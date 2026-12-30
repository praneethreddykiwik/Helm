// R305 (review of 16 Dec 2026): leads, nurture and the CRM archive. The database side (Convert, archive / restore, lost leads,
// same-name clients, no quote details without Quotes access) is proven in tests/db/r305-leads.sql.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
const r = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const STORE = r('public/store-api.js'), LEADS = r('public/leads.html'), NUR = r('public/nurture.html'), CRM = r('public/crm.html');
const cut = (s, a, b) => { const i = s.indexOf(a), j = s.indexOf(b, i); assert.ok(i > 0 && j > i, a); return s.slice(i, j); };
const J = (x) => JSON.parse(JSON.stringify(x));
// the store's own lead + nurture code, offline (localStorage) or against a recording stand-in for the database
function store({ ls = {}, today = '2026-12-16', rows = [{ id: 'x' }] } = {}) {
  const m = new Map(Object.entries(ls).map(([k, v]) => [k, JSON.stringify(v)])), calls = [];
  const q = new Proxy({}, { get: (_, k) => k === 'then' ? (ok) => ok({ data: rows, error: null }) : (...a) => { calls.push([k, ...a]); return q; } });
  const ctx = { Intl, Date, console, setTimeout, q, calls,
    localStorage: { getItem: (k) => m.has(k) ? m.get(k) : null, setItem: (k, v) => m.set(k, String(v)) } };
  vm.createContext(ctx);
  const helpers = cut(STORE, '  function likeEscape(s)', '  // run a built query for one page') + cut(STORE, '  function textHit(term', '  // HEAD count');
  vm.runInContext(`
    var mode='local', n=0, LEADS_K='bp_leads', ARCH_LS='bp_arch', leadArchiveHasRestored=true, supa={ from:()=>q }, CFG={};
    var uid=()=>'id'+(++n), now=()=>'2026-12-16T10:00:00Z', BPStore={ todayLocal:()=>'${today}' };
    var readLs=(k)=>JSON.parse(localStorage.getItem(k)||'[]'), readLeadsLs=()=>readLs(LEADS_K), writeLeadsLs=(a)=>localStorage.setItem(LEADS_K,JSON.stringify(a));
    var pushArchiveLs=()=>{}, phoneOrThrow=(p)=>p||null, arrPage=(rows)=>({rows}), sbPage=async(b)=>({rows:[]}), sbAll=async()=>[], rpc=()=>{}, quotes={}, lsq={};
    ${helpers}
    ${cut(STORE, '  // R305: a search that is a phone number', '  dropInflightOnWrite(leads, "leads.list");')}
    ${cut(STORE, '  const NURTURE_LS = "bp_nurture";', '  /* ---------------- discovery & requirements')}
    this.leads=leads; this.nurture=nurture; this.setMode=(x)=>{ mode=x; }; this.tel=leadTelDigits;`, ctx);
  return ctx;
}
const lead = (o) => ({ status: 'new', quote_id: null, phone: null, email: null, updated_at: '2026-12-01', ...o });

test('a lead is found however the phone number is typed', async () => {
  const s = store({ ls: { bp_leads: [lead({ id: 'a', name: 'Asha', phone: '+919876543210' }), lead({ id: 'b', name: 'Form', phone: '9811122233' })] } });
  const find = async (t) => (await s.leads.page({ search: t })).rows.map((x) => x.id).join();
  for (const t of ['9876543210', '98765 43210', '+91 98765 43210', '+91 98765-43210', '09876543210']) assert.equal(await find(t), 'a', t);
  assert.equal(await find('+919811122233'), 'b', 'saved without +91 by the enquiry form');
  assert.equal(await find('asha'), 'a'); assert.equal(await find('98765'), 'a', 'part of a number still works');
  assert.equal(s.tel('Hall 2027'), ''); assert.equal(s.tel('12 34'), ''); assert.equal(s.tel('2027-02-18'), '20270218');
  s.setMode('supabase'); await s.leads.page({ search: '98765 43210' });
  assert.match(s.calls.find((c) => c[0] === 'or')[1], /,phone\.ilike\."%9876543210%"$/);
});
test('a save that reached no lead is never reported as saved', async () => {
  const gone = { leadGone: true }, s = store({ rows: [] });
  await assert.rejects(s.leads.update('z', { name: 'x' }), gone); await assert.rejects(s.leads.setStatus('z', 'won'), gone);
  s.setMode('supabase'); await assert.rejects(s.leads.update('z', { name: 'x' }), gone); await assert.rejects(s.leads.setStatus('z', 'won'), gone);
  const ok = store(); ok.setMode('supabase'); assert.equal(await ok.leads.update('x', { name: 'y' }), true);
  assert.deepEqual(J(ok.calls.filter((c) => c[0] !== 'then')), [['update', { name: 'y' }], ['eq', 'id', 'x'], ['select', 'id']]);
});
test('offline Restore refuses a second lead for one quote, like the server', async () => {
  const arch = [{ id: 'r', lead_id: 'a', action: 'deleted', snapshot: { name: 'A', quote_id: 'q1' } }];
  await assert.rejects(store({ ls: { bp_arch: arch, bp_leads: [lead({ id: 'b', quote_id: 'q1' })] } }).leads.restoreArchived('r'), /already has this quote/);
  assert.equal((await store({ ls: { bp_arch: arch } }).leads.restoreArchived('r')).result, 'restored');
});
test('CRM archive: one filter label asks for every saved spelling', async () => {
  const arch = ['enquiry_form', 'Enquiry form', 'social', 'website'].map((source, i) => ({ id: 'r' + i, lead_id: 'l' + i, source, archived_at: '2026-12-0' + (i + 1) }));
  const s = store({ ls: { bp_arch: arch } });
  assert.deepEqual(J((await s.leads.archivePage({ source: ['enquiry_form', 'Enquiry form'] })).rows.map((x) => x.id)).sort(), ['r0', 'r1']);
  assert.equal((await s.leads.archivePage({ source: 'Website' })).rows.length, 1, 'one plain value still works');
  assert.equal((await s.leads.archivePage({ source: '' })).rows.length, 4);
  s.setMode('supabase'); await s.leads.archivePage({ source: ['enquiry_form'] });
  assert.equal(s.calls.find((c) => c[0] === 'or')[1], 'source.ilike."enquiry\\\\_form"');
  const els = { '#fSource': {}, '#fStage': {} }, ctx = { $: (x) => els[x], esc: String, stgLbl: String,
    srcLbl: (v) => ({ enquiry_form: 'Enquiry form', 'enquiry form': 'Enquiry form', social: 'Other social' }[v.toLowerCase()] || v),
    BPStore: { leads: { archiveFacets: async () => ({ sources: ['enquiry_form', 'Enquiry form', 'social', null, 'enquiry_form'], stages: [] }) } } };
  vm.createContext(ctx); vm.runInContext(cut(CRM, '  let srcSpellings={};', '  async function renderAccount') + '\nthis.go=fillFilters; this.map=()=>srcSpellings;', ctx);
  await ctx.go(); assert.deepEqual(J(ctx.map()), { 'Enquiry form': ['enquiry_form', 'Enquiry form'], 'Other social': ['social'] });
  assert.match(CRM, /source:srcSpellings\[fSource\]\|\|fSource/);
});
test('nurture: the next birthday, never a past event date', async () => {
  const s = store(), next = (d) => s.nurture._nextYearly(d);
  assert.equal(next('1985-03-04'), '2027-03-04'); assert.equal(next('2015-12-16'), '2026-12-16', 'today counts'); assert.equal(next('2015-12-15'), '2027-12-15');
  assert.equal(next('2000-02-29'), '2027-02-28'); assert.equal(store({ today: '2028-01-05' }).nurture._nextYearly('2000-02-29'), '2028-02-29');
  assert.equal(next('2028-03-01'), '2028-03-01', 'a date still to come stays'); assert.equal(next(''), null); assert.equal(next('soon'), null);
  const add = async (o) => (await s.nurture.add({ name: 'N', ...o })).next_followup;
  assert.equal(await add({ occasion_type: 'anniversary', occasion_date: '2015-11-20' }), '2027-11-20');
  assert.equal(await add({ occasion_type: 'birthday', occasion_date: '1985-03-04', next_followup: '2027-01-01' }), '2027-01-01', 'a given date is kept');
  assert.equal(await add({ occasion_type: 'festival', occasion_date: '2015-11-20' }), undefined); assert.equal(await add({ occasion_type: 'birthday' }), undefined);
  const conv = async (o) => { const c = await s.nurture.add({ name: 'C', occasion: 'Birthday', ...o }); return (await s.nurture.convertToLead(c.id)).event_date; };
  assert.equal(await conv({ occasion_type: 'birthday', occasion_date: '1985-03-04' }), '2027-03-04');
  assert.equal(await conv({ occasion_type: 'custom', occasion_date: '2015-11-20' }), null); assert.equal(await conv({ occasion_type: 'custom', occasion_date: '2027-11-20' }), '2027-11-20');
  assert.equal(await conv({ occasion_type: 'birthday' }), null);
});
test('nurture: a longer name never keeps another client\'s e-mail and phone', () => {
  const els = {}; for (const k of ['n_name', 'n_email', 'n_phone', 'n_occ', 'n_occd']) els['#' + k] = { value: '', on: {}, addEventListener(t, f) { this.on[t] = f; } };
  const ctx = { $: (x) => els[x], Date, autoFilledAt: 0, CLIENTS: { anil: { email: 'anil@example.com', phone: '+919876543210', occasion: 'Wedding', date: '2027-02-18' } } };
  vm.createContext(ctx); vm.runInContext(cut(NUR, '  // R305: "Anil" on the way', '  $("#n_add").addEventListener("click",addOne);'), ctx);
  const n = els['#n_name'], type = (v) => { n.value = v; n.on.input({ inputType: 'insertText' }); }, all = () => ['n_email', 'n_phone', 'n_occ', 'n_occd'].map((k) => els['#' + k].value).join();
  type('Anil'); assert.equal(all(), ',,,', 'nothing while typing'); type('Anil Kumar'); n.on.change(); assert.equal(all(), ',,,');
  n.value = 'Anil'; n.on.input({ inputType: 'insertReplacementText' }); assert.equal(all(), 'anil@example.com,+919876543210,Wedding,2027-02-18', 'picked from the list');
  els['#n_occ'].value = 'Silver jubilee'; type('Anil K'); assert.equal(all(), ',,Silver jubilee,', 'what the person typed stays');
});
test('Leads board: Undo works with the card off screen and keeps the step when the save fails', async () => {
  let saved = [], fail = null, loads = 0, toasts = [];
  const ctx = { lead: null, leadById: () => ctx.lead, render() {}, syncDetail() {}, updateUndoUI() {}, stageLabel: String, load: async () => { loads++; }, lastLocalWrite: 0, Date,
    undoStack: [{ id: 'a', from: 'new', to: 'qualified' }], redoStack: [], BPUI: { toast: (m) => toasts.push(m), friendlyError: (e) => e.message },
    BPStore: { leads: { setStatus: async (id, s) => { if (fail) throw fail; saved.push(id + ':' + s); } } } };
  vm.createContext(ctx); vm.runInContext(cut(LEADS, '  async function stepMove(', '  $("#undoBtn").addEventListener'), ctx);
  await ctx.undo(); assert.deepEqual([saved, loads, ctx.undoStack.length, ctx.redoStack.length], [['a:new'], 1, 0, 1]);
  await ctx.redo(); assert.deepEqual([saved[1], ctx.undoStack.length, ctx.redoStack.length], ['a:qualified', 1, 0]);
  ctx.lead = { id: 'a', status: 'qualified' }; fail = new Error('offline'); await ctx.undo();
  assert.deepEqual([ctx.lead.status, ctx.undoStack.length, ctx.redoStack.length], ['qualified', 1, 0], 'a failed undo can be tried again');
  fail = Object.assign(new Error('gone'), { leadGone: true }); await ctx.undo(); assert.deepEqual([ctx.undoStack.length, ctx.redoStack.length], [0, 0], 'an archived lead never blocks older steps');
});
test('lead form: only changed boxes are sent, a clash is asked about, a short phone is refused', () => {
  const save = cut(LEADS, '  async function saveLead(){', '  $("#newBtn").addEventListener');
  assert.match(save, /if\(nowV\[k\]===formWas\[k\]\) delete patch\[k\]/); assert.match(save, /Object\.keys\(patch\)\.length\) await BPStore\.leads\.update\(id, patch\)/);
  assert.match(save, /This lead was changed/); assert.match(save, /HelmPhone\.validate\(phone\); if\(!hv\.ok\)\{ fail\(hv\.error,\$\("#f_phone"\)\); return; \}/);
  assert.match(save, /d\.length>=10\?d\.slice\(-10\):d/);
  assert.match(save, /if\(!cur && toStage\) patch\.status=toStage/, 'a stage change on a card that left the board is saved or refused, never lost in silence');
  assert.match(save, /saved=\(editingId&&leadWas\|\|\{\}\)\.event_date/);
});
