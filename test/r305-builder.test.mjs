#!/usr/bin/env node
/* R305 builder fixes: the shipping functions are lifted out of public/builder.js, layout-wizard.js and builder-3d.js and run
 * with small stand-ins. Pure Node, no browser. */
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
const rd = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const js = rd('public/builder.js'), js3 = rd('public/builder-3d.js'), wiz = rd('public/layout-wizard.js'), css = rd('public/builder.css');
const require = createRequire(import.meta.url), HelmSizing = require('../public/event-sizing.js');
let n = 0; const t = async (name, f) => { await f(); n++; console.log('  ok - ' + name); };
const fn = (name, src = js) => {
  let start = src.indexOf('function ' + name + '('); assert.ok(start >= 0, name + ' exists');
  if (src.slice(start - 6, start) === 'async ') start -= 6;
  let i = src.indexOf('{', src.indexOf(')', start)), d = 0;
  for (; i < src.length; i++) { if (src[i] === '{') d++; else if (src[i] === '}' && --d === 0) break; }
  return src.slice(start, i + 1);
};
const J = (o) => JSON.parse(JSON.stringify(o));

await t('builder-4: undo and redo bring the hall back with the items; capacity typed since stays; same hall = margins untouched', () => {
  const B = new Function(`
    const WORLD={w:200,h:140}, store={items:[{id:'a',x:190}],margins:{left:1},venue:{capacity:null,room:{w:200,h:140}},past:[],future:[],selectedIds:[]}, hall=[];
    let historyBase=null; const noop=()=>{}; const isDragging=()=>false, ensureSelectionValid=noop, syncHistoryButtons=noop, renderAll=noop, fitView=noop, markDirty=noop, scheduleAutosave=noop, toast=noop, updateDimsLabel=noop, sizeCanvas=noop, specSyncAll=noop, renderState=noop;
    const keepQuoteHall=(f)=>hall.push(f);
    ${['snapshot', 'restoreSnapshot', 'resetHistory', 'commit', 'undo', 'redo'].map((f) => fn(f)).join('\n')}
    return { WORLD, store, hall, resetHistory, commit, undo, redo };`)();
  B.resetHistory();
  B.WORLD.w = 80; B.WORLD.h = 60; B.store.venue.room = { w: 80, h: 60 }; B.store.items = [{ id: 'b', x: 10 }]; B.commit();
  B.store.venue.capacity = 500;
  B.undo();
  assert.deepEqual(J(B.WORLD), { w: 200, h: 140 }); assert.equal(B.store.items[0].id, 'a');
  assert.deepEqual(J(B.store.venue), { capacity: 500, room: { w: 200, h: 140 } });
  B.redo(); assert.deepEqual(J(B.WORLD), { w: 80, h: 60 }); assert.equal(B.store.items[0].id, 'b');
  assert.equal(B.hall.length, 2);
  B.store.items[0].x = 20; B.commit(); B.store.margins = { left: 9 }; B.undo();
  assert.equal(B.store.items[0].x, 10); assert.deepEqual(B.store.margins, { left: 9 }); assert.equal(B.hall.length, 2);
});

await t('builder-5: a draft of another version becomes the next free kept copy, never overwrites one, and survives a full store', () => {
  const mk = (ls) => new Function('localStorage', `const currentQuoteId='q', userKey=()=>'u', draftKey=id=>'bps.draft.u.'+id, conflictKey=id=>'bps.conflict.u.'+id;
    ${js.match(/const conflictSlot = .*/)[0]}
    function clearDraft(){ localStorage.removeItem(draftKey(currentQuoteId)); }
    ${fn('moveDraftToCopy')} ${fn('conflictCopyKey')} ${fn('readConflictCopy')} return { moveDraftToCopy, conflictCopyKey, readConflictCopy };`)(ls);
  const store = (limit) => { const m = new Map(); return { m, getItem: (k) => (m.has(k) ? m.get(k) : null), removeItem: (k) => m.delete(k),
    setItem(k, v) { if (limit && limit(k)) throw new Error('quota'); m.set(k, String(v)); } }; };
  const ls = store(), B = mk(ls), d = (x) => ({ name: x, data: { items: [] } });
  ls.setItem('bps.draft.u.q', JSON.stringify(d('one'))); assert.equal(B.moveDraftToCopy(d('one')), true);
  ls.setItem('bps.draft.u.q', JSON.stringify(d('two'))); assert.equal(B.moveDraftToCopy(d('two')), true);
  assert.deepEqual([...ls.m.keys()], ['bps.conflict.u.q', 'bps.conflict.u.q.2']);
  assert.equal(B.readConflictCopy().name, 'one'); ls.removeItem(B.conflictCopyKey()); assert.equal(B.readConflictCopy().name, 'two');
  const full = store((k) => /conflict/.test(k)), F = mk(full); full.m.set('bps.draft.u.q', 'x');
  assert.equal(F.moveDraftToCopy(d('three')), false); assert.equal(JSON.parse(full.m.get('bps.draft.u.q')).name, 'three', 'still there');
});

await t('builder-5 / 10: view only never removes the safety copy; a hall size being tried in the classic dialog is not copied', () => {
  const mk = (RO, w) => new Function(`const RO=${RO}, currentQuoteId='q', draftReady=true, WORLD={w:${w},h:100}, _ceHall={w:200,h:100}, m=new Map([['d','old']]), timers=[]; let draftT=null;
    const draftKey=()=>'d', currentVersionNo=1, $=()=>({value:''}), serialize=()=>({items:[]}), setTimeout=f=>timers.push(f), clearTimeout=()=>{}, localStorage={ setItem:(k,v)=>m.set(k,v), removeItem:k=>m.delete(k) };
    ${js.match(/const hallOnTrial=.*/)[0]}
    ${fn('clearDraft')} ${fn('writeDraftNow')} return { m, timers, clearDraft, writeDraftNow };`)();
  let B = mk(true, 200); B.clearDraft(); assert.equal(B.m.get('d'), 'old'); B = mk(false, 200); B.clearDraft(); assert.equal(B.m.size, 0);
  B = mk(false, 80); assert.equal(B.writeDraftNow(), false); assert.equal(B.m.get('d'), 'old'); assert.equal(B.timers.length, 1, 'tried again later');
  B = mk(false, 200); assert.equal(B.writeDraftNow(), true); assert.notEqual(B.m.get('d'), 'old');
});

await t('builder-5 / 6: restoring keeps the stored version as the baseline; view only never drops a draft', () => {
  const f = fn('offerDraftRestore');
  assert.match(f, /if\(!d \|\| RO\) return;/); assert.match(f, /const stored=savedSig; applyLayout\(d\.data\);[\s\S]*savedSig=stored;[\s\S]*markDirty\(\)/);
  const pb = js.slice(js.indexOf("$('#conflictPutBackBtn').addEventListener"), js.indexOf("$('#conflictDiscardBtn') &&"));
  assert.match(pb, /dirty\.isDirty\(\) && !\(await BPUI\.confirm/); assert.match(pb, /savedSig=stored; draftRestored=true; markDirty\(\)/);
  assert.match(pb, /if\(writeDraftNow\(\)\)\{ try\{ localStorage\.removeItem\(key\)/);
});

await t('builder-0: the remembered wizard answers take the quote\'s current guests, seats and hall', () => {
  const W = require('../public/layout-wizard.js');
  const run = (mem, cl, PR, qid = 'q') => new Function('W', 'mem', 'G', `const { defaults, fitSeating, seatPlan } = W; const posInt=v=>{ const n=Math.round(+v); return n>0?n:0; };
    const g=(k)=>G[k], recall=()=>mem, studioCountry=()=>'IN'; ${fn('prefillSpec', wiz)} return prefillSpec();`)(W, mem,
    { PRICING: PR, currentClient: cl, currentQuoteId: qid, WORLD: { w: 200, h: 140 }, store: { venue: {} }, quoteChairsNow: () => HelmSizing.quoteChairs(cl, PR, 0) });
  const mem = () => { const s = W.defaults('wedding', { country: 'IN', guests: 200, chairs: 140, w: 200, h: 140 }); s.carpet = true; return s; };
  const s = run(mem(), { guests: 400, hallLen: 260, hallWid: 180 }, { guests: 400 });
  assert.deepEqual([s.guests, s.chairs, s.hall.w, s.hall.h, s.carpet], [400, 280, 260, 180, true]); assert.ok(W.seatPlan(s).total >= 280, 'seating re-fitted');
  const hand = mem(); hand._seatManual = true; hand.seating.spt = 12; hand.seating.tables = 3;
  assert.equal(run(J(hand), { guests: 200 }, { guests: 200 }).seating.tables, 3, 'same numbers: hand-typed seating stays');
  assert.equal(run(J(hand), { guests: 400 }, { guests: 400 })._seatManual, false, 'another count: fitted again');
  assert.equal(run(mem(), {}, {}, null).guests, 200, 'no quote open: memory as before');
});

await t('builder-8: "Keep quote" puts plates, chairs and head count back; a head count saved by somebody else stays', async () => {
  const run = async (client, before, pr, server) => new Function('HelmSizing', 'server', `const window={HelmSizing}, PRICING={guests:1}, $=()=>null, renderPrice=()=>{}, syncChairsPanel=()=>{};
    let currentClient=${JSON.stringify(client)}, _sizingBefore=${JSON.stringify(before)};
    async function saveClientFields(a){ currentClient=a(Object.assign({}, server||currentClient)); return currentClient; }
    ${fn('keepQuoteSizing')} return keepQuoteSizing(${JSON.stringify(pr)}).then(()=>({ c:currentClient, g:PRICING.guests }));`)(HelmSizing, server);
  let r = await run({ guests: 200, chairs: 300, chairsManual: true }, { guests: 200 }, { guests: 200, chairs: 140 });
  assert.deepEqual([r.g, r.c.chairs, r.c.chairsManual, r.c.guests], [200, 140, false, 200]);
  r = await run({ guests: 200, chairs: 300, chairsManual: true }, { guests: 200, chairsManual: true }, { guests: 200, chairs: 140 });
  assert.deepEqual([r.c.chairs, r.c.chairsManual], [140, true], 'a count typed by hand before stays a typed one');
  r = await run({ guests: 250, chairs: 175 }, { guests: 150 }, { guests: 200, chairs: 140, chairsManual: false });
  assert.deepEqual([r.c.guests, HelmSizing.quoteChairs(r.c, { guests: 200, chairs: 140, chairsManual: false }, 0)], [150, 140]);
  r = await run({ guests: 250, chairs: 175 }, { guests: 150 }, { guests: 200, chairs: 140 }, { guests: 180, name: 'x' });
  assert.deepEqual([r.c.guests, r.c.name], [180, 'x']);
  assert.match(js, /cancelLabel:'Keep quote', reveal:true/, 'builder-9: the amounts are readable in the question');
  assert.match(rd('public/store-api.js'), /o\.reveal \? " hbp-skip"/);
});

await t('builder-15 / 11: rows change only the depth, columns only the width; spacing limits are feet in any unit', () => {
  const B = new Function(`const WORLD={w:200,h:140}, clamp=(v,a,b)=>Math.max(a,Math.min(b,v)), round1=v=>Math.round(v*10)/10;
    ${js.match(/function seatPitchFt\(it\)\{.*/)[0]}\n${fn('seatSpacingFt')} ${fn('resizeSeatAxis')} return resizeSeatAxis;`)();
  const it = { x: 10, y: 10, width: 24, height: 24, properties: { rows: 10, cols: 10, pitch: 2.4 } };
  B(it, 'rows', 11); assert.deepEqual([it.width, it.height], [24, 26.4], 'even block: as before');
  it.width = 60; B(it, 'rows', 12); assert.deepEqual([it.width, it.height], [60, 28.8]);
  B(it, 'cols', 5); assert.equal(it.width, 30);
  B(it, 'rows', 80); assert.equal(it.height, 140); B(it, 'rows', 10); assert.equal(it.height, 24, 'squeezed by the hall, then back');
  const row = { x: 0, y: 0, width: 24, height: 2, properties: { rows: 1, cols: 10 } }; B(row, 'rows', 2); assert.deepEqual([row.width, row.height], [24, 4.8]);
  assert.match(js, /seatField\('f_pitch',\{min:toU\(1\.4\),max:toU\(12\)/); assert.match(js, /id="f_pitch" step="0\.1" min="\$\{fmtU\(1\.4\)\}" max="\$\{fmtU\(12\)\}"/);
});

await t('builder-3: view only refuses every write; the fields are locked', async () => {
  for (const f of ['setQuoteChairs', 'persistSizing', 'persistGuests', 'syncQuotePricing', 'syncQuotePricingNow', 'onPickPackage', 'resetQuoteChairs'])
    assert.match(fn(f).slice(0, 220), /\bRO\b[^\n]*return/, f);
  assert.match(fn('applyReadonly'), /'bPkg','bChairs','bChairsUse'/); assert.match(fn('buildMenuControls'), /id="bPkg" \$\{CAN_CREATE && !RO/);
});

await t('builder-2: a package asks before dishes are replaced; "no" and a failed read change nothing', async () => {
  const run = async (list, yes) => new Function('list', 'yes', `const RO=false, log=[], sel={value:'g'}, $=()=>sel, currentQuoteId='q', toast=()=>{}, renderAll=()=>{}, syncQuotePricing=()=>log.push('price'); let pkgCleared=false;
    const PRICING={appliedPkgId:'old',menuPlatePrice:5,packages:[{id:'g',name:'Gold',price_per_plate:9}]};
    const BPStore={ eventMenu:{ list:async()=>{ if(!list) throw 1; return list; } }, menuTemplates:{ apply:async()=>{ log.push('apply'); } } }, BPUI={ confirm:async(m,o)=>{ log.push('ask'); return yes; } };
    ${fn('onPickPackage')} return onPickPackage().then(()=>({ log, v:sel.value, p:PRICING.menuPlatePrice }));`)(list, yes);
  assert.deepEqual(await run([{}, {}], false), { log: ['ask'], v: 'old', p: 5 });
  assert.deepEqual((await run([{}], true)).log, ['ask', 'apply', 'price']);
  assert.deepEqual((await run([], false)).log, ['apply', 'price'], 'no dishes: no question');
  assert.deepEqual((await run(null, false)).log, ['ask']);
});

await t('builder-7 / 17 / 1: empty plates = the event guests; typed numbers keep the studio limit; only the real total is shown', () => {
  assert.match(fn('quotePricingNow'), /PRICING\.guests!=null \? PRICING\.guests : \(eventGuests\(\) \|\| chairs\)/);
  const cap = new Function(`const said=[], toast=m=>said.push(m); ${fn('typedCap')} return (n,m)=>[typedCap(n,m), said.length];`)();
  assert.deepEqual(cap(200, 20000), [200, 0]); assert.deepEqual(cap(9999999, 20000), [20000, 1]);
  // R324: "Use layout count" no longer saves chairs over the studio's Max chairs (the quote flow refuses the same count); a kept number stays
  assert.match(js, /if\(n>\+CAPS\.chairs && !keptOk\('chairs', n\)\)\{[^\n]*\n    setQuoteChairs\(n, true\); \}\);/, 'the layout count follows Max chairs');
  assert.ok(!/manualAmt|Event price \(shown/.test(js)); assert.match(fn('renderManualPrice'), /inr\(total\)/);
});

await t('builder-10: closing the classic dialog puts a hall that does not fit back; one that fits is an undoable change', () => {
  const run = (w, h) => new Function(`const WORLD={w:${w},h:${h}}, store={items:[{x:100,y:80,width:20,height:10}],margins:{},venue:{capacity:7,room:{w:${w},h:${h}}}}, log=[], $=()=>({}), noop=()=>{};
    let _ceHall={w:200,h:140,venue:JSON.stringify({capacity:null,room:{w:200,h:140}})}; const sanitizeMargins=m=>m, commit=()=>log.push('commit'), renderAll=noop, toast=noop, updateDimsLabel=noop, sizeCanvas=noop, fitView=noop, markDirty=()=>log.push('dirty'), keepQuoteHall=(f)=>log.push('hall '+f.w), BPUI={toast:noop};
    ${fn('closeCustomModal')} closeCustomModal(); return { W:WORLD, log, v:store.venue };`)();
  assert.deepEqual(run(90, 60), { W: { w: 200, h: 140 }, log: ['dirty'], v: { capacity: 7, room: { w: 200, h: 140 } } });
  assert.deepEqual(run(260, 200).W, { w: 260, h: 200 }); assert.deepEqual(run(260, 200).log, ['commit', 'hall 200']);
});

await t('builder-18: the plain picture stays at double size for normal halls and inside the browser limit for huge ones', () => {
  const S = (ua, ft) => new Function('navigator', `${fn('plainExportScale')} return plainExportScale;`)({ userAgent: ua, platform: '', maxTouchPoints: 0 })(ft * 12, ft * 12);
  assert.equal(S('Chrome', 200), 2);
  for (const ft of [690, 1000]) { const px = ft * 12 * S('Chrome', ft); assert.ok(px <= 16384 && px * px <= 100e6 + 1); }
  assert.ok((690 * 12 * S('iPhone', 690)) ** 2 <= 16e6 + 1);
});

await t('builder-16: above the limit chairs are thinned over every block and a note says so; below it nothing changes', () => {
  const a = js3.indexOf('    const want=store.items.reduce'), b = js3.indexOf('    for(const it of store.items){\n      const g=buildFurniture');
  const run = (k) => new Function(`const MAX_CHAIRS_3D=6000, chairs=[], store={items:[0,1,2].map(id=>({id,properties:{rows:${k},cols:60}}))}; ${js3.slice(a, b)}
    for(const it of store.items) for(let i=0;i<it.properties.rows*60;i++) chairs.push({id:it.id});
    return { seen, by:[0,1,2].map(i=>chairs.filter(c=>c.id===i).length), len:chairs.length };`)();
  const big = run(50); assert.equal(big.seen, 9000); assert.ok(big.len <= 6000 && big.len > 5980); big.by.forEach((x) => assert.ok(Math.abs(x - 2000) < 20));
  assert.deepEqual(run(10), { seen: 1800, by: [600, 600, 600], len: 1800 });
  assert.match(js3, /noteChairs\(chairs\.length, seen\)/);
});

await t('builder-13: no 3D link field; a stored model that cannot load falls back to the normal item', () => {
  assert.ok(!/id="f_model"/.test(js)); assert.match(js3, /const cg=buildModelGroup\(it\); if\(cg\) return cg;/);
});

await t('builder-12 / 14, admin-6: More menu flips, the Inspector gets the panel, the access row explains itself', () => {
  assert.match(css, /\.hmenu\.flip>\.hmenu-pop\{left:0;right:auto\}/); assert.match(css, /aside\.right\.item-on>\.scroller/);
  assert.match(fn('endDrag'), /none && e\.type==='pointerup'\) revealInspector\(\)/);
  assert.match(rd('public/role-defaults.js'), /People who can change quotes can also change floor plans\./);
});
console.log(n + ' R305 builder checks passed');
