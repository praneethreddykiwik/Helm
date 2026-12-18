/* photo-render-settings.js - Settings card (0095): photo renders on / off, photos per month,
   render requests per hour, this month's usage + cost estimate. Reads / writes ONLY through
   BPStore.photoRender.settings / setSettings (photo_render_settings_get / _set; Settings EDIT).
   DOM API only. Hidden for people who can't manage it and on servers older than 0095. */
(function (global) {
  "use strict";
  if (typeof document === "undefined") return;
  var $ = function (id) { return document.getElementById(id); };
  var started = false, tries = 0;

  /* R313 (0493): pure - the words of the card from photo_render_settings_get (exported for tests).
     monthly_quota = the limit that counts now; plan_allowance = what the plan includes; max_monthly_quota = plan (or Helm's
     own number for the studio) + extra pictures from Helm this month (the most the studio may set). */
  function words(s) {
    s = s || {};
    var used = Number(s.used_this_month) || 0, lim = s.monthly_quota != null ? Number(s.monthly_quota) : null;
    var plan = s.plan_allowance != null ? Number(s.plan_allowance) : null, extra = Number(s.topup_this_month) || 0;
    var line = lim == null ? "This month: " + used + " photos made." :
      used + " of " + lim + " pictures used this month" + (plan != null ? " (your plan includes " + plan + (extra ? ", plus " + extra + " extra from Helm" : "") + ")" : "") + ".";
    var own = s.own_limit != null && plan != null && Number(s.own_limit) < (s.hq_override != null ? Number(s.hq_override) : plan)
      ? "Your studio's own lower limit: " + Number(s.own_limit) + " a month." : "";
    var full = lim != null && used >= lim;
    return { line: line, own: own, full: full,
      fullMsg: full ? "All of this month's pictures are used. New photo renders start again next month, or ask Helm for more pictures now." : "",
      max: s.max_monthly_quota != null ? Number(s.max_monthly_quota) : 10000,
      quota: s.own_limit != null ? Math.min(Number(s.own_limit), s.max_monthly_quota != null ? Number(s.max_monthly_quota) : 10000) : (lim != null ? lim : 30) };
  }
  function paint(s) {
    var w = words(s);
    $("pr_on").checked = s.enabled !== false;
    $("pr_quota").value = String(w.quota); $("pr_quota").max = String(w.max);
    $("pr_hourly").value = String(s.hourly_limit != null ? s.hourly_limit : 20);
    $("pr_status").textContent = w.line + (w.own ? " " + w.own : "") + " About US$" + Number(s.cost_this_month_usd || 0).toFixed(2) +
      " this month (estimate). If photos aren’t available in the builder yet, contact Helm support to switch them on.";
    var box = $("pr_more_box");
    if (box) { box.hidden = false; $("pr_more_msg").textContent = w.full ? w.fullMsg : "Need more pictures than your plan includes? Ask Helm — we add them for this month."; }
  }
  var lastMax = 10000;
  async function save() {
    var q = Number($("pr_quota").value), h = Number($("pr_hourly").value), m = $("pr_msg");
    if (!Number.isInteger(q) || q < 0 || q > lastMax) { m.textContent = "Your own limit must be a whole number from 0 to " + lastMax + " (what your plan includes this month)."; return; }
    if (!Number.isInteger(h) || h < 1 || h > 500) { m.textContent = "Requests per hour must be a whole number from 1 to 500."; return; }
    var b = $("pr_save"); b.disabled = true; m.textContent = "Saving…";
    try { var s2 = await global.BPStore.photoRender.setSettings($("pr_on").checked, q, h) || {}; lastMax = words(s2).max; paint(s2); m.textContent = "Saved."; }
    catch (e) { m.textContent = (e && e.code === "42501") ? "You don't have permission to change these settings."
      : (e && e.hint === "render_above_plan") ? "You can only set a number up to what your plan includes. Use “Get more pictures” to ask Helm for more." : "Couldn't save — please try again."; }
    finally { b.disabled = false; }
  }
  async function askMore() {
    var form = $("pr_more_form"), m = $("pr_more_msg"), b = $("pr_more");
    if (form.hidden) { form.hidden = false; b.textContent = "Send request to Helm"; $("pr_more_n").focus(); return; }
    var n = Number($("pr_more_n").value);
    if (!Number.isInteger(n) || n < 1 || n > 10000) { m.textContent = "Enter how many pictures: a whole number from 1 to 10000."; return; }
    if (!global.BPStore.photoRender.requestMore) { m.textContent = "Please contact Helm support to ask for more pictures."; return; }
    b.disabled = true; m.textContent = "Sending…";
    try {
      var r = await global.BPStore.photoRender.requestMore(n, $("pr_more_note").value || null) || {};
      m.textContent = r.duplicate ? "Helm already has your request from today. We’ll contact you within one working day."
        : "Request sent. Helm will contact you within one working day and add the pictures for this month.";
      form.hidden = true; b.textContent = "Get more pictures";
    } catch (e) {
      m.textContent = (e && e.hint === "trial_locked") ? "Photo renders aren’t part of the free trial. Choose a plan to use them."
        : (e && e.code === "42501") ? "Only a studio admin can ask for more pictures." : "Couldn’t send — please try again.";
    } finally { b.disabled = false; }
  }
  async function init() {
    if (started) return;
    var card = $("prCard"); if (!card) return;
    var B = global.BPStore;
    if (!B || !B.photoRender || !B.auth || !B.auth.user || !B.auth.user()) { if (++tries < 30) setTimeout(init, 1000); return; }
    started = true;
    var s = null;
    try { s = await B.photoRender.settings(); } catch (e) { s = null; }
    if (!s || !s.can_manage) return;               // older server / not a manager: keep hidden
    card.hidden = false; lastMax = words(s).max; paint(s);
    $("pr_save").addEventListener("click", save);
    if ($("pr_more")) $("pr_more").addEventListener("click", askMore);
  }
  global.HelmPhotoRenderSettings = { init: init, words: words };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", function () { setTimeout(init, 500); });
  else setTimeout(init, 500);
})(typeof window !== "undefined" ? window : globalThis);
