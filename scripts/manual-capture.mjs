// Headed screenshot capture for the user manual (docs/manual/USER-MANUAL.html).
//
// SHOTS below is ALSO the manual's screenshot TODO list: every "Screenshot to add" box in the manual
// (<div class="shot-todo" data-shot="NAME">) has one entry here, with its caption (test/manual-r19.test.mjs
// keeps the two in step). Once NAME is uploaded to the private "helm-manual" bucket under screenshots/,
// /manual swaps the box for the picture by itself (public/manual.js) - no manual edit needed.
//
// The OWNER signs in by hand in the window this opens (the script never types credentials and never
// creates anything). Use a studio with demo data, never real client data. It captures 1440x900 @2x.
//   node scripts/manual-capture.mjs --list                      print the TODO list, no browser
//   HELM_URL=https://staging.example EVENT_ID=<demo quote id> node scripts/manual-capture.mjs
// Optional: PLAYWRIGHT_MODULE (path to playwright's index.mjs), CHROME_PATH (browser executable).
// Shots marked hand:true need a client link or an open dialog - capture those by hand and save them under
// docs/manual/screenshots/ with the same name.
import { fileURLToPath, pathToFileURL } from 'node:url';

export const SHOTS = [
  // R307: nothing open - the last box (team chat) is a real picture now. New box: { name: 'm-x.webp', path: '/page', caption: '...' }
];

async function main() {
  if (process.argv.includes('--list')) {
    for (const s of SHOTS) console.log((s.hand ? '[by hand] ' : '') + s.name + '  ' + s.path + '  - ' + s.caption);
    return;
  }
  const OUT = fileURLToPath(new URL('../docs/manual/screenshots/', import.meta.url));
  const B = (process.env.HELM_URL || 'http://127.0.0.1:4401').replace(/\/$/, ''), E = process.env.EVENT_ID || '';
  const { chromium } = await import(process.env.PLAYWRIGHT_MODULE ? pathToFileURL(process.env.PLAYWRIGHT_MODULE).href : 'playwright');
  const ctx = await chromium.launchPersistentContext('/private/tmp/helm-manual-capture-profile', {
    headless: false, viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2,
    ...(process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {}) });
  const p = ctx.pages()[0] || await ctx.newPage();
  async function shoot(s) {
    try {
      await p.goto(B + s.path.replace('{E}', encodeURIComponent(E)), { waitUntil: 'networkidle', timeout: 30000 });
      await p.waitForTimeout(2500);
      if (s.click) { await p.click(s.click); await p.waitForTimeout(600); }
      await p.screenshot({ path: OUT + s.name });
      console.log('ok', s.name);
    } catch (e) { console.log('FAIL', s.name, String(e && e.message || e).split('\n')[0]); }
  }
  for (const s of SHOTS) if (s.before) await shoot(s);   // signed-out pages first
  await p.goto(B + '/login');
  console.log('Sign in by hand in the opened window (a demo studio); waiting up to 15 min...');
  await p.waitForURL(/\/dashboard/, { timeout: 900000 });
  for (const s of SHOTS) {
    if (s.before) continue;
    if (s.hand) { console.log('BY HAND', s.name, '-', s.caption); continue; }
    if (s.path.includes('{E}') && !E) { console.log('SKIP (set EVENT_ID)', s.name); continue; }
    await shoot(s);
  }
  await ctx.close();
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
