// R330 chatpnl (speed round 2, items D / E / F): the chat page reads one chat through chat_conversation_page, the chat list and the
// bell take their unread counts from chat_unread_counts, the Business page asks business_pnl_fast - each with the old read kept as
// the fallback when 0504 is not installed. The database side (same rows / counts / byte-identical profit report) is proven by
// tests/db/r330-chat-pnl-0504.sql (run-all.sh). Here: static checks + the bell / thread / business code run for real on fake data.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };
const store = rd('public/store-api.js'), chat = rd('public/chat.html'), sql = rd('supabase/migrations/0504_r330_chat_pnl.sql');
const apply = rd('supabase/APPLY-0504.sql'), manifest = rd('supabase/migrations/MANIFEST'), runAll = rd('scripts/db-test/run-all.sh');

// helpers lifted out of store-api.js (run for real)
const grab = (from, to) => { const a = store.indexOf(from), b = store.indexOf(to, a + 1); assert.ok(a > 0 && b > a, 'found ' + from); return store.slice(a, b); };
const rpcMissing = new Function(grab('  const rpcMissing = (e) =>', '  /* R235 (0401)') + 'return rpcMissing;')();
const helpers = new Function(grab('  function chatPreviewText(m) {', '  // Conversations the viewer muted') + grab('  function chatFixTitle(t)', '\n', 0) + '\n'
  + grab('  function chatMergeMentions(out, mentions) {', '  let chatMentionsMissing') + 'return { chatPreviewText, chatFixTitle, chatMergeMentions };')();

// ---- fake studio data: 3 chats, a lot of unread in one (more than the old read's 60 newest messages) -------------------------------
const ME = 'u-me', OTHER = 'u-ot', THIRD = 'u-3';
const at = (i) => new Date(Date.UTC(2026, 11, 1, 0, i)).toISOString();
const convs = [
  { id: 'c-bc', kind: 'broadcast', title: 'Everyone', last_message_at: at(500) },
  { id: 'c-grp', kind: 'group', title: 'Ops \u00ac\u2211 Team', last_message_at: at(400) },
  { id: 'c-dm', kind: 'dm', dm_key: [ME, OTHER].sort().join(':'), last_message_at: at(300) },
];
const mem = { 'c-grp': { conversation_id: 'c-grp', last_read_at: at(10) }, 'c-dm': { conversation_id: 'c-dm', last_read_at: at(299) } };
function makeMsgs(many) {
  const out = [];
  const k = many ? 120 : 20;
  for (let i = 1; i <= k; i++) out.push({ id: 'g' + i, conversation_id: 'c-grp', sender_id: i % 10 === 0 ? null : (i % 3 ? OTHER : ME), kind: i % 10 === 0 ? 'card' : 'text', body: 'g ' + i, meta: i % 10 === 0 ? { kind: 'event', code: 'E' + i } : null, deleted: i % 7 === 0, created_at: at(i) });
  for (let i = 1; i <= 8; i++) out.push({ id: 'b' + i, conversation_id: 'c-bc', sender_id: THIRD, kind: 'text', body: 'b ' + i, meta: null, deleted: false, created_at: at(200 + i) });
  out.push({ id: 'd1', conversation_id: 'c-dm', sender_id: OTHER, kind: 'text', body: 'hi', meta: null, deleted: false, created_at: at(300) });
  return out;
}
// what 0504's chat_unread_counts answers (the SQL proven by the DB test), from the same rows
function unreadRows(msgs) {
  return convs.map((c) => {
    const lr = mem[c.id] && mem[c.id].last_read_at;
    const after = msgs.filter((m) => m.conversation_id === c.id && (!lr || m.created_at > lr));
    const bell = after.filter((m) => m.sender_id != null && m.sender_id !== ME && !m.deleted).sort((a, b) => b.created_at.localeCompare(a.created_at));
    const lu = bell[0];
    return { conversation_id: c.id, kind: c.kind, title: c.title || null, dm_key: c.dm_key || null, last_read_at: lr || null, unread: bell.length,
      unread_any: after.filter((m) => m.sender_id !== ME).length,
      last_unread: lu ? { id: lu.id, conversation_id: lu.conversation_id, sender_id: lu.sender_id, kind: lu.kind, body: lu.body, meta: lu.meta, created_at: lu.created_at } : null };
  });
}
// a fake supabase: the old REST read (newest 60 from others, not deleted) and the new RPC
function fakeSupa(msgs, calls, has0504) {
  return {
    rpc: async (fn, args) => {
      calls.push('rpc:' + fn);
      if (!has0504) return { data: null, error: { code: 'PGRST202', message: 'Could not find the function public.' + fn } };
      if (fn === 'chat_unread_counts') { assert.deepEqual(args, { p_detail: false }); return { data: unreadRows(msgs), error: null }; }
      throw new Error('unexpected rpc ' + fn);
    },
    from: (tbl) => {
      calls.push('rest:' + tbl);
      const st = { rows: msgs.slice(), lim: 1e9 };
      const q = {
        select: () => q, neq: (k, v) => { st.rows = st.rows.filter((r) => r[k] != null && r[k] !== v); return q; },
        eq: (k, v) => { st.rows = st.rows.filter((r) => r[k] === v); return q; },
        order: (k, o) => { st.rows.sort((a, b) => (o && o.ascending === false ? -1 : 1) * String(a[k]).localeCompare(String(b[k]))); return q; },
        limit: (x) => { st.lim = x; return q; },
        then: (res, rej) => Promise.resolve({ data: st.rows.slice(0, st.lim), error: null }).then(res, rej),
      };
      return q;
    },
  };
}
function bellFor(msgs, has0504, calls) {
  const src = grab('    async __notificationsRead(me, muted, cap) {', '    // My unread @mentions');
  const make = new Function('supa', 'rpcMissing', 'chatPreviewText', 'chatFixTitle', 'chatMergeMentions', 'personDisplayName', 'global',
    'let chatUnreadMissing = false, chatBackendMissing = false; return {' + src + '};');
  const o = make(fakeSupa(msgs, calls, has0504), rpcMissing, helpers.chatPreviewText, helpers.chatFixTitle, helpers.chatMergeMentions, (p) => p.full_name, {});
  o.conversations = async () => { calls.push('rest:chat_conversations'); return convs.map((c) => Object.assign({}, c, { title: helpers.chatFixTitle(c.title) })); };
  o.myMemberships = async () => { calls.push('rest:chat_members'); return mem; };
  o.roster = async () => [{ id: OTHER, full_name: 'Other Person' }, { id: THIRD, full_name: 'Third Person' }, { id: ME, full_name: 'Me' }];
  o.mentionsForMe = async () => [];
  return o;
}
const strip = (rows) => rows.map((r) => ({ ...r }));

await t('E the bell: with 0504 the same items, titles, previews, order and counts as the old read when everything unread is among the newest 60', async () => {
  const msgs = makeMsgs(false);
  const oc = [], nc = [];
  const old = await bellFor(msgs, false, oc).__notificationsRead(ME, new Set(), 50);
  const neu = await bellFor(msgs, true, nc).__notificationsRead(ME, new Set(), 50);
  assert.ok(old.length === 3 && old.__ok && neu.__ok);
  assert.deepEqual(strip(neu), strip(old));
  assert.equal(neu.find((x) => x.conversation_id === 'c-grp').title, 'Ops \u00b7 Team', 'the mis-encoded middle dot is fixed as before');
  assert.deepEqual(nc, ['rpc:chat_unread_counts'], 'one read (was chats + memberships + messages)');
  assert.ok(oc.includes('rest:chat_messages') && oc.includes('rest:chat_conversations') && oc.includes('rest:chat_members'));
});
await t('E the bell: more unread than the old 60-message window - every one is counted (the old read stopped at 60)', async () => {
  const msgs = makeMsgs(true);
  const old = await bellFor(msgs, false, []).__notificationsRead(ME, new Set(), 50);
  const neu = await bellFor(msgs, true, []).__notificationsRead(ME, new Set(), 50);
  const truth = msgs.filter((m) => m.conversation_id === 'c-grp' && m.created_at > at(10) && m.sender_id && m.sender_id !== ME && !m.deleted).length;
  assert.equal(neu.find((x) => x.conversation_id === 'c-grp').count, truth);
  assert.ok(old.find((x) => x.conversation_id === 'c-grp').count < truth, 'the old read under-counted');
  // everything else (which chats, who, preview, newest message) is unchanged
  const pick = (r) => r.map(({ count, ...x }) => x);
  assert.deepEqual(pick(neu), pick(old));
});
await t('E the bell: a muted chat stays out; no 0504 = the old reads, remembered (asked once)', async () => {
  const neu = await bellFor(makeMsgs(false), true, []).__notificationsRead(ME, new Set(['c-bc']), 50);
  assert.ok(!neu.some((x) => x.conversation_id === 'c-bc'));
  const calls = []; const o = bellFor(makeMsgs(false), false, calls);
  await o.__notificationsRead(ME, new Set(), 50); await o.__notificationsRead(ME, new Set(), 50);
  assert.equal(calls.filter((c) => c === 'rpc:chat_unread_counts').length, 1, 'a missing 0504 is asked once');
});

// ---- D: thread() reads one chat through chat_conversation_page -----------------------------------------------------------------
function threadFor(rows, has0504, calls) {
  const src = grab('    async thread(convId, limit, opts) {', '    async startDm(otherId) {');
  const sorted = rows.slice().sort((a, b) => a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id));
  const supa = {
    rpc: async (fn, a) => {
      calls.push(['rpc', fn, a]);
      if (!has0504) return { data: null, error: { code: 'PGRST202', message: 'Could not find the function' } };
      let d = sorted.filter((m) => m.conversation_id === a.p_conversation);
      if (a.p_since) return { data: d.filter((m) => m.created_at >= a.p_since), error: null };
      if (a.p_before_at) d = d.filter((m) => m.created_at < a.p_before_at || (a.p_before_id && m.created_at === a.p_before_at && m.id < a.p_before_id));
      return { data: d.reverse().slice(0, a.p_limit), error: null };
    },
    from: (tbl) => { const q = { select: () => q, eq: () => q, in: () => q, gte: () => q, or: () => q, order: () => q, limit: () => q,
      then: (res, rej) => { calls.push(['rest', tbl]); return Promise.resolve({ data: tbl === 'chat_members' ? [{ user_id: ME }] : [], error: null }).then(res, rej); } }; return q; },
  };
  const make = new Function('supa', 'rpcMissing', 'mode', 'pgQuote', 'chatReadLs', 'CHAT_LS_M', 'CHAT_LS_R', 'CHAT_LS_C',
    'let chatPageMissing = false; return {' + src + '};');
  return make(supa, rpcMissing, 'supabase', (x) => '"' + x + '"', () => [], 'm', 'r', 'c');
}
await t('D thread(): newest page / older page / re-sync come from chat_conversation_page with the same arguments the old read filtered by', async () => {
  const rows = []; for (let i = 1; i <= 70; i++) rows.push({ id: 'm' + String(i).padStart(3, '0'), conversation_id: 'c1', created_at: at(i < 40 ? i : 40) });
  const calls = []; const o = threadFor(rows, true, calls);
  const p1 = await o.thread('c1', 50);
  assert.equal(p1.messages.length, 50); assert.equal(p1.hasMore, true);
  assert.deepEqual(p1.messages.map((m) => m.id), rows.slice(20).map((m) => m.id), 'the newest 50, oldest first');
  assert.deepEqual(calls[0], ['rpc', 'chat_conversation_page', { p_conversation: 'c1', p_limit: 51 }]);
  const p2 = await o.thread('c1', 50, { before: p1.messages[0] });
  assert.deepEqual(p2.messages.map((m) => m.id), rows.slice(0, 20).map((m) => m.id)); assert.equal(p2.hasMore, false);
  assert.deepEqual(calls.find((c) => c[0] === 'rpc' && c[2].p_before_at)[2], { p_conversation: 'c1', p_limit: 51, p_before_at: p1.messages[0].created_at, p_before_id: p1.messages[0].id });
  const s = await o.thread('c1', 50, { since: at(40) });
  assert.deepEqual(s.messages.map((m) => m.id), rows.slice(39).map((m) => m.id)); assert.equal(s.hasMore, undefined);
  assert.ok(!calls.some((c) => c[0] === 'rest' && c[1] === 'chat_messages'), 'no chat_messages REST read');
  assert.ok(calls.some((c) => c[0] === 'rest' && c[1] === 'chat_reactions') && calls.some((c) => c[0] === 'rest' && c[1] === 'chat_members'), 'reactions + members as before');
});
await t('D thread(): without 0504 the old chat_messages read is used (and 0504 is asked once)', async () => {
  const calls = []; const o = threadFor([], false, calls);
  await o.thread('c1', 50); await o.thread('c1', 50);
  assert.equal(calls.filter((c) => c[0] === 'rpc').length, 1);
  assert.equal(calls.filter((c) => c[0] === 'rest' && c[1] === 'chat_messages').length, 2);
});

// ---- F: the Business page asks business_pnl_fast ---------------------------------------------------------------------------------
function bizFor(behaviour, calls) {
  const src = grab('    async business(from, to) {', '  };');
  const rpc = async (fn, a) => { calls.push(fn); const b = behaviour[fn]; if (b instanceof Error) throw b; return b; };
  return new Function('rpc', 'rpcMissing', 'mode', 'let pnlFastMissing = false; return {' + src + '};')(rpc, rpcMissing, 'supabase');
}
await t('F business(): business_pnl_fast first; missing -> business_pnl from then on; any other error is shown as before', async () => {
  let calls = []; let o = bizFor({ business_pnl_fast: { events: [1] }, business_pnl: { events: [2] } }, calls);
  assert.deepEqual(await o.business('2026-01-01', '2026-12-31'), { events: [1] }); assert.deepEqual(calls, ['business_pnl_fast']);
  const miss = Object.assign(new Error('Could not find the function public.business_pnl_fast'), { code: 'PGRST202' });
  calls = []; o = bizFor({ business_pnl_fast: miss, business_pnl: { events: [2] } }, calls);
  assert.deepEqual(await o.business(null, null), { events: [2] }); await o.business(null, null);
  assert.deepEqual(calls, ['business_pnl_fast', 'business_pnl', 'business_pnl']);
  const denied = Object.assign(new Error('not authorized'), { code: '42501' });
  calls = []; o = bizFor({ business_pnl_fast: denied }, calls);
  await assert.rejects(o.business(null, null), /not authorized/); assert.deepEqual(calls, ['business_pnl_fast']);
});

// ---- wiring --------------------------------------------------------------------------------------------------------------------
await t('wiring: the three new functions are shared reads (STABLE list) and signed-in only in the browser', () => {
  for (const f of ['business_pnl_fast', 'chat_conversation_page', 'chat_unread_counts']) {
    assert.match(store, new RegExp('const READ_RPCS_STABLE = new Set\\(\\[[^\\]]*"' + f + '"'), f + ' in READ_RPCS_STABLE');
    assert.match(store, new RegExp('const SIGNED_IN_ONLY = [^\\n]*\\b' + f + '\\b'), f + ' signed-in only');
  }
});
await t('wiring: the chat list uses ONE listState read when 0504 is there (no per-chat 80-message reads), the old path otherwise', () => {
  assert.match(store, /async listState\(\) \{[^]*?supa\.rpc\("chat_unread_counts", \{ p_detail: true \}\)/);
  const i = chat.indexOf('st=await BPStore.chat.listState()'), j = chat.indexOf('BPStore.chat.thread(c.id,80,{light:true})');
  assert.ok(i > 0 && j > i, 'listState first, the per-chat read only after it (fallback)');
  const branch = chat.slice(i, j);
  assert.match(branch, /c\._unread=c\._last\?\(Number\(s\.unread_any\)\|\|0\):0;/, 'the list keeps its rule: no newest message = no badge');
  assert.match(branch, /await resolveEventTypes\(\);\s*renderConvs\(\);\s*return;/);
  assert.match(chat, /const card=c\._evCard!==undefined\?\(isEventCard\(c\._evCard\)\?c\._evCard:null\):\(c\._msgs\|\|\[\]\)\.filter\(isEventCard\)\.pop\(\);/);
});
await t('SQL 0504: additive (three new STABLE definer functions, empty search_path, anon refused), no existing function replaced', () => {
  const fns = [...sql.matchAll(/create or replace function public\.([a-z_]+)\(/g)].map((m) => m[1]);
  assert.deepEqual(fns, ['chat_conversation_page', 'chat_unread_counts', 'business_pnl_fast']);
  assert.equal((sql.match(/language plpgsql stable security definer set search_path to ''/g) || []).length, 3);
  assert.equal((sql.match(/from public, anon;/g) || []).length, 3);
  const code = sql.split('\n').filter((l) => !/^\s*--/.test(l)).join('\n');   // comments (the manual ROLLBACK note) left out
  assert.doesNotMatch(code, /\b(drop|alter|delete|update|insert|truncate)\b\s+(table|function|policy|from|into|public\.)/i);
  assert.match(sql, /if not coalesce\(public\.chat_can_see\(p_conversation\), false\) then return; end if;/);
  assert.match(sql, /e := public\._vb_event_pnl\(x\.id, v_org\);/);
  assert.doesNotMatch(sql, /[^\x00-\x7F]/, 'ASCII only');
  assert.ok(apply.includes(sql.slice(sql.indexOf('-- ---- D:'))), 'APPLY-0504 carries the migration body');
  assert.match(apply, /^begin;\nset local lock_timeout = '5s';/m); assert.match(apply, /^commit;$/m);
  assert.match(manifest, /^forward  supabase\/migrations\/0504_r330_chat_pnl\.sql$/m);
  assert.match(runAll, /run "r330-chat-pnl-0504" "R330-CHAT-PNL-0504: ALL PASS \\\(26\/26\\\)"/);
});
console.log(`r330-chatpnl: ${n} passed`);
