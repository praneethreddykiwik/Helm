// email-unsubscribe - public opt-out endpoint for NON-transactional Helm e-mail (0165).
// Deploy with --no-verify-jwt (recipients are not signed in; the signed token is the proof).
//
//   POST ?t=<token>  body "List-Unsubscribe=One-Click"  -> RFC 8058 one-click from Gmail/Yahoo/etc.
//                    (no cookies, no redirect, answers 200; the token is HMAC-checked in the DB)
//   POST JSON { t, action: "status" | "unsubscribe" | "resubscribe" }  -> the /unsubscribe page
//   GET  ?t=<token>  -> 303 to APP_URL/unsubscribe?t=... (a GET never changes anything, so link
//                    scanners / previews cannot unsubscribe anyone)
// The token names one recipient + one sender (a studio, or Helm itself). A malformed or forged
// token gets { ok: false }. Logs never carry the token or the address.
// R284 (0464): v2 tokens ("v2.<random id>.<hmac>", no address in them) name one recipient + sender + TOPIC and go to
// email_unsub2_status / email_unsub2_set (re-subscribe only within 30 days of the opt-out); v1 tokens keep the 0165 calls.
// The /unsubscribe page itself now calls the public_email_prefs_* database functions directly (this function stays the
// RFC 8058 one-click target named in the List-Unsubscribe header, and the page's fallback).
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { errTag, responders, sentryOnce } from "../_shared/cors.ts";
import { BodyTooLarge, clientIp, checkLimits, readBodyCapped, tooMany } from "../_shared/limits.ts";
import { appBase, UNSUB_TOKEN_RE, UNSUB_TOKEN_V2_RE } from "../_shared/email-compliance.mjs";
import { logger } from "../_shared/log.ts";

export const ONE_CLICK_RE = /(^|&)List-Unsubscribe=One-Click(&|$)/;

export async function handler(req: Request): Promise<Response> {
  const log = logger("email-unsubscribe", req);   // R142: JSON log lines with the request id
  const report = sentryOnce(req);                  // R142: a 500 reaches Sentry (function name + tag only)
  const { cors, json } = responders(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const url = new URL(req.url);
  const app = appBase(Deno.env.get("APP_URL"));
  try {
    if (req.method === "GET") {
      const t = String(url.searchParams.get("t") || "");
      const to = app + "/unsubscribe" + (UNSUB_TOKEN_RE.test(t) ? "?t=" + t : "");
      return new Response(null, { status: 303, headers: { Location: to, "Cache-Control": "no-store" } });
    }
    if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
    const wait = await checkLimits([["unsub:ip:" + clientIp(req), 30, 60_000]]);
    if (wait) return tooMany(json, wait);

    const raw = await readBodyCapped(req, 4096);
    const ctype = String(req.headers.get("content-type") || "").toLowerCase();
    let token = String(url.searchParams.get("t") || "");
    let action = "";
    let source = "link";
    if (ctype.includes("application/json")) {
      let b: any = {};
      try { b = JSON.parse(raw || "{}"); } catch (_) { return json({ error: "bad request" }, 400); }
      token = String(b?.t ?? token);
      action = String(b?.action ?? "");
    } else if (ONE_CLICK_RE.test(raw.trim()) || /List-Unsubscribe=One-Click/.test(raw)) {
      action = "unsubscribe"; source = "one_click";   // form-urlencoded or multipart one-click
    }
    if (!["status", "unsubscribe", "resubscribe"].includes(action)) return json({ error: "bad request" }, 400);
    if (!UNSUB_TOKEN_RE.test(token)) return json({ ok: false });

    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const v2 = UNSUB_TOKEN_V2_RE.test(token);
    const { data, error } = action === "status"
      ? await admin.rpc(v2 ? "email_unsub2_status" : "email_unsub_status", { p_token: token })
      : await admin.rpc(v2 ? "email_unsub2_set" : "email_unsub_set", { p_token: token, p_opt_out: action === "unsubscribe", p_source: source });
    if (error) { log.error("rpc failed", errTag(error)); report.error(error); return json({ error: "internal error" }, 500); }
    const d: any = data && typeof data === "object" ? data : { ok: false };
    if (source === "one_click") return new Response(d.ok ? "unsubscribed" : "invalid", { status: 200, headers: { ...cors, "Content-Type": "text/plain" } });
    return json({ ok: !!d.ok, sender: d.ok ? String(d.sender ?? "") : undefined, email: d.ok ? String(d.email ?? "") : undefined, opted_out: d.ok ? !!d.opted_out : undefined,
      ...(d.ok && v2 ? { topic: String(d.topic ?? ""), topic_label: String(d.topic_label ?? ""), can_undo: !!d.can_undo, ...(d.reason ? { reason: String(d.reason) } : {}) } : {}) });
  } catch (e) {
    if (e instanceof BodyTooLarge) return json({ error: "payload too large" }, 413);
    log.error("email-unsubscribe error", errTag(e));
    report.error(e);
    return json({ error: "internal error" }, 500);
  }
}

Deno.serve(handler);
