#!/usr/bin/env node
/* R330 (speed round 2, "lists"): the narrowed reads give the same answers as the reads they replace. Pure Node, no browser,
 * no network. The SHIPPING code is lifted out of public/store-api.js (and the page files) and run against a small in-memory
 * stand-in of the database API (filters / order / range as PostgREST applies them), next to the old read of the same rows. */
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const rd = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const S = rd('public/store-api.js'), CAL = rd('public/calendar.html'), DASH = rd('public/shell-b-dash.js'), MONEY = rd('public/shell-b-money.js'),
  DASHP = rd('public/dashboard.html'), TRAIL = rd('public/nav-trail.js');
let n = 0; const t = async (name, f) => { await f(); n++; console.log('  ok - ' + name); };
const J = (o) => JSON.parse(JSON.stringify(o));

// a method / function body out of the store, by its first line
function lift(head, src = S) {
  const a = src.indexOf(head); assert.ok(a >= 0, 'found: ' + head);
  let i = src.indexOf('{', a + head.length - 1), d = 0;
  for (; i < src.length; i++) { if (src[i] === '{') d++; else if (src[i] === '}' && --d === 0) break; }
  return src.slice(a, i + 1);
}

/* ---------- an in-memory PostgREST stand-in (only what these reads use) ---------- */
const NULL = Symbol('null');
function parseList(v) { return v.replace(/^\(|\)$/g, '').split(',').map((x) => x.replace(/^"(.*)"$/, '$1')); }
function cond(col, op, val) {   // one PostgREST condition -> row => true / false / null (SQL three-valued)
  return (r) => {
    const x = r[col];
    if (op === 'is') return val === 'null' ? x == null : null;
    if (x == null) return null;
    if (op === 'eq') return String(x) === val;
    if (op === 'neq') return String(x) !== val;
    if (op === 'in') return parseList(val).includes(String(x));
    if (op === 'lt') return String(x) < val;
    throw new Error('op ' + op);
  };
}
function orCond(expr) {   // "a.is.null,b.eq.,c.not.in.(x,y)"
  const parts = []; let d = 0, cur = '';
  for (const ch of expr) { if (ch === '(') d++; if (ch === ')') d--; if (ch === ',' && !d) { parts.push(cur); cur = ''; } else cur += ch; }
  parts.push(cur);
  const fs = parts.map((p) => { const m = /^([a-z_]+)\.(not\.)?([a-z]+)\.(.*)$/.exec(p); assert.ok(m, 'or part ' + p);
    const c = cond(m[1], m[3], m[4]); return m[2] ? (r) => { const v = c(r); return v == null ? null : !v; } : c; });
  return (r) => { let unknown = false; for (const f of fs) { const v = f(r); if (v === true) return true; if (v == null) unknown = true; } return unknown ? null : false; };
}
function table(rows) {
  const calls = [];
  const from = (name) => {
    const q = { sel: '*', fs: [], ord: [], lim: null, rng: null, name };
    const api = {
      select(s) { q.sel = s; return api; },
      eq(c, v) { q.fs.push(cond(c, 'eq', String(v))); return api; },
      neq(c, v) { q.fs.push(cond(c, 'neq', String(v))); return api; },
      in(c, v) { q.fs.push(cond(c, 'in', '(' + v.join(',') + ')')); return api; },
      is(c, v) { assert.equal(v, null); q.fs.push(cond(c, 'is', 'null')); return api; },
      not(c, op, v) { const f = cond(c, op, v === null ? 'null' : String(v)); q.fs.push((r) => { const x = f(r); return x == null ? null : !x; }); return api; },
      or(e) { q.fs.push(orCond(e)); return api; },
      order(c, o) { q.ord.push([c, !o || o.ascending !== false]); return api; },
      limit(k) { q.lim = k; return api; },
      range(a, b) { q.rng = [a, b]; return api; },
      then(res, rej) { return Promise.resolve(run()).then(res, rej); },
    };
    function pick(r) {
      if (q.sel === '*') return J(r);
      const o = {};
      for (const part of q.sel.split(',')) {
        const m = /^(?:([a-z_]+):)?([a-z_]+)(?:(->>|->)([a-z_]+))?$/.exec(part); assert.ok(m, 'select part ' + part);
        const key = m[1] || m[2]; let v = r[m[2]];
        if (m[3]) { v = v && typeof v === 'object' ? v[m[4]] : undefined; if (v === undefined) v = null; else if (m[3] === '->>' && v !== null) v = typeof v === 'object' ? JSON.stringify(v) : String(v); }
        o[key] = v === undefined ? null : J(v);
      }
      return o;
    }
    function run() {
      calls.push({ table: name, select: q.sel });
      let a = rows[name].filter((r) => q.fs.every((f) => f(r) === true));
      a = a.slice().sort((x, y) => { for (const [c, asc] of q.ord) { const u = x[c], v = y[c]; if (u === v) continue; if (u == null) return asc ? 1 : -1; if (v == null) return asc ? -1 : 1; return (u < v ? -1 : 1) * (asc ? 1 : -1); } return 0; });
      if (q.rng) a = a.slice(q.rng[0], q.rng[1] + 1); if (q.lim != null) a = a.slice(0, q.lim);
      return { data: a.map(pick), error: null };
    }
    return api;
  };
  return { from, calls };
}
async function sbAll(build) { let out = []; for (let off = 0; ; off += 1000) { const { data } = await build().range(off, off + 999); out = out.concat(data); if (data.length < 1000) return out; } }

/* ---------- seeded data: every status the database allows, mixed case where the column is free text ---------- */
let seed = 7; const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const pickOf = (a) => a[Math.floor(rnd() * a.length)];
const uuid = (i) => ('00000000' + i.toString(16)).slice(-8) + '-0000-4000-8000-' + ('000000000000' + (i * 7919).toString(16)).slice(-12);
const day = (k) => new Date(Date.UTC(2026, 0, 1) + k * 864e5).toISOString();
const LEADS = Array.from({ length: 2600 }, (_, i) => ({ id: uuid(i + 1), name: 'Lead ' + i, status: pickOf([null, '', 'new', 'New', 'contacted', 'qualified', 'discovery', 'quoted', 'Quoted', 'won', 'lost', 'LOST', 'converted']),
  quote_id: rnd() < 0.3 ? uuid(90000 + i) : null, event_date: rnd() < 0.2 ? null : rnd() < 0.05 ? 'soon' : day(Math.floor(rnd() * 500)).slice(0, 10), event_type: pickOf(['Wedding', 'Birthday', null]),
  guest_count: rnd() < 0.5 ? null : Math.floor(rnd() * 900), is_demo: rnd() < 0.1, created_at: day(Math.floor(rnd() * 730) - 100), updated_at: day(Math.floor(rnd() * 20)), phone: '9', notes: 'x'.repeat(50) }));
const TASK_ST = ['unassigned', 'assigned', 'accepted', 'rejected', 'in_progress', 'completed', 'cancelled'];
const TASKS = Array.from({ length: 2300 }, (_, i) => ({ id: uuid(500000 + i), quote_id: uuid(1 + Math.floor(rnd() * 300)), crew_id: rnd() < 0.15 ? null : uuid(700000 + Math.floor(rnd() * 40)),
  title: 'T' + i, status: pickOf(TASK_ST), org_id: 'o', category: pickOf(['Decor', 'Food', 'Sound']), verify_status: pickOf(['unverified', 'pending', 'passed', 'rejected']), assignee_kind: pickOf(['in_house', 'outsourced']), assignee_name: pickOf(['A', 'B', 'Vendor C']) }));

await t('calendar clash check: the server leaves out finished tasks - the same live tasks as reading all and dropping them', async () => {
  const body = lift('const resP = ', S); assert.ok(/ofEvents\(\(\) => supa\.from\("event_tasks"\)\.select\("quote_id,crew_id,status"\)/.test(S));
  const m = /\.not\("status", "in", "(\([^"]+\))"\)/.exec(S.slice(S.indexOf('select("quote_id,crew_id,status")'))); assert.ok(m, 'status filter');
  const db = table({ event_tasks: TASKS });
  const keep = (a) => a.filter((t) => !['done', 'completed', 'cancelled'].includes(String(t.status || '').toLowerCase()));   // load()'s own filter (still there)
  assert.ok(S.includes('tasks = (tasks || []).filter((t) => !["done", "completed", "cancelled"].includes(String(t.status || "").toLowerCase()));'));
  const old = keep(await sbAll(() => db.from('event_tasks').select('id,quote_id,crew_id,title,status').eq('org_id', 'o').not('crew_id', 'is', null).order('id')));
  const neu = keep(await sbAll(() => db.from('event_tasks').select('quote_id,crew_id,status').eq('org_id', 'o').not('crew_id', 'is', null).not('status', 'in', m[1]).order('id')));
  assert.deepEqual(neu, old.map((x) => ({ quote_id: x.quote_id, crew_id: x.crew_id, status: x.status })));
  assert.ok(neu.length > 100 && neu.length < old.length * 1.01 && body.length > 0);
});

await t('calendar lead markers: listDatedOpen + the page filter = the page filter on every lead, same order', async () => {
  const fn = lift('async listDatedOpen() {');
  const pageFilter = new Function('rows', 'validDate', 'return ' + /return \(rows\|\|\[\]\)\.filter\((l=>[^;]+)\);/.exec(CAL)[1].replace(/^/, '(rows||[]).filter(') + ')');
  const validDate = (d) => /^\d{4}-\d{2}-\d{2}$/.test(String(d || ''));
  const db = table({ leads: LEADS });
  const leads = { list: () => sbAll(() => db.from('leads').select('*').order('updated_at', { ascending: false }).order('id', { ascending: false })) };
  const run = new Function('mode', 'supa', 'sbAll', 'memoRead', 'shareInflight', 'isMissingColumn', 'leads', 'readLeadsLs', 'const MEMO_LIST_MS = 8000; return ({' + fn + '}).listDatedOpen();');
  const neu = await run('supabase', db, sbAll, (k, ms, f) => f(), (k, f) => f(), () => false, leads, () => []);
  const all = await leads.list();
  const shape = (a) => a.map((l) => [l.id, l.name, l.event_date, l.event_type, l.guest_count, l.is_demo, l.event_time || '', l.venue || '']);
  assert.deepEqual(shape(pageFilter(neu, validDate)), shape(pageFilter(all, validDate)));
  assert.ok(pageFilter(all, validDate).length > 200 && neu.length < all.length / 2);
  assert.match(CAL, /BPStore\.leads\.listDatedOpen\?BPStore\.leads\.listDatedOpen\(\):BPStore\.leads\.list\(\)/);
});

await t('dashboard + business: listStats gives every count, tile, percentage and the Follow-ups list of listLite', async () => {
  const fn = lift('async listStats() {');
  const db = table({ leads: LEADS });
  const lite = await sbAll(() => db.from('leads').select('id,name,status,quote_id,created_at,updated_at,event_type,event_date').order('updated_at', { ascending: false }).order('id', { ascending: false }));
  const run = new Function('mode', 'supa', 'sbAll', 'memoRead', 'shareInflight', 'readLeadsLs', 'const MEMO_LIST_MS = 8000; return ({' + fn + '}).listStats();');
  const st = await run('supabase', db, sbAll, (k, ms, f) => f(), (k, f) => f(), () => []);
  assert.equal(st.length, lite.length, 'every lead exactly once');
  // the shipping rules (dashboard fallbacks = shell-b.js HelmLeadRules)
  const R = new Function(lift('function uncontacted(l) {', DASH) + lift('function leadConverted(l) {', DASH) + lift('function leadConv(list) {', DASH) + lift('function dpBack(list, t, nowT, days) {', DASH) +
    'return { uncontacted, leadConverted, leadConv, dpBack };')();
  const leadConvAll = new Function(lift('function leadConvAll(list) {', MONEY) + 'return leadConvAll;')();
  const openOf = (L) => L.filter(function (l) { var s = String(l.status || 'new'); return !l.quote_id && s !== 'lost' && s !== 'won' && s !== 'converted'; }).length;
  assert.ok(DASH.includes('var openLeads = leads.filter(function (l) { var s = String(l.status || "new"); return !l.quote_id && s !== "lost" && s !== "won" && s !== "converted"; });'));
  const nowT = Date.parse(day(400));
  const view = (L) => ({ n: L.length, conv: R.leadConv(L), conv2: leadConvAll(L), open: openOf(L),
    stale: L.filter(R.uncontacted).map((l) => [l.id, l.name, l.event_type, l.event_date, l.created_at]),
    tiles: [7, 30, 182, 365].map((d) => { const w = R.dpBack(L, (l) => Date.parse(l.created_at), nowT, d); return [w.cur, w.prev, R.leadConv(w.items)]; }),
    month: L.filter((l) => { const x = new Date(l.created_at); return x.getUTCFullYear() === 2026 && x.getUTCMonth() === 5; }).length, any: L.length > 0, few: L.length > 2 });
  assert.deepEqual(view(st), view(lite));
  assert.ok(view(lite).stale.length > 300 && view(lite).conv.conv > 300);
  assert.ok(DASH.includes('S().leads.listStats ? S().leads.listStats()') && MONEY.includes('S().leads.listStats ? S().leads.listStats()'));
});

await t('dashboard: one quotes request - pageHead is page({limit 25}) cut from the shared 500 (rows, hasMore, next offset)', async () => {
  const QUOTES = Array.from({ length: 640 }, (_, i) => ({ id: uuid(i + 1), updated_at: day(i % 37), code: 'C' + i }));
  const db = table({ quotes: QUOTES });
  const PAGE_SIZE = 25, pageLimit = (k) => Math.max(1, Math.min(500, parseInt(k, 10) || PAGE_SIZE));
  const sbPage = new Function('pageLimit', 'pageOffset', 'return ' + lift('async function sbPage(query, o) {'))(pageLimit, (k) => Math.max(0, parseInt(k, 10) || 0));
  const page = (o) => sbPage(db.from('quotes').select('id').order('updated_at', { ascending: false }).order('id', { ascending: false }), o);
  for (const total of [640, 500, 30, 25, 3, 0]) {
    const rowsOf = QUOTES.slice(0, total), db2 = table({ quotes: rowsOf });
    const page2 = (o) => sbPage(db2.from('quotes').select('id').order('updated_at', { ascending: false }).order('id', { ascending: false }), o);
    let bigCalls = 0;
    const quotes = { pageBig: async (o) => { bigCalls++; return page2(Object.assign({}, o, { offset: 0, limit: 500 })); } };
    const head = new Function('pageLimit', 'quotes', 'return ({' + lift('async pageHead(o) {') + '}).pageHead;')(pageLimit, quotes);
    assert.deepEqual(await head({ sort: 'updated' }), await page2({ sort: 'updated' }), 'total ' + total);
    assert.equal(bigCalls, 1);
  }
  assert.ok(page);
  assert.match(DASHP, /!offset && BPStore\.quotes\.pageHead && document\.documentElement\.hasAttribute\("data-dash"\) \? BPStore\.quotes\.pageHead\(\{ sort: "updated" \}\)/);
  assert.ok(DASH.includes('S().quotes.pageBig ? S().quotes.pageBig({ sort: "updated" })') && MONEY.includes('S().quotes.pageBig ? S().quotes.pageBig({ sort: "updated" })'));
  assert.match(S, /const k = "quotes\.list\.pageBig:"/, 'a write drops the shared in-flight answer (prefix quotes.list)');
});

await t('Recent activity: audit.feed = what the card reads from audit.list (who, what, area, when, code / title / name)', async () => {
  const AUD = Array.from({ length: 40 }, (_, i) => ({ id: uuid(i + 1), at: day(i), actor: i % 3 ? uuid(9) : null, actor_email: i % 5 ? 'a@x' : 'helm:maintenance', action: pickOf(['insert', 'update', 'delete']), entity: pickOf(['leads', 'quotes', 'event_tasks']),
    changed: i % 7 === 0 ? null : { code: i % 2 ? 'Q-' + i : null, title: i % 3 ? 'T' + i : '', name: i % 4 ? null : 'N' + i, other: 'x'.repeat(300), n: i }, entity_id: 'e', quote_id: null, org_id: 'o' }));
  const db = table({ audit_log: AUD });
  const aud = new Function('supa', 'isMissingColumn', 'return ({' + lift('async feed(limit) {') + ', list(o) { throw new Error("no"); } });')(db, () => false);
  const feed = await aud.feed(12);
  const full = (await db.from('audit_log').select('*').order('at', { ascending: false }).limit(12)).data;
  const card = (r) => { const ch = r.changed && typeof r.changed === 'object' ? r.changed : {}; return [r.id, r.at, r.actor, r.actor_email, r.action, r.entity, String(ch.code || ch.title || ch.name || ''), r.actor_name]; };
  assert.deepEqual(feed.map(card), full.map(card));
  assert.ok(JSON.stringify(feed).length < JSON.stringify(full).length / 2, "smaller");
  assert.equal(DASH.split('S().audit.feed ? S().audit.feed(12) : S().audit.list({ limit: 12 })').length - 1, 2);
});

await t('Insights: tasks of the period, 100 events a request, joined in id order = the old all-tasks read filtered to the period', async () => {
  assert.ok(S.includes('.order("id")))).then((a) => [].concat(...a).sort((x, y) => (x.id < y.id ? -1 : x.id > y.id ? 1 : 0)));'));
  assert.ok(S.includes('const evP = noMargins ? quotes.listDays() : quotes.list();'));
  const db = table({ event_tasks: TASKS });
  const ids = [...new Set(TASKS.map((x) => x.quote_id))].filter(() => rnd() < 0.7);
  const cols = /const TASK_COLS = "([^"]+)"/.exec(S)[1];
  const parts = []; for (let i = 0; i < ids.length; i += 100) parts.push(ids.slice(i, i + 100));
  const neu = [].concat(...await Promise.all(parts.map((p) => sbAll(() => db.from('event_tasks').select(cols).in('quote_id', p).order('id'))))).sort((x, y) => (x.id < y.id ? -1 : x.id > y.id ? 1 : 0));
  const set = new Set(ids), old = (await sbAll(() => db.from('event_tasks').select('id,category,status,verify_status,assignee_kind,assignee_name,quote_id').order('id'))).filter((x) => set.has(x.quote_id));
  assert.deepEqual(neu, old); assert.ok(parts.length >= 2);
});

await t('Calendar quotes: QUOTE_CAL_COLS keeps every field the calendar draws or checks; QUOTE_DAY_COLS the period day', async () => {
  const cols = /const QUOTE_CAL_COLS = ("[^;]+);/.exec(S)[1].replace(/"\s*\+\s*"/g, '').replace(/"/g, '');
  for (const c of ['id', 'code', 'title', 'event_type', 'status', 'lifecycle_stage', 'approval_status', 'event_date', 'event_time', 'updated_at', 'client_venue:client->>venue', 'client_address:client->>address', 'client_city:client->>city', 'pricing_guests:pricing->guests', 'client_guests:client->>guests'])
    assert.ok(cols.split(',').includes(c), c);
  assert.match(S, /const QUOTE_DAY_COLS = "id,event_date,created_at";/);
  assert.match(S, /dayEvents \|\| quotes\.listCal\(\)/);
});

await t('Calendar / event clash card: staff + partners by id and name only; one-event day skips the double-booking reads', async () => {
  assert.match(S, /const namesOf = \(table\) => sbAll\(\(\) => supa\.from\(table\)\.select\("id,name"\)\.order\("id"\)\);/);
  assert.match(S, /const solo = !!\(opts && opts\.conflictsOnly && ids && ids\.length < 2\);/);
  assert.match(S, /await this\.load\(day, \{ conflictsOnly: true \}\);/);
  // the clash rules that need two events (partner, staff, venue) - unchanged
  assert.ok(S.includes('if (qset.size > 1) { const v = vendById[vid];') && S.includes('if (qset.size > 1) { const p = staffById[sid];') && S.includes('if (uniq.length < 2) return;'));
});

await t('shared reads are not dropped by: recent_touch (only recently opened), a tidy-up that moved nothing, read-only quote / lead calls', async () => {
  assert.match(S, /recent_touch: \{ reads: \/\\\/rest\\\/v1\\\/rpc\\\/recent_list\(\\\?\|\$\)\/, memo: \[\] \}/);
  const blk = lift('if (method === "POST" && /\\/rest\\/v1\\/rpc\\/discard_empty_drafts(\\?|$)/.test(u)) {');
  let dropped = 0; const mk = (ok, body) => ({ ok, clone: () => ({ json: async () => body }) });
  for (const [resp, want] of [[mk(true, { discarded: 0 }), 0], [mk(true, { discarded: 2 }), 1], [mk(false, {}), 1], [mk(true, null), 1]]) {
    dropped = 0;
    const f = new Function('method', 'u', 'timedFetch', 'readCache', 'memoClear', 'swrClear', 'input', 'init', blk.replace(/^if[^{]+\{/, '').replace(/\}$/, ''));
    const r = await f('POST', '/rest/v1/rpc/discard_empty_drafts', async () => resp, { clear() { dropped++; } }, () => {}, () => {}, '', {});
    assert.equal(r, resp); assert.equal(dropped, want, JSON.stringify(want));
  }
  const ro = /const READ_ALSO = new Set\(\[([^\]]+)\]\)/.exec(S)[1].replace(/\s/g, '').split(',').map((x) => x.replace(/"/g, ''));
  for (const k of ro) { assert.ok(!/^(add|set|update|remove|create|confirm|cancel|restore|resume|reissue|rebrand|convert|unlink|archive(?!dList|Facets)|discard|start)/.test(k), k);
    const h = new RegExp('\\n    (async )?' + k + '[ (:]'); const m = h.exec(S); assert.ok(m, k);
    const body = S.slice(m.index + 1, m.index + 1200).split(/\n    (?:async )?[a-zA-Z_]+[:(]/)[0]; assert.ok(!/\.(insert|update|upsert|delete)\(|rpc\("(resume|set|move|cancel|restore)/.test(body), k + ' reads only'); }
  assert.ok(!ro.includes('resumeLinks') && !ro.includes('archivePage'));
  assert.match(TRAIL, /tk !== lastTouch\) \{ lastTouch = tk; api\.touch\(href, current\.title, kind\)/);
});

await t('version check per tab: a known answer is kept per database + person for 10 minutes; unknown / other person = asked again', async () => {
  const ss = new Map(); const sessionStorage = { getItem: (k) => (ss.has(k) ? ss.get(k) : null), setItem: (k, v) => ss.set(k, String(v)), removeItem: (k) => ss.delete(k) };
  const code = lift('function schemaTabOwner() {') + lift('function schemaTabGet() {') + lift('function schemaTabSet(i) {');
  const mk = (user, url) => new Function('sessionStorage', 'CFG', 'currentUser', 'Date', 'const SCHEMA_TAB_KEY = "bp_schema_v1", SCHEMA_TAB_MS = 600000;' + code + 'return { get: schemaTabGet, set: schemaTabSet };')(sessionStorage, { url }, user, Date);
  const a = mk({ id: 'u1' }, 'https://x.supabase.co'); assert.equal(a.get(), null);
  a.set({ version: 503, applied: [412, 424, 427], known: true });
  assert.deepEqual(a.get(), { version: 503, applied: [412, 424, 427], known: true });
  assert.equal(mk({ id: 'u2' }, 'https://x.supabase.co').get(), null, 'another person');
  assert.equal(mk({ id: 'u1' }, 'https://y.supabase.co').get(), null, 'another database');
  const old = JSON.parse(ss.get('bp_schema_v1')); old.t -= 600001; ss.set('bp_schema_v1', JSON.stringify(old)); assert.equal(a.get(), null, 'expired');
  mk(null, 'https://x.supabase.co').set({ version: 1, applied: [], known: true }); assert.equal(a.get(), null, 'never stored signed out');
  assert.match(S, /schemaTabGet\(\) \? Promise\.resolve\(schemaTabGet\(\)\) : rpc\("helm_schema_version", \{\}\)/);
  assert.match(S, /sessionStorage\.removeItem\(SCHEMA_TAB_KEY\)/, 'a sign-in change forgets it');
});

await t('event workspace: one column list for the crew task reads (shared answer), event day from the row it just read', async () => {
  assert.equal(S.split('.select(CREW_TASK_COLS).eq("quote_id", quoteId).not("crew_id", "is", null)').length - 1, 4);
  const cols = /const CREW_TASK_COLS = "([^"]+)";/.exec(S)[1].split(',');
  for (const c of ['id', 'crew_id', 'assignee_name', 'assignee_phone', 'category', 'title', 'status']) assert.ok(cols.includes(c), c);
  assert.match(S, /memoPrime\("quotes\.day:" \+ r1\.data\.id/); assert.match(S, /memoRead\("quotes\.day:" \+ quoteId, MEMO_LIST_MS/);
  assert.match(S, /ids && ids\.length === 1 \? inventory\.reservations\(ids\[0\]\)/);
});

await t('review: a primed event day from a read that started before a write is dropped; listStats falls back; a failed touch is retried', async () => {
  const a = S.indexOf('  var _memo = new Map();'), b = S.indexOf('  /* R163 (prod pg_stat_statements');
  assert.ok(a > 0 && b > a);
  const mk = new Function('mode', 'currentUser', S.slice(a, b) + '\nreturn { memoClear, memoGen, memoPrime, memoRead, get _memo() { return _memo; } };');
  const m = mk('supabase', { id: 'u1' });
  const g0 = m.memoGen(); m.memoClear();                       // a write lands while get() is on its way
  m.memoPrime('quotes.day:q1', { id: 'q1', event_date: '2027-01-01' }, g0);
  assert.equal(m._memo.has('quotes.day:q1'), false, 'stale prime dropped');
  m.memoPrime('quotes.day:q1', { id: 'q1', event_date: '2027-01-02' }, m.memoGen());
  let reads = 0; const v = await m.memoRead('quotes.day:q1', 8000, async () => { reads++; return null; });
  assert.deepEqual(v, { id: 'q1', event_date: '2027-01-02' }); assert.equal(reads, 0, 'fresh prime served');
  assert.match(S, /const g0 = memoGen\(\);[\s\S]{0,900}memoPrime\("quotes\.day:" \+ r1\.data\.id, \{[^}]+\}, g0\)/);
  assert.match(lift('    async listStats() {'), /\}\)\)\.catch\(\(\) => leads\.listLite\(\)\);/);
  assert.match(TRAIL, /api\.touch\(href, current\.title, kind\)\.catch\(\(\) => \{ if \(lastTouch === tk\) lastTouch = null; \}\)/);
});

console.log(`r330-lists: ${n} passed`);
