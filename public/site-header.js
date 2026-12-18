/* site-header.js - r23: the ONE public header (markup from scripts/gen-site-header.mjs, styles in site-header.css).
   Same behaviour as the home page nav (home.js): mega panels on click / hover, the phone sheet behind the burger,
   Escape closes everything. CSP-safe: it only toggles classes and ARIA attributes (no HTML strings, no inline styles). */
(function () {
  'use strict';
  function ready(fn) { if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', fn); else fn(); }
  ready(function () {
    var nav = document.querySelector('header.sh');
    if (!nav) return;
    var burger = nav.querySelector('.sh-burger'), menu = nav.querySelector('.sh-menu');
    var megas = Array.prototype.slice.call(nav.querySelectorAll('.sh-mi'));
    var fine = !!(window.matchMedia && window.matchMedia('(pointer:fine)').matches);
    var mobile = function () { return window.innerWidth < 1024; };
    function btnOf(li) { return li.querySelector('.sh-link'); }
    function closeMegas(except) {
      megas.forEach(function (li) {
        if (li === except) return;
        li.classList.remove('open');
        var b = btnOf(li); if (b) b.setAttribute('aria-expanded', 'false');
      });
    }
    // R301: a menu opens on hover only when the pointer RESTS on its name. It used to open the moment the pointer crossed the
    // header, and the panel then covered the page under it (on /contact-sales: the Name box) with the pointer already inside,
    // so it never closed. rest(): looks every `every` ms; moved less than 6 px since the last look = resting.
    function rest(el, every, then) {
      var x = 0, y = 0, px = null, py = null, t = null;
      function look() { if (px !== null && Math.abs(x - px) < 6 && Math.abs(y - py) < 6) { stop(); then(); return; } px = x; py = y; t = setTimeout(look, every()); }
      function move(e) { x = e.clientX; y = e.clientY; }
      function stop() { clearTimeout(t); t = null; el.removeEventListener('mousemove', move); }
      return { start: function (e) { stop(); move(e); px = x; py = y; el.addEventListener('mousemove', move); t = setTimeout(look, every()); }, stop: stop };
    }
    function anyOpen() { return megas.some(function (li) { return li.classList.contains('open'); }); }
    megas.forEach(function (li) {
      var btn = btnOf(li), t = null, hoverAt = 0, hover = null;
      if (!btn) return;
      btn.addEventListener('click', function () {
        if (hover) hover.stop();
        // a mouse click lands right after the hover opened the panel: keep it open instead of toggling it shut
        if (fine && !mobile() && li.classList.contains('open') && Date.now() - hoverAt < 600) return;
        var open = !li.classList.contains('open');
        closeMegas(li);
        li.classList.toggle('open', open);
        btn.setAttribute('aria-expanded', String(open));
      });
      if (fine) {
        hover = rest(li, function () { return anyOpen() ? 50 : 110; }, function () { if (mobile()) return; closeMegas(li); hoverAt = Date.now(); li.classList.add('open'); btn.setAttribute('aria-expanded', 'true'); });
        li.addEventListener('mouseenter', function (e) { if (mobile()) return; clearTimeout(t); if (!li.classList.contains('open')) hover.start(e); });
        li.addEventListener('mouseleave', function () { hover.stop(); if (mobile()) return; t = setTimeout(function () { li.classList.remove('open'); btn.setAttribute('aria-expanded', 'false'); }, 220); });
      }
    });
    document.addEventListener('click', function (e) { if (!e.target.closest || !e.target.closest('.sh-mi')) closeMegas(); });
    // R301: going to (or typing in) a field of the page closes an open menu, so it never lies over the form
    ['focusin', 'input'].forEach(function (ev) { document.addEventListener(ev, function (e) { if (!mobile() && !nav.contains(e.target)) closeMegas(); }); });
    function setMenu(open) {
      if (!burger) return;
      burger.setAttribute('aria-expanded', String(open));
      burger.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
      nav.classList.toggle('sh-open', open);
      document.body.classList.toggle('sh-lock', open);
      if (!open) closeMegas();
    }
    if (burger) burger.addEventListener('click', function () { setMenu(burger.getAttribute('aria-expanded') !== 'true'); });
    if (menu) menu.addEventListener('click', function (e) { if (e.target.closest && e.target.closest('a')) { setMenu(false); closeMegas(); } });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape') { setMenu(false); closeMegas(); } });
    window.addEventListener('resize', function () { if (!mobile() && nav.classList.contains('sh-open')) setMenu(false); }, { passive: true });
  });
})();
