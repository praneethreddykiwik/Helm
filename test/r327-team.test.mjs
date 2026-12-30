// r327-team.test.mjs - R327 team group (round-3 tester findings TEAM-01..09): the task time picker keeps a typed hour,
// the Inbox snooze clock opens its menu, the open-shift form marks the field it is about, closing a pop-up with typing
// asks first, staff day rate / notes limits, names need letters, reason boxes show their limit, people search in
// Chat pop-ups, one invite toast at a time.
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };

await t('TEAM-01: the hour is saved before focus moves to the minutes box; 13-23 typed as an hour means PM', () => {
  const s = r('when-picker.js');
  const h = s.slice(s.indexOf('hh.addEventListener("input"'), s.indexOf('mm.addEventListener("input"'));
  assert.ok(h.indexOf('commit();') > 0 && h.indexOf('commit();') < h.indexOf('mm.focus(); try { mm.select()', h.indexOf('hh.value = v;')), 'commit before mm.focus');
  assert.match(h, /\+v > 12 && \+v <= 23\) \{ v = String\(\+v - 12\); setAp\(true\);/);
});

await t('TEAM-01 (runtime, Chrome if installed): 4,30,p -> 16:30; 6:32 pm -> 18:32; 1832 -> 18:32; 7 -> 07:00', async () => {
  const pw = '/Users/koushikgoudshaganti/wt-r324-guest-limits/node_modules/playwright/index.mjs';
  if (!existsSync(pw)) { console.log('    (skipped: no playwright)'); return; }
  const { chromium } = await import(pw);
  let b; try { b = await chromium.launch({ channel: 'chrome', headless: true }); } catch (e) { console.log('    (skipped: no Chrome)'); return; }
  try {
    const p = await b.newPage();
    await p.setContent('<label for="w">Start</label><input id="w" type="datetime-local"><button id="away">x</button>');
    await p.addScriptTag({ content: r('when-picker.js') });
    await p.evaluate(() => HelmWhen.attach(document.getElementById('w'), { zoneNote: false }));
    const run = async (keys) => {
      await p.evaluate(() => { const i = document.getElementById('w'); i.value = '2027-01-10T09:00'; i.dispatchEvent(new Event('input')); });
      await p.click('.whenp-hh'); for (const k of keys) await p.keyboard.type(k); await p.click('#away');
      return p.evaluate(() => document.getElementById('w').value);
    };
    assert.equal(await run(['4', '30', 'p']), '2027-01-10T16:30');
    assert.equal(await run(['6:32 pm']), '2027-01-10T18:32');
    assert.equal(await run(['1832']), '2027-01-10T18:32');
    assert.equal(await run(['7']), '2027-01-10T07:00');
    assert.equal(await run(['1', '0', '45']), '2027-01-10T10:45');
  } finally { await b.close(); }
});

await t('TEAM-02: a click on the SVG inside the snooze button does not close its menu', () => {
  const s = r('inbox.js');
  assert.match(s, /menu\.__btn && menu\.__btn\.contains\(e\.target\)/);
  assert.doesNotMatch(s, /e\.target === menu\.__btn/);
});

await t('TEAM-03: open-shift form - message under the field, wage max, overnight confirm, role needs letters', () => {
  const s = r('crew-shifts.js');
  assert.match(s, /var WAGE_MAX = 9999999;/);
  assert.match(s, /"data-no-clamp": ""/);
  assert.match(s, /function bad\(input, text\) \{[\s\S]*?input\.setAttribute\("aria-invalid", "true"\)[\s\S]*?scrollIntoView/);
  assert.match(s, /bad\(title, "Write the role in words/);
  assert.match(s, /Number\(w\) <= WAGE_MAX/);
  assert.match(s, /title: "Overnight shift\?"/);
  assert.match(r('crew-shifts.css'), /\.cs-form \[aria-invalid="true"\]/);
});

await t('TEAM-04: closing with typing asks first - Add & assign sheet, New group, Log an issue, Invite panel', () => {
  const ob = r('ops-board.js');
  assert.match(ob, /function requestClose\(\)/);
  assert.match(ob, /\$\("#tcScrim"\)\.addEventListener\("click", requestClose\)/);
  assert.match(ob, /e\.preventDefault\(\); requestClose\(\); return;/);
  const ops = r('ops.html');
  assert.match(ops, /sheetDirty:\(\)=>/);
  assert.match(ops, /sheetClosed:\(\)=>\{ \$\("#taskList"\)\.querySelectorAll\("\.tk:checked"\)\.forEach\(c=>\{ c\.checked=false; \}\)/);
  assert.match(r('chat.html'), /const dirty=!!\$\("#gName",ov\)\.value\.trim\(\)\|\|picked\(\)\.length>0;/);
  assert.match(r('monitor.js'), /function askDone\(\)[\s\S]*?BPUI\.confirmDiscard/);
  assert.match(r('control.html'), /async function umInviteClose\(\)\{[\s\S]*?BPUI\.confirmDiscard/);
});

await t('TEAM-05: staff day rate max and notes limit are checked before saving', () => {
  const s = r('staff.html');
  assert.match(s, /BPStore\.validate\.money\(raw,\{field:"Day rate",max:STAFF_RATE_MAX\}\)/);
  assert.match(s, /<input id="s_notes" placeholder="Optional" maxlength="20000"/);
  assert.match(s, /if\(!checkNotes\(\)\)\{ bad\("#s_notes"/);
});

await t('TEAM-06: names / titles that are only digits are refused (staff, checklist task, chat group)', () => {
  assert.match(r('staff.html'), /!\/\\p\{L\}\/u\.test\(v\)\?"Name needs letters, not only numbers\."/);
  assert.match(r('ops.html'), /if\(!\/\\p\{L\}\/u\.test\(title\)\)\{ setMsg\("err","Write the task in words/);
  assert.match(r('chat.html'), /if\(!\/\\p\{L\}\/u\.test\(name\)\) return \{ok:false,field:"name"/);
  const L = /\p{L}/u; assert.equal(L.test('12345'), false); assert.equal(L.test('Ravi 2'), true); assert.equal(L.test('రవి'), true);
});

await t('TEAM-07: reason prompts carry their limit; BPUI.prompt shows a counter for a limited box', () => {
  assert.match(r('crew-shifts.js'), /okLabel: "Mark can't work", required: false, maxLength: 200, validate: noAngle \}/);
  assert.match(r('crew-shifts.js'), /okLabel: "Decline", required: false, maxLength: 300, validate: noAngle \}/);
  assert.match(r('crew-self.js'), /required: false, maxLength: 120,/);
  assert.match(r('store-api.js'), /var cnt = h\("p", \{ class: "bpui-count", "aria-live": "polite" \}\);/);
});

await t('TEAM-08: New chat / New group get a people search box over 8 people', () => {
  const s = r('chat.html');
  assert.match(s, /const PEOPLE_SEARCH_MIN=9;/);
  assert.match(s, /<h3>New chat<\/h3>\$\{peopleSearch\(people\)\}/);
  assert.match(s, /<p class="gcount" id="gCount" aria-live="polite"><\/p>\$\{peopleSearch\(people\)\}/);
  assert.match(s, /\.modal \.prow\[hidden\]\{display:none\}/);
});

await t('TEAM-09: one invite refusal toast at a time, closed when the field is edited', () => {
  const s = r('control.html');
  assert.match(s, /function umToastSet\(which, t\)\{ umToastClose\(which\);/);
  assert.match(s, /function umBoxHide\(which\)\{[^\n]*umToastClose\(which\); \}/);
  assert.match(s, /\$\("#inv_email"\)\.addEventListener\("input",\(\)=>umBoxHide\("inv"\)\);/);
});

console.log(`r327-team: ${n} passed`);
