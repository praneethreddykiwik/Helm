// email-compliance.mjs - one place for the legal bits every Helm e-mail carries (no I/O, pure).
// Used by the Deno edge functions and by the node tests. See docs/ops/EMAIL-COMPLIANCE.md.
//
//   * Transactional mail (sign-in codes, invites, approval links, receipts, billing, security):
//     txFooter(reason) -> "You received this because ... · Privacy · Helm Events, <postal address>".
//     NO unsubscribe link (these are messages the recipient needs for a service they use).
//   * Non-transactional mail (sales follow-ups, nurture greetings, trial nudges):
//     mktFooter(unsubUrl) adds a visible "Unsubscribe" link + the postal address (CAN-SPAM), and
//     listUnsubHeaders(httpsUrl, mailto) gives the RFC 2369 + RFC 8058 one-click headers
//     (Gmail / Yahoo bulk-sender rules).
// The postal address comes from HELM_POSTAL_ADDRESS when set; otherwise the registered default
// (DEFAULT_POSTAL_ADDRESS) is used. POSTAL_PLACEHOLDER is kept as an alias for older callers/tests.

export const DEFAULT_POSTAL_ADDRESS = "Mindspace IT Park, Madhapur, Hyderabad, Telangana 500081";
export const POSTAL_PLACEHOLDER = DEFAULT_POSTAL_ADDRESS;
export const DEFAULT_APP = "https://www.helm.events";
export const DEFAULT_UNSUB_MAILTO = "unsubscribe@helm.events";
const EMAIL_RE = /^[^\s@<>"',;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$/;

const esc = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
const oneLine = (s, n) => String(s == null ? "" : s).replace(/[\r\n\t]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);

export function postalAddress(env) {
  const v = oneLine(env ? env("HELM_POSTAL_ADDRESS") : "", 200);
  return v || POSTAL_PLACEHOLDER;
}
export function appBase(v) {
  const s = String(v || "").trim().replace(/\/+$/, "");
  return /^https:\/\/[A-Za-z0-9.-]{1,190}(:[0-9]{1,5})?$/.test(s) ? s : DEFAULT_APP;
}

// Why the recipient got a transactional e-mail (keep these short and honest).
export const TX_REASONS = {
  auth: "someone (hopefully you) asked to sign in, sign up or change the e-mail on a Helm account",
  invite: "a studio on Helm invited this address to join their team",
  welcome: "you created a Helm studio account",
  client_link: "your event planner sent you a link about your event",
  otp: "a one-time code was requested to confirm your event on Helm",
  payment: "a payment was made or is due for your event",
  pay_reminder: "a payment is due for your event with this planner",
  package: "you are a client or team member on an event that uses Helm",
  billing: "you manage billing for a studio on Helm",
  security: "you are an owner or admin of a studio on Helm",
  test: "a studio admin sent a test message from Helm's Integrations page",
  delivery: "a studio on Helm scheduled a delivery or arrival with you for an event",
};

// R284: must-send mail to a Helm account holder may carry a "Manage e-mail preferences" link (Account settings ->
// E-mail preferences, auth-ui.js opens it from this hash). Never an unsubscribe link, never a List-Unsubscribe header.
export const PREFS_PATH = "/dashboard#email-preferences";
export function prefsUrl(app) { return appBase(app) + PREFS_PATH; }

export function txFooter(reasonKey, o = {}) {
  const reason = TX_REASONS[reasonKey] || oneLine(reasonKey, 200) || TX_REASONS.auth;
  const app = appBase(o.app);
  const addr = o.address || POSTAL_PLACEHOLDER;
  const privacy = app + "/privacy";
  // o.prefs: add "Manage e-mail preferences" (R284; must-send mail to signed-up people only - billing, trial deletion, plan)
  const pu = o.prefs && !o.noLinks ? prefsUrl(o.app) : "";
  // o.noLinks: security alerts carry no links at all (anti-phishing) - privacy is named, not linked
  if (o.noLinks) {
    const host = app.replace(/^https:\/\//, "") + "/privacy";
    return { text: "\n\n--\nYou received this because " + reason + ".\nPrivacy: " + host + "\nHelm Events, " + addr,
             html: '<p style="margin:24px 0 0;font-size:12px;line-height:1.5;color:#6b7280">You received this because ' + esc(reason) +
               ". &middot; Privacy: " + esc(host) + " &middot; Helm Events, " + esc(addr) + "</p>" };
  }
  return {
    text: "\n\n--\nYou received this because " + reason + ".\nPrivacy: " + privacy + (pu ? "\nManage e-mail preferences: " + pu : "") + "\nHelm Events, " + addr,
    html: '<p style="margin:24px 0 0;font-size:12px;line-height:1.5;color:#6b7280">You received this because ' + esc(reason) +
      '. &middot; <a href="' + esc(privacy) + '" style="color:#6b7280">Privacy</a>' +
      (pu ? ' &middot; <a href="' + esc(pu) + '" style="color:#6b7280">Manage e-mail preferences</a>' : "") + " &middot; Helm Events, " + esc(addr) + "</p>",
  };
}

export function mktFooter(unsubUrl, o = {}) {
  const app = appBase(o.app);
  const addr = o.address || POSTAL_PLACEHOLDER;
  const who = oneLine(o.sender, 60) || "Helm";
  const reason = oneLine(o.reason, 200) || ("you are in touch with " + who);
  const privacy = app + "/privacy";
  const u = String(unsubUrl || "");
  // R311: o.linkText = "Stop these e-mails" for a studio's reminders (same link, same page)
  const lt = oneLine(o.linkText, 40) || "Unsubscribe";
  return {
    text: "\n\n--\nYou received this because " + reason + ". Don't want these e-mails? " + lt + ": " + u +
      "\nPrivacy: " + privacy + "\nHelm Events, " + addr,
    html: '<p style="margin:24px 0 0;font-size:12px;line-height:1.5;color:#6b7280">You received this because ' + esc(reason) +
      '. &middot; <a href="' + esc(u) + '" style="color:#6b7280">' + esc(lt) + '</a> &middot; <a href="' + esc(privacy) +
      '" style="color:#6b7280">Privacy</a> &middot; Helm Events, ' + esc(addr) + "</p>",
  };
}

// RFC 2369 List-Unsubscribe (mailto + https) + RFC 8058 List-Unsubscribe-Post.
// The https URL must accept a POST with body "List-Unsubscribe=One-Click" (email-unsubscribe).
/** @returns {Record<string, string>} */
export function listUnsubHeaders(httpsUrl, mailto) {
  const u = String(httpsUrl || "");
  if (!/^https:\/\/[^\s<>,]+$/.test(u)) return {};
  const m = EMAIL_RE.test(String(mailto || "").trim()) ? String(mailto).trim() : DEFAULT_UNSUB_MAILTO;
  return {
    "List-Unsubscribe": "<mailto:" + m + "?subject=unsubscribe>, <" + u + ">",
    "List-Unsubscribe-Post": "List-Unsubscribe=One-Click",
  };
}

// Tokens are made by the database - only the shape is checked here.
//   v1 (0165, still accepted - already in people's inboxes): "v1.<org>.<address hex>.<hmac>" = everything optional from a sender
//   v2 (R284 / 0464, every new e-mail): "v2.<random id>.<hmac>" - NO address in it; one address + sender + topic
export const UNSUB_TOKEN_V1_RE = /^v1\.[0-9a-f]{32}\.[0-9a-f]{2,520}\.[0-9a-f]{64}$/;
export const UNSUB_TOKEN_V2_RE = /^v2\.[0-9a-f]{32}\.[0-9a-f]{64}$/;
export const UNSUB_TOKEN_RE = /^(?:v1\.[0-9a-f]{32}\.[0-9a-f]{2,520}\.[0-9a-f]{64}|v2\.[0-9a-f]{32}\.[0-9a-f]{64})$/;

// visible link -> the public page; header link -> the one-click POST endpoint
export function unsubLinks(token, o = {}) {
  if (!UNSUB_TOKEN_RE.test(String(token || ""))) return null;
  const app = appBase(o.app);
  const fn = String(o.functionsUrl || "").replace(/\/+$/, "");
  const post = /^https:\/\/[A-Za-z0-9.-]+(\/[A-Za-z0-9/_-]*)?$/.test(fn) ? fn + "/email-unsubscribe?t=" + token : app + "/unsubscribe?t=" + token;
  return { page: app + "/unsubscribe?t=" + token, oneClick: post };
}

/** @param {{text?: string, html?: string}} body @param {{text: string, html: string}} footer @returns {{text: string, html?: string}} */
// Text/html body + footer in one call (html is optional: a plain-text-only message stays text-only).
export function withFooter(body, footer) {
  /** @type {{text: string, html?: string}} */
  const out = { text: String(body.text || "") + footer.text };
  if (body.html) {
    const h = String(body.html);
    out.html = /<\/body>/i.test(h) ? h.replace(/<\/body>/i, footer.html + "</body>") : h + footer.html;
  }
  return out;
}

// ---- R284 (0464): what Helm sends, and which e-mails are optional ------------------------------------------------------
// Topics of OPTIONAL e-mail. scope "helm" = Helm's own mail (sender key = zero uuid), "studio" = a studio's mail.
export const EMAIL_TOPICS = {
  trial: { scope: "helm", label: "free-trial reminders and follow-ups" },
  welcome: { scope: "helm", label: "welcome and getting-started e-mails" },
  activity: { scope: "helm", label: "inbox e-mail digests" },
  follow_up: { scope: "studio", label: "follow-up e-mails about your enquiry" },
  greetings: { scope: "studio", label: "greetings (birthdays, anniversaries and similar)" },
  reminders: { scope: "studio", label: "payment and quote reminder e-mails" },   // R311 (0491): link says "Stop these e-mails"
};
// must = must-send (the person needs it for a service they use, or the law requires the notice): never an unsubscribe link,
//        never List-Unsubscribe; prefs = also "Manage e-mail preferences" (a Helm account holder).
// optional = can be stopped: visible Unsubscribe link + RFC 8058 one-click headers, sender checks the opt-out first.
// docs/ops/EMAIL-COMPLIANCE.md section 2 is this table in words; test/r284-unsubscribe.test.mjs keeps them in step.
export const EMAIL_CATALOG = [
  { id: "auth", name: "Sign-up confirmation, magic link, password reset, change e-mail, re-authentication", sender: "Supabase Auth templates", cls: "must" },
  { id: "team_invite", name: "Team invitation", sender: "invite-mailer", cls: "must" },
  { id: "client_link", name: "Approval / booklet / invitation-site / payment links to a client", sender: "client-mailer, comms-dispatch", cls: "must" },
  { id: "otp", name: "One-time code to approve an event", sender: "send-otp", cls: "must" },
  { id: "package", name: "Package chosen (client + staff notices)", sender: "pkg-client-notify", cls: "must" },
  { id: "payment", name: "Payment received / needs attention", sender: "razorpay-webhook", cls: "must" },
  { id: "pay_reminder", name: "Client payment reminder, quote-expiry reminder", sender: "comms-dispatch", cls: "optional", topic: "reminders" },
  { id: "billing", name: "Subscription renews soon / payment past due", sender: "billing-reminder", cls: "must", prefs: true },
  { id: "security", name: "Security alerts, studio security notices, team safety", sender: "security-alert-mailer, comms-dispatch", cls: "must" },
  { id: "plan_active", name: "Plan activated", sender: "comms-dispatch (helm notices)", cls: "must", prefs: true },
  { id: "trial_deletion", name: "Trial data deletion warnings (30 / 7 / 1 days)", sender: "comms-dispatch (trial retention)", cls: "must", prefs: true },
  { id: "work", name: "Staff task / shift / run-sheet / delivery / vendor / vendor-bill / can't-work / enquiry-reply e-mails", sender: "comms-dispatch", cls: "must" },
  { id: "account_notices", name: "Upgrade ask, close request / decision, studio name change, HQ staff changes, sales requests + thank-you, suggestions", sender: "comms-dispatch (helm notices)", cls: "must" },
  { id: "integrations_test", name: "Integrations \"send test\"", sender: "integrations-test", cls: "must" },
  { id: "ops_alert", name: "System alert to the Helm HQ address (System health stays red)", sender: "ops-alert", cls: "must" },
  { id: "welcome", name: "Welcome to Helm / you joined a studio", sender: "comms-dispatch (welcome lane), welcome-mailer", cls: "optional", topic: "welcome" },
  { id: "trial_nudge", name: "Free-trial reminders (ends in 7 / 3 / 1 days, ended; day 5 / 7 / 8)", sender: "comms-dispatch, billing-reminder", cls: "optional", topic: "trial" },
  { id: "trial_followup", name: "Trial follow-ups after the trial ended (day 0 / 2 / 7 / 14)", sender: "comms-dispatch (trial retention)", cls: "optional", topic: "trial" },
  { id: "inbox_digest", name: "Inbox e-mail digest / instant important unread items", sender: "comms-dispatch (helm notices)", cls: "optional", topic: "activity" },
  { id: "follow_up", name: "A studio's sales follow-up to an enquiry", sender: "comms-dispatch", cls: "optional", topic: "follow_up" },
  { id: "greetings", name: "A studio's greetings (birthday, anniversary ...)", sender: "notifications (no real sender yet)", cls: "optional", topic: "greetings" },
];
export function emailClass(id) { const e = EMAIL_CATALOG.find((x) => x.id === id); return e ? e.cls : null; }

// footer + one-click headers for an OPTIONAL e-mail from the database's answer u = { ok, opted_out, token }, or why not:
//   { skip: "opted_out" } - the person left this topic (or everything from this sender): do not send, never retry
//   { skip: "no_link" }   - no valid token (database not ready): do not send (fail closed: never optional mail without a way out)
export function optionalExtra(u, o = {}) {
  if (u && u.ok === true && u.opted_out === true) return { skip: "opted_out" };
  if (!u || u.ok !== true) return { skip: "no_link" };
  const links = unsubLinks(String(u.token ?? ""), { app: o.app, functionsUrl: o.functionsUrl });
  if (!links) return { skip: "no_link" };
  return { extra: { footer: mktFooter(links.page, { app: o.app, address: o.address, sender: o.sender, reason: o.reason }),
                    headers: listUnsubHeaders(links.oneClick, o.mailto) } };
}
