// R99: on-demand 3D rendering (idle = 0 frames), 2D two-finger pinch-zoom / pan, and 3D errors reported to HQ
// (telemetry.js -> Sentry) with no PII / scene data and nothing shown to the client.
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const r = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { try { fn(); n++; } catch (e) { console.error('FAIL', name); throw e; } };
const B3 = r('public/builder-3d.js'), B2 = r('public/builder.js'), CSS = r('public/builder.css');
const fnSrc = (src, name) => { const i = src.indexOf('function ' + name + '('); assert.ok(i > -1, name);
  let d = 0, j = src.indexOf('{', i); for (; j < src.length; j++) { if (src[j] === '{') d++; else if (src[j] === '}' && --d === 0) break; }
  return src.slice(i, j + 1); };

t('the loop no longer re-schedules itself unconditionally (idle -> stop)', () => {
  const loop = fnSrc(B3, 'loop');
  assert.ok(!/^\s*function loop\(\)\{ if\(!active\) return; raf=requestAnimationFrame\(loop\)/.test(loop), 'old always-on loop');
  assert.match(loop, /raf=null/);
  assert.match(loop, /const moved=controls\.update\(\)/, 'damping keeps it alive');
  assert.match(loop, /busy \|\| needsRender>0/, 'only re-arms while busy');
  assert.match(loop, /R\.render\(scene,camera\)/);
});
t('invalidate() exists and every scene-changing path calls it', () => {
  assert.match(B3, /function invalidate\(n\)\{[^}]*requestAnimationFrame\(loop\)/);
  assert.match(B3, /function markShadows\(\)\{ shadowDirty=3; invalidate\(\); \}/, 'every scene/light edit (build, gizmo, profile, evening)');
  assert.match(fnSrc(B3, 'resize'), /invalidate\(\)/);
  assert.match(B3, /controls\.addEventListener\('change',\(\)=>invalidate\(\)\)/);
  assert.match(B3, /transform\.addEventListener\('change',\(\)=>invalidate\(\)\)/);
  assert.match(B3, /const loadHook=\(\)=>invalidate\(\);/, 'texture / model loads'); assert.match(B3, /DefaultLoadingManager\.onLoad=loadHook;/, 'texture / model loads (R331: one named hook)');
  assert.match(B3, /ResizeObserver/);
  assert.match(B3, /\/\^set\/\.test\(k\)/, 'walkthrough setView / setFlying / setHighlight ... redraw');
  assert.match(fnSrc(B3, 'zoomBy'), /invalidate\(\)/); assert.match(fnSrc(B3, 'zoomFit3D'), /invalidate\(\)/);
  assert.match(fnSrc(B3, 'pan3D'), /invalidate\(\)/); assert.match(fnSrc(B3, 'recenter3D'), /invalidate\(\)/);
  assert.match(fnSrc(B3, 'setTMode'), /invalidate\(\)/);
  assert.match(fnSrc(B3, 'activate'), /invalidate\(3\)/);
  assert.match(B3, /__on3DGridChange=function\(\)\{[^}]*invalidate\(\)/);
  assert.match(B3, /setInterval\(\(\)=>\{ if\(active && !raf/, 'stale-frame safety net');
});
t('R284: page-level hooks live only while 3D is on (the read-only layout viewer copy leaves nothing behind)', () => {
  assert.match(fnSrc(B3, 'activate'), /startNet\(\); invalidate\(3\)/);
  assert.match(fnSrc(B3, 'deactivate'), /stopNet\(\)/);
  const stop = fnSrc(B3, 'stopNet');
  assert.match(stop, /clearInterval\(netTimer\)/);
  assert.match(stop, /removeEventListener\('pointerup',netUp,true\)/);
  assert.match(stop, /removeEventListener\('visibilitychange',netVis\)/);
  assert.match(stop, /netRO\.disconnect\(\)/);
  assert.equal(B3.split('window.addEventListener(').length - 1, 2, 'gen-floor-view maps exactly 2 window listeners');
  assert.ok(!/^  setInterval\(/m.test(B3), 'no page-lifetime timer');
});
t('captures still render synchronously and redraw the live view afterwards', () => {
  const cap = fnSrc(B3, 'capture3D');
  assert.match(cap, /R\.render\(scene,camera\);\s*\n\s*const out=document\.createElement\('canvas'\)/);
  assert.match(cap, /report3D\('capture', e\); \} invalidate\(\);/);
});
t('the frame counter is only exposed with ?debug3d=1', () => {
  assert.match(B3, /\/\[\?&\]debug3d=1\(&\|\$\)\/\.test\(location\.search\) \? \(window\.__helm3DPerf=/);
});
t('3D errors go to HelmTelemetry (HQ) only: throttled, no scene data, nothing user-facing', () => {
  assert.ok(!/catch\(e\)\{ \/\* skip this frame \*\/ \}/.test(B3), 'silent catch removed');
  assert.match(fnSrc(B3, 'loop'), /catch\(e\)\{ report3D\('frame', e\); \}/);
  assert.match(B3, /'webglcontextlost',e=>\{ e\.preventDefault\(\); report3D\('contextlost'/);
  assert.match(fnSrc(B3, 'activate'), /report3D\('init', e\)/);
  const src = fnSrc(B3, 'report3D');
  assert.ok(!/toast|BPUI|alert|store\.|items|label/.test(src), 'no UI, no layout data');
  const sent = [];
  const ctx = { window: { HelmTelemetry: { report: (k, e) => sent.push([k, e]) } }, Error, String };
  ctx.HelmTelemetry = ctx.window.HelmTelemetry;
  vm.runInNewContext('const errSeen={};' + src + ';this.report3D=report3D;', ctx);
  for (let i = 0; i < 150; i++) ctx.report3D('frame', new Error('boom ' + 'x'.repeat(500)));
  ctx.report3D('contextlost', 'lost');
  assert.deepEqual(sent.map((s) => s[1].message.match(/\(x(\d+)\)/)[1]), ['1', '10', '100', '1'], 'first + milestones only');
  assert.ok(sent.every((s) => s[0] === 'builder3d' && s[1].message.length < 220), 'short, fixed kind');
  ctx.window.HelmTelemetry = null; assert.doesNotThrow(() => ctx.report3D('init', null), 'never throws');
});
t('2D pinch: touch-only, two pointers, zoom via setZoom (clamped) around the midpoint + pan', () => {
  const i = B2.indexOf('const pinch2D='); assert.ok(i > -1);
  const p = B2.slice(i, B2.indexOf('window.__pinch2D=pinch2D;'));
  assert.match(p, /e\.pointerType!=='touch'/, 'mouse / trackpad / Apple Pencil unaffected');
  assert.match(p, /pts\.size===2/);
  assert.match(p, /setZoom\(g\.z\*\(m\.d\/g\.d\), \{x:scrollEl\.scrollLeft\+sx/);
  assert.match(p, /scrollEl\.scrollLeft-=m\.x-g\.x/);
  assert.match(p, /cancelDrag\(\)/, 'first finger drag is undone');
  assert.match(B2, /function setZoom\(z, anchor\)\{[\s\S]{0,80}z=clamp\(z,ZOOM_MIN,3\)/, 'existing clamp');
  assert.match(B2, /if\(!\(e\.ctrlKey\|\|e\.metaKey\)\)return;/, 'ctrl/cmd + wheel zoom kept');
  assert.match(CSS, /\.scroll\{[^}]*touch-action:pan-x pan-y/);
});
console.log(`r99-3d-perf: ${n} passed`);
