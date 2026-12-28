// send-phone-code — sends a member their 6-digit phone-verification code on WhatsApp
// (Meta WhatsApp Cloud API, same credentials as send-whatsapp). 0055.
//
// DORMANT until ALL of: the HQ switch helm_hq_settings.phone_otp_on is ON (R284 / 0466 - the
// database refuses every code while it is off, HL503 -> 503 here), Helm's own WhatsApp sender is
// configured (WHATSAPP_TOKEN + WHATSAPP_PHONE_ID + WHATSAPP_WABA_ID) and the AUTHENTICATION template
// is APPROVED by Meta (checked live, cached 10 minutes). While dormant the page tells the member
// "Phone verification will be available shortly — you can continue". Sender choice + template:
// _shared/wa-auth-code.mjs (Helm's own number, never a studio's).
//
// Secrets / env:
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY   (provided automatically)
//   WHATSAPP_TOKEN, WHATSAPP_PHONE_ID, WHATSAPP_API_VERSION      (as send-whatsapp)
//   WHATSAPP_WABA_ID          — R284: Helm's WhatsApp Business Account id (to check the template is approved)
//   WHATSAPP_VERIFY_TEMPLATE  — approved AUTHENTICATION template name (R284 default "helm_auth_code")
//   WHATSAPP_VERIFY_LANG      — its language code (R284 default "en")
//
// Safety:
//   * caller must be signed in (their JWT, not the anon key); the code is minted for
//     THAT user only, by public.phone_verify_request (service role only — the browser can
//     never call it, so a code never reaches a page or this function's response);
//   * the DB enforces 60 s between sends, 5 per user per hour, 10 per user per day (0466),
//     10 per number per day; codes last 5 minutes (0466) and allow 5 wrong tries;
//     this function adds IP / user burst limits;
//   * the code is never logged and never returned; errors are generic;
//   * aggregate spend caps (audit run-3 edge/send-phone-code/uncapped-paid-auth-messages),
//     durable across isolates (public.rate_hit), checked before a code is minted:
//       - a confirmed e-mail (or phone) on the account is required (farmed sign-ups that
//         never confirmed cannot send),
//       - E2E-1226 EDGE-01, checked FIRST so a refused request never uses up the shared budget:
//         per account per day         PHONE_CODE_USER_PER_DAY          (default 10)
//         per network (IP) per day    PHONE_CODE_IP_PER_DAY            (default 30)
//         accounts with no studio, all together, per day PHONE_CODE_NO_STUDIO_PER_DAY (default 200)
//       - per studio per day          PHONE_CODE_ORG_PER_DAY           (default 50)
//       - Helm-wide per day           PHONE_CODE_GLOBAL_PER_DAY        (default 2000) - checked last
//       - per destination country/day PHONE_CODE_COUNTRY_PER_DAY       (default 100) for
//         countries outside PHONE_CODE_HOME_CC (default "91,971": India, UAE), which get
//         PHONE_CODE_HOME_COUNTRY_PER_DAY (default 1500),
//       - optional allowlist          PHONE_CODE_ALLOWED_CC="91,971"   (others refused).
//     Also set a spend alert in Meta Business Manager (owner action).
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { bearer, errTag, responders } from "../_shared/cors.ts";
import { BodyTooLarge, clientIp, checkLimits, readJsonCapped, tooMany } from "../_shared/limits.ts";
import { fetchWithTimeout, isTimeout } from "../_shared/http.ts";   // R142: Meta call has a deadline
import { logger } from "../_shared/log.ts";
import { graphClient, senderConfig } from "../_shared/wa-auth-code.mjs";   // R284: Helm's own sender + template check

const DAY_MS = 86_400_000;
// ITU-T E.164 country calling codes: 1 and 7 are one digit; this set is every two-digit
// code; every other code is three digits. Enough to bucket spend by destination country.
const CC2 = new Set(["20", "27", "30", "31", "32", "33", "34", "36", "39", "40", "41", "43", "44", "45", "46", "47", "48", "49",
  "51", "52", "53", "54", "55", "56", "57", "58", "60", "61", "62", "63", "64", "65", "66", "81", "82", "84", "86",
  "90", "91", "92", "93", "94", "95", "98"]);
export function callingCode(e164: string): string {
  const d = String(e164 || "").replace(/^\+/, "");
  if (!/^[1-9][0-9]{6,14}$/.test(d)) return "";
  if (d[0] === "1" || d[0] === "7") return d[0];
  if (CC2.has(d.slice(0, 2))) return d.slice(0, 2);
  return d.slice(0, 3);
}
function envInt(k: string, dflt: number): number {
  const n = Number(Deno.env.get(k) || "");
  return Number.isFinite(n) && n >= 1 ? Math.floor(n) : dflt;
}
function ccList(k: string, dflt: string): string[] {
  return (Deno.env.get(k) ?? dflt).split(",").map((x) => x.trim().replace(/^\+/, "")).filter((x) => /^[0-9]{1,3}$/.test(x));
}

// E2E-1226 EDGE-01: the daily spend caps in the order they are checked (narrowest first, the Helm-wide budget last)
export function spendCaps(o: { uid: string; ip: string; org?: unknown; cc: string; home: boolean }): Array<[string, number, number]> {
  const org = typeof o.org === "string" && o.org ? o.org : "";
  return [
    ["pv:userday:" + o.uid, envInt("PHONE_CODE_USER_PER_DAY", 10), DAY_MS],          // one account (the DB also allows 10 a day)
    ["pv:ipday:" + o.ip, envInt("PHONE_CODE_IP_PER_DAY", 30), DAY_MS],               // one network (many sign-ups from one place)
    org ? ["pv:org:" + org, envInt("PHONE_CODE_ORG_PER_DAY", 50), DAY_MS]            // one studio
        : ["pv:nostudio:all", envInt("PHONE_CODE_NO_STUDIO_PER_DAY", 200), DAY_MS], // every account without a studio, together
    ["pv:cc:" + o.cc, o.home ? envInt("PHONE_CODE_HOME_COUNTRY_PER_DAY", 1500) : envInt("PHONE_CODE_COUNTRY_PER_DAY", 100), DAY_MS],
    ["pv:global:all", envInt("PHONE_CODE_GLOBAL_PER_DAY", 2000), DAY_MS],             // Helm-wide, last
  ];
}

const SENDER = senderConfig((k: string) => Deno.env.get(k));
// R142: every Meta call has a deadline (fetchWithTimeout); one client per isolate (template approval cached 10 min)
const WA = SENDER.ok ? graphClient((u: string, i: RequestInit) => fetchWithTimeout(u, i), SENDER.cfg) : null;

function requestFailure(code: string, msg: string): [number, string, number?] {
  if (code === "HL429") {
    const m = /wait (\d+) seconds/.exec(msg || "");
    return [429, m ? "please wait before asking for another code" : "too many codes requested — try again later", m ? Number(m[1]) : undefined];
  }
  if (code === "22023") return [400, "enter a valid mobile number"];
  if (code === "HL503") return [503, "phone verification is not available yet"];   // R284: the HQ switch is off
  return [400, "could not send a code — please try again later"];
}

Deno.serve(async (req) => {
  const { cors, json, serverError } = responders(req);
  const log = logger("send-phone-code", req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  try {
    const ipWait = await checkLimits([["pv:ip:" + clientIp(req), 20, 60_000]]);
    if (ipWait) return tooMany(json, ipWait);
    const body: any = await readJsonCapped(req);
    const url = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
    const jwt = bearer(req);
    if (!jwt || !anonKey || jwt === anonKey) return json({ error: "sign in first" }, 401);
    const asCaller = createClient(url, anonKey, {
      global: { headers: { Authorization: "Bearer " + jwt } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: { user } } = await asCaller.auth.getUser(jwt);
    if (!user) return json({ error: "sign in first" }, 401);
    // r57 (audit A-10): a sign-in is checked BEFORE saying whether the feature is configured (no config disclosure)
    // and a banned login (0283 deactivation sets banned_until) can't ask for codes with a still-valid token
    const banned = Date.parse(String((user as any).banned_until || ""));
    if (Number.isFinite(banned) && banned > Date.now()) return json({ error: "sign in first" }, 401);
    if (!WA) return json({ error: "phone verification is not available yet" }, 503);
    // R284 (0466): the HQ switch first - while it is off nothing else runs (no limiter hit, no Meta call)
    const { data: st, error: sErr } = await asCaller.rpc("phone_verify_status");
    if (sErr || !st || (st as any).on !== true) return json({ error: "phone verification is not available yet" }, 503);
    const userWait = await checkLimits([["pv:user:" + user.id, 5, 60_000]]);
    if (userWait) return tooMany(json, userWait);

    const phone = String((body && body.phone) || "").slice(0, 32);
    if (!/^\+[1-9][0-9]{6,14}$/.test(phone)) return json({ error: "enter a valid mobile number" }, 400);

    // ---- aggregate spend caps (audit run-3) ----
    if (!(user as any).email_confirmed_at && !(user as any).phone_confirmed_at) {
      return json({ error: "confirm your e-mail address first" }, 403);
    }
    const cc = callingCode(phone);
    const allowed = ccList("PHONE_CODE_ALLOWED_CC", "");
    if (!cc || (allowed.length && !allowed.includes(cc))) {
      return json({ error: "WhatsApp verification isn't available for numbers in that country yet" }, 400);
    }
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const { data: prof, error: pErr } = await admin.from("profiles").select("org_id").eq("id", user.id).maybeSingle();
    if (pErr) { log.error("profile lookup failed", errTag(pErr)); return json({ error: "could not send a code — please try again later" }, 500); }
    // r57 (A-10): a member deactivated by their studio (0283 team_member_status) gets no codes either
    if ((prof as any)?.org_id) {
      const { data: tms, error: tErr } = await admin.from("team_member_status").select("status")
        .eq("user_id", user.id).eq("org_id", (prof as any).org_id).maybeSingle();
      if (tErr && !/team_member_status|PGRST205|42P01/i.test(String(tErr.message || "") + " " + String((tErr as any).code || ""))) {
        log.error("member status lookup failed", errTag(tErr)); return json({ error: "could not send a code — please try again later" }, 500);
      }
      if ((tms as any)?.status === "deactivated") return json({ error: "sign in first" }, 401);
    }
    const home = ccList("PHONE_CODE_HOME_CC", "91,971").includes(cc);
    // E2E-1226 EDGE-01: the caps run from the narrowest to the widest - this account, this network, this studio, then the
    // destination country and LAST the Helm-wide budget - so a request one of the narrow caps refuses never uses up the
    // shared budget (checkLimits stops at the first refusal; nothing after it is counted). Every new free account had its
    // own "studio" bucket before; accounts with no studio now share ONE pool, so many sign-ups can't add up to the
    // Helm-wide budget. Still fail-closed: a database error in the durable limiter refuses (checkLimits, _shared/limits.ts).
    const capWait = await checkLimits(spendCaps({ uid: user.id, ip: clientIp(req), org: (prof as any)?.org_id, cc, home }));
    if (capWait) {
      const r = json({ error: "too many codes requested — try again later", retry_after: capWait }, 429);
      r.headers.set("Retry-After", String(capWait));
      return r;
    }

    // R284: no code is made unless Meta has APPROVED the authentication template (a code that can't be sent is never minted)
    if (!(await WA.templateApproved())) return json({ error: "phone verification is not available yet" }, 503);
    const { data: issued, error: iErr } = await admin.rpc("phone_verify_request", { p_user: user.id, p_phone: phone });
    if (iErr || !issued || !issued.code) {
      const [status, msg, retry] = requestFailure(String(iErr?.code || ""), String(iErr?.message || ""));
      return json(retry ? { error: msg, retry_after: retry } : { error: msg }, status);
    }
    // Meta AUTHENTICATION template: the code goes in the body AND the copy-code button (_shared/wa-auth-code.mjs).
    // R142: a Meta call that passes its 10 s deadline is answered like Meta refusing it (502, try again later)
    let r: { ok: boolean; status: number };
    try {
      r = await WA.send(String(issued.phone), String(issued.code));
    } catch (e) {
      if (!isTimeout(e)) throw e;
      log.error("phone code send timed out", errTag(e));
      return json({ error: "could not send the WhatsApp message — try again later" }, 502);
    }
    if (!r.ok) { log.error("phone code send failed", r.status); return json({ error: "could not send the WhatsApp message — try again later" }, 502); }
    return json({ sent: true, expires_in: Number(issued.expires_in) || 300, resend_after: Number(issued.resend_after) || 60 });
  } catch (e) {
    if (e instanceof BodyTooLarge) return json({ error: "payload too large" }, 413);
    log.error("send-phone-code error", errTag(e));
    return serverError(e);
  }
});
