#!/usr/bin/env node
// R284 optional invitation passcode (SQL 0468; the parked R40 work on today's main + the follow-ups). Static checks always: guest page,
// studio, store-api / client-api, the share message (studio preview == what comms-dispatch sends), #fragment handling, SQL / APPLY
// shape. A headless-Chromium run follows when Playwright is available (`playwright`, or HELM_PLAYWRIGHT=<path to playwright-core>);
// it is skipped, not failed, without it. The browser run uses a local static server on port 4972, blocks EVERY non-localhost request
// and answers Supabase calls from a stub that checks the passcode proof header like the server.
import { readFileSync } from 'node:fs';
import { skipBrowser } from './_need-browser.mjs';
import { join, dirname, extname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import http from 'node:http';
import vm from 'node:vm';
import assert from 'node:assert/strict';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const read = (p) => readFileSync(join(ROOT, p), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ✓ ' + name); };
const invite = read('public/invite.html'), studio = read('public/invite-studio.html'), store = read('public/store-api.js');
const clientApi = read('public/client-api.js'), tours = read('public/page-tours.js');
const sql = read('supabase/migrations/0468_r284_invite_passcode.sql'), apply = read('supabase/APPLY-0468.sql');
const dispatch = read('supabase/functions/comms-dispatch/index.ts');

// the shared helpers, loaded the way the pages load them
const sandbox = { window: {}, globalThis: {} }; sandbox.window = sandbox; vm.createContext(sandbox);
vm.runInContext(read('public/invite-extras.js'), sandbox);
const HX = sandbox.HelmInviteX;
const { inviteSiteMessage, passcodeLink: serverPasscodeLink } = await import('../supabase/functions/comms-dispatch/invite-site.mjs');

await t('share link: the passcode rides in the #fragment, never a ?query; any old fragment replaced', () => {
  assert.equal(HX.passcodeLink('https://www.helm.events/i/ayla-sam-ab12', 'Rose 2026'), 'https://www.helm.events/i/ayla-sam-ab12#passcode=Rose%202026');
  assert.equal(HX.passcodeLink('https://www.helm.events/i/x#preview', 'a&b=c'), 'https://www.helm.events/i/x#passcode=a%26b%3Dc');
  assert.equal(HX.passcodeLink('https://www.helm.events/i/x', ''), 'https://www.helm.events/i/x', 'no passcode = the plain link');
  assert.ok(!HX.passcodeLink('https://h/i/x', 'Rose').includes('?'), 'never a query string');
  assert.equal(serverPasscodeLink('https://h/i/x#old', 'Rose 2026'), HX.passcodeLink('https://h/i/x#old', 'Rose 2026'), 'the sender builds the same link');
});
await t('fragment handling: read once, decoded, bounded; removed from the address bar keeping anything else', () => {
  assert.equal(HX.passcodeFromHash('#passcode=Rose%202026'), 'Rose 2026');
  assert.equal(HX.passcodeFromHash('#preview&passcode=rose+2026'), 'rose 2026');
  assert.equal(HX.passcodeFromHash('#passcode=a%26b%3Dc'), 'a&b=c');
  assert.equal(HX.passcodeFromHash('#passcode=%E0%A4'), '', 'broken encoding -> nothing');
  assert.equal(HX.passcodeFromHash('#passcode=' + 'x'.repeat(41)), '', 'too long -> nothing');
  assert.equal(HX.passcodeFromHash('#passcode=%0Aab'), 'ab', 'ends trimmed');
  assert.equal(HX.passcodeFromHash('#passcode=a%07b'), '', 'control characters -> nothing');
  assert.equal(HX.passcodeFromHash('#preview'), '');
  assert.equal(HX.passcodeFromHash(''), '');
  assert.equal(HX.hashWithoutPasscode('#passcode=x'), '');
  assert.equal(HX.hashWithoutPasscode('#preview&passcode=x'), '#preview');
  assert.equal(HX.hashWithoutPasscode('#preview'), '#preview');
});
await t('studio checks: 4-20 characters', () => {
  assert.equal(HX.passProblem('abc'), 'The passcode must be 4 to 20 characters.');
  assert.equal(HX.passProblem('x'.repeat(21)), 'The passcode must be 4 to 20 characters.');
  assert.equal(HX.passProblem('  '), 'Type a passcode (4 to 20 characters).');
  assert.equal(HX.passProblem('Rose 2026'), '');
});
await t('share message: the studio preview is word for word what comms-dispatch sends; off = exactly as before', () => {
  const payload = { body: 'Hi Ayla Rao, here is your invitation website:', link_path: 'i/ayla-sam-ab12', studio: 'Studio A' }, origin = 'https://www.helm.events';
  const link = origin + '/i/ayla-sam-ab12';
  const sent = inviteSiteMessage(payload, origin, 'Rose 2026').text;
  assert.equal(sent, 'Hi Ayla Rao, here is your invitation website: https://www.helm.events/i/ayla-sam-ab12#passcode=Rose%202026 (passcode: Rose 2026)');
  assert.equal(HX.passcodeMessage('Hi Ayla Rao, here is your invitation website:', link, 'Rose 2026'), sent, 'preview == sent');
  assert.equal(inviteSiteMessage(payload, origin).text, 'Hi Ayla Rao, here is your invitation website: ' + link, 'no passcode: unchanged');
  assert.equal(inviteSiteMessage(payload, origin, '').text, inviteSiteMessage(payload, origin).text);
  assert.equal(inviteSiteMessage(payload, origin, 'abc').text, inviteSiteMessage(payload, origin).text, 'an invalid passcode is never sent');
  assert.equal(HX.passcodeMessage('Hi Ayla Rao, here is your invitation website:', link, ''), 'Hi Ayla Rao, here is your invitation website: ' + link);
  assert.equal(inviteSiteMessage({ body: 'bad', link_path: 'i/x' }, origin, 'Rose 2026').text, '', 'a bad row still fails closed');
});
await t('comms-dispatch: reads the CURRENT passcode at send time (service role), plain link when none', () => {
  assert.match(dispatch, /admin\.rpc\("invite_site_send_passcode", \{ p_outbox: id \}\)/);
  assert.match(dispatch, /if \(purpose === "invite_site" && msg\.text\) \{ const pc = await invitePasscode\(admin, id\); if \(pc\) msg = inviteSiteMessage\(payload, origin, pc\); \}/);
});

await t('guest page: a passcode box on the cover, hidden unless the server says the invitation needs one', () => {
  assert.match(invite, /<form id="passForm" class="pass-form" novalidate hidden>/);
  assert.match(invite, /<input id="passIn" type="text" maxlength="40" autocomplete="off" autocapitalize="none"/);
  assert.match(invite, /if\(BPStore\.sites\.isPasscodeError&&BPStore\.sites\.isPasscodeError\(e\)\)\{/);
  const gate = invite.slice(invite.indexOf('async function showLocked('), invite.indexOf('async function submitPass('));
  assert.match(gate, /\$\("#coverNames"\)\.textContent="You're invited";/);
  assert.match(gate, /Please enter the passcode your host shared with you\./);
  assert.match(gate, /HX\.has\(tpl\)/, 'the theme comes from the server, validated against the theme keys');
  assert.doesNotMatch(gate, /innerHTML|insertAdjacentHTML/, 'gate text set with textContent only');
  assert.match(gate, /\$\("#page"\)\.replaceChildren\(\)/, 'nothing from an earlier render stays in the page');
  assert.match(invite, /\$\("#passForm"\)\.hidden=true; \$\("#openBtn"\)\.hidden=false;/, 'the normal cover once unlocked');
});
await t('guest page: the #passcode= link is read once, removed from the address bar, unlocks without typing', () => {
  assert.match(invite, /if\(XP&&XP\.passcodeFromHash&&\/passcode=\/\.test\(h\)\)\{ HASH_CODE=XP\.passcodeFromHash\(h\);/);
  assert.match(invite, /history\.replaceState\(history\.state,"",location\.pathname\+location\.search\+XP\.hashWithoutPasscode\(h\)\)/);
  assert.match(invite, /if\(HASH_CODE\)\{ const c=HASH_CODE; HASH_CODE=""; await tryUnlock\(c,true\); \}/);
  assert.match(invite, /The passcode in this link no longer works - the host may have changed it\. Please type the new passcode\./);
  assert.doesNotMatch(invite, /searchParams\.get\("passcode"\)|URLSearchParams\(location\.search\)\.get\("pass/, 'never read from a query string');
  assert.doesNotMatch(invite, /localStorage\.setItem\([^)]*HASH_CODE/, 'the passcode itself is never stored');
});
await t('guest page: the proof is remembered on this device until it expires, sent with every guest call', () => {
  assert.match(invite, /const passKey=\(\)=>"helm-pass:"\+getSlug\(\);/);
  assert.match(invite, /Number\(String\(o\.t\)\.split\("\."\)\[1\]\)\*1000>Date\.now\(\)/, 'an expired proof is not used');
  for (const re of [/BPStore\.sites\.public\(slug,PASS\)/, /BPStore\.sites\.publicInfo\(slug,PASS\)/, /BPStore\.sites\.reveal\(slug,tok,PASS\)/,
    /BPStore\.sites\.rsvp\(getSlug\(\),f,PASS\)/, /BPStore\.sites\.mediaUrls\(need,undefined,\(site&&site\.slug\)\|\|getSlug\(\),PASS\)/]) assert.match(invite, re);
  assert.match(invite, /const had=!!PASS; clearPass\(\);/);
  assert.match(invite, /if\(r&&r\.reason==="passcode"\)\{ clearPass\(\); showLocked\(getSlug\(\),/);
  assert.match(invite, /if\(new URLSearchParams\(location\.search\)\.get\("preview"\)==="1"\)\{ document\.documentElement\.classList\.add\("pv"\);[^\n]*return; \}/, 'the studio preview never asks');
});
await t('store-api + client-api: the proof travels in x-helm-invite-pass on a session-less guest client; studio RPCs', () => {
  for (const src of [store, clientApi]) {
    assert.match(src, /const INVITE_PASS_RE = \/\^p1\\\.\[0-9\]\{9,11\}\\\.\[0-9a-f\]\{64\}\$\/;/);
    assert.match(src, /if \(pass\) headers\["x-helm-invite-pass"\] = pass;/);
    for (const fn of ['public_event_site', 'public_invite_info', 'public_invite_rsvp', 'public_invite_reveal']) assert.match(src, new RegExp('guestRpcClient\\(slug, pass\\)\\.rpc\\("' + fn + '"'));
    assert.match(src, /guestMediaClient\(slug, pass\) \|\| supa/);
    assert.match(src, /supa\.rpc\("public_invite_unlock", \{ p_slug:/);
  }
  assert.match(store, /passcodeState: \(siteId\) => rpc\("event_site_passcode_state"/);
  assert.match(store, /passcodeReveal: \(siteId\) => rpc\("event_site_passcode_reveal"/);
  assert.match(store, /setPasscode: \(siteId, on, code\) => rpc\("event_site_set_passcode"/);
  assert.match(store, /invite_passcode_tries: \["🔐", String\(d\.label/, 'the bell line');
  assert.match(store, /if \(k === "invite_passcode_tries"\) return "invite-studio\.html\?quote=" \+ enc\(q\) \+ "#passBox";/);
});
await t('studio: OFF by default, show / copy, change = kill switch with a warning, one-tap link + message, tour step', () => {
  assert.match(studio, /<section class="pass-box" id="passBox" aria-labelledby="passTitle" hidden>/);
  assert.match(studio, /<p class="pass-state off" id="passState" role="status">Passcode is off<\/p>/);
  assert.match(studio, /id="passShowBtn" type="button" data-ro-keep/);
  assert.match(studio, /id="passCopyBtn" type="button" data-ro-keep/);
  assert.match(studio, /<button class="btn" id="passChangeBtn" type="button">Change passcode<\/button>/);
  assert.match(studio, /The old passcode stops working at once\./);
  assert.match(studio, /<input id="passLink" readonly>/);
  assert.match(studio, /message:\(q,link\)=>passShareMessage\(q,link\)/, 'the Send to client preview uses the passcode message');
  assert.match(studio, /\["input","change"\]\.forEach\(t=>\$\("#passBox"\)\.addEventListener\(t,e=>e\.stopPropagation\(\)\)\)/, 'not part of the unsaved-changes tracking');
  assert.doesNotMatch(studio.slice(studio.indexOf('function gather('), studio.indexOf('function gather(') + 3000), /f_pass|PASS_CODE/, 'never saved into the invitation data');
  assert.match(tours, /title: "Address privacy & passcode", desc: "[^"]*optional passcode[^"]*one-tap link/);
});
await t('SQL: off by default, hash + Vault copy only, 30 wrong / 15 min per network + 250 / hour per invitation, slowed not locked, audited, ASCII, no doubled quotes in the paste', () => {
  assert.match(sql, /enabled     boolean not null default false/);
  assert.doesNotMatch(sql, /passcode\s+text|plain_?code|code_text/i, 'no column for the passcode itself');
  assert.match(sql, /'wrong_max', 30, 'window_s', 900, 'slow_s', 60, 'alert_s', 900/);
  assert.doesNotMatch(sql, /inv_pass\.(site|all)/, 'no cap that locks the whole invitation');
  // R284 review: wrong tries are also counted per invitation across all networks (250 / hour) -> every caller SLOWED, never locked
  assert.match(sql, /'site_max', 250, 'site_window_s', 3600/);
  assert.match(sql, /perform public\.rate_hit\('inv_pass\.wrong_site', s\.id::text, \(c ->> 'site_window_s'\)::integer, \(c ->> 'site_max'\)::integer\);/);
  assert.match(sql, /if v_net_full or v_site_full then\n\s+v_wait := public\.rate_hit\('inv_pass\.slow', v_key,/, 'slowed per network, not one try a minute for everyone together');
  const passOk = sql.slice(sql.indexOf('function public._r284_pass_ok('), sql.indexOf('function public._r284_slug_ok('));
  assert.doesNotMatch(passOk, /rate_hit|inv_pass/, 'guests holding a valid proof are never counted or slowed');
  assert.match(sql, /char_length\(v_code\) between 4 and 20 and extensions\.crypt/, 'minimum passcode length unchanged');
  assert.match(sql, /public\._integ_vault_put\(k\.vault_id, v_typed, 'invite_pass:' \|\| s\.id::text\)/);
  assert.match(sql, /'event_site\.passcode'/);
  assert.match(sql, /secret = encode\(extensions\.gen_random_bytes\(32\), 'hex'\), vault_id = v_vid, version = version \+ 1/, 'a change = a new secret');
  for (const [name, src] of [['migration', sql], ['APPLY', apply]]) {
    assert.ok(/^[\x00-\x7f]*$/.test(src), name + ' is ASCII only');
    assert.ok(!src.includes("''"), name + ' has no doubled single quotes');
    assert.doesNotMatch(src, /create temp(orary)? table|^\s*set (?!local )/im, name + ': no temp tables / session settings');
  }
  assert.ok(apply.includes(sql), 'APPLY carries the migration word for word');
  assert.match(apply, /\) c\("check", ok\);\ncommit;\n$/);
});

// ---- headless browser ----------------------------------------------------------------------------------------------------------
let pw = null;
try { pw = await import('playwright'); } catch (e) {
  if (process.env.HELM_PLAYWRIGHT) { try { pw = await import(join(resolve(process.env.HELM_PLAYWRIGHT), 'index.mjs')); } catch (e2) { pw = null; } }
}
let br = null;
if (pw && pw.chromium) { try { br = await pw.chromium.launch(); } catch (e) { br = null; } }
if (!br) { skipBrowser('r284-invite-passcode', 'headless browser checks skipped (playwright / chromium not available)'); console.log(`r284-invite-passcode: ${n} passed`); process.exit(0); }

const PUB = join(ROOT, 'public'), PORT = 4972, BASE = 'http://127.0.0.1:' + PORT;
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'application/javascript', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml', '.mp3': 'audio/mpeg', '.json': 'application/json', '.woff2': 'font/woff2' };
const srv = http.createServer((q, r) => {
  let u = decodeURIComponent(new URL(q.url, 'http://x').pathname);
  if (/^\/i\/[^/]+$/.test(u)) u = '/invite.html';
  const f = join(PUB, u);
  if (!f.startsWith(PUB)) { r.writeHead(403); return r.end(); }
  try { const b = readFileSync(f); r.writeHead(200, { 'content-type': TYPES[extname(f)] || 'application/octet-stream' }); r.end(b); }
  catch (e) { r.writeHead(404); r.end(); }
});
await new Promise((ok, no) => { srv.once('error', no); srv.listen(PORT, '127.0.0.1', ok); });

// the stub "server": one locked site (the passcode is "Rose 2026"), one open site
const SLUG = 'ayla-sam-0123456789abcdef', OPEN = 'maya-0123456789abcdef';
let CODE = 'rose 2026', VALID = 'p1.4102444800.' + 'ab'.repeat(32);
const PRIVATE = { names: 'Ayla & Sam', headline: 'are getting married', date: '2026-12-28', time: '18:30', venue: 'The Grand Palm', address: '12 Lake Road, Hyderabad',
  host: 'Rao family', hostPhone: '+91 98765 43210', country: 'IN', schedule: [{ time: '7 PM', label: 'Sangeet' }], rsvpForm: true, rsvpContact: true };
const SECRET_WORDS = ['Ayla', 'Grand Palm', 'Lake Road', '98765', 'Sangeet', 'Rao family', 'Studio A'];
const blocked = new Set(), errors = [], calls = [];
async function stub(r) {
  const req = r.request(), u = new URL(req.url());
  if (u.hostname === '127.0.0.1') return r.continue();
  if (!u.hostname.endsWith('.supabase.co')) { blocked.add(u.hostname); return r.abort(); }   // never reaches the network
  const H = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'content-range': '0-0/1' };
  const J = (o, st) => r.fulfill({ status: st || 200, contentType: 'application/json', headers: H, body: JSON.stringify(o) });
  if (req.method() === 'OPTIONS') return r.fulfill({ status: 204, headers: H, body: '' });
  const fn = (/\/rest\/v1\/rpc\/(\w+)/.exec(u.pathname) || [])[1];
  if (u.pathname === '/auth/v1/user') return J(STUDIO_USER);
  if (!fn) return STUDIO_TABLE(r, u, J);
  const body = (() => { try { return JSON.parse(req.postData() || '{}'); } catch (e) { return {}; } })();
  const pass = req.headers()['x-helm-invite-pass'] || '';
  calls.push({ fn, pass, slug: body.p_slug, code: body.p_code, url: req.url() });
  const locked = body.p_slug === SLUG && pass !== VALID;
  if (fn === 'public_event_site') {
    if (body.p_slug === OPEN) return J([{ event_type: 'birthday', template: 'jubilee', title: 'Maya', data: { names: 'Maya turns 30', venue: 'Skyline Rooftop', country: 'IN' } }]);
    if (locked) return J({ code: 'P0001', message: 'This invitation needs a passcode', hint: 'passcode', details: null }, 400);
    return J([{ event_type: 'wedding', template: 'gala', title: 'Ayla & Sam', data: PRIVATE }]);
  }
  if (fn === 'public_invite_info') return J(locked ? { state: 'live', locked: true, template: 'gala' } : { state: 'live', studio: 'Studio A' });
  if (fn === 'public_invite_unlock') {
    if (body.p_slug === OPEN) return J({ ok: true, open: true });
    const c = String(body.p_code || '').trim().toLowerCase();
    return J(c === CODE ? { ok: true, token: VALID, expires_at: '2100-01-01T00:00:00Z' }
      : { ok: false, reason: 'wrong', message: 'That passcode did not work. Please check it and try again.' });
  }
  if (fn === 'public_invite_rsvp') return J(locked ? { ok: false, reason: 'passcode', message: 'Please enter the passcode first.' } : { ok: true, token: 'a'.repeat(64) });
  if (fn === 'public_invite_reveal') return J(locked ? { ok: false, reason: 'passcode' } : { ok: false });
  return STUDIO_RPC(fn, body, J);
}

// ---- the studio stubs (a signed-in admin of "Studio A", one confirmed event, one published site) ----
const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const UID = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee', ORG = 'a0000000-0000-4000-8000-000000000001', Q = 'a0000000-0000-4000-8000-00000000da01';
const JWT = b64({ alg: 'HS256', typ: 'JWT' }) + '.' + b64({ sub: UID, role: 'authenticated', exp: 4102444800, aud: 'authenticated', email: 'owner@studio.test', aal: 'aal1' }) + '.sig';
const STUDIO_USER = { id: UID, aud: 'authenticated', role: 'authenticated', email: 'owner@studio.test', user_metadata: {}, app_metadata: {} };
const SESSION = { access_token: JWT, refresh_token: 'rrrrrrrr', token_type: 'bearer', expires_in: 3600, expires_at: 4102444800, user: STUDIO_USER };
const QUOTE = { id: Q, org_id: ORG, code: 'WED-001', title: 'Ayla & Sam Wedding', status: 'confirmed', event_type: 'Wedding', event_date: '2026-12-28', client: { name: 'Ayla Rao' }, pricing: {}, current_version: 1 };
const SITE = { id: '11111111-1111-4111-8111-111111111111', org_id: ORG, quote_id: Q, event_type: 'wedding', template: 'gala', slug: SLUG, status: 'published',
  published_at: '2026-10-20T10:00:00Z', title: 'Ayla & Sam', data: { names: 'Ayla & Sam', venue: 'The Grand Palm', country: 'IN' }, private_data: {} };
let PASS_STATE = { on: false, set: false, can_show: false }, PASS_SAVED = '';
function STUDIO_RPC(fn, body, J) {
  if (fn === 'event_site_passcode_state') return J(PASS_STATE);
  if (fn === 'event_site_passcode_reveal') return J({ on: PASS_STATE.on, passcode: PASS_STATE.on ? PASS_SAVED : null });
  if (fn === 'event_site_set_passcode') {
    const code = body.p_code;
    if (body.p_on && code != null && (String(code).trim().length < 4 || String(code).trim().length > 20)) return J({ code: '22023', message: 'The passcode must be 4 to 20 characters.' }, 400);
    if (code != null) PASS_SAVED = String(code).trim();
    PASS_STATE = { on: !!body.p_on, set: PASS_STATE.set || code != null, can_show: true, version: 1, changed_at: '2026-12-10T10:00:00Z' };
    return J(PASS_STATE);
  }
  const R = { user_role: 'admin', current_org_id: ORG, has_area: true, event_site_rsvp_list: { rows: [], replies: 0, yes: 0, maybe: 0, no: 0, guests_yes: 0 },
    event_site_old_links: [], event_site_live_until: '2027-01-04T18:30:00Z', event_site_send_log: [], my_role_access: [], mfa_status: {} }[fn];
  return J(R === undefined ? null : R);
}
function STUDIO_TABLE(r, u, J) {
  const tbl = (/\/rest\/v1\/(\w+)/.exec(u.pathname) || [])[1], one = /vnd\.pgrst\.object/.test(r.request().headers()['accept'] || '');
  if (r.request().method() === 'PATCH') { calls.push({ fn: 'PATCH ' + tbl, body: r.request().postData() }); return r.fulfill({ status: 204, headers: { 'access-control-allow-origin': '*' }, body: '' }); }
  if (tbl === 'profiles') { const p = { id: UID, email: 'owner@studio.test', role: 'admin', org_id: ORG, must_change_password: false, full_name: 'Owner' }; return J(one ? p : [p]); }
  if (tbl === 'organizations') { const o = { id: ORG, name: 'Studio A', public_slug: null, country: 'IN', timezone: 'Asia/Kolkata', currency: 'INR' }; return J(one ? o : [o]); }
  if (tbl === 'quotes') return J(one ? QUOTE : [QUOTE]);
  if (tbl === 'event_sites') return J(one ? SITE : [SITE]);
  return J(one ? null : []);
}

const MOB = { width: 390, height: 844 };
async function guestPage(viewport) {
  const ctx = await br.newContext({ viewport: viewport || MOB, deviceScaleFactor: 1, isMobile: true, hasTouch: true });
  await ctx.route('**/*', stub);
  const page = await ctx.newPage();
  page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
  page.on('console', (m) => { if (m.type() === 'error' && !/Failed to load resource|net::ERR|status of 400/.test(m.text())) errors.push(m.text()); });
  return { ctx, page };
}
const pageText = (page) => page.evaluate(() => document.body.innerText + ' ' + document.getElementById('page').innerHTML + ' ' + document.title);

try {
  // 1) locked: only the theme + "You're invited" + the passcode box; wrong / right; remembered; a changed passcode asks again
  { calls.length = 0;
    const { ctx, page } = await guestPage();
    await page.goto(BASE + '/i/' + SLUG, { waitUntil: 'load' });
    await page.waitForSelector('#passForm', { state: 'visible', timeout: 15000 });
    for (const w of SECRET_WORDS) assert.ok(!(await pageText(page)).includes(w), '"' + w + '" must not be on the locked page');
    assert.equal(await page.evaluate(() => document.body.className), 't-gala', 'the gate wears the theme');
    assert.equal((await page.textContent('#coverNames')).trim(), "You're invited");
    assert.ok(await page.isHidden('#openBtn') && await page.isHidden('#shareBtm'));
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), 'no sideways scroll on a phone');
    await page.fill('#passIn', 'tulip'); await page.click('#passBtn');
    await page.waitForFunction(() => /did not work/.test(document.getElementById('passSt').textContent));
    for (const w of SECRET_WORDS) assert.ok(!(await pageText(page)).includes(w), 'wrong passcode: ' + w);
    await page.fill('#passIn', '  ROSE 2026 '); await page.click('#passBtn');
    await page.waitForFunction(() => document.getElementById('cover').classList.contains('gone'), null, { timeout: 15000 });
    const open = await page.textContent('#page');
    assert.ok(open.includes('Ayla & Sam') && open.includes('The Grand Palm') && open.includes('Sangeet'), 'unlocked: the full invitation');
    const kept = await page.evaluate((s) => localStorage.getItem('helm-pass:' + s), SLUG);
    assert.equal(JSON.parse(kept).t, VALID, 'the proof (not the passcode) is remembered');
    assert.ok(!kept.toLowerCase().includes('rose'), 'the passcode itself is never stored');
    assert.ok(calls.filter((c) => /^public_(event_site|invite_info)$/.test(c.fn) && c.pass === VALID).length >= 2, 'later calls carry the proof header');
    await page.reload({ waitUntil: 'load' }); await page.waitForSelector('#openBtn', { state: 'visible', timeout: 15000 });
    assert.ok(await page.isHidden('#passForm'), 'remembered on this device');
    VALID = 'p1.4102444800.' + 'cd'.repeat(32);   // the host changes the passcode: the old proof stops working
    await page.reload({ waitUntil: 'load' }); await page.waitForSelector('#passForm', { state: 'visible', timeout: 15000 });
    assert.match(await page.textContent('#passSt'), /the host changed it/);
    assert.equal(await page.evaluate((s) => localStorage.getItem('helm-pass:' + s), SLUG), null, 'the stale proof is dropped');
    await ctx.close(); }
  console.log('  ✓ browser: locked gate shows only the theme + "You\'re invited"; wrong / right passcode; remembered; a new passcode asks again');

  // 2) the one-tap link: #passcode= unlocks without typing, the address bar loses it, the unlock call carries it in the BODY only
  { calls.length = 0;
    const { ctx, page } = await guestPage();
    await page.goto(BASE + '/i/' + SLUG + '#passcode=Rose%202026', { waitUntil: 'load' });
    await page.waitForSelector('#openBtn', { state: 'visible', timeout: 15000 });
    assert.ok(await page.isHidden('#passForm'), 'no box to type into');
    assert.equal(await page.evaluate(() => location.hash), '', 'the passcode is gone from the address bar');
    assert.equal((await page.textContent('#coverNames')).trim(), 'Ayla & Sam');
    const un = calls.filter((c) => c.fn === 'public_invite_unlock');
    assert.equal(un.length, 1); assert.equal(un[0].code, 'Rose 2026');
    assert.ok(calls.every((c) => !/passcode|rose/i.test(new URL(c.url).search)), 'never in a URL query');
    await page.click('#openBtn'); await page.waitForFunction(() => document.getElementById('cover').classList.contains('gone'), null, { timeout: 10000 });
    await ctx.close(); }
  { const { ctx, page } = await guestPage();
    await page.goto(BASE + '/i/' + SLUG + '#passcode=Lily%202025', { waitUntil: 'load' });   // an old link after the host changed it
    await page.waitForFunction(() => /no longer works/.test(document.getElementById('passSt').textContent), null, { timeout: 15000 });
    assert.ok(await page.isVisible('#passForm')); assert.equal(await page.evaluate(() => location.hash), '');
    for (const w of SECRET_WORDS) assert.ok(!(await pageText(page)).includes(w), 'old link: ' + w);
    await ctx.close(); }
  console.log('  ✓ browser: the #passcode= link opens with one tap, is removed from the address bar, never sent in a URL; an old link asks for the new passcode');

  // 3) a site without a passcode: exactly the old cover; a stray #passcode= is ignored and removed
  { calls.length = 0;
    const { ctx, page } = await guestPage();
    await page.goto(BASE + '/i/' + OPEN + '#passcode=whatever', { waitUntil: 'load' }); await page.waitForSelector('#openBtn', { state: 'visible', timeout: 15000 });
    assert.ok(await page.isHidden('#passForm')); assert.equal((await page.textContent('#coverNames')).trim(), 'Maya turns 30');
    assert.ok(!calls.some((c) => c.fn === 'public_invite_unlock'), 'no unlock call for an open invitation');
    assert.equal(await page.evaluate(() => location.hash), '');
    await ctx.close(); }
  console.log('  ✓ browser: an invitation without a passcode opens exactly as before');

  // 4) the studio live preview never asks for the passcode
  { const { ctx, page } = await guestPage({ width: 1200, height: 900 });
    await page.goto(BASE + '/invite.html?preview=1', { waitUntil: 'load' });
    await page.evaluate((d) => window.postMessage({ type: 'helm-preview', site: { template: 'gala', event_type: 'wedding', title: 'Ayla & Sam', data: d } }, location.origin), PRIVATE);
    await page.waitForFunction(() => /Grand Palm/.test(document.getElementById('page').textContent), null, { timeout: 10000 });
    assert.ok(await page.isHidden('#passForm'));
    await ctx.close(); }
  console.log('  ✓ browser: the studio live preview bypasses the gate');

  // 5) the studio: OFF by default; turn on (4-20 check), show / copy, the one-tap link + message, turn off
  { CODE = 'rose 2026'; calls.length = 0;
    const ctx = await br.newContext({ viewport: { width: 1366, height: 1000 } });
    await ctx.addInitScript(([s]) => { try { for (const k of ['sb-xizehqgeyjcfpzrdymly-auth-token', 'sb-nqltzgiwznphugcfhmbm-auth-token', 'sb-hxbrxakfqoywuzdvipsd-auth-token']) localStorage.setItem(k, s); } catch (e) {} }, [JSON.stringify(SESSION)]);
    await ctx.route('**/*', stub);
    const page = await ctx.newPage(); page.on('pageerror', (e) => errors.push('studio pageerror: ' + e.message));
    await page.goto(BASE + '/invite-studio.html?quote=' + Q, { waitUntil: 'load' });
    await page.waitForSelector('#passBox', { state: 'visible', timeout: 20000 });
    assert.match(await page.textContent('#passState'), /Passcode is off/);
    assert.ok(await page.isVisible('#passOnBtn') && await page.isHidden('#passLinkWrap'), 'off by default, no passcode link');
    await page.click('#passOnBtn'); await page.fill('#f_pass', 'abc'); await page.click('#passSaveBtn');
    await page.waitForFunction(() => /4 to 20 characters/.test(document.getElementById('passMsg').textContent));
    assert.ok(!calls.some((c) => c.fn === 'event_site_set_passcode'), 'nothing sent for a too-short passcode');
    await page.fill('#f_pass', 'Rose 2026'); await page.click('#passSaveBtn');
    await page.waitForFunction(() => /Passcode is on/.test(document.getElementById('passState').textContent), null, { timeout: 10000 });
    assert.equal(calls.filter((c) => c.fn === 'event_site_set_passcode').length, 1);
    assert.ok(!calls.filter((c) => c.fn === 'PATCH event_sites').some((c) => /rose/i.test(c.body || '')), 'never in the saved site data');
    assert.doesNotMatch(await page.textContent('#passVal'), /Rose/, 'masked until Show');
    await page.click('#passShowBtn'); assert.equal((await page.textContent('#passVal')).trim(), 'Rose 2026');
    await page.waitForSelector('#passLinkWrap', { state: 'visible' });
    const link = await page.inputValue('#passLink');
    assert.equal(link, BASE + '/i/' + SLUG + '#passcode=Rose%202026');
    assert.match(await page.textContent('#ishPreview'), /^Hi Ayla Rao, here is your invitation website: http:\/\/127\.0\.0\.1:4972\/i\/ayla-sam-0123456789abcdef#passcode=Rose%202026 \(passcode: Rose 2026\)$/,
      'the Send to client message carries the one-tap link');
    assert.equal(await page.evaluate(() => (window.HelmInviteX && document.querySelector('#passBox')) ? true : false), true);
    await page.click('#passOffBtn');
    await page.getByRole('button', { name: 'Turn off', exact: true }).click();
    await page.waitForFunction(() => /Passcode is off/.test(document.getElementById('passState').textContent), null, { timeout: 10000 });
    assert.ok(await page.isHidden('#passLinkWrap'));
    assert.match(await page.textContent('#ishPreview'), /website: http:\/\/127\.0\.0\.1:4972\/i\/ayla-sam-0123456789abcdef$/, 'off: the plain message again');
    await ctx.close(); }
  console.log('  ✓ browser: studio - off by default, 4-20 check, turned on through the RPC only, masked / Show, one-tap link + message, off again');

  assert.deepEqual(errors, [], 'no page errors');
  console.log('  ✓ browser: no page errors; blocked non-localhost hosts: ' + ([...blocked].join(', ') || 'none'));
} finally { await br.close(); srv.close(); }
console.log(`r284-invite-passcode: ${n} static + browser checks passed`);
