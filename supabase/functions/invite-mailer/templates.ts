// invite-mailer template (migration 0131; 2026-10 redesign). Uses the shared Helm layout
// (_shared/email-layout.mjs: light-only green layout (R207), hosted logo PNG). No tracking. Every user-entered value (inviter, studio) is cleaned + HTML-escaped. The Join link
// is built here from APP_URL + a hex-only token - nothing else in the e-mail comes from the DB.

import { layout, h1, para, strong, button, fallback, note, C } from "../_shared/email-layout.mjs";

export const SUPPORT = "notifications@helm.events";

export const ROLE_LABELS: Record<string, string> = {
  admin: "Admin", manager: "Event manager", planner: "Planner", sales: "Sales",
  supervisor: "Supervisor", quality: "Quality engineer",
  operations: "Operations", crew: "Crew", worker: "Worker",
};

export const esc = (s: unknown) =>
  String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

// trim + strip control chars + collapse whitespace + cap length (names are user-entered)
export const clean = (s: unknown, max = 80) =>
  String(s ?? "").replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, max);

// R305: an invitation goes to an address somebody only typed in, so a studio / person "name" that is really a web address is
// not repeated. Narrow on purpose (known endings): "St.Mary Events" and "J.K.Events" stay as they are.
const LINKY = /:\/\/|www\.|[a-z0-9-]\.(?:com|net|org|info|biz|xyz|online|site|store|shop|app|dev|live|link|click|top|pro|club|vip|co|io|in|me|uk|us|ae|sg|ru|cn|tk|ml|ga|cf|gq|ly|cc|tv)(?![a-z0-9])/i;
export const safeName = (v: unknown, fallback: string, max = 80): string => { const n = clean(v, max); return n && !LINKY.test(n) ? n : fallback; };

// subject lines must not carry CR/LF or angle brackets
const subj = (s: string) => s.replace(/[\r\n<>]/g, " ");

export const TOKEN_RE = /^[0-9a-f]{16,128}$/i;

export function appUrl(): string {
  const v = (Deno.env.get("APP_URL") || "https://www.helm.events").trim().replace(/\/+$/, "");
  try { const u = new URL(v); if (u.protocol === "https:") return u.origin; } catch (_) { /* fall through */ }
  return "https://www.helm.events";
}

// R32 AUTH-1: `key` = the invitation's mail key (hex, one per invitation - mintMailKey). It rides ONLY in the
// e-mailed link (&k=), so opening the e-mail - not holding the token the studio can copy - is what lets
// invite-signup make the login already confirmed.
export const MAIL_KEY_RE = /^[0-9a-f]{32,128}$/;
export function joinLink(token: string, key?: string): string | null {
  if (!TOKEN_RE.test(token)) return null;
  const k = key && MAIL_KEY_RE.test(key) ? `&k=${key}` : "";
  return `${appUrl()}/login?invite=${encodeURIComponent(token)}${k}`;
}
export async function sha256Hex(s: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
// E2E-1226 EDGE-02: the mail key is DERIVED from the invitation token with a server-only secret
// (HMAC-SHA256, cut to 24 bytes = 48 hex, the same shape as before). Every e-mail for the SAME invitation
// carries the SAME key, so a re-send - the signed-out "e-mail me my invitation" (invite-signup
// { email_send }) or the studio's Resend - no longer replaces the key in an earlier invitation e-mail.
// Different invitations still get different keys, and the studio (which can copy the token) cannot work
// the key out without the secret. Secret: HELM_INVITE_MAIL_KEY_SECRET if set (32+ characters), else the
// function's own SUPABASE_SERVICE_ROLE_KEY (always present on Supabase). No usable secret -> a random key
// per e-mail, exactly as before (an older e-mail's key then stops working; never a weaker key).
const MAIL_KEY_LABEL = "helm-invite-mail-key:v1:";
function mailKeySecret(): string {
  let own = "", srk = "";
  try { own = (Deno.env.get("HELM_INVITE_MAIL_KEY_SECRET") || "").trim(); srk = (Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "").trim(); } catch (_) { /* no env access */ }
  if (own.length >= 32) return own;
  return srk.length >= 32 ? srk : "";
}
export async function deriveMailKey(token: string, secret = mailKeySecret()): Promise<string> {
  if (!TOKEN_RE.test(token) || secret.length < 32) return "";
  const enc = new TextEncoder();
  const k = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", k, enc.encode(MAIL_KEY_LABEL + token.toLowerCase())));
  return [...mac.slice(0, 24)].map((x) => x.toString(16).padStart(2, "0")).join("");
}
// the mail key for an invitation e-mail: the e-mail gets the key, the database only its SHA-256
// (invite_mail_key_set, 0282, service role). "" = not stored (0282 not applied / error) - the e-mail then
// goes out without &k= and invite-signup answers { fallback: true } (normal confirm-by-e-mail sign-up).
// deno-lint-ignore no-explicit-any
export async function mintMailKey(admin: any, token: string): Promise<string> {
  try {
    if (!TOKEN_RE.test(token)) return "";
    let key = await deriveMailKey(token);
    if (!key) key = [...crypto.getRandomValues(new Uint8Array(24))].map((x) => x.toString(16).padStart(2, "0")).join("");
    const { data, error } = await admin.rpc("invite_mail_key_set", { p_token: token, p_hash: await sha256Hex(key) });
    return !error && data === true ? key : "";
  } catch (_) { return ""; }
}

function fmtDate(iso: unknown): string {
  const d = new Date(String(iso ?? ""));
  if (isNaN(d.getTime())) return "";
  return d.toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
}

export type Mail = { subject: string; html: string; text: string };

export function roleLabel(role: unknown): string {
  const k = String(role ?? "");
  return ROLE_LABELS[k] || clean(k, 40) || "a team member";
}

// 0205: the SAME invitation for every invitee (brand-new address, existing account, re-invite):
// "Join <Studio> on Helm" - "<Inviter> invited you as <Role>" - [Accept invitation] -> /login?invite=<token>.
// The Supabase Auth fallback templates (docs/ops/email-templates invite-user + magic-link) use the same words.
export function inviteEmail(opts: { token: unknown; inviter?: unknown; studio?: unknown; role?: unknown; expires_at?: unknown; key?: string }): Mail | null {
  const link = joinLink(String(opts.token ?? ""), opts.key);
  if (!link) return null;
  const studio = safeName(opts.studio, "your studio");
  const inviter = safeName(opts.inviter, "Your studio admin", 60);
  const role = roleLabel(opts.role);
  const expires = fmtDate(opts.expires_at);
  const headline = `Join ${studio} on Helm`;
  const line = `${inviter} invited you as ${role}`;
  const site = appUrl();

  // layout() escapes title + preheader itself
  const title = `Join ${studio} on Helm`, pre = `${line}.`;
  const html = layout(title, pre,
    h1(esc(headline)) +
    para(`${strong(esc(inviter))} invited you as ${strong(esc(role))}. Accept below with this e-mail address: you choose your password (or sign in, if you already use Helm) and land straight in ${strong(esc(studio))}.`) +
    button(esc(link), "Accept invitation") +
    (expires ? para(`This invitation expires on ${strong(esc(expires))}. After that, ask ${esc(inviter)} for a new one.`, "0 0 16px") : "") +
    fallback(esc(link)) +
    note(`Didn't expect this? You can ignore this e-mail - nothing happens unless you click the link. Helm will never ask for your password by e-mail. Questions: <a href="mailto:${SUPPORT}" class="lnk" style="color:${C.brand};">${SUPPORT}</a>.`),
    { site: esc(site) });

  const text = [
    headline,
    "",
    `${line}. Open this link to accept with this e-mail address - you choose your password (or sign in, if you already use Helm) and land straight in ${studio}:`,
    "",
    link,
    "",
    expires ? `This invitation expires on ${expires}.` : "",
    "Didn't expect this? Ignore this e-mail - nothing happens unless you open the link.",
    `Questions? ${SUPPORT}`,
    "",
    "--",
    "Helm Events · helm.events",
  ].join("\n");

  return { subject: subj(headline), html, text };
}

// 0205 (invite-signup "Email me a new link"): the invitation already made a login with no password and
// its one-time link is gone. `link` is the Supabase sign-in link (generateLink) that lands on
// /login?invite=<token> signed in → "Set your password" → the studio. Same look as the invitation.
export function newLinkEmail(opts: { link: unknown; studio?: unknown; inviter?: unknown; role?: unknown }): Mail | null {
  const link = String(opts.link ?? "");
  let ok = false; try { const u = new URL(link); ok = u.protocol === "https:"; } catch (_) { ok = false; }
  if (!ok || link.length > 4000) return null;
  const studio = safeName(opts.studio, "your studio");
  const inviter = safeName(opts.inviter, "Your studio admin", 60);
  const role = roleLabel(opts.role);
  const headline = `Join ${studio} on Helm`;
  const html = layout(headline, "Your new link to set your password.",
    h1(esc(headline)) +
    para(`${strong(esc(inviter))} invited you as ${strong(esc(role))}. Here is the new link you asked for: open it in the same browser, choose your password and you land straight in ${strong(esc(studio))}.`) +
    button(esc(link), "Set my password") +
    para("This link works once, within 24 hours.", "0 0 16px") +
    fallback(esc(link)) +
    note(`Didn't ask for this? Ignore this e-mail - nothing happens unless you open the link. Helm will never ask for your password by e-mail. Questions: <a href="mailto:${SUPPORT}" class="lnk" style="color:${C.brand};">${SUPPORT}</a>.`),
    { site: esc(appUrl()) });
  const text = [headline, "", `${inviter} invited you as ${role}. Open this new link in the same browser to choose your password and join ${studio}:`, "", link, "",
    "This link works once, within 24 hours.", "Didn't ask for this? Ignore this e-mail.", `Questions? ${SUPPORT}`, "", "--", "Helm Events · helm.events"].join("\n");
  return { subject: subj(headline), html, text };
}
