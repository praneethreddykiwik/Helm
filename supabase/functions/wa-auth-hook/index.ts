// wa-auth-hook - R284 (0466): Supabase Auth "Send SMS" hook -> the WhatsApp two-step code, from HELM'S OWN number.
// Deploy with --no-verify-jwt (Supabase Auth calls it with a Standard Webhooks signature, never a user JWT).
//
// DORMANT until ALL of:
//   1  the hook is enabled in the dashboard (Authentication -> Hooks -> Send SMS -> HTTPS -> this function's URL) and
//      its secret is saved here as SEND_SMS_HOOK_SECRET ("v1,whsec_..."); without the secret every call is refused;
//   2  the phone two-step factor is enabled (Authentication -> Multi-Factor -> Phone: enroll + verify on, code length 6,
//      expiry 300 s) - a paid Supabase add-on ("Advanced MFA - Phone");
//   3  the HQ switch helm_hq_settings.phone_otp_on is ON (the database gate refuses every send while it is off);
//   4  Helm's sender is configured (WHATSAPP_TOKEN, WHATSAPP_PHONE_ID, WHATSAPP_WABA_ID) and Meta has APPROVED the
//      AUTHENTICATION template (WHATSAPP_VERIFY_TEMPLATE, default helm_auth_code / WHATSAPP_VERIFY_LANG, default en).
//
// What it does, per call:
//   * verifies the signature over the RAW body (webhook-id / webhook-timestamp within 5 minutes / webhook-signature)
//     BEFORE parsing; anything else -> 401 and nothing happens;
//   * serves ONLY sms_type "mfa" (the phone two-step factor: sms.phone = the factor's number). Helm has no phone sign-in,
//     so every other kind of SMS is refused (fail closed);
//   * asks public.phone_mfa_send_gate(user, phone) (service role): switch on, not an HQ person, not deactivated, a number
//     this account VERIFIED with a 0055 code, 30 s / 5 per 15 min / 10 per day per account, 10 per day per number;
//   * sends the code with the approved AUTHENTICATION template. The code is never logged and never in any answer.
// Wrong-code tries: Supabase Auth checks the code itself; the 0158 MFA verification hook locks the account after 5 wrong
// codes in 15 minutes (every factor type, this one included).
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { errTag, sentryOnce } from "../_shared/cors.ts";
import { BodyTooLarge, clientIp, checkLimits, readBodyCapped, WEBHOOK_BODY_LIMIT } from "../_shared/limits.ts";
import { fetchWithTimeout } from "../_shared/http.ts";
import { logger } from "../_shared/log.ts";
import { deliverCode, graphClient, hookTarget, senderConfig, verifyHookSignature } from "../_shared/wa-auth-code.mjs";

const SENDER = senderConfig((k: string) => Deno.env.get(k));
const WA = SENDER.ok ? graphClient((u: string, i: RequestInit) => fetchWithTimeout(u, i), SENDER.cfg) : null;

// Supabase Auth shows { error: { http_code, message } } to the person (a short, generic text)
const answer = (status: number, message?: string) => new Response(
  JSON.stringify(status === 200 ? {} : { error: { http_code: status, message: message || "Could not send the code. Try again later." } }),
  { status, headers: { "Content-Type": "application/json" } });
const TEXT: Record<string, string> = {
  unavailable: "WhatsApp codes are not available right now. Use your authenticator app.",
  too_many: "Too many codes requested. Wait a minute and try again.",
  not_allowed: "WhatsApp codes are not available for this account. Use your authenticator app.",
  send_failed: "Could not send the WhatsApp message. Try again later.",
};

Deno.serve(async (req) => {
  const log = logger("wa-auth-hook", req);
  const report = sentryOnce(req);
  if (req.method !== "POST") return answer(405, "method not allowed");
  try {
    const ipWait = await checkLimits([["wah:ip:" + clientIp(req), 60, 60_000]]);
    if (ipWait) return answer(429, TEXT.too_many);
    const secret = Deno.env.get("SEND_SMS_HOOK_SECRET") || "";
    if (!secret) return answer(503, TEXT.unavailable);                       // not set up: refuse, say nothing more
    const raw = await readBodyCapped(req, WEBHOOK_BODY_LIMIT);
    const okSig = await verifyHookSignature(secret, (h: string) => req.headers.get(h), raw);
    if (!okSig) return answer(401, "invalid signature");
    let payload: unknown = null;
    try { payload = JSON.parse(raw); } catch (_) { return answer(400, "bad request"); }
    const t = hookTarget(payload);
    if (!t.ok) { log.warn("refused", t.why); return answer(t.why === "type" ? 403 : 400, TEXT.not_allowed); }
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const out = await deliverCode({
      configured: SENDER.ok, client: WA, user: t.user, phone: t.phone, code: t.code,
      gate: async (user: string, phone: string) => {
        const { data, error } = await admin.rpc("phone_mfa_send_gate", { p_user: user, p_phone: phone });
        return error ? { error: { code: String((error as any).code || "") } } : (data || { error: { code: "" } });
      },
    });
    if (out.status === 200) return answer(200);
    if (out.status >= 500 && out.error === "failed") log.error("gate failed");
    else if (out.status === 502) log.error("send failed");
    return answer(out.status, TEXT[out.error || ""] || undefined);
  } catch (e) {
    if (e instanceof BodyTooLarge) return answer(413, "payload too large");
    log.error("wa-auth-hook error", errTag(e));
    report.error(e);
    return answer(500);
  }
});
