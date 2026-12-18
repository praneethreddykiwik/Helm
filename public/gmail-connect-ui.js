/* gmail-connect-ui.js (R304 / 0477) - Integrations > E-mail: "Connect Gmail". The studio's client e-mails go out from the
   studio's own Gmail / Google Workspace address instead of Helm's. Studio admin only, fresh two-step code, not in a free trial.
   Loaded BEFORE the other scripts: when Google sends the person back here, the one-time code in the address is taken out of the
   address bar at once, so it never reaches the history, the telemetry or another page.
   DOM nodes only (no HTML strings). Nothing secret is ever on this page. window.HelmGmail / require(). */
(function (root) {
  "use strict";
  // Google's answer: ?state=...&code=... (allowed) or ?state=...&error=access_denied (Cancel)
  function readReturn(search) {
    var p; try { p = new URLSearchParams(String(search || "")); } catch (e) { return null; }
    var state = p.get("state") || "", code = p.get("code") || "", err = p.get("error") || "";
    if (!/^[0-9a-f]{64}$/.test(state) || (!code && !err)) return null;
    return { state: state, code: code, error: err };
  }
  function cleanSearch(search) {
    var p = new URLSearchParams(String(search || ""));
    ["state", "code", "error", "error_description", "error_subtype", "scope", "authuser", "prompt", "hd", "iss"].forEach(function (k) { p.delete(k); });
    var s = p.toString(); return s ? "?" + s : "";
  }
  var WHY = {
    access_removed: "Google no longer lets Helm send from this mailbox. This usually happens after a password change, or when access was removed in the Google account.",
    permission: "Helm is not allowed to send from this mailbox any more.",
    domain_policy: "Your Google Workspace settings do not allow it. Ask the person who manages your Google Workspace.",
    no_mailbox: "This Google account has no Gmail mailbox.",
  };
  // pure: what the box says. m = my_studio_mail(), available = Helm's Google set-up is on
  function view(m, available) {
    if (!m || (!available && m.status === "none")) return null;                      // not offered yet: no box at all
    var fallback = " Until then, client e-mails come from Helm's address and replies still reach you.";
    if (m.status === "connected") return { state: m.paused ? "wait" : "on", label: m.paused ? "Paused" : "Connected",
      text: m.paused ? "Gmail's sending limit was reached for " + m.email + ". For about an hour, client e-mails come from Helm's address, then Gmail is used again."
        : "Client and vendor e-mails are sent from " + m.email + ". You can find them in that mailbox under Sent.", connect: false, disconnect: !!m.is_admin, adminNote: !m.is_admin };
    if (m.status === "error") return { state: "off", label: "Needs reconnecting", text: m.email + ": " + (WHY[m.error] || "Google refused the connection.") + fallback,
      connect: !!m.is_admin && !!available, disconnect: !!m.is_admin, adminNote: !m.is_admin };
    if (m.trial) return { state: "off", label: "Paid plan", text: "Send client e-mails from your own Gmail address. This opens with a paid plan.", connect: false, disconnect: false, adminNote: false };
    return { state: "off", label: "Not connected", text: "Send client and vendor e-mails from your own Gmail or Google Workspace address, instead of Helm's.",
      connect: !!m.is_admin, disconnect: false, adminNote: !m.is_admin, points: true };
  }
  function friendly(e) {
    var m = String((e && e.message) || "");
    if (e && e.cancelled) return "Not connected - this needs your two-step code.";
    if (e && e.stepUp) return m;
    if (/MAIL_TRIAL/.test(m)) return "Connecting your own Gmail opens with a paid plan.";
    if (/MAIL_BUSY/.test(m)) return "Too many tries. Wait 10 minutes and try again.";
    if (!m || /HTTP \d|Failed to fetch|NetworkError|Load failed/i.test(m)) return "Helm couldn't reach Google just now. Try again in a minute.";
    return m.charAt(0).toUpperCase() + m.slice(1).replace(/\.$/, "") + ".";
  }

  async function mount(host, opts) {
    var S = opts.store, I = (S && S.integrations) || {}, doc = root.document, back = root.__helmGmailReturn || null, onChange = opts.onChange || function () {};
    root.__helmGmailReturn = null;
    if (!host || !I.gmailMine) return null;
    var two = await Promise.all([I.gmailMine().catch(function () { return null; }), I.gmailCall("status").catch(function () { return null; })]);
    var mine = two[0], available = !!(two[1] && two[1].available), note = null;
    if (!mine) return null;                                                           // a database without 0477
    function h(tag, cls, text) { var e = doc.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
    function paint() {
      var v = view(mine, available); host.replaceChildren(); host.hidden = !v && !note; if (host.hidden) { onChange(mine); return; }
      var head = h("div", "itg-gm-h"); head.append(h("h4", "", "Send from your own Gmail")); host.append(head);
      if (v) {
        var b = h("span", "itg-badge", v.label); b.setAttribute("data-state", v.state); head.append(b);
        host.append(h("p", "itg-d", v.text));
        if (v.points) {
          var ul = h("ul", "itg-gm-l");
          ["Helm can only send. It can't read your inbox.", "Clients' replies go to your reply-to address above.", "Sign-in codes, team invites and staff tasks still come from Helm.", "You need two-step sign-in to connect. You can disconnect any time."]
            .forEach(function (t) { ul.append(h("li", "", t)); });
          host.append(ul);
        }
        var row = h("div", "itg-row");
        if (v.connect) { var c = h("button", "btn btn-pri", mine.status === "error" ? "Connect Gmail again" : "Connect Gmail"); c.type = "button"; c.id = "itgGmailConnect"; c.addEventListener("click", function () { connect(c); }); row.append(c); }
        if (v.disconnect) { var d = h("button", "btn", "Disconnect"); d.type = "button"; d.id = "itgGmailOff"; d.addEventListener("click", function () { off(d); }); row.append(d); }
        if (row.firstChild) host.append(row);
        if (v.adminNote) host.append(h("p", "itg-note", "Only a studio admin can change this."));
      }
      var r = h("p", "itg-result", note ? note.text : ""); r.setAttribute("role", "status"); r.setAttribute("aria-live", "polite"); if (note) r.setAttribute("data-state", note.state); host.append(r);
      onChange(mine);
    }
    function say(state, text) { note = { state: state, text: text }; paint(); }
    async function connect(btn) {
      if (btn.disabled) return; btn.disabled = true;
      try {
        var ticket = await I.gmailBegin();                                             // admin + two-step, checked by the database
        var r = await I.gmailCall("start", { state: ticket });
        var u = new URL(String((r && r.url) || ""));
        if (u.origin !== "https://accounts.google.com") throw new Error("");
        (opts.go || function (x) { root.location.assign(x); })(u.toString());
      } catch (e) { btn.disabled = false; say("off", friendly(e)); }
    }
    async function off(btn) {
      var ok = root.BPUI && root.BPUI.confirm ? await root.BPUI.confirm("Client e-mails will come from Helm's address again. E-mails already sent stay in your Gmail.", { title: "Disconnect " + mine.email + "?", okLabel: "Disconnect" }) : true;
      if (!ok) return; btn.disabled = true;
      try { await I.gmailCall("disconnect"); mine = (await I.gmailMine()) || mine; say("on", "Disconnected. Helm removed its access."); }
      catch (e) { btn.disabled = false; say("off", friendly(e)); }
    }
    paint();
    if (back) {
      if (back.error) say("wait", back.error === "access_denied" ? "Nothing was connected - you pressed Cancel at Google." : "Google did not finish the connection. Press Connect Gmail again.");
      else {
        say("wait", "Finishing the connection…");
        try { var f = await I.gmailCall("finish", { state: back.state, code: back.code }); mine = (await I.gmailMine()) || mine; say("on", "Connected to " + f.email + ". Press Send test e-mail to me to see it."); }
        catch (e) { say("off", friendly(e)); }
      }
      try { host.scrollIntoView({ block: "center" }); } catch (e) {}
    }
    return { mine: function () { return mine; } };
  }

  var api = { readReturn: readReturn, cleanSearch: cleanSearch, view: view, friendly: friendly, mount: mount };
  root.HelmGmail = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  if (!root.document || !root.location) return;
  var got = readReturn(root.location.search);
  if (got) { root.__helmGmailReturn = got; try { root.history.replaceState(root.history.state, "", root.location.pathname + cleanSearch(root.location.search) + root.location.hash); } catch (e) {} }
})(typeof window !== "undefined" ? window : globalThis);
