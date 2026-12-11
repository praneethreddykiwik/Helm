// R99 @perf @smoke: 3D builder speed test on the public sandbox (/try) - no sign-in, no staging data, no writes.
// Load -> open 3D -> orbit briefly -> idle: an idle 3D view must draw ~0 frames (on-demand rendering), orbiting
// must stay above a frame-rate floor, and the JS heap must stay sane. The frame counter (window.__helm3DPerf)
// only exists with ?debug3d=1. Run: npx playwright test --grep @perf
import { test, expect } from '@playwright/test';

// Chromium headless defaults to software GL (~1 fps), which makes frame timing meaningless - use the real GPU.
test.use({ launchOptions: [async ({ browserName }, use) => use(browserName === 'chromium'
  ? { args: ['--enable-gpu', '--ignore-gpu-blocklist', ...(process.platform === 'darwin' ? ['--use-angle=metal'] : [])] } : {}), { scope: 'worker' }] });

const FPS_FLOOR = Number(process.env.HELM_E2E_FPS_FLOOR || 20);

test('@perf @smoke 3D view idles at ~0 frames and orbits smoothly (/try)', async ({ page, browserName }) => {
  test.setTimeout(90_000);
  const errors = []; page.on('pageerror', (e) => errors.push(e.message));
  await page.goto('/try?debug3d=1');
  await page.locator('#tryModes [data-m="3d"]').click();
  await page.waitForFunction(() => window.__helm3D && window.__helm3D.isActive() && window.__helm3DPerf, null, { timeout: 30_000 });
  const perf = () => page.evaluate(() => ({ ...window.__helm3DPerf, t: performance.now() }));
  // the sandbox runs a short "fit" camera glide after opening 3D; let it and the orbit damping finish
  await expect.poll(async () => { const a = await perf(); await page.waitForTimeout(1000); const b = await perf(); return b.renders - a.renders; },
    { timeout: 20_000, intervals: [0] }).toBeLessThanOrEqual(1);

  const cv = page.locator('#scene3d'); const box = await cv.boundingBox();
  const cx = box.x + box.width / 2, cy = box.y + box.height / 2;
  let a = await perf();
  await page.mouse.move(cx, cy); await page.mouse.down();
  for (let i = 0; i < 45; i++) { await page.mouse.move(cx + Math.sin(i / 6) * 180, cy + Math.cos(i / 9) * 50); await page.waitForTimeout(16); }
  await page.mouse.up();
  let b = await perf();
  const fps = (b.renders - a.renders) / ((b.t - a.t) / 1000);
  expect(b.renders - a.renders, 'orbiting redraws').toBeGreaterThan(5);
  const sw = await page.evaluate(() => { try { const gl = document.createElement('canvas').getContext('webgl2'); const x = gl.getExtension('WEBGL_debug_renderer_info');
    return /swiftshader|llvmpipe|software/i.test(x ? gl.getParameter(x.UNMASKED_RENDERER_WEBGL) : ''); } catch (_) { return false; } });
  if (!sw && browserName !== 'webkit') expect(fps, `orbit fps (floor ${FPS_FLOOR})`).toBeGreaterThan(FPS_FLOOR);   // software GL / headless WebKit is too slow to judge
  else expect(fps).toBeGreaterThan(0);

  // after the damping settles the loop stops: ~0 frames over 2 s of idle
  await expect.poll(async () => { const p = await perf(); await page.waitForTimeout(500); return (await perf()).renders - p.renders; },
    { timeout: 15_000, intervals: [0] }).toBe(0);
  a = await perf(); await page.waitForTimeout(2000); b = await perf();
  expect(b.renders - a.renders, 'idle frames in 2 s').toBeLessThanOrEqual(1);
  expect(b.loops - a.loops, 'idle animation-frame callbacks in 2 s').toBeLessThanOrEqual(1);

  // a wheel zoom wakes it again (no stale frame)
  a = await perf(); await page.mouse.wheel(0, -300); await page.waitForTimeout(600); b = await perf();
  expect(b.renders - a.renders, 'zoom redraws').toBeGreaterThan(0);

  const heapMB = await page.evaluate(() => (performance.memory ? performance.memory.usedJSHeapSize / 1e6 : 0));
  expect(heapMB, 'JS heap (MB)').toBeLessThan(250);
  expect(errors).toEqual([]);
});

test('@perf normal visitors get no debug counter', async ({ page }) => {
  await page.goto('/try');
  await page.locator('#tryModes [data-m="3d"]').click();
  await page.waitForFunction(() => window.__helm3D && window.__helm3D.isActive(), null, { timeout: 30_000 });
  expect(await page.evaluate(() => typeof window.__helm3DPerf)).toBe('undefined');
});
