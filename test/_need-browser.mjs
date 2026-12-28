// E2E-1226 (UNIT-01): a headless-browser check may be skipped on a laptop without Playwright's Chromium, but never in CI -
// there a skip used to pass silently, so two browser checks went stale unseen. In CI (process.env.CI set) a skip fails.
export function skipBrowser(test, why) {
  if (process.env.CI) { console.error(`  FAIL ${test}: the headless browser check cannot run in CI (${why}). CI must install Playwright Chromium first.`); process.exit(1); }
  console.log(`  - ${why}`);
}
