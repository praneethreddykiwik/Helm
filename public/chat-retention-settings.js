/* chat-retention-settings.js - R284 (0465, owner decision 10 Dec 2026: "Studio opts in"): the "Chat files" card in
   Settings -> Data & compliance. A studio ADMIN chooses "Automatically delete chat files older than: Off / 30 days /
   90 days / 1 year". Off is the default. Turning it on (or a shorter period) asks first: "Files older than N days in team
   chat will be permanently deleted. This can't be undone." and waits 7 days before the first clean-up, so the admins can
   change their mind. Reads and writes ONLY through BPStore.chatRetention (chat_file_retention_get / _preview / _set:
   admins only, numbers only - never a file name). Hidden on a database without 0465 and for everyone who is not an admin.
   DOM API only (textContent, no HTML strings). */
(function (global) {
  "use strict";
  var LABEL = { 0: "Off", 30: "30 days", 90: "90 days", 365: "1 year" };
  var started = false, tries = 0, cur = null, busy = false;

  function size(b) {
    var n = Number(b) || 0;
    if (n >= 1073741824) return (Math.round(n / 107374182.4) / 10) + " GB";
    if (n >= 1048576) return (Math.round(n / 104857.6) / 10) + " MB";
    if (n >= 1024) return Math.round(n / 1024) + " KB";
    return n + " bytes";
  }
  function files(n) { n = Number(n) || 0; return n.toLocaleString("en-IN") + " file" + (n === 1 ? "" : "s"); }
  function word(days) { return LABEL[days] || (days + " days"); }
  // the confirm text (also used by the tests)
  function askText(days, prev) {
    var w = Number(days) === 365 ? "1 year" : days + " days";
    var lines = ["Files older than " + w + " in team chat will be permanently deleted. This can't be undone."];
    lines.push("Only photos and voice notes are deleted - the messages stay, with \"File removed after " + w + " (studio setting)\".");
    if (prev && prev.files != null) lines.push("About " + files(prev.files) + ", " + size(prev.bytes) + " would be removed at the first clean-up on " + (prev.first_cleanup_date || "the date shown") + ".");
    lines.push("Nothing is deleted for 7 days, so you can still change your mind.");
    return lines.join("\n\n");
  }
  // the status lines for a view from chat_file_retention_get
  function lines(v) {
    var out = { state: "", preview: "", done: "" };
    if (!v) return out;
    var d = Number(v.days) || 0;
    if (!d) out.state = "Off: chat photos and voice notes are kept until someone deletes them.";
    else if (v.grace) out.state = "On: files older than " + word(d) + " will be deleted. First clean-up on " + (v.first_cleanup_date || "") + ". Until then you can still turn it off.";
    else out.state = "On: files older than " + word(d) + " are deleted automatically (checked every few minutes).";
    if (d && v.held === "suspended") out.state += " Paused while the studio's Helm subscription is on hold.";
    else if (d && v.held) out.state += " Paused for now: nothing is deleted while the studio is read-only.";
    if (d && v.stopped) out.state += " Paused by Helm for now.";
    if (d) out.preview = "About " + files(v.preview_files) + ", " + size(v.preview_bytes) + (v.grace ? " would be removed at the first clean-up." : " are waiting to be removed.");
    if (Number(v.removed_files) > 0) out.done = "Removed so far: " + files(v.removed_files) + ", " + size(v.removed_bytes) + ".";
    return out;
  }

  function $(id) { return document.getElementById(id); }
  function paint(v) {
    cur = v;
    var sel = $("cfr_days"); if (sel) sel.value = String(Number(v.days) || 0);
    var t = lines(v);
    $("cfr_state").textContent = t.state;
    $("cfr_preview").textContent = t.preview; $("cfr_preview").hidden = !t.preview;
    $("cfr_done").textContent = t.done; $("cfr_done").hidden = !t.done;
    $("cfr_save").disabled = true;
  }
  function toast(msg, type) { try { if (global.BPUI && BPUI.toast) BPUI.toast(msg, { type: type || "ok" }); } catch (e) {} }
  function ask(msg, okLabel) {
    try {
      if (global.BPUI && typeof BPUI.confirm === "function") return Promise.resolve(BPUI.confirm(msg, { title: "Delete old chat files automatically?", okLabel: okLabel, danger: true }));
      if (typeof global.confirm === "function") return Promise.resolve(global.confirm(msg));
    } catch (e) { return Promise.resolve(false); }
    return Promise.resolve(false);   // nobody to ask: never turn it on silently
  }

  async function save() {
    if (busy || !cur) return;
    var B = global.BPStore, days = Number($("cfr_days").value) || 0, old = Number(cur.days) || 0;
    if (days === old) return;
    var confirmed = false;
    busy = true; $("cfr_save").disabled = true;
    try {
      if (days > 0 && (old === 0 || days < old)) {
        var prev = null;
        try { prev = await B.chatRetention.preview(days); } catch (e) { prev = null; }
        confirmed = !!(await ask(askText(days, prev), "Turn on"));
        if (!confirmed) { $("cfr_days").value = String(old); return; }
      }
      var v = await B.chatRetention.set(days, confirmed);
      if (v) { paint(v); toast(days ? "Saved. Chat files older than " + word(days) + " will be deleted automatically." : "Automatic deletion of chat files is off."); }
    } catch (e) {
      toast((e && e.message) || "Could not save. Please try again.", "err");
      $("cfr_days").value = String(old);
    } finally { busy = false; if (cur) $("cfr_save").disabled = Number($("cfr_days").value) === (Number(cur.days) || 0); }
  }

  async function init() {
    if (started || typeof document === "undefined") return;
    var card = $("cfrCard"); if (!card) return;
    var B = global.BPStore;
    if (!B || !B.chatRetention || !B.auth || !B.auth.user || !B.auth.user()) { if (++tries < 30) setTimeout(init, 1000); return; }
    started = true;
    var role = null; try { role = await B.auth.role(); } catch (e) { role = null; }
    if (role !== "admin") return;              // R311: studio admins only (the server refuses others) - no refused call for everyone else
    var v = null;
    try { v = await B.chatRetention.get(); } catch (e) { v = null; }
    if (!v || v.days == null) return;          // older database / not an admin: keep hidden
    card.hidden = false;
    paint(v);
    $("cfr_days").addEventListener("change", function () { $("cfr_save").disabled = busy || Number($("cfr_days").value) === (Number(cur && cur.days) || 0); });
    $("cfr_save").addEventListener("click", save);
    if (String(global.location && global.location.hash || "").toLowerCase() === "#chat-files") { try { card.scrollIntoView({ block: "center" }); } catch (e) {} }
  }
  global.HelmChatRetention = { init: init, _askText: askText, _lines: lines, _size: size };
  if (typeof document === "undefined") return;
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", function () { setTimeout(init, 600); });
  else setTimeout(init, 600);
})(typeof window !== "undefined" ? window : globalThis);
