// _shared/studio-mail.ts - R304 (0477): a studio's CLIENT e-mails from the studio's own Gmail / Google Workspace mailbox.
//
// Used only for mail to the studio's clients and vendors. Helm's own mail (sign-in codes, team invitations, staff tasks,
// billing, trial, security) never goes through a studio mailbox.
//
// How a send goes (mailer.ts sendMail, opts.own):
//   accepted by Gmail            -> "sent"
//   surely NOT sent              -> "refused": the same message goes out from Helm's address, so nothing is lost
//   no answer to the send itself -> "unknown": never sent twice from two addresses; a queued row is tried again later
// Google refused the key (removed, expired, password change ...) -> the mailbox is marked "error", the page says so and the
// person who connected it gets ONE e-mail. A sending limit -> Helm's address for an hour.
//
// The key (refresh token, permission gmail.send ONLY - Helm can't read a mailbox) comes from the Vault through
// studio_mail_creds (service role), goes only to oauth2.googleapis.com and is never logged or returned. Logs carry a fixed
// reason word and an HTTP status, never an address.
// Secrets: GOOGLE_MAIL_CLIENT_ID, GOOGLE_MAIL_CLIENT_SECRET (a Google Cloud project of its own, not the sign-in one).
// Not set = this file does nothing and makes no database call.
import { buildMessage } from "./smtp.ts";
import { sendMail } from "./mailer.ts";   // only for the "please reconnect" e-mail, always from Helm's address (mailer.ts imports types from here, nothing else)
import { postalAddress, txFooter } from "./email-compliance.mjs";
import { fetchWithTimeout } from "./http.ts";
import { errTag } from "./cors.ts";
import { logger } from "./log.ts";
const log = logger("studio-mail");

type EnvGet = (k: string) => string | undefined;
const envOf: EnvGet = (k) => Deno.env.get(k);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const GMAIL_SCOPE = "https://www.googleapis.com/auth/gmail.send";
export const TOKEN_URL = "https://oauth2.googleapis.com/token";
export const REVOKE_URL = "https://oauth2.googleapis.com/revoke";
export const SEND_URL = "https://gmail.googleapis.com/gmail/v1/users/me/messages/send";

export type OwnResult = "sent" | "refused" | "unknown";
export type RawOut = { from: string; to: string; subject: string; text: string; html?: string; replyTo?: string; headers?: Record<string, string> };
export type OwnSender = { email: string; name: string; send: (mail: RawOut) => Promise<OwnResult> };

export function googleMail(env: EnvGet = envOf): { id: string; secret: string } | null {
  const id = String(env("GOOGLE_MAIL_CLIENT_ID") || "").trim(), secret = String(env("GOOGLE_MAIL_CLIENT_SECRET") || "").trim();
  return /^[A-Za-z0-9._-]{10,200}\.apps\.googleusercontent\.com$/.test(id) && secret.length >= 10 ? { id, secret } : null;
}

export function b64url(bytes: Uint8Array): string {
  let s = ""; for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// what Google's answer to a token request means. broken = the studio has to connect again
export function tokenFailure(status: number, body: unknown): { broken: boolean; why: string } {
  const e = String((body as { error?: unknown })?.error ?? "");
  if (e === "invalid_grant") return { broken: true, why: "access_removed" };
  if (e === "invalid_client" || e === "unauthorized_client") return { broken: false, why: "helm_setup" };
  return { broken: false, why: status >= 500 ? "google_down" : "token_refused" };
}

// what Gmail's answer to a send means
export function sendFailure(status: number, body: unknown): { kind: "broken" | "wait" | "refused"; why: string } {
  const err = (body as { error?: { status?: unknown; errors?: { reason?: unknown }[]; details?: { reason?: unknown }[] } })?.error || {};
  const words = [String(err.status ?? ""), ...(Array.isArray(err.errors) ? err.errors : []).map((x) => String(x?.reason ?? "")),
    ...(Array.isArray(err.details) ? err.details : []).map((x) => String(x?.reason ?? ""))].join(" ");
  if (status === 429 || /rateLimitExceeded|RateLimitExceeded|dailyLimitExceeded|quotaExceeded|RESOURCE_EXHAUSTED/.test(words)) return { kind: "wait", why: "sending_limit" };
  if (/insufficientPermissions|ACCESS_TOKEN_SCOPE_INSUFFICIENT/.test(words)) return { kind: "broken", why: "permission" };
  if (/domainPolicy/.test(words)) return { kind: "broken", why: "domain_policy" };
  if (status === 400 && /failedPrecondition|FAILED_PRECONDITION/.test(words)) return { kind: "broken", why: "no_mailbox" };
  if (status === 403 && /accessNotConfigured|SERVICE_DISABLED/.test(words)) return { kind: "refused", why: "helm_setup" };
  return { kind: "refused", why: status >= 500 ? "google_down" : "refused" };
}

// deno-lint-ignore no-explicit-any
type Admin = any;
type Creds = { org_id: string; email: string; name: string; connected_at: string; token: string };
export type OnBroken = (info: { to: string; email: string; why: string }) => Promise<void>;

// One per run / request. of(org) -> the studio's sender, or null (not connected, paused, trial, not set up): use Helm's address.
export function studioMailer(admin: Admin, opts: { env?: EnvGet; onBroken?: OnBroken; fetcher?: typeof fetchWithTimeout } = {}) {
  const env = opts.env || envOf, g = googleMail(env), call = opts.fetcher || fetchWithTimeout;
  const senders = new Map<string, OwnSender | null>();
  const tell: OnBroken = opts.onBroken || (async (x) => {
    const app = String(env("APP_URL") || "https://www.helm.events"), m = brokenNotice(x.email, app);
    await sendMail({ to: x.to, subject: m.subject, text: m.text, studio: null, footer: txFooter("security", { app, address: postalAddress(env) }) }, { env, prefer: "smtp" });
  });
  let orgs: Promise<Set<string>> | null = null;

  const connected = (): Promise<Set<string>> => {
    if (!orgs) {
      orgs = (async () => {
        try { const { data, error } = await admin.rpc("studio_mail_orgs", {}); return new Set<string>(!error && Array.isArray(data) ? data.map(String) : []); }
        catch (_) { return new Set<string>(); }
      })();
    }
    return orgs;
  };
  const mark = async (c: Creds, result: string, why?: string) => {
    try {
      const { data, error } = await admin.rpc("studio_mail_mark", { p_org: c.org_id, p_connected_at: c.connected_at, p_result: result, p_error: why ?? null });
      if (error) { log.error("mark failed", errTag(error)); return; }
      if (result === "broken" && data?.notify === true && data.to) {
        try { await tell({ to: String(data.to), email: String(data.email || c.email), why: why || "other" }); } catch (e) { log.error("notice failed", errTag(e)); }
      }
    } catch (e) { log.error("mark failed", errTag(e)); }
  };

  const make = (c: Creds): OwnSender => {
    let access: string | null = null, off = false;
    const stop = async (kind: "broken" | "wait" | "refused", why: string, status: number) => {
      log.error("studio mailbox not used", status, { why });
      if (kind !== "refused") { off = true; await mark(c, kind, why); }
      return "refused" as const;
    };
    const token = async (): Promise<string | null> => {
      if (access) return access;
      const r = await call(TOKEN_URL, { method: "POST", redirect: "error", headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ client_id: g!.id, client_secret: g!.secret, refresh_token: c.token, grant_type: "refresh_token" }).toString() });
      const body = await r.json().catch(() => null);
      const at = String(body?.access_token || "");
      if (r.status === 200 && at) return (access = at);
      const f = tokenFailure(r.status, body);
      await stop(f.broken ? "broken" : "refused", f.why, r.status);
      return null;
    };
    return { email: c.email, name: c.name,
      send: async (mail) => {
        if (off) return "refused";
        let at: string | null;
        try { at = await token(); } catch (e) { log.error("google token", errTag(e)); return "refused"; }   // nothing was sent yet
        if (!at) return "refused";
        let r: Response;
        try {
          r = await call(SEND_URL, { method: "POST", redirect: "error", headers: { "Authorization": "Bearer " + at, "Content-Type": "application/json" },
            body: JSON.stringify({ raw: b64url(new TextEncoder().encode(buildMessage(mail))) }) });
        } catch (e) { log.error("gmail gave no answer", errTag(e)); return "unknown"; }
        const body = await r.json().catch(() => null);
        if (r.status >= 200 && r.status < 300) { await mark(c, "ok"); return "sent"; }
        const f = sendFailure(r.status, body);
        return await stop(f.kind, f.why, r.status);
      } };
  };

  return {
    enabled: !!g,
    async of(org: string | null | undefined): Promise<OwnSender | null> {
      const id = String(org || "").toLowerCase();
      if (!g || !admin || !UUID.test(id)) return null;
      if (senders.has(id)) return senders.get(id)!;
      let s: OwnSender | null = null;
      try {
        if ((await connected()).has(id)) {
          const { data, error } = await admin.rpc("studio_mail_creds", { p_org: id });
          if (!error && data && data.email && data.token) s = make({ ...data, name: String(data.name || "") } as Creds);
        }
      } catch (e) { log.error("mailbox lookup", errTag(e)); s = null; }
      senders.set(id, s);
      return s;
    },
    // the studio of a queued row (a lane of reply-to.mjs LANE_TABLES). No studio has a mailbox -> no row is read
    async ofRow(table: string | undefined, rowId: string): Promise<OwnSender | null> {
      if (!g || !admin || !table || !UUID.test(String(rowId || "")) || !(await connected()).size) return null;
      try { const { data, error } = await admin.from(table).select("org_id").eq("id", rowId).maybeSingle(); return error ? null : await this.of(data?.org_id); }
      catch (_) { return null; }
    },
  };
}

// the one e-mail to the person who connected the mailbox (sent by Helm, from Helm's address)
export function brokenNotice(email: string, appUrl: string): { subject: string; text: string } {
  return { subject: "Please connect your Gmail to Helm again",
    text: "Hi,\n\nHelm can no longer send e-mails from " + email + ". This usually happens after a password change, or when access was removed in the Google account.\n\n" +
      "Your client e-mails keep going out. Until you reconnect, they come from Helm's own address and replies still go to your studio.\n\n" +
      "To fix it, open Integrations and press Connect Gmail:\n" + appUrl.replace(/\/+$/, "") + "/integrations\n" };
}
