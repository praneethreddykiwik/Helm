/* =========================================================================
   HELM - quote flow: ask before the browser's Back leaves with unsaved work (R299).
   The browser's own "leave this page?" prompt is the browser's to show or skip, and it cannot offer to
   save. So Back / a swipe back gets the page's own question instead. This keeps ONE spare history entry
   under the page once the person has typed something:

     [... previous page] [quote: "base"] [quote: "top"]   <- the person is on "top"

   Back lands on "base" (same page, nothing reloads). Then:
     - nothing unsaved  -> one more step back at once, so Back behaves exactly as before;
     - unsaved work     -> the page's own "Save this quote?" dialog. "Stay" puts "top" back,
                           "Leave" walks out past every entry of this page.

   Nothing is saved, deleted or sent from here - it only reads and writes this tab's history state
   (a small mark under the key "hfg"; any other state on the entry is kept). Every history call is
   wrapped: if the browser refuses one, the page simply behaves as it did before.
   window.HelmFlowLeaveGuard / require().
   ========================================================================= */
(function (root) {
  "use strict";
  var KEY = "hfg";
  // opts: { history, isUnsaved() -> boolean, ask(leave, stay), fallback()?, setTimeout?, wait? }
  //   ask: show the confirmation; call leave() or stay() once.
  //   fallback: called when "Leave" could not go back (the tab has no earlier page) - go somewhere sensible.
  function create(opts) {
    var H = opts.history, cur = null, asking = false, gone = false;
    var later = opts.setTimeout || (root.setTimeout ? root.setTimeout.bind(root) : function () {});
    function state() { try { return H.state; } catch (e) { return null; } }
    function read() { var s = state(), m = s && typeof s === "object" ? s[KEY] : null;
      return m && typeof m === "object" && typeof m.i === "number" && isFinite(m.i) && m.i >= 0 ? m : null; }
    // the entry's own state, with our mark added (other keys kept)
    function withMark(m) { var s = state(), out = {}, k;
      if (s && typeof s === "object" && !Array.isArray(s)) for (k in s) if (Object.prototype.hasOwnProperty.call(s, k)) out[k] = s[k];
      out[KEY] = m; return out; }
    function replace(m) { try { H.replaceState(withMark(m), ""); return true; } catch (e) { return false; } }
    function push(m) { var o = {}; o[KEY] = m; try { H.pushState(o, ""); return true; } catch (e) { return false; } }

    // number the entry the page opened on (a reload / coming back keeps the number it already has)
    function init() { var m = read(); if (!m) { m = { i: 0 }; replace(m); } cur = m; return api; }

    // popstate / hashchange: keep `cur` in step with the entry now showing; a Back that lands on "base" asks
    function sync() {
      if (!cur) return;
      var m = read();
      if (!m) {                                    // a new entry of this page (a step link changed the #hash)
        m = { i: cur.i + 1 }; if (cur.t || cur.g) m.g = 1;
        replace(m); cur = m; return;
      }
      var prev = cur; cur = m;
      if (m.b && m.i < prev.i) attempt();
    }
    function attempt() {
      if (asking || gone) return;
      var dirty = false; try { dirty = !!opts.isUnsaved(); } catch (e) { dirty = false; }
      if (!dirty) { try { H.back(); } catch (e) {} return; }      // nothing to lose: an ordinary Back
      asking = true;
      var done = false;
      var leave = function () { if (done) return; done = true; asking = false; out(); };
      var stay = function () { if (done) return; done = true; asking = false; var m = { i: cur.i + 1, t: 1 }; if (push(m)) cur = m; };
      try { opts.ask(leave, stay); } catch (e) { done = true; asking = false; }
    }
    // leave the page for real: past every entry of this page (cur.i of them sit under this one)
    function out() {
      gone = true;
      var n = (cur && cur.i ? cur.i : 0) + 1;
      try { H.go(-n); } catch (e) {}
      later(function () { if (!gone) return; gone = false; if (typeof opts.fallback === "function") { try { opts.fallback(); } catch (e) {} } },
        opts.wait == null ? 900 : opts.wait);
    }
    // the person typed something: make sure the spare entry is there (cheap, safe to call on every keystroke)
    function arm() {
      if (!cur || asking || gone) return false;
      if (!read()) replace(cur);                    // another script cleared this entry's state: put our mark back
      if (cur.t || cur.g) return false;              // already above a "base"
      if (!cur.b) { var b = { i: cur.i, b: 1 }; if (!replace(b)) return false; cur = b; }
      var t = { i: cur.i + 1, t: 1 }; if (!push(t)) return false; cur = t; return true;
    }
    // the page was really left (pagehide) or shown again from the browser's page cache (pageshow)
    function left() { gone = false; asking = false; }
    function shown() { gone = false; asking = false; var m = read(); if (m) cur = m; }
    var api = { init: init, sync: sync, arm: arm, left: left, shown: shown,
      current: function () { return cur; }, asking: function () { return asking; } };
    return api;
  }
  var api = { create: create, KEY: KEY };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  root.HelmFlowLeaveGuard = api;
})(typeof window !== "undefined" ? window : globalThis);
