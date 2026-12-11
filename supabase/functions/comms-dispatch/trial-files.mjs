// R282 (0463, owner 9 Dec 2026): the uploaded files of free-trial studios whose data the trial deletion has ALREADY deleted.
// The database decides what is due (trial_retention_files_due: deletion switched on, schedule 'deleted', _trial_retention_block =
// 'already_deleted', not the sample master / 00000000 template, a studio-upload bucket, first folder exactly the studio id).
// This file checks every row AGAIN before anything is removed (defence in depth): a row that fails any check is dropped and
// counted as "refused", never removed. Supabase Storage removes files only through the Storage API (service key), so
// comms-dispatch removes exactly the names planned here - nothing else - and records the result with
// trial_retention_files_mark. Studios that are due but have NO file left (never uploaded anything, or cleaned by hand) are
// recorded first with trial_retention_files_mark_empty (files_left = 0, last check = now; it removes nothing), so they are
// looked at again at most once a day instead of on every run. No customer data is logged: counts only.

// the buckets Helm writes studio files to, each under <studio id>/... (0009 / 0016 / 0027 / 0038 / 0041 / 0048 / 0069 / 0256).
// NOT here on purpose: helm-manual (Helm's own manual) and upload-quarantine (<bucket>/<studio>/..., the upload checker's).
export const TRIAL_FILE_BUCKETS = Object.freeze(["booklet-snapshots", "chat-media", "event-docs", "invite-media", "member-avatars", "task-proof", "vendor-invoices"]);
export const SAMPLE_ORG_ID = "00000000-0000-4000-8000-000000000001";   // the Helm template studio: never
export const SAMPLE_MASTER_ID = "a5a5a5a5-0166-4000-8000-000000000001";  // the 0166 Helm Sample Master: never
export const NEVER_ORGS = Object.freeze([SAMPLE_ORG_ID, SAMPLE_MASTER_ID]);
export const REMOVE_BATCH = 100;   // names per Storage remove call
export const MAX_ROWS = 1000;      // rows looked at per run, at most

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;   // lower case, as Postgres writes uuid::text

// one row from trial_retention_files_due -> { org, bucket, name } or null (refused)
export function checkFileRow(row, allowlist = TRIAL_FILE_BUCKETS) {
  if (!row || typeof row !== "object") return null;
  const org = row.org_id, bucket = row.bucket, name = row.name;
  if (typeof org !== "string" || typeof bucket !== "string" || typeof name !== "string") return null;
  if (!UUID.test(org) || NEVER_ORGS.includes(org)) return null;
  if (!Array.isArray(allowlist) || !allowlist.includes(bucket)) return null;
  if (name.length <= org.length + 1 || name.length > 1024) return null;
  if (!name.startsWith(org + "/")) return null;
  const parts = name.split("/");
  if (parts[0] !== org) return null;
  if (name.includes("..") || name.includes("\\") || /[\u0000-\u001f\u007f]/.test(name)) return null;
  if (parts.some((p) => p === "" || p === ".")) return null;   // no empty folder ("a//b", trailing "/") and no "."
  return { org, bucket, name };
}

// rows -> { batches: [{ bucket, names }], perOrg: { org: count }, planned, refused }. Pure: no I/O.
// Duplicates are planned once. Batches hold at most REMOVE_BATCH names of ONE bucket.
export function planFileRemovals(rows, allowlist = TRIAL_FILE_BUCKETS) {
  const list = Array.isArray(rows) ? rows.slice(0, MAX_ROWS) : [];
  const byBucket = new Map(), perOrg = {}, seen = new Set();
  let refused = Array.isArray(rows) && rows.length > MAX_ROWS ? rows.length - MAX_ROWS : 0, planned = 0;
  for (const row of list) {
    const ok = checkFileRow(row, allowlist);
    if (!ok) { refused++; continue; }
    const key = ok.bucket + "\n" + ok.name;
    if (seen.has(key)) continue;
    seen.add(key);
    if (!byBucket.has(ok.bucket)) byBucket.set(ok.bucket, []);
    byBucket.get(ok.bucket).push(ok.name);
    perOrg[ok.org] = (perOrg[ok.org] || 0) + 1;
    planned++;
  }
  const batches = [];
  for (const [bucket, names] of byBucket) {
    for (let i = 0; i < names.length; i += REMOVE_BATCH) batches.push({ bucket, names: names.slice(i, i + REMOVE_BATCH) });
  }
  return { batches, perOrg, planned, refused };
}

// the studio a planned name belongs to (its first folder; planFileRemovals already proved it is a studio id)
export function orgOfName(name) { return String(name).split("/")[0]; }

// which planned names Storage says it removed: only names that were in this batch count (anything else is ignored)
export function removedNames(batchNames, data) {
  const want = new Set(batchNames), got = new Set();
  for (const o of Array.isArray(data) ? data : []) {
    const n = o && typeof o === "object" ? o.name : null;
    if (typeof n === "string" && want.has(n)) got.add(n);
  }
  return [...got];
}

const missingFn = (e) => /PGRST202|42883/.test(String((e && e.code) || ""));

// One clean-up run. admin = the service-role Supabase client. Removes ONLY the planned names, one Storage call per batch,
// then records per studio: removed this run, left = planned - removed. Never throws: every error is returned in `errors`
// (log-safe tags are made by the caller) and the files simply wait for the next run.
/** @param {any} admin @param {{ allowlist?: readonly string[], limit?: number, overBudget?: () => boolean }} [opts] */
export async function removeTrialFiles(admin, { allowlist = TRIAL_FILE_BUCKETS, limit = 200, overBudget = () => false } = {}) {
  const out = { due: 0, planned: 0, refused: 0, removed: 0, left: 0, failed: 0, studios: 0, marked: 0, empty: 0, missing: false, errors: [] };
  // R284 review: due studios with nothing left in the seven buckets -> "0 left, checked now" (two columns; removes nothing).
  // An older database without the function is fine (skipped); any other error is reported and the run goes on.
  try {
    const { data, error } = await admin.rpc("trial_retention_files_mark_empty");
    if (error) { if (!missingFn(error)) out.errors.push(error); }
    else { const n = Number(data); out.empty = Number.isFinite(n) && n > 0 ? Math.floor(n) : 0; }
  } catch (e) { out.errors.push(e); }
  let rows;
  try {
    const { data, error } = await admin.rpc("trial_retention_files_due", { p_limit: limit });
    if (error) { if (missingFn(error)) out.missing = true; else out.errors.push(error); return out; }
    rows = Array.isArray(data) ? data : [];
  } catch (e) { out.errors.push(e); return out; }
  out.due = rows.length;
  if (!rows.length) return out;
  const plan = planFileRemovals(rows, allowlist);
  out.planned = plan.planned; out.refused = plan.refused;
  const removedBy = {};
  for (const b of plan.batches) {
    if (overBudget()) break;   // the rest stay for the next run
    let res;
    try { res = await admin.storage.from(b.bucket).remove(b.names.slice()); } catch (e) { res = { data: null, error: e }; }
    if (res && res.error) { out.failed += b.names.length; out.errors.push(res.error); continue; }
    const gone = removedNames(b.names, res && res.data);
    for (const n of gone) { const o = orgOfName(n); removedBy[o] = (removedBy[o] || 0) + 1; }
    out.removed += gone.length;
  }
  // A full list (limit reached) may have cut the LAST studio's files short (the database sorts by studio): count again what
  // is still listed, so a studio with more files is never recorded as "0 left" (that would rest it for a day). Read only.
  let still = null;
  if (rows.length >= limit) {
    try {
      const { data, error } = await admin.rpc("trial_retention_files_due", { p_limit: limit });
      if (!error && Array.isArray(data)) { still = {}; for (const r of data) { const o = r && r.org_id; if (typeof o === "string") still[o] = (still[o] || 0) + 1; } }
    } catch (_) { still = null; }
  }
  const lastOrg = rows.length >= limit && rows[rows.length - 1] ? rows[rows.length - 1].org_id : null;
  for (const org of Object.keys(plan.perOrg)) {
    const removed = removedBy[org] || 0;
    let left = Math.max(0, plan.perOrg[org] - removed);
    if (still) left = Math.max(left, still[org] || 0);
    else if (org === lastOrg) left = Math.max(left, 1);   // could not count again: keep it on the list for the next run
    out.studios++; out.left += left;
    try {
      const { error } = await admin.rpc("trial_retention_files_mark", { p_org: org, p_removed: removed, p_left: left });
      if (error) out.errors.push(error); else out.marked++;
    } catch (e) { out.errors.push(e); }
  }
  return out;
}
