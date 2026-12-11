// _shared/wa-auth-code.mjs - R284 (0466): one-time codes on WhatsApp from HELM'S OWN number (pure helpers: no Deno APIs,
// no network of its own - the caller passes fetch - so node tests drive them with a fake WhatsApp client).
//
// Used by send-phone-code (verify the mobile on my profile) and wa-auth-hook (Supabase Auth "Send SMS" hook for the
// WhatsApp two-step factor). Both are DORMANT until the HQ switch helm_hq_settings.phone_otp_on is ON (the database refuses
// every code while it is off) AND Helm's WhatsApp sender is configured AND the authentication template is APPROVED by Meta.
//
// WHICH SENDER and why: Helm's own WhatsApp Business number (secrets WHATSAPP_TOKEN, WHATSAPP_PHONE_ID, WHATSAPP_WABA_ID),
// never a studio's number (_shared/wa-studio.mjs). A sign-in / verification code belongs to the person's Helm login, not
// to a studio: a person may belong to no studio or change studios, a studio's number may be disconnected or limited at
// any time, the studio's WhatsApp account would see every code in its own delivery logs, and Meta's AUTHENTICATION
// template category has to be approved once in the sending account (Helm's), not in every studio's account.
//
// The template (Meta category AUTHENTICATION - Meta writes the body text itself, only the shape below is chosen):
//   name   helm_auth_code (WHATSAPP_VERIFY_TEMPLATE), language en (WHATSAPP_VERIFY_LANG)
//   body   "<code> is your verification code. For your security, do not share this code."
//   footer "This code expires in 5 minutes."
//   button "Copy code" (COPY_CODE one-time-password button)

import { graphVersion } from "./wa-studio.mjs";

export const AUTH_TEMPLATE_NAME = "helm_auth_code";
export const AUTH_TEMPLATE_LANG = "en";
export const CODE_TTL_MINUTES = 5;
const GRAPH = "https://graph.facebook.com";

// the Meta "create message template" body the owner submits once in Helm's WhatsApp Business Account
export function authTemplate(name, lang) {
  return {
    name: name || AUTH_TEMPLATE_NAME, language: lang || AUTH_TEMPLATE_LANG, category: "AUTHENTICATION",
    message_send_ttl_seconds: CODE_TTL_MINUTES * 60,
    components: [
      { type: "BODY", add_security_recommendation: true },
      { type: "FOOTER", code_expiration_minutes: CODE_TTL_MINUTES },
      { type: "BUTTONS", buttons: [{ type: "OTP", otp_type: "COPY_CODE", text: "Copy code" }] },
    ],
  };
}

const NAME = /^[a-z0-9_]{1,64}$/, LANG = /^[a-z]{2,3}(_[A-Z]{2})?$/, ID = /^[0-9]{5,25}$/;

// Helm's sender settings from the environment -> { ok, cfg } (ok = false: not configured, every send refused)
export function senderConfig(env) {
  const g = (k) => String((env && env(k)) || "").trim();
  const cfg = {
    token: g("WHATSAPP_TOKEN"), phoneId: g("WHATSAPP_PHONE_ID"), wabaId: g("WHATSAPP_WABA_ID"),
    template: g("WHATSAPP_VERIFY_TEMPLATE") || AUTH_TEMPLATE_NAME, lang: g("WHATSAPP_VERIFY_LANG") || AUTH_TEMPLATE_LANG,
    version: graphVersion(g),   // R283: the one shared Graph API version (_shared/wa-studio.mjs; WHATSAPP_API_VERSION still overrides)
  };
  const ok = !!cfg.token && ID.test(cfg.phoneId) && ID.test(cfg.wabaId) && NAME.test(cfg.template) && LANG.test(cfg.lang);
  return { ok, cfg };
}

// the Graph "send message" body for one code (the code goes in the body AND in the copy-code button)
export function codeMessage(to, code, template, lang) {
  return {
    messaging_product: "whatsapp", to: String(to).replace(/^\+/, ""), type: "template",
    template: {
      name: template, language: { code: lang },
      components: [
        { type: "body", parameters: [{ type: "text", text: String(code) }] },
        { type: "button", sub_type: "url", index: "0", parameters: [{ type: "text", text: String(code) }] },
      ],
    },
  };
}

// Meta's template list answer -> is OUR template APPROVED in OUR language?
export function templateApprovedIn(list, name, lang) {
  const rows = list && Array.isArray(list.data) ? list.data : Array.isArray(list) ? list : [];
  return rows.some((t) => t && t.name === name && t.language === lang && String(t.status || "").toUpperCase() === "APPROVED");
}

// A WhatsApp client over Graph (fetchFn = fetch or a fake). Template approval is cached per isolate for 10 minutes so a
// burst of codes asks Meta once; a refusal / error is never cached as "approved".
export function graphClient(fetchFn, cfg, now) {
  const clock = now || (() => Date.now());
  let approvedUntil = 0;
  const headers = { "Authorization": "Bearer " + cfg.token, "Content-Type": "application/json" };
  return {
    async templateApproved() {
      if (approvedUntil > clock()) return true;
      const url = GRAPH + "/" + cfg.version + "/" + encodeURIComponent(cfg.wabaId) + "/message_templates?fields=name,language,status&limit=50&name=" + encodeURIComponent(cfg.template);
      let ok = false;
      try {
        const r = await fetchFn(url, { method: "GET", headers, redirect: "error" });
        const body = await r.json().catch(() => null);
        ok = r.ok && templateApprovedIn(body, cfg.template, cfg.lang);
      } catch (_) { ok = false; }
      if (ok) approvedUntil = clock() + 600_000;
      return ok;
    },
    async send(to, code) {
      const r = await fetchFn(GRAPH + "/" + cfg.version + "/" + encodeURIComponent(cfg.phoneId) + "/messages", {
        method: "POST", headers, redirect: "error", body: JSON.stringify(codeMessage(to, code, cfg.template, cfg.lang)),
      });
      await r.text().catch(() => "");
      return { ok: r.ok, status: r.status };
    },
  };
}

// ---- Supabase Auth "Send SMS" hook (Standard Webhooks signature) -----------------------------------------------------------
const enc = new TextEncoder();
function b64ToBytes(s) {
  const bin = atob(String(s));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function bytesToB64(buf) {
  let s = "";
  const b = new Uint8Array(buf);
  for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
  return btoa(s);
}
function sameText(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
// secret "v1,whsec_<base64>" (as the Supabase dashboard shows it). headers: a get(name) function.
// The signed content is "<webhook-id>.<webhook-timestamp>.<body>"; the timestamp must be within 5 minutes.
export async function verifyHookSignature(secret, get, body, nowSec, subtle) {
  const raw = String(secret || "").trim().replace(/^v1,/, "").replace(/^whsec_/, "");
  const id = String(get("webhook-id") || ""), ts = String(get("webhook-timestamp") || ""), sig = String(get("webhook-signature") || "");
  if (!raw || !id || !/^[0-9]{1,12}$/.test(ts) || !sig) return false;
  const now = typeof nowSec === "number" ? nowSec : Math.floor(Date.now() / 1000);
  if (Math.abs(now - Number(ts)) > 300) return false;
  let keyBytes;
  try { keyBytes = b64ToBytes(raw); } catch (_) { return false; }
  if (!keyBytes.length) return false;
  const S = subtle || globalThis.crypto.subtle;
  const key = await S.importKey("raw", keyBytes, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const want = bytesToB64(await S.sign("HMAC", key, enc.encode(id + "." + ts + "." + String(body))));
  return sig.split(" ").some((p) => p.startsWith("v1,") && sameText(p.slice(3), want));
}

// the hook payload -> { ok, user, phone, code } | { ok: false, why }. Only the two-step factor ("mfa") is served: Helm has
// no phone sign-in / phone sign-up, so every other kind of SMS is refused.
export function hookTarget(payload) {
  const p = payload && typeof payload === "object" ? payload : {};
  const user = p.user && typeof p.user === "object" ? p.user : {}, sms = p.sms && typeof p.sms === "object" ? p.sms : {};
  if (String(sms.sms_type || "") !== "mfa") return { ok: false, why: "type" };
  const id = String(user.id || "");
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) return { ok: false, why: "user" };
  const digits = String(sms.phone || "").replace(/[^0-9]/g, "");
  if (!/^[1-9][0-9]{6,14}$/.test(digits)) return { ok: false, why: "phone" };
  const code = String(sms.otp || "");
  if (!/^[0-9]{6}$/.test(code)) return { ok: false, why: "code" };
  return { ok: true, user: id, phone: "+" + digits, code };
}

// One delivery, fail-closed at every step. gate(user, phone) -> { ok } | { error: { code } } (the 0466 database gate).
// -> { status, error? } - the caller turns it into its own answer. The code is never part of any answer or log line.
export async function deliverCode({ configured, client, gate, user, phone, code }) {
  if (!configured || !client) return { status: 503, error: "unavailable" };
  // template first: a send the gate counts must be one that can really go out
  if (!(await client.templateApproved())) return { status: 503, error: "unavailable" };
  const g = await gate(user, phone);
  if (!g || g.error) {
    const c = String((g && g.error && g.error.code) || "");
    if (c === "HL429") return { status: 429, error: "too_many" };
    if (c === "HL503") return { status: 503, error: "unavailable" };
    if (c === "42501" || c === "22023") return { status: 403, error: "not_allowed" };
    return { status: 500, error: "failed" };
  }
  const r = await client.send(phone, code);
  return r && r.ok ? { status: 200 } : { status: 502, error: "send_failed" };
}
