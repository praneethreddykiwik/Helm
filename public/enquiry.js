/* enquiry.js - /<studio>/enquiry (0269). Anyone can send an enquiry to a studio without signing in; the studio gets a
   new lead (source "Enquiry form") and, when it switched it on, an instant thank-you e-mail goes to the client.
   Talks only to the public RPCs public_enquiry_info (the studio's NAME and its Max guests, nothing else - R324) and public_enquiry_submit
   (answers ok or a plain-words reason; nothing is ever read back). The hidden "website" field is a bot trap.
   r26: when config.js has a Turnstile site key, a security check shows above the button; its one-use pass (captcha.js ->
   captcha-verify) goes in the "captcha" field. No key = the form works exactly as before.
   Text only (textContent), no inline script. */
(function () {
  "use strict";
  var $ = function (id) { return document.getElementById(id); };
  var cfg = window.SUPABASE_CONFIG || {};
  var base = String(cfg.url || "").replace(/\/+$/, "");
  // the studio's public link name: /<slug>/enquiry, or /enquiry?studio=<slug>
  var m = /^\/([a-z0-9][a-z0-9-]{1,62})\/enquir(?:y|e)\/?$/.exec(location.pathname);
  var slug = (m ? m[1] : String(new URLSearchParams(location.search).get("studio") || "")).trim().toLowerCase();
  var studio = "";
  var cap = null;   // r26: the security check (null = off), mounted once the form opens
  var maxGuests = 100000, maxText = "";   // R324: the studio's Max guests (public_enquiry_info, 0497); none (an older server, the trial preview) = Helm's 1,00,000

  function rpc(fn, body) {
    if (!base || !cfg.anonKey) return Promise.resolve({ ok: false, error: "config" });
    return fetch(base + "/rest/v1/rpc/" + fn, { method: "POST", credentials: "omit",
      headers: { "Content-Type": "application/json", apikey: cfg.anonKey, Authorization: "Bearer " + cfg.anonKey },
      body: JSON.stringify(body) })
      .then(function (r) { return r.json().then(function (j) { return r.ok ? { ok: true, data: j } : { ok: false, error: "" }; }, function () { return { ok: false, error: "" }; }); })
      .catch(function () { return { ok: false, error: "network" }; });
  }
  // r290: the "not available" state is a branded, centred Helm card with a way out (never says WHY it is closed)
  function closed(title, msg) { $("eq-title").textContent = title; $("eq-msg").textContent = msg; $("eq-form").hidden = true;
    $("eq-brand").hidden = false; $("eq-out").hidden = false; $("eq-foot-t").hidden = true; document.body.classList.add("eq-is-closed"); }
  // R301: true when the BROWSER filled this box (autofill), not a bot - a real person's message must not be thrown away
  function autofilled(el) { return [":autofill", ":-webkit-autofill"].some(function (s) { try { return el.matches(s); } catch (e) { return false; } }); }
  // R301: the message sits right under the box it is about (on a phone it was far below, off the screen); no box = above the button
  function placeErr(e, el) {
    var home = $("eq-send"); if (e._for) { e._for.removeAttribute("aria-describedby"); e._for = null; }
    if (el && el.type !== "checkbox") { el.insertAdjacentElement("afterend", e); el.setAttribute("aria-describedby", e.id); e._for = el; }
    else home.parentNode.insertBefore(e, home);
  }
  function err(msg, field) {
    var e = $("eq-err"); e.hidden = !msg;
    ["eq-name", "eq-phone", "eq-email", "eq-date", "eq-guests", "eq-consent"].forEach(function (id) { $(id).removeAttribute("aria-invalid"); });
    var map = { name: "eq-name", phone: "eq-phone", email: "eq-email", event_date: "eq-date", guests: "eq-guests", consent: "eq-consent" };
    placeErr(e, field && map[field] ? $(map[field]) : null); e.textContent = msg || "";
    if (field && map[field]) { $(map[field]).setAttribute("aria-invalid", "true"); try { $(map[field]).focus(); } catch (x) {} }
  }
  // r37: the studio's day (India time - the public page only knows the studio's name), not the guest's browser day
  // R309: or the guest's own day when that is earlier - a guest in the US could not pick their own today. The server checks with the studio's real day.
  function today() {
    var d = new Date(), p = function (n) { return (n < 10 ? "0" : "") + n; }, mine = d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()), india = "";
    try { var H = window.HelmCountry; if (H && H.todayIn) india = H.todayIn(H.FALLBACK_TZ || "Asia/Kolkata"); } catch (e) {}
    return india && india < mine ? india : mine; }

  function start() {
    if (!/^[a-z0-9][a-z0-9-]{1,62}$/.test(slug)) return closed("This link isn't available", "Please ask the person who sent it to you for a new one.");
    rpc("public_enquiry_info", { p_slug: slug }).then(function (r) {
      var d = r.ok ? r.data : null;
      if (!d || d.ok !== true) {
        if (d && d.reason === "rate") return closed("Please wait a moment", "Too many tries from this network. Try again in a few minutes.");
        return closed("This link isn't available", "Please ask the person who sent it to you for a new one.");
      }
      studio = String(d.studio || "").slice(0, 80);
      document.title = "Send an enquiry · " + (studio || "Helm");
      $("eq-title").textContent = studio ? "Enquire with " + studio : "Send an enquiry";
      $("eq-msg").textContent = "Tell us about your event and we will get back to you.";
      $("eq-consent-t").textContent = "I agree that " + (studio || "this studio") + " may contact me about my enquiry.";
      $("eq-date").min = today();
      // R324: the studio's own Max guests (Settings) and the way the studio writes it ("20,000"); the server checks the same number
      { var mg = Math.floor(Number(d.max_guests)), mt = String(d.max_guests_text == null ? "" : d.max_guests_text);
        if (mg >= 1 && mg <= 100000) { maxGuests = mg; maxText = /^[0-9][0-9,]{0,10}$/.test(mt) ? mt : ""; }
        $("eq-guests").max = String(maxGuests); }
      $("eq-form").hidden = false;
      if (!cap && window.HelmCaptcha) cap = window.HelmCaptcha.guard($("eq-captcha"), "enquiry");
    });
  }

  $("eq-form").addEventListener("submit", function (ev) {
    ev.preventDefault();
    var name = $("eq-name").value.trim(), phone = $("eq-phone").value.trim(), email = $("eq-email").value.trim();
    if (name.length < 2) return err("Please enter your name.", "name");
    if (!phone && !email) return err("Please give a phone number or an e-mail so the studio can reply.", "phone");
    if (phone && !/^\+?[0-9\s().-]{10,20}$/.test(phone)) return err("Please enter a valid phone number (10 digits).", "phone");
    if (email && !/^[^\s@<>"',;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$/.test(email)) return err("Please enter a valid e-mail address.", "email");
    // R324 (CP-11): a number the browser can't read (1,00,000 typed with commas, letters) is said - never sent as "no guests"
    if ($("eq-guests").validity && $("eq-guests").validity.badInput) return err("Guests: numbers only, without commas (e.g. 500).", "guests");
    var g = $("eq-guests").value.trim();
    if (g && !(/^[0-9]{1,6}$/.test(g) && +g >= 1 && +g <= maxGuests)) return err("Guests: a number from 1 to " + (maxText || maxGuests.toLocaleString("en-IN")) + ".", "guests");
    if (!$("eq-consent").checked) return err("Please tick the box so the studio may contact you.", "consent");
    err("");
    var body = { name: name, phone: phone || null, email: email || null, event_type: $("eq-type").value.trim() || null,
      event_date: $("eq-date").value || null, guests: g || null, message: $("eq-message").value.trim() || null, consent: true };
    var trap = $("eq-hp"); if (trap.value && !autofilled(trap)) body.website = trap.value;
    var btn = $("eq-send"); btn.disabled = true; btn.textContent = "Sending…";
    (cap ? cap.pass() : Promise.resolve({ ok: true, pass: null })).then(function (c) {
      if (!c.ok) return { ok: false, captcha: c.message };
      if (c.pass) body.captcha = c.pass;
      return rpc("public_enquiry_submit", { p_slug: slug, p: body });
    }).then(function (r) {
      if (r.captcha) { btn.disabled = false; btn.textContent = "Send enquiry"; return err(r.captcha); }
      btn.disabled = false; btn.textContent = "Send enquiry";
      var d = r.ok ? r.data : null;
      if (d && d.ok === true) {
        $("eq-form").hidden = true;
        $("eq-title").textContent = "Thank you!";
        $("eq-msg").textContent = "";
        var done = document.createElement("p"); done.className = "eq-done";
        done.textContent = (studio || "The studio") + " has your enquiry and will get back to you soon.";
        $("eq-msg").appendChild(done);
        return;
      }
      if (d && d.reason === "closed") return closed("Enquiry form not open", String(d.message || "This studio is not taking enquiries online right now."));
      err(d && d.message ? String(d.message).slice(0, 200) : (r.error === "network" ? "No connection. Check your internet and try again." : "Something went wrong. Please try again."), d && d.field);
    });
  });
  start();
})();
