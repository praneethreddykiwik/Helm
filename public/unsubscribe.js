/* unsubscribe.js - /unsubscribe?t=<signed token> (0165, R284 / 0464). Works signed out: the token is the only key.
   Shows what will stop (sender, topic, masked address), ONE button "Unsubscribe", a confirmation, and "Undo" (only
   within 30 days of the opt-out - the database decides). Talks to the public database functions
   public_email_prefs_get / public_email_prefs_set (anon key; the token is HMAC-checked and rate-limited in the
   database); a database without 0464 -> the email-unsubscribe edge function as before. New links carry no address
   (v2); the page never shows the full address and never logs the token. Text only (textContent, no HTML strings). */
(function () {
  "use strict";
  var TOKEN_RE = /^(?:v1\.[0-9a-f]{32}\.[0-9a-f]{2,520}\.[0-9a-f]{64}|v2\.[0-9a-f]{32}\.[0-9a-f]{64})$/;
  var $ = function (id) { return document.getElementById(id); };
  var params = new URLSearchParams(location.search);
  var token = String(params.get("t") || "");
  var cfg = window.SUPABASE_CONFIG || {};
  var base = String(cfg.url || "").replace(/\/+$/, "");
  var endpoint = base ? base + "/functions/v1/email-unsubscribe" : "";
  var rpcBase = base ? base + "/rest/v1/rpc/" : "";
  var useEdge = false;   // set once the database answers "no such function" (0464 not applied yet)
  var GENERIC = "follow-up, greeting and trial e-mails";

  function show(title, msg, what, unsub, undo) {
    $("us-title").textContent = title;
    $("us-msg").textContent = msg;
    $("us-what").textContent = what || "";
    $("us-what").hidden = !what;
    $("us-unsub").hidden = !unsub; $("us-resub").hidden = !undo;
    $("us-unsub").disabled = false; $("us-resub").disabled = false;
  }
  function render(d) {
    if (d && d.reason === "rate") return show("Please wait a moment", "Too many tries with this link. Wait a few minutes, then reload this page.", "", false, false);
    if (!d || d.ok !== true) return show("Link not valid", "This unsubscribe link is not valid. Use the link in the most recent e-mail, or reply to that e-mail and ask to be removed.", "", false, false);
    var who = d.sender || "this sender";
    var what = d.topic_label || GENERIC;
    // the edge function answers v1 links without can_undo: re-subscribe stays possible there, as before
    var undo = d.can_undo === true || (useEdge && d.can_undo === undefined);
    if (d.opted_out) {
      var tail = undo ? " Changed your mind?"
        : d.reason === "undo_closed" ? " This link can no longer turn them back on. If you have a Helm account, use Account settings > E-mail preferences." : "";
      return show("You are unsubscribed", d.email + " will no longer get " + what + " from " + who + "." + tail, "Stopped: " + what, false, undo);
    }
    show("Unsubscribe?", "Stop " + what + " from " + who + " to " + d.email + "?", "What will stop: " + what, true, false);
  }
  function viaEdge(action) {
    if (!endpoint) return Promise.resolve(null);
    var h = { "Content-Type": "application/json" };
    if (cfg.anonKey) h.apikey = cfg.anonKey;
    return fetch(endpoint, { method: "POST", headers: h, body: JSON.stringify({ t: token, action: action }), credentials: "omit", cache: "no-store" })
      .then(function (r) { return r.ok ? r.json() : null; })
      .catch(function () { return null; });
  }
  function viaDb(action) {
    if (!rpcBase || !cfg.anonKey) { useEdge = true; return viaEdge(action); }
    var fn = action === "status" ? "public_email_prefs_get" : "public_email_prefs_set";
    var body = action === "status" ? { p_token: token } : { p_token: token, p_unsubscribe: action === "unsubscribe" };
    return fetch(rpcBase + fn, { method: "POST", credentials: "omit", cache: "no-store",
      headers: { "Content-Type": "application/json", apikey: cfg.anonKey, Authorization: "Bearer " + cfg.anonKey },
      body: JSON.stringify(body) })
      .then(function (r) {
        if (r.status === 404) { useEdge = true; return viaEdge(action); }   // 0464 not applied yet
        return r.ok ? r.json() : null;
      })
      .catch(function () { return null; });
  }
  function call(action) { return useEdge ? viaEdge(action) : viaDb(action); }
  function act(action) {
    $("us-unsub").disabled = true; $("us-resub").disabled = true;
    call(action).then(function (d) {
      if (!d) return show("Something went wrong", "We could not save that just now. Please try again in a minute.", "", action === "unsubscribe", action === "resubscribe");
      render(d);
      try { $("us-title").focus(); } catch (e) {}
    });
  }
  function start() {
    $("us-unsub").addEventListener("click", function () { act("unsubscribe"); });
    $("us-resub").addEventListener("click", function () { act("resubscribe"); });
    if (!TOKEN_RE.test(token)) return render(null);
    call("status").then(function (d) { if (d === null) show("Something went wrong", "We could not load this link just now. Please try again in a minute.", "", false, false); else render(d); });
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start); else start();
})();
