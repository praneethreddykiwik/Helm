/* walkthrough-boot.js — R317 (builder speed): the small eager half of the venue walkaround.
 *
 * walkthrough.js (~115 KB) is only needed once someone starts a walkthrough or a 3D view preset, so builder.html
 * no longer loads it with the page. This file builds and mounts, at the same moment and in the same places as
 * walkthrough.js did, everything the page shows or reads before then:
 *   - the View ▾ menu's "Explore" field (#wtLbl, #wtStart ⌾ Walkthrough, ↗ Overview, ▧ Floor plan, ☾ Evening,
 *     Labels off/on) — same text, titles, ids, classes, roles and order; the page tour points at .wt-field / #wtStart
 *   - the floating ⌾ Walkthrough button (.wt-fab) in #fabStack (prepended here, so fullscreen.js still lands ahead of it)
 *   - the hidden .wt-overlay shell in .viewport (walkthrough.js fills it on load)
 *   - window.HelmWalkthrough._ui with start / preset: builder-immersive.js shows its Walk button only when
 *     _ui.start exists, and fullscreen.js / the phone rail call it
 * The first Walkthrough / Overview / Floor plan / Evening click loads walkthrough.js once (busy cursor meanwhile,
 * a failed load can simply be clicked again), which then takes over these elements (window.__wtBoot) and replaces
 * HelmWalkthrough with the real engine + UI. The Labels button needs no engine and works straight away.
 * DOM built with createElement only. Inert inside the headless capture host (gen-capture-host.mjs also drops this tag).
 */
(function (G) {
  'use strict';
  const doc = G.document;
  if (!doc || !doc.querySelector || doc.querySelector('meta[name="helm-capture"]')) return;
  if (G.HelmWalkthrough) return;   // the full walkthrough.js is already here (nothing to stand in for)
  const me = doc.currentScript, SRC = (me && me.getAttribute('data-wt-src')) || 'walkthrough.js';

  function el(tag, cls, text) { const e = doc.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
  const real = () => { const u = G.HelmWalkthrough && G.HelmWalkthrough._ui; return u && !u.__stub ? u : null; };

  // ---- load walkthrough.js once, on first use ----
  let loading = null;
  function load() {
    if (real()) return Promise.resolve(real());
    if (loading) return loading;
    const root = doc.documentElement;
    root.classList.add('wt-loading'); seg.setAttribute('aria-busy', 'true');
    loading = new Promise((ok, no) => {
      const sc = doc.createElement('script');
      sc.src = (function(u){return /^(https?:)?\/\//.test(u)||u.charAt(0)==='/'?u:'/'+u;})(SRC);   // R317: from the site root - the builder renames its address after it opens
      sc.onload = () => { const u = real(); if (u) ok(u); else { sc.remove(); no(new Error('walkthrough')); } };
      sc.onerror = () => { sc.remove(); no(new Error('walkthrough')); };
      (doc.head || root).appendChild(sc);
    }).then((u) => { root.classList.remove('wt-loading'); seg.removeAttribute('aria-busy'); return u; }, (e) => {
      loading = null;   // the next click tries again
      root.classList.remove('wt-loading'); seg.removeAttribute('aria-busy');
      try { if (typeof G.toast === 'function') G.toast('Could not load the walkthrough — check your connection and try again'); } catch (_) {}
      throw e;
    });
    return loading;
  }
  function start() {
    const u = real(); if (u) return u.start();
    B.focus = doc.activeElement;   // where focus goes back to on Esc (same as when walkthrough.js was loaded with the page)
    return load().then((r) => r.start(), () => {});
  }
  function preset(kind) {
    const u = real(); if (u) return u.preset(kind);
    return load().then((r) => r.preset(kind), () => {});
  }

  // ---- the overlay shell (walkthrough.js fills it) ----
  const ov = el('div', 'wt-overlay'); ov.hidden = true; ov.setAttribute('role', 'region'); ov.setAttribute('aria-label', 'Venue walkaround');

  // ---- the Explore field + the floating button: same as walkthrough.js built them ----
  let lastLabels = 'names', labelsOn = false;
  function toggleLabels() {
    const cur = doc.querySelector('#labels3d [aria-pressed="true"]');
    const mode = cur ? cur.dataset.l : 'none';
    if (mode !== 'none') lastLabels = mode;
    const nextMode = mode === 'none' ? lastLabels : 'none';
    if (typeof G.__set3DLabels === 'function') G.__set3DLabels(nextMode);
    labelsOn = nextMode !== 'none'; bLab.textContent = labelsOn ? 'Labels on' : 'Labels off'; bLab.setAttribute('aria-pressed', String(labelsOn));
  }
  const field = el('div', 'field wt-field');
  const lbl = el('span', 'flabel', 'Explore'); lbl.id = 'wtLbl';
  const seg = el('div', 'seg'); seg.setAttribute('role', 'group'); seg.setAttribute('aria-labelledby', 'wtLbl');
  const mk = (t, ttl, fn) => { const b = el('button', null, t); b.type = 'button'; b.title = ttl; b.addEventListener('click', fn); seg.append(b); return b; };
  const bWalk = mk('⌾ Walkthrough', 'Guided 3D walkaround past every item in the venue (Space pauses, ← → step, Esc exits)', start);
  bWalk.id = 'wtStart';
  mk('↗ Overview', 'Three-quarter overview of the whole venue (3D)', () => preset('overview'));
  mk('▧ Floor plan', 'Top-down floor plan in 3D', () => preset('top'));
  const bEve = mk('☾ Evening', 'Evening lighting: darker room, warm lights on the stage and tables', () => preset('evening'));
  bEve.setAttribute('aria-pressed', 'false');
  const bLab = mk('Labels off', 'Show or hide labels in 3D', toggleLabels);
  field.append(lbl, seg);
  const fab = el('button', 'wt-fab', '⌾ Walkthrough'); fab.type = 'button'; fab.hidden = true; fab.title = 'Start the guided venue walkaround';
  fab.addEventListener('click', start);

  function mount() {
    // the builder's View ▾ menu hosts the explore controls; older hosts keep them beside the View switch
    const slot = doc.getElementById('viewMenuSlot');
    if (slot) { field.classList.add('tm-group'); seg.querySelectorAll('button').forEach((b) => b.setAttribute('role', 'menuitem')); slot.prepend(field); }
    else { const viewField = doc.getElementById('viewSeg') && doc.getElementById('viewSeg').closest('.field'); if (viewField) viewField.after(field); }
    const vp = doc.querySelector('.viewport');
    // one floating stack (bottom-right) holds every canvas control so nothing overlaps
    const stack = doc.getElementById('fabStack');
    if (vp) { vp.append(ov); if (stack) stack.prepend(fab); else vp.append(fab); }
    const L = doc.getElementById('leftPanel'), R = doc.getElementById('rightPanel');
    const sync = () => { fab.hidden = !(L && R && L.classList.contains('collapsed') && R.classList.contains('collapsed')); };
    if (L && R && G.MutationObserver) { const mo = new G.MutationObserver(sync); mo.observe(L, { attributes: true, attributeFilter: ['class'] }); mo.observe(R, { attributes: true, attributeFilter: ['class'] }); }
    sync();
    const cur = doc.querySelector('#labels3d [aria-pressed="true"]');
    labelsOn = !!(cur && cur.dataset.l !== 'none'); bLab.textContent = labelsOn ? 'Labels on' : 'Labels off'; bLab.setAttribute('aria-pressed', String(labelsOn));
  }

  // handed to walkthrough.js when it loads: it reuses these instead of building (and mounting) its own
  const B = G.__wtBoot = { ov, field, seg, bWalk, bEve, bLab, fab, load, focus: null };
  // stand-in until walkthrough.js replaces it (same shape the callers read; nothing runs before a walk starts)
  G.HelmWalkthrough = { eveningLightPoints: () => [],
    _ui: { __stub: true, start, preset, exit() {}, state: () => null, viewFor: () => null, layoutChanged() {}, explore() {}, setAuto() {}, go() {}, rebuild() {} } };
  if (doc.readyState === 'loading') doc.addEventListener('DOMContentLoaded', mount); else mount();
})(typeof window !== 'undefined' ? window : globalThis);
