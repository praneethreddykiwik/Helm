// razorpay-webhook — verifies the Razorpay signature, settles the quote, and sends the
// confirmation to the client + the studio by email (shared mailer: Resend or SMTP, R154g).
// Set this URL as a webhook in the Razorpay dashboard for the `payment_link.paid`
// (and `payment.captured`) events, with the same secret as RAZORPAY_WEBHOOK_SECRET.
//
// Secrets / env:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
//   RAZORPAY_WEBHOOK_SECRET
//   RESEND_API_KEY, RESEND_FROM          (e.g. "Helm <events@helm.events>" — the ADDRESS is
//                                         used; the display name is the paying studio's name)
//   or SMTP_HOST, SMTP_USER, SMTP_PASS (+ SMTP_PORT, SMTP_FROM) - R154g, the shared mailer. Neither (or no valid
//                                         sender address) -> nothing is sent, notifications.status = 'simulated'.
//   MANAGER_EMAIL                        (OPTIONAL platform-ops copy: carries NO tenant data —
//                                         no client, amount or studio details)
//
// Audit Phase 8:
//   * every supabase-js error is checked → HTTP 500, so Razorpay retries the delivery;
//   * the whole decision is ONE DB transaction (public.razorpay_settle, 0027) under the
//     per-quote money lock: the quote is resolved from the link's provider_ref first
//     (notes.quote_id is only a fallback), the same payment id is applied once, and a
//     payment that cannot settle the quote (already paid, short, superseded link, over
//     the balance) is RECORDED in payment_reconciliation for a refund — never dropped;
//   * emails are per studio: organizations.name / business_email of the quote's org,
//     not a global manager address or hard-coded branding.
//
// 0117 (DORMANT until a studio connects its own Razorpay account):
//   * per-studio webhook URL  .../razorpay-webhook?org=<studio uuid>  is verified with
//     THAT studio's webhook secret (org_razorpay_creds, service role); a payment it signs
//     may only settle a quote of that studio (razorpay_settle_for_org -> 'org_mismatch'
//     is ignored, never settled). Without ?org= the global RAZORPAY_WEBHOOK_SECRET path
//     is unchanged.
//   * payment.failed, payment_link.cancelled, payment_link.expired, refund.processed
//     are recorded idempotently (razorpay_record_event, unique per SIGNED body hash - R32: the
//     x-razorpay-event-id header is not covered by the signature, so it is no longer the key);
//     a cancelled/expired link's open reservation is closed so it is never reused.
//     Refunds are recorded only - the ledger is never rewritten automatically.
// R142: every 500 (Razorpay retries) and the top-level catch also reach Sentry when SENTRY_DSN is set - one event per
//   delivery, function name + error tag only. Logs are JSON lines (_shared/log.ts) with the request id.
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { errTag, escHtml, sentryOnce, UUID_RE } from "../_shared/cors.ts";
import { htmlToText, mailConfig, sendMail } from "../_shared/mailer.ts";   // R154g: Resend or SMTP (R142 deadline inside)
import { logger } from "../_shared/log.ts";
import { quoteCur, symMoney } from "../_shared/money.ts";
import { BodyTooLarge, clientIp, checkLimits, readBodyCapped, WEBHOOK_BODY_LIMIT } from "../_shared/limits.ts";
import { postalAddress, txFooter } from "../_shared/email-compliance.mjs";
import { isMissingRpc } from "../_shared/limits.ts";
import { studioBillingEmail } from "../_shared/billing-email.ts";

const enc = new TextEncoder();
async function hmacHex(secret: string, body: string) {
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(body));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
// constant-time string compare — avoids leaking the signature via response timing
function timingSafeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const EMAIL = /^[^\s@<>"',;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$/;
const L = logger("razorpay-webhook");
// R154g: the display name for a payment mail - the paying studio's (sanitized) name, else "Helm". The sending ADDRESS
// is the configured sender of the shared mailer (RESEND_FROM / SMTP_FROM); there is no fallback sender any more.
function fromName(studio: string) {
  return String(studio || "Helm").replace(/[\r\n<>"\\]/g, " ").replace(/\s+/g, " ").trim().slice(0, 60) || "Helm";
}

// returns the notifications.status to record: sent | failed | simulated (no provider / no valid sender: nothing sent)
// R154g: through the SHARED mailer (_shared/mailer.ts sendMail: Resend when RESEND_API_KEY + RESEND_FROM are set, else
// SMTP) - before, Resend only, so an SMTP-only setup never sent a payment receipt. Plain-text part from the same HTML.
// The payment itself is settled before any mail; a mail problem never changes the 200 answer to Razorpay.
async function sendEmail(to: string, subject: string, html: string, name: string, replyTo?: string): Promise<string> {
  const env = (k: string) => Deno.env.get(k);
  if (!mailConfig(env).provider) return "simulated";   // as before: no provider -> simulated (checked first)
  if (!to || !EMAIL.test(to)) return "failed";
  const r = await sendMail({ to, subject, html, text: htmlToText(html), studio: null, fromName: name,
    replyTo: replyTo && EMAIL.test(replyTo) ? replyTo : null,
    footer: txFooter("payment", { app: env("APP_URL"), address: postalAddress(env) }) }, { env });
  if (r.status === "sent") return "sent";
  if (r.status === "not_configured") return "simulated";
  L.error("mail failed", r.provider || "unknown");
  return "failed";
}

// 0117: events that are RECORDED (idempotently), never settled
export const RECORD_ONLY = ["payment.failed", "payment_link.cancelled", "payment_link.expired", "refund.processed"];
const REF = (re: RegExp, v: unknown) => re.test(String(v || "")) ? String(v) : null;
async function sha256Hex(s: string) {
  const d = await crypto.subtle.digest("SHA-256", enc.encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
// deno-lint-ignore no-explicit-any
async function recordEvent(admin: any, req: Request, raw: string, evt: any, org: string | null): Promise<Response> {
  const type = String(evt.event);
  const log = logger("razorpay-webhook", req);
  // R32 SRV-2: the de-duplication key comes only from the SIGNED body. The x-razorpay-event-id header
  // is not signed, so a replayed body with a new header id used to be recorded again. Razorpay
  // re-sends the identical body on retries, so the body hash is stable per event.
  void req;
  const eventId = "body:" + await sha256Hex(raw);
  const link = evt.payload?.payment_link?.entity || {};
  const pay = evt.payload?.payment?.entity || {};
  const rf = evt.payload?.refund?.entity || {};
  const linkRef = REF(/^plink_[A-Za-z0-9]+$/, link.id);
  const payRef = REF(/^pay_[A-Za-z0-9]+$/, pay.id) || REF(/^pay_[A-Za-z0-9]+$/, rf.payment_id);
  const refundRef = REF(/^rfnd_[A-Za-z0-9]+$/, rf.id);
  const hint = link.notes?.quote_id || pay.notes?.quote_id || rf.notes?.quote_id || null;
  const amount = Number(type === "refund.processed" ? rf.amount : type === "payment.failed" ? pay.amount : link.amount);
  const status = String((type === "refund.processed" ? rf.status : type === "payment.failed" ? pay.status : link.status) || "").slice(0, 40) || null;
  const { data, error: recErr } = await admin.rpc("razorpay_record_event", {
    p_event_id: eventId, p_org: org, p_type: type, p_link_ref: linkRef, p_payment_ref: payRef, p_refund_ref: refundRef,
    p_amount_paise: Number.isFinite(amount) ? Math.round(amount) : null, p_status: status,
    p_quote_hint: hint && UUID_RE.test(String(hint)) ? String(hint) : null,
  });
  if (recErr) {
    // r59 (audit E-01): razorpay_record_event comes with 0117, which production does not have yet. These events are
    // only RECORDED (never settled), so a missing function answers 200 "ignored" - a 500 here made Razorpay retry and
    // then switch the whole webhook off, which would also stop the real payment_link.paid deliveries.
    if (isMissingRpc(recErr)) {
      log.error("razorpay_record_event missing (0117 not applied) - event ignored", undefined, { event: type });
      return new Response(JSON.stringify({ ignored: true }), { status: 200, headers: { "Content-Type": "application/json" } });
    }
    sentryOnce(req).error(recErr); log.error("razorpay_record_event failed", errTag(recErr)); return new Response("error", { status: 500 });
  }
  if (data?.result === "replay") return new Response("already recorded (idempotent)", { status: 200 });
  if (data?.result === "org_mismatch") return new Response("ignored", { status: 200 });
  return new Response("recorded", { status: 200 });
}

const oneLine = (s: unknown) => String(s ?? "").replace(/[\r\n]/g, " ").slice(0, 120);

Deno.serve(async (req) => {
  const log = logger("razorpay-webhook", req);
  const report = sentryOnce(req);   // R142: one Sentry event per delivery at most
  try {
    const wait = await checkLimits([["rzp:ip:" + clientIp(req), 300, 60_000]]);
    if (wait) return new Response("too many requests", { status: 429, headers: { "Retry-After": String(wait) } });
    const raw = await readBodyCapped(req, WEBHOOK_BODY_LIMIT);
    const sig = req.headers.get("x-razorpay-signature") || "";
    // 0117: ?org=<uuid> -> that studio's own webhook secret; otherwise the global one
    const orgParam = new URL(req.url).searchParams.get("org");
    if (orgParam !== null && !UUID_RE.test(orgParam)) return new Response("invalid signature", { status: 401 });
    let secret = "";
    let admin: any = null;
    const db = () => admin ||= createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    if (orgParam) {
      // R167: a bad/unknown ?org (or a prod where org_razorpay_creds is not yet applied) must fail
      // CLOSED as a signature failure (401), never a 500. Before, any lookup error returned 500
      // BEFORE the signature check, so an unsigned stranger could flood 500s / Sentry with ?org=<uuid>.
      // We still log the error for real diagnosis; Razorpay retries a 401 the same as a 500.
      const { data: cr, error: cErr } = await db().rpc("org_razorpay_creds", { p_org: orgParam });
      if (cErr) { report.error(cErr); log.error("org_razorpay_creds failed", errTag(cErr)); secret = ""; }
      else secret = typeof cr?.webhook_secret === "string" ? cr.webhook_secret : "";
    } else {
      secret = Deno.env.get("RAZORPAY_WEBHOOK_SECRET") || "";
    }
    if (!secret || !timingSafeEqual(await hmacHex(secret, raw), sig)) return new Response("invalid signature", { status: 401 });

    let evt: any;
    try { evt = JSON.parse(raw); } catch (_) { return new Response("bad payload", { status: 200 }); }
    const type = evt?.event;
    if (RECORD_ONLY.includes(type)) return await recordEvent(db(), req, raw, evt, orgParam);
    if (!["payment_link.paid", "payment.captured"].includes(type)) return new Response("ignored", { status: 200 });

    const linkEnt = evt.payload?.payment_link?.entity || {};
    const payEnt = evt.payload?.payment?.entity || {};
    const linkId = /^plink_[A-Za-z0-9]+$/.test(String(linkEnt.id || "")) ? String(linkEnt.id) : null;
    const payId = /^pay_[A-Za-z0-9]+$/.test(String(payEnt.id || "")) ? String(payEnt.id) : null;
    const noteQuote = linkEnt.notes?.quote_id || payEnt.notes?.quote_id || null;
    // a malformed id would make the RPC throw → 500 → endless Razorpay retries
    const quoteHint = noteQuote && UUID_RE.test(String(noteQuote)) ? String(noteQuote) : null;
    if (!linkId && !quoteHint) return new Response("no quote", { status: 200 });
    // r31: Helm makes payment links in INR only (create-payment-link). A paid event in any other currency is never
    // settled automatically: the amount is left blank, so razorpay_settle files it under payment reconciliation
    // (amount_mismatch) for the studio to check by hand - money is never dropped, never counted at the wrong value.
    const payCur = String(payEnt.currency || linkEnt.currency || "INR").trim().toUpperCase();
    const paidPaise = payCur === "INR" ? Number(linkEnt.amount_paid ?? payEnt.amount ?? NaN) : NaN;
    if (payCur !== "INR") log.error("paid event not in INR - sent to reconciliation", undefined, { currency: oneLine(payCur).slice(0, 8) });
    // r31: razorpay_settle de-duplicates on the payment id. An event WITHOUT one can't be de-duplicated, so a
    // re-sent copy would file another reconciliation row and e-mail the studio again: only a fresh one is used.
    if (!payId) {
      const maxAge = Math.max(60, Number(Deno.env.get("RAZORPAY_EVENT_MAX_AGE_SEC")) || 86400);
      const created = Number(evt?.created_at), now = Math.floor(Date.now() / 1000);
      if (!Number.isFinite(created) || created < now - maxAge || created > now + 300) {
        log.error("paid event without a payment id and not fresh - ignored", undefined, { event: type });
        return new Response("stale event", { status: 200 });
      }
    }

    admin = db();
    const settleArgs = {
      p_quote: quoteHint, p_link_ref: linkId, p_payment_ref: payId,
      p_paid_paise: Number.isFinite(paidPaise) ? Math.round(paidPaise) : null, p_event: type,
    };
    let out: any = null, sErr: any = null;
    if (orgParam) {
      const { data: oOut, error: oErr } = await admin.rpc("razorpay_settle_for_org", { p_org: orgParam, ...settleArgs });
      out = oOut; sErr = oErr;
    } else {
      const { data: gOut, error: gErr } = await admin.rpc("razorpay_settle", settleArgs);
      out = gOut; sErr = gErr;
    }
    if (sErr || !out) {
      report.error(sErr);
      log.error("razorpay_settle failed", errTag(sErr));
      return new Response("error", { status: 500 });                    // Razorpay retries
    }
    if (out.result === "org_mismatch") { log.error("payment belongs to another studio - ignored", undefined, { event: type }); return new Response("ignored", { status: 200 }); }
    if (out.result === "unmatched") { log.error("payment matched no quote", undefined, { event: type }); return new Response("no quote", { status: 200 }); }
    // IDEMPOTENCY: a replayed delivery was already recorded by razorpay_settle (the same payment id is applied
    // exactly once), so the payment is NEVER re-recorded here. Normally there is nothing more to do. BUT if the
    // FIRST delivery recorded the payment and then failed with a 500 (a quote / studio / billing-email lookup error,
    // or a crash) BEFORE the receipt e-mails were sent, this used to return 200 and the client + studio receipt was
    // lost for good. R168: on a replay we (re)send the receipt ONLY when no receipt notification for THIS exact
    // payment exists yet - an idempotent "emails_sent" guard keyed on the payment ref - so a genuine duplicate never
    // re-mails and nothing is re-recorded or double-charged.
    let resendResult: "settled" | "reconcile" | null = null;
    if (out.result === "replay") {
      const quoteId = String(out.quote_id || "");
      // a replay always carries the matched quote + payment id (settle returns 'replay' only when the payment ref
      // matched an existing row). Without them we cannot tie a resend to this payment, so behave exactly as before.
      if (!UUID_RE.test(quoteId) || !payId) return new Response("already recorded (idempotent)", { status: 200 });
      const { data: already, error: nLookErr } = await admin.from("notifications").select("id")
        .eq("quote_id", quoteId).in("kind", ["payment_receipt", "payment_reconcile"]).eq("detail->>payment_ref", payId).limit(1);
      if (nLookErr) { report.error(nLookErr); log.error("receipt lookup failed", errTag(nLookErr)); return new Response("error", { status: 500 }); }
      if (Array.isArray(already) && already.length) return new Response("already recorded (idempotent)", { status: 200 });
      // the receipt never went out: find whether the first delivery SETTLED or RECONCILED this payment, then resend that mail
      const { data: paidRow, error: pLookErr } = await admin.from("quote_payments").select("id")
        .eq("quote_id", quoteId).eq("provider", "razorpay").eq("provider_payment_ref", payId).eq("status", "paid").limit(1);
      if (pLookErr) { report.error(pLookErr); log.error("payment lookup failed", errTag(pLookErr)); return new Response("error", { status: 500 }); }
      if (Array.isArray(paidRow) && paidRow.length) resendResult = "settled";
      else {
        const { data: recRow, error: rLookErr } = await admin.from("payment_reconciliation").select("id")
          .eq("quote_id", quoteId).eq("provider", "razorpay").eq("provider_payment_ref", payId).limit(1);
        if (rLookErr) { report.error(rLookErr); log.error("reconciliation lookup failed", errTag(rLookErr)); return new Response("error", { status: 500 }); }
        resendResult = (Array.isArray(recRow) && recRow.length) ? "reconcile" : null;
      }
      // recorded as neither paid nor reconciled (should not happen) -> nothing to resend, plain idempotent 200
      if (!resendResult) return new Response("already recorded (idempotent)", { status: 200 });
    }
    // which e-mail to (re)send: a resend uses the outcome we just looked up, a first delivery uses settle's result
    const effResult = resendResult ?? out.result;

    // per-studio details for the emails
    const { data: q, error: qErr } = await admin.from("quotes").select("id, code, title, client, pricing, org_id, currency, tax_snapshot").eq("id", out.quote_id).maybeSingle();
    if (qErr) { report.error(qErr); log.error("quote load failed", errTag(qErr)); return new Response("error", { status: 500 }); }
    if (!q) return new Response("ok", { status: 200 });
    const { data: org, error: oErr } = await admin.from("organizations").select("name").eq("id", q.org_id).maybeSingle();
    if (oErr) { report.error(oErr); log.error("studio load failed", errTag(oErr)); return new Response("error", { status: 500 }); }
    const studio = String(org?.name || "Your event studio");
    // r59 (audit E-03): the studio e-mail only once confirmed, else the studio owner's login e-mail
    const billTo = await studioBillingEmail(admin, String(q.org_id));
    if (billTo === null) { report.fail("billing_email_lookup"); log.error("studio e-mail lookup failed"); return new Response("error", { status: 500 }); }
    const studioEmail = billTo;
    const from = fromName(studio);
    const subjCode = oneLine(q.code);

    if (effResult === "reconcile") {
      // money arrived that could not settle the quote: tell the studio (refund / match by hand)
      const html = `<h2>Payment needs your attention — ${escHtml(q.code)}</h2><p>A Razorpay payment for <b>${escHtml(q.title || q.code)}</b> could not be applied automatically (${escHtml(String(out.reason ?? "please check"))}). It is listed under payment reconciliation; refund or match it in Razorpay.</p>`;
      const st = await sendEmail(studioEmail, `Payment needs attention — ${subjCode}`, html, fromName("Helm"));
      const { error: nErr } = await admin.from("notifications").insert(
        { quote_id: q.id, channel: "email", recipient: studioEmail || null, kind: "payment_reconcile", status: st, detail: payId ? { payment_ref: payId } : {} });
      if (nErr) log.error("notification log failed", errTag(nErr));
      return new Response("recorded for reconciliation", { status: 200 });
    }

    // settled → confirmations (title/code are staff-entered — escaped)
    // India audit: say what was PAID (this payment + ledger total) and the balance - never the quote total as if paid in full
    const grand = Number(out.invoice_total ?? q.pricing?.total ?? 0);
    const { data: pays, error: paysErr } = await admin.from("quote_payments").select("amount").eq("quote_id", q.id).eq("status", "paid");
    if (paysErr) log.error("payments load failed", errTag(paysErr));   // email still goes, using this payment only
    const paidSum = (pays || []).reduce((a: number, r: { amount: unknown }) => a + (Number(r.amount) || 0), 0);
    const thisPay = Number.isFinite(paidPaise) ? Math.round(paidPaise) / 100 : paidSum;
    // R307 (0486): settle answers what is still owed (approved changes and TDS counted); a resend falls back to the sum above
    const owed = out.balance == null ? NaN : Number(out.balance);
    const bal = Number.isFinite(owed) ? Math.max(0, owed) : Math.max(0, grand - paidSum);
    const amt = symMoney(thisPay, quoteCur(q)), totalTxt = symMoney(grand, quoteCur(q));   // 0092: the quote's own currency
    const html = `<h2>Payment received — ${escHtml(q.code)}</h2><p>Your booking for <b>${escHtml(q.title || q.code)}</b> is confirmed.</p><p>Amount received: <b>${amt}</b></p>`
      + (bal > 0.5 ? `<p>Quote total: ${totalTxt} · Balance due: <b>${symMoney(bal, quoteCur(q))}</b></p>` : `<p>Your event is now paid in full (${totalTxt}).</p>`)
      + `<p>Thank you — ${escHtml(studio)}.</p>`;
    const clientEmail = String(q.client?.email || "");
    const clientStatus = await sendEmail(clientEmail, `Payment received — ${subjCode}`, html, from, studioEmail);
    // studio copy: the studio admin may have switched the automatic "payment received"
    // e-mail off (0036 notification_prefs). Fail-open: if the check errors, send as before.
    const { data: studioOn, error: pErr } = await admin.rpc("notify_allowed", { p_org: q.org_id, p_role: "*", p_type: "advance_paid", p_channel: "email" });
    if (pErr) log.error("notification prefs check failed", errTag(pErr));
    const studioStatus = (pErr || studioOn !== false)
      ? await sendEmail(studioEmail, `Event confirmed (paid) — ${subjCode}`, html, from)
      : "suppressed";
    const { error: nErr } = await admin.from("notifications").insert([
      { quote_id: q.id, channel: "email", recipient: clientEmail || null, kind: "payment_receipt", status: clientStatus, detail: payId ? { payment_ref: payId } : {} },
      { quote_id: q.id, channel: "email", recipient: studioEmail || null, kind: "payment_receipt", status: studioStatus, detail: payId ? { payment_ref: payId } : {} },
    ]);
    if (nErr) log.error("notification log failed", errTag(nErr));

    // optional platform-ops copy: no tenant data at all
    const ops = Deno.env.get("MANAGER_EMAIL") || "";
    if (ops) await sendEmail(ops, "Helm: a Razorpay payment was settled", "<p>A payment-link payment was settled. Details are in the studio's own account.</p>", fromName("Helm"));
    return new Response("ok", { status: 200 });
  } catch (e) {
    if (e instanceof BodyTooLarge) return new Response("payload too large", { status: 413 });
    log.error("webhook error", errTag(e));
    report.error(e);
    return new Response("error", { status: 500 });
  }
});
