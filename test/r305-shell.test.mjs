// R305 team shell: side menu on touch, tour over a form, date picker, guest check-in, calendar "could not check", chat drafts / partial refresh
import { readFileSync } from 'node:fs'; import assert from 'node:assert/strict'; import vm from 'node:vm';
const R = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const S = R('public/store-api.js'), CHAT = R('public/chat.html'), CSS = R('public/shell-b.css'), SHELL = R('public/shell-b.js'), TOUR = R('public/tour.js'), PICK = R('public/ui-pickers.js');
let n = 0; const t = async (name, f) => { await f(); n++; console.log('  ok  ' + name); };
const cut = (src, from, to) => { const a = src.indexOf(from); assert.ok(a >= 0, 'missing: ' + from); const b = src.indexOf(to, a); assert.ok(b > a, 'missing end: ' + to); return src.slice(a, b); };

await t('side menu: no stars over the slim touch rail; a closed phone menu is hidden, not only moved away', () => {
  assert.match(CSS, /@media \(hover: none\) and \(min-width: 820px\) \{ html\[data-shell="b"\]:not\(\.hb-pinned\) \.hb-rail \.hb-star \{ display: none !important; \} \}/);
  const phone = CSS.slice(CSS.indexOf('@media (max-width: 819px)'));
  assert.match(phone, /\.hb-rail \{[^}]*visibility: hidden;/); assert.match(phone, /\.hb-drawer \.hb-rail \{[^}]*visibility: visible;/);
  assert.ok(!/classList\.toggle\("hb-drawer"\)/.test(SHELL), 'every open / close goes through drawer()');
});

await t('phone menu: opening moves the cursor to the first item, closing gives it back', () => {
  const on = new Set(), log = [], item = { offsetParent: {}, focus: () => log.push('item') }, more = { isConnected: true, offsetParent: {}, focus: () => log.push('more') };
  const c = { document: { querySelectorAll: () => [item], querySelector: () => null }, safe: (f) => f() };
  vm.runInNewContext(cut(SHELL, 'var drawerFrom = null;', '/* ---- mobile bottom tab bar') + ';this.drawer=drawer', c);
  const root = { classList: { toggle: (k, v) => (v ? on.add(k) : on.delete(k)) } };
  c.drawer(root, true, more); assert.ok(on.has('hb-drawer')); c.drawer(root, false); assert.ok(!on.has('hb-drawer')); assert.deepEqual(log, ['item', 'more']);
});

await t('tour: over an open form the card never takes the cursor or the keys', () => {
  assert.equal((TOUR.match(/querySelector\("\.next"\)\.focus/g) || []).length, 2);
  for (const m of TOUR.matchAll(/([^\n]*)root\.querySelector\("\.next"\)\.focus/g)) assert.match(m[1], /if \(!otherModalOpen\(\)\)/);
  assert.match(cut(TOUR, 'function onKey(e)', 'function onView'), /if \(otherModalOpen\(\)\) return;[^\n]*\n\s*const tip/);
});

await t('date picker: 7 finger-size days fit, focus comes back to the field', () => {
  assert.match(PICK, /coarse \? 350 : 296/); assert.match(R('public/ui-pickers.css'), /\.uip-cal \.uip-day \{ min-width: 0; \}/);
  assert.match(PICK, /if \(refocus\) \{ face\.focus\(\); setTimeout/);
});

await t('guest check-in: two phones tapping at once both count', async () => {
  let arrived = 50, locked = false; const wait = () => new Promise((r) => setTimeout(r, Math.random() * 8));
  const table = () => { const q = { f: {}, eq(k, v) { q.f[k] = v; return q; }, is(k, v) { q.f[k] = v; return q; }, update(p) { q.p = p; return q; }, select() { return q; },
    single: async () => { await wait(); return { data: { arrived } }; },
    then(ok, no) { return (async () => { await wait(); if (locked || q.f.arrived !== arrived) return { data: [] }; arrived = q.p.arrived; return { data: [{ id: q.f.id }] }; })().then(ok, no); } }; return q; };
  const c = { mode: 'supabase', supa: { from: table }, setTimeout: (f) => setTimeout(f, Math.random() * 12), Math, Number, Promise, Error };
  vm.runInNewContext('this.g={' + cut(S, 'async checkIn(id, delta)', 'async remove(id)') + '}', c);
  await Promise.all([1, 2].map(async () => { for (let i = 0; i < 10; i++) await c.g.checkIn('x', 1); }));
  assert.equal(arrived, 70); await c.g.checkIn('x', -100); assert.equal(arrived, 0);
  locked = true; await assert.rejects(c.g.checkIn('x', 1), /Couldn't save the count/); assert.equal(arrived, 0);
});

await t('calendar: a list that could not be read is named; no access or no table is not a failure', () => {
  const c = { global: { BPUI: { isMissingTable: (e) => e.code === 'PGRST205', isMissingFunction: () => false } } };
  vm.runInNewContext(cut(S, 'const unchecked = [], miss', 'const one = quoteDay') + ';this.u=unchecked;this.miss=miss', c);
  assert.equal(c.miss('staff')({ code: '57014' }).length, 0); c.miss('staff')(new TypeError('Failed to fetch')); c.miss('stock')({ code: '42501' }); c.miss('vendors')({ code: 'PGRST205' });
  assert.deepEqual([...c.u], ['staff']);
  const load = cut(S, '// Pull every commitment across all events', 'const evLive = calEvLive'); assert.ok(!/\.catch\(\(\) => \[\]\)/.test(load.replace(/staff\.list\(true\)\)?\.catch[^\n]*|vendors\.listAll\(true\)\)?\.catch[^\n]*/g, '')));
  assert.match(R('public/event.html'), /unchecked:\["other events"\]/);
  assert.match(R('public/calendar.html'), /if\(un\.length\)\{ host\.replaceChildren\(uncheckedNote\(\)\); return; \}[^\n]*allclear/);
});

// the chat page's refresh(), run with a fake store
const chatCtx = () => { const c = { reads: [], list: [], mem: {}, fail: null, renders: 0, document: { visibilityState: 'visible' }, setTimeout: () => 1, clearTimeout() {}, Date, Map, Promise, Object };
  c.window = c; c.BPUI = { isMissingTable: (e) => e.code === '42P01', isMissingFunction: () => false };
  c.BPStore = { chat: { conversations: async () => { if (c.fail) throw c.fail; return c.list.map((x) => ({ ...x })); }, myMemberships: async () => c.mem, thread: async (id) => { c.reads.push(id); return { members: [], messages: [{ id: 'm' + id, sender_id: 'z', created_at: '2026-01-02' }] }; } } };
  vm.createContext(c);
  vm.runInContext('let convs=[], activeId=null, backendReady=true, ME={id:"me"}; async function resolveEventTypes(){} function renderConvs(){ renders++; }' + cut(CHAT, 'function unreadCount(c)', '\n') + '\n' + cut(CHAT, 'const justMade=new Map()', '/* ---------- thread ---------- */') + ';this.refresh=refresh;this.get=()=>({convs,backendReady,listErr});', c); return c; };

await t('chat: one message re-reads one chat; a changed or new chat is picked up; a full refresh reads all', async () => {
  const c = chatCtx(); c.list = Array.from({ length: 42 }, (_, i) => ({ id: 'c' + i, last_message_at: '1' }));
  await c.refresh(); assert.equal(c.reads.length, 42); c.reads.length = 0;
  await c.refresh(['c3']); assert.deepEqual(c.reads, ['c3']); assert.ok(c.get().convs.every((x) => x._last && x._unread === 1)); c.reads.length = 0;
  c.list[7].last_message_at = '2'; c.list.push({ id: 'new', last_message_at: '2' }); await c.refresh(['c3']); assert.deepEqual([...c.reads].sort(), ['c3', 'c7', 'new']); c.reads.length = 0;
  c.mem = { c5: { last_read_at: '2026-01-03' } }; await c.refresh([]); assert.equal(c.get().convs.find((x) => x.id === 'c5')._unread, 0); assert.equal(c.reads.length, 0);
  // a full refresh overtaken by a small one still happens
  const a = c.refresh(), b = c.refresh(['c1']); await Promise.all([a, b]); assert.equal(c.reads.filter((x, i, l) => l.indexOf(x) === i).length, 43);
  // an edit in one chat whose refresh is overtaken by another chat's is still read
  c.reads.length = 0; await Promise.all([c.refresh(['c2']), c.refresh(['c4'])]); assert.deepEqual([...c.reads].sort(), ['c2', 'c4']);
});

await t('chat: a lost connection keeps the list; "not set up" only when the table is missing', async () => {
  const c = chatCtx(); c.fail = new TypeError('Failed to fetch'); await c.refresh(); assert.ok(c.get().listErr && c.get().backendReady);
  c.fail = null; c.list = [{ id: 'a', last_message_at: '1' }]; await c.refresh(); assert.equal(c.get().listErr, null);
  c.fail = new TypeError('Failed to fetch'); await c.refresh(['a']); assert.equal(c.get().convs.length, 1); assert.ok(c.get().backendReady);
  c.fail = { code: '42P01' }; await c.refresh(); assert.equal(c.get().backendReady, false);
});

await t('chat: nothing is sent to "the chat that is open now"; a failed message goes back', () => {
  const send = cut(CHAT, '/* ---------- sending ---------- */', 'function tickRec');
  assert.ok(!/(?:chat\.send|uploadMedia)\(activeId/.test(CHAT)); assert.match(send, /putBack\(conv,draft\)/); assert.match(CHAT, /if\(swap\) setComposer\(takeDraft\(id\)\)/);
  // two failed messages come back in the order they were sent
  const p = { activeId: 'a', drafts: new Map(), box: null, composerDraft() { return p.box; }, takeDraft() { return null; }, storeDraft() {}, setComposer(d) { p.box = d; }, $: () => ({ value: '', selectionStart: 0, setSelectionRange() {} }), Map, Math };
  vm.runInNewContext(cut(CHAT, 'const back=new Map();', '// a photo / voice note that') + ';this.putBack=putBack', p);
  p.putBack('a', { text: 'one', seq: 1, mentions: [] }); p.putBack('a', { text: 'two', seq: 2, mentions: [] }); assert.equal(p.box.text, 'one\ntwo');
  p.box = { text: 'typing', mentions: [] }; p.putBack('a', { text: 'three', seq: 3, mentions: [] }); assert.equal(p.box.text, 'three\ntyping');
  assert.match(CHAT, /onClose:\(\)=>unsent\.delete\(m\)/);
  assert.match(CHAT, /sendVoice\(new Blob\([^\n]*r\._conv\)/); assert.match(S, /indexOf\("helm_chatdraft:"\) === 0\) sessionStorage\.removeItem/);
  assert.match(S, /cspec\("chat_messages"\), \(p\) => \{ chatNotifMemo = null; fan\(p\); \}/);   // R329: the event still goes along (the shared unread read is dropped first)
});

await t('0485 + senders: STOP per studio with the old check as the fallback; WhatsApp to reconnect = wait', () => {
  const sql = R('supabase/migrations/0485_r305_shell.sql'); assert.match(R('supabase/migrations/MANIFEST'), /^forward {2}supabase\/migrations\/0485_r305_shell\.sql$/m);
  assert.ok(!/\b(drop (table|column|function)|delete from|truncate|update public\.)\b/i.test(sql.replace(/--[^\n]*/g, ''))); assert.ok(/^[\x00-\x7f]*$/.test(sql));
  for (const f of ['comms-dispatch', 'pkg-client-notify']) { const s = R('supabase/functions/' + f + '/index.ts'); assert.match(s, /rpc\("wa_recipient_opted_out_for", \{ p_phone: to, p_org: org \}\)/); assert.match(s, /PGRST202\|42883[\s\S]{0,160}rpc\("wa_recipient_opted_out", \{ p_phone: to \}\)/); }
  assert.match(R('supabase/functions/pkg-client-notify/index.ts'), /res === "held" \? "retry"/);
});
console.log('r305-shell: ' + n + ' passed');
