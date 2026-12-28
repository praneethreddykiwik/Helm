/* photo-render-boot.js — R317 (builder speed): the small eager half of the AI photo render dialog.
 *
 * photo-render-prompt.js (~125 KB) + photo-render-ui.js (~38 KB) are only needed once someone clicks ✦ Render, so
 * builder.html keeps their tags as inert <script type="text/plain" data-lazy="photo-render"> placeholders (never
 * fetched) and loads this file instead. At load it does exactly what photo-render-ui.js's wire() showed before then:
 *   - the free-trial tooltip on the Render button (same text, same data-paid-title swap, same helm:trial event and
 *     <html class> observer) — keep TRIAL_TITLE identical to photo-render-ui.js (a test compares them)
 * The first Render click (direct, keyboard, fullscreen.js's view switch or the phone's floating controls) loads both
 * files once, in order, with a busy cursor meanwhile, then opens the dialog (the same open() wire() calls). From then on
 * photo-render-ui.js's own listener handles every click. Hover / focus / touch starts the download early. A failed load
 * shows a toast and the next click tries again. builder-3d.js's own Render handler is untouched and still runs first.
 */
(function () {
  'use strict';
  var TRIAL_TITLE = 'Realistic 3D look of this plan (AI photos come with a paid plan)';
  function start() {
    var b = document.querySelector('#viewSeg [data-v="render"]'); if (!b) return;
    // same as photo-render-ui.js syncTitle (idempotent: the ui's copy re-runs it later with the same data-paid-title)
    function inTrial() {
      try { if (window.HelmTrialLock && HelmTrialLock.isTrial && HelmTrialLock.isTrial()) return true; return document.documentElement.classList.contains('helm-trial'); } catch (e) { return false; }
    }
    function syncTitle() {
      if (!b.dataset.paidTitle) b.dataset.paidTitle = b.title || '';
      b.title = inTrial() ? TRIAL_TITLE : b.dataset.paidTitle;
    }
    syncTitle();
    try { window.addEventListener('helm:trial', syncTitle); } catch (e) {}
    try { new MutationObserver(syncTitle).observe(document.documentElement, { attributes: true, attributeFilter: ['class'] }); } catch (e) {}

    var p = null, pending = false;
    function load() {
      if (window.HelmPhotoRenderUI) return Promise.resolve();
      if (p) return p;
      var tags = document.querySelectorAll('script[type="text/plain"][data-lazy="photo-render"]');
      p = new Promise(function (ok, no) {
        var left = tags.length, bad = false;
        if (!left) { no(new Error('photo-render: no placeholders')); return; }
        Array.prototype.forEach.call(tags, function (t) {
          var s = document.createElement('script');
          s.async = false;   // keeps prompt -> ui order
          s.onload = function () { if (--left === 0) { if (bad || !window.HelmPhotoRenderUI) no(new Error('photo-render')); else ok(); } };
          s.onerror = function () { bad = true; s.remove(); if (--left === 0) no(new Error('photo-render')); };
          s.src = (function(u){return /^(https?:)?\/\//.test(u)||u.charAt(0)==='/'?u:'/'+u;})(t.getAttribute('src'));   // R317: from the site root - the builder renames its address after it opens
          (document.head || document.documentElement).appendChild(s);
        });
      }).catch(function (e) { p = null; throw e; });   // the next click tries again
      return p;
    }
    // warm-up: hover / keyboard focus / touch starts the download, so the first click usually finds it loaded
    ['pointerenter', 'focus', 'touchstart'].forEach(function (ev) {
      b.addEventListener(ev, function () { load().catch(function () {}); }, { once: true, passive: true });
    });
    b.addEventListener('click', function () {
      if (window.HelmPhotoRenderUI || pending) return;   // once loaded, photo-render-ui.js's own listener opens the dialog
      pending = true;
      var root = document.documentElement;
      root.style.cursor = 'progress'; b.style.cursor = 'progress'; b.setAttribute('aria-busy', 'true');
      function done() { pending = false; root.style.cursor = ''; b.style.cursor = ''; b.removeAttribute('aria-busy'); }
      load().then(function () {
        done(); setTimeout(function () { window.HelmPhotoRenderUI.open(); }, 0);
      }, function () {
        done();
        try { if (window.BPUI && BPUI.toast) BPUI.toast('Photo renders couldn’t load — check your connection and try again.', { type: 'err' }); } catch (e) {}
      });
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})();
