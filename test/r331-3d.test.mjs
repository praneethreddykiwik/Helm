// R331: 3D view fixes from the lab test.
//  1. scroll-zoom never walks the camera off the hall (zoom-in follows the cursor only on/near the floor, zoom-out keeps
//     the target, the target is clamped with the same rule as the pan pad)
//  2. two-finger pinch zooms on touch, through the same clamped zoomBy() as the wheel / + - buttons
//  3. the event-day viewer frees its 3D on close (controls, gizmo, renderer, textures, the shared DFG LUT listener,
//     the loading-manager hook) - no canvases / listeners left behind per open
//  4. on a phone the app-bar handle no longer covers the walkthrough's Exit button
//  5. "Starting at Exit 1", not "Arriving through the exit 1", when no entrance item exists
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const ok = (c, m) => { assert.ok(c, m); n++; };

const b3 = rd('public/builder-3d.js'), f3 = rd('public/floor-3d.js'), fv = rd('public/floor-view.js');
const body = (src, head) => { const i = src.indexOf(head); assert.ok(i >= 0, head + ' not found'); return src.slice(i, src.indexOf('\n  }\n', i) + 4); };

/* ---------- 1. zoom drift ---------- */
{
  const clampSrc = /function clampToHall\(t\)\{[^\n]*\n[^\n]*\n/.exec(b3), nearSrc = /function nearFloor\(p\)\{[^\n]*\n[^\n]*\n/.exec(b3);
  ok(clampSrc && nearSrc, 'clampToHall + nearFloor exist');
  const cx = { floorW: 200, floorH: 140, WORLD: { w: 200, h: 140 }, Math };
  vm.createContext(cx); vm.runInContext(clampSrc[0] + nearSrc[0] + ';this.clampToHall=clampToHall;this.nearFloor=nearFloor;', cx);
  const t = cx.clampToHall({ x: 1837, y: 0, z: -900 });
  ok(t.x === 150 && t.z === -150, 'a far target is pulled back to the hall margin (0.75 x span)');
  ok(cx.nearFloor({ x: 90, z: 60 }) && cx.nearFloor({ x: 110, z: 0 }), 'on / just around the floor = anchor allowed');
  ok(!cx.nearFloor({ x: 180, z: 0 }) && !cx.nearFloor({ x: 0, z: -400 }) && !cx.nearFloor(null), 'far off the floor = no anchor');
  const pan = body(b3, 'function pan3D(dir, frac){');
  ok(/clampToHall\(controls\.target\.clone\(\)\.add\(d\)\)/.test(pan), 'the pan pad uses the same clamp');
  const zb = body(b3, 'function zoomBy(scale, anchor){');
  ok(/zoomAnchor = scale<1 && nearFloor\(anchor\) \? clampToHall\(anchor\.clone\(\)\) : null;/.test(zb), 'anchor only when zooming in, on the floor, clamped');
  ok(!/anchor\.distanceTo\(controls\.target\) < Math\.max\(floorW,floorH\)/.test(b3), 'the old "a whole hall away" anchor rule is gone');
  const sz = body(b3, 'function stepZoom(){');
  ok(/if\(zoomAnchor\)\{ if\(s<1\) controls\.target\.lerp\(zoomAnchor, 1-s\);[^\n]*\n\s*clampToHall\(controls\.target\); \}/.test(sz), 'the zoom step lerps only inward and clamps the target');
}

/* ---------- 2. pinch ---------- */
{
  ok(/controls\.enableZoom=false;/.test(b3), 'OrbitControls zoom stays off (the zoom is ours)');
  const init = body(b3, 'function initScene(){');
  ok(/cv\.addEventListener\('pointerdown',e=>\{ if\(e\.pointerType!=='touch'\) return; pinch\.set\(/.test(init), 'touch pointers are tracked');
  ok(/zoomBy\(Math\.max\(0\.6, Math\.min\(1\.6, pinchD\/d\)\), floorPoint\(/.test(init), 'pinch goes through zoomBy (same limits / anchor rule as the wheel)');
  ok(/cv\.addEventListener\('pointerup',pinchEnd\); cv\.addEventListener\('pointercancel',pinchEnd\);/.test(init), 'a lifted finger ends the pinch');
  ok(!/stopPropagation|preventDefault/.test(init.slice(init.indexOf('const pinch=new Map()'), init.indexOf('syncZoomLimits();', init.indexOf('const pinch=new Map()')))), 'the pinch never swallows the press (walkthrough still pauses)');
  ok(/if\(!active \|\| !camera \|\| !controls \|\| !controls\.enabled/.test(body(b3, 'function zoomBy(scale, anchor){')), 'zoomBy still ignores input while a glide owns the camera');
  // the event-day viewer no longer pinches on its own (it would zoom twice)
  ok(!/touchmove[^\n]*__zoom3D/.test(fv), 'floor-view has no second pinch zoom');
  ok(/B\.cv\.addEventListener\("touchend"[^\n]*__zoom3D\(0\.6\)/.test(fv), 'double tap still zooms in');
}

/* ---------- 3. viewer teardown ---------- */
{
  const i = b3.indexOf('window.__free3D=function(){'), free = b3.slice(i, b3.indexOf('\n  };\n', i));
  ok(i > 0 && free.length > 200, '__free3D exists');
  for (const [re, what] of [[/deactivate\(\)/, 'stops the loop / page hooks'], [/controls\.dispose\(\)/, 'OrbitControls.dispose (its document keydown listener)'],
    [/transform\.detach\(\); transform\.dispose\(\)/, 'TransformControls.dispose'], [/flushLabelCache\(\); flushBadgeCache\(\)/, 'label / badge CanvasTextures'],
    [/SCREEN_TEX\.forEach\(v=>\{ if\(v\.tex\) v\.tex\.dispose\(\); \}\)/, 'screen textures'], [/u\.dfgLUT\.value[\s\S]*lut\.dispose\(\)/, 'the shared DFG LUT listener'],
    [/onLoad===loadHook\) THREE\.DefaultLoadingManager\.onLoad=undefined/, 'only OUR loading-manager hook, set to undefined (no new closure)'],
    [/R\.renderLists\.dispose\(\); R\.dispose\(\)/, 'the renderer'], [/R=null; scene=null; camera=null; controls=null; transform=null;/, 'drops the references']])
    ok(re.test(free), '__free3D: ' + what);
  ok(/THREE\.DefaultLoadingManager\.onLoad=loadHook;/.test(b3) && /const loadHook=\(\)=>invalidate\(\);/.test(b3), 'one named loading-manager hook');
  ok(/H\.out\.__free3D=function\(\)\{/.test(f3), 'the generated viewer copy has the teardown (gen-floor-view.mjs)');
  ok(/B\.free = function \(\) \{ offs\.forEach\(function \(f\) \{ f\(\); \}\); offs = \[\]; try \{ b2\.click\(\); \} catch \(e\) \{\} try \{ if \(B\.out\.__free3D\) B\.out\.__free3D\(\); \} catch \(e\) \{\}/.test(fv), 'the viewer calls it when 3D closes');
}

/* ---------- 4. phone: Exit button clear of the app-bar handle ---------- */
{
  const css = rd('public/builder-immersive.css');
  const m = /@media \(pointer:coarse\) and \(orientation:landscape\) and \(max-height:500px\) and \(max-width:767\.98px\), \(pointer:coarse\) and \(orientation:portrait\) and \(max-width:599px\)\{([\s\S]*?)\n\}/.exec(css);
  ok(m, 'the handle media block');
  ok(/\.bim-b\.bim-navh\{display:inline-flex;position:fixed;z-index:901;right:calc\(4px/.test(m[1]), 'handle: 40 px, 4 px from the right');
  const pr = /html:not\(\.helm-sandbox\) body\.hmn-on\.wt-on:not\(\.fs-on\) \.wt-overlay\{padding-right:calc\((\d+)px \+ env\(safe-area-inset-right,0px\)\)\}/.exec(m[1]);
  ok(pr && +pr[1] >= 4 + 40 + 4, 'while a tour is on, the card stops left of the handle (4 + 40 px + a gap)');
}

/* ---------- 5. entrance wording ---------- */
{
  const cx = { window: {} }; cx.globalThis = cx; vm.createContext(cx);
  vm.runInContext(rd('public/capture-frame.js'), cx); cx.window.HelmCaptureFrame = cx.window.HelmCaptureFrame || cx.HelmCaptureFrame;
  vm.runInContext(rd('public/walkthrough.js'), cx);
  const WT = cx.window.HelmWalkthrough, hall = { w: 200, h: 140 };
  const it = (id, type, x, y, w, h, label) => ({ id, type, x, y, width: w, height: h, label, category: 'structure', rotation: 0, properties: {} });
  const base = [it('s', 'stage', 80, 6, 40, 16, 'Main Stage'), it('d', 'dancefloor', 88, 48, 24, 24, 'Dance Floor')];
  const ent = (items) => WT.walkthroughStops(items, hall, { aspect: 1.6 }).find((s) => s.key === 'entrance');
  const e1 = ent(base.concat([it('x1', 'exit', 0, 128, 12, 6, 'Exit'), it('x2', 'exit', 188, 128, 12, 6, 'Exit')]));
  ok(/^Starting at Exit 1 — the first view of the venue$/.test(e1.desc), 'plain exit: ' + e1.desc);
  ok(!/arriving through the exit/i.test(e1.desc), 'never "arriving through the exit"');
  const e2 = ent(base.concat([it('g', 'entrancegate', 90, 130, 20, 6, 'Gate'), it('x1', 'exit', 0, 128, 12, 6, 'Exit')]));
  ok(/^Arriving through the entrance gate — /.test(e2.desc), 'a real entrance keeps its wording: ' + e2.desc);
  const e3 = ent(base);
  ok(/^Walking in from the hall entrance/.test(e3.desc), 'no entry item at all: unchanged: ' + e3.desc);
}

console.log('r331-3d: ' + n + ' checks passed');
