// R284 (0465, owner decision 10 Dec 2026: "Studio opts in"): team-chat photos / voice notes older than the period a studio admin
// chose in Settings (Off by default / 30 days / 90 days / 1 year) are removed from Storage. The database decides what is due
// (chat_file_retention_due: Helm emergency stop off, the studio opted in and its 7-day grace period is over, not the sample
// studio / a sample master / suspended / cancelled / read-only / trial deletion, bucket chat-media, first folder exactly the
// studio id, referenced by ONE live photo / voice message of that studio older than the cutoff).
// This file checks every row AGAIN before anything is removed (defence in depth): a row that fails any check is dropped and
// counted as "refused", never removed. Then, per studio:
//   1  chat_file_retention_record(studio, 'planned', items)  BEFORE the delete - the database re-checks every item and answers
//      with the accepted ones; ONLY names both sides accepted are removed;
//   2  storage.from("chat-media").remove(names)  at most REMOVE_BATCH names per call;
//   3  chat_file_retention_record(studio, 'removed' | 'failed', items)  AFTER - 'removed' is accepted by the database only when
//      Storage no longer has the object; the chat then shows "File removed after N days (studio setting)".
// A row the database lists as planned but no longer in Storage (an earlier run removed it but could not record it) is only
// recorded, never removed again. Runs again and again safely. No customer data is logged: counts only. Never throws.

export const CHAT_BUCKET = "chat-media";                                  // the ONLY bucket this file ever touches
export const SAMPLE_ORG_ID = "00000000-0000-4000-8000-000000000001";     // the Helm sample studio: never
export const SAMPLE_MASTER_ID = "a5a5a5a5-0166-4000-8000-000000000001";  // the 0166 Helm Sample Master: never
export const NEVER_ORGS = Object.freeze([SAMPLE_ORG_ID, SAMPLE_MASTER_ID]);
export const REMOVE_BATCH = 100;   // names per Storage remove call
export const MAX_ROWS = 200;       // rows looked at per run, at most (the database caps at 500)

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;   // lower case, as Postgres writes uuid::text
// <studio id>/<conversation id>/<file>.<ext> - the shape uploadMedia() writes (store-api.js CHAT_MEDIA_KEY), nothing else
const KEY = /^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/[0-9a-fA-F-]{36}\/[A-Za-z0-9-]{1,64}\.[a-z0-9]{2,5}$/;

// one row from chat_file_retention_due -> { org, message, name, gone } or null (refused)
export function checkChatRow(row) {
  if (!row || typeof row !== "object") return null;
  const org = row.org_id, message = row.message_id, bucket = row.bucket, name = row.name;
  if (typeof org !== "string" || typeof message !== "string" || typeof bucket !== "string" || typeof name !== "string") return null;
  if (!UUID.test(org) || !UUID.test(message) || NEVER_ORGS.includes(org)) return null;
  if (bucket !== CHAT_BUCKET) return null;
  if (name.length > 200 || name.includes("..") || name.includes("\\") || /[\u0000-\u001f\u007f]/.test(name)) return null;
  const m = KEY.exec(name);
  if (!m || m[1] !== org || !name.startsWith(org + "/")) return null;
  const days = Number(row.days);
  if (![30, 90, 365].includes(days)) return null;
  // planned earlier and no longer in Storage: only record it (never call Storage for it)
  const gone = row.in_storage === false && row.planned === true;
  if (row.in_storage === false && !gone) return null;
  return { org, message, name, gone };
}

// rows -> { byOrg: Map(org -> { remove: [{message, name}], gone: [{message, name}] }), planned, refused }. Pure: no I/O.
// A name is planned once (duplicates dropped).
export function planChatRemovals(rows) {
  const all = Array.isArray(rows) ? rows : [];
  const list = all.slice(0, MAX_ROWS);
  const byOrg = new Map(), seen = new Set();
  let refused = all.length > MAX_ROWS ? all.length - MAX_ROWS : 0, planned = 0;
  for (const row of list) {
    const ok = checkChatRow(row);
    if (!ok) { refused++; continue; }
    if (seen.has(ok.name)) continue;
    seen.add(ok.name);
    if (!byOrg.has(ok.org)) byOrg.set(ok.org, { remove: [], gone: [] });
    byOrg.get(ok.org)[ok.gone ? "gone" : "remove"].push({ message: ok.message, name: ok.name });
    planned++;
  }
  return { byOrg, planned, refused };
}

// which of a batch Storage says it removed: only names that were in the batch count (anything else is ignored)
export function removedNames(batchNames, data) {
  const want = new Set(batchNames), got = new Set();
  for (const o of Array.isArray(data) ? data : []) {
    const n = o && typeof o === "object" ? o.name : null;
    if (typeof n === "string" && want.has(n)) got.add(n);
  }
  return [...got];
}

const items = (list) => list.map((x) => ({ message_id: x.message, name: x.name }));
const missingFn = (e) => /PGRST202|42883/.test(String((e && e.code) || ""));

// the names the database accepted (a row it did not return is not accepted)
async function record(admin, org, stage, list, out) {
  if (!list.length) return new Set();
  try {
    const { data, error } = await admin.rpc("chat_file_retention_record", { p_org: org, p_stage: stage, p_items: items(list) });
    if (error) { out.errors.push(error); return new Set(); }
    const ok = new Set();
    for (const r of Array.isArray(data) ? data : []) if (r && typeof r.name === "string") ok.add(r.name);
    return ok;
  } catch (e) { out.errors.push(e); return new Set(); }
}

// One clean-up run. admin = the service-role Supabase client. Never throws: every error is returned in `errors`
// (log-safe tags are made by the caller) and the files simply wait for the next run.
/** @param {any} admin @param {{ limit?: number, overBudget?: () => boolean }} [opts] */
export async function removeChatFiles(admin, { limit = MAX_ROWS, overBudget = () => false } = {}) {
  const out = { due: 0, planned: 0, refused: 0, accepted: 0, removed: 0, recorded: 0, failed: 0, studios: 0, missing: false, errors: [] };
  let rows;
  try {
    const { data, error } = await admin.rpc("chat_file_retention_due", { p_limit: Math.min(Math.max(1, Number(limit) || MAX_ROWS), MAX_ROWS) });
    if (error) { if (missingFn(error)) out.missing = true; else out.errors.push(error); return out; }
    rows = Array.isArray(data) ? data : [];
  } catch (e) { out.errors.push(e); return out; }
  out.due = rows.length;
  if (!rows.length) return out;
  const plan = planChatRemovals(rows);
  out.planned = plan.planned; out.refused = plan.refused;
  for (const [org, p] of plan.byOrg) {
    if (overBudget()) break;   // the rest stay for the next run
    out.studios++;
    // already gone (an earlier run removed them): record only
    if (p.gone.length) out.recorded += (await record(admin, org, "removed", p.gone, out)).size;
    if (!p.remove.length) continue;
    // 1) BEFORE: the database re-checks and records every item; only the accepted ones go
    const accepted = await record(admin, org, "planned", p.remove, out);
    const go = p.remove.filter((x) => accepted.has(x.name));
    out.accepted += go.length;
    // 2) remove, one bucket (chat-media), <= REMOVE_BATCH names per call
    for (let i = 0; i < go.length; i += REMOVE_BATCH) {
      if (overBudget()) break;   // planned rows wait: the next run lists them again
      const batch = go.slice(i, i + REMOVE_BATCH), names = batch.map((x) => x.name);
      let res;
      try { res = await admin.storage.from(CHAT_BUCKET).remove(names.slice()); } catch (e) { res = { data: null, error: e }; }
      const gone = res && !res.error ? new Set(removedNames(names, res.data)) : new Set();
      if (res && res.error) out.errors.push(res.error);
      const done = batch.filter((x) => gone.has(x.name)), notDone = batch.filter((x) => !gone.has(x.name));
      out.removed += done.length;
      // 3) AFTER: removed (the database checks Storage no longer has it) / failed (listed again next run)
      if (done.length) out.recorded += (await record(admin, org, "removed", done, out)).size;
      if (notDone.length) { out.failed += notDone.length; await record(admin, org, "failed", notDone, out); }
    }
  }
  return out;
}
