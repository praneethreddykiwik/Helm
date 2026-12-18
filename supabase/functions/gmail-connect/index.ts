// gmail-connect - R304 (0477): "Connect Gmail" on the Integrations page. A studio ADMIN lets Helm send the studio's client
// e-mails from the studio's own Gmail / Google Workspace mailbox. Deploy WITH the JWT check (config.toml verify_jwt = true).
//
// Request: { action: "status" | "start" | "finish" | "disconnect", state?, code? }
//   status      { available } - are Google's two secrets set (nothing else is told)
//   start       { state } from studio_mail_begin() (the page asks the database first: admin + fresh two-step code, no trial)
//               -> { url }: Google's permission page. Permissions: e-mail address + SEND only. PKCE; the verifier stays here.
//   finish      { state, code } from Google's return address (<site>/integrations). The ticket is used up, the code is swapped
//               for the key with the verifier, "send" must really have been allowed, the key goes into the Vault.
//   disconnect  gives the key back to Google (revoke), then studio_mail_disconnect() removes it from the Vault.
// Every action is the signed-in admin of the studio (studio_mail_org, asked AS the caller); a ticket works only for the person
// and the studio that asked for it, once, for 10 minutes. The key, the code and the verifier are never logged or returned.
// Secrets: GOOGLE_MAIL_CLIENT_ID, GOOGLE_MAIL_CLIENT_SECRET.
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { bearer, errTag, isAllowedOrigin, responders } from "../_shared/cors.ts";
import { BodyTooLarge, clientIp, checkLimits, readJsonCapped, tooMany } from "../_shared/limits.ts";
import { fetchWithTimeout, isTimeout } from "../_shared/http.ts";
import { b64url, GMAIL_SCOPE, googleMail, REVOKE_URL, TOKEN_URL } from "../_shared/studio-mail.ts";
import { logger } from "../_shared/log.ts";

const env = (k: string) => Deno.env.get(k);
const STATE = /^[0-9a-f]{64}$/;
const CODE = /^[A-Za-z0-9/_.~-]{10,1024}$/;
const missing = (e: unknown) => /PGRST202|42883/.test(String((e as { code?: string })?.code || ""));

// Google sends the person back to the page they came from: one of Helm's own sites, always /integrations
export function redirectUri(req: Request, e: (k: string) => string | undefined = env): string {
  const o = req.headers.get("origin");
  if (isAllowedOrigin(o)) return o + "/integrations";
  const app = String(e("APP_ORIGIN") || e("APP_URL") || "").trim().replace(/\/+$/, "");
  return (/^https:\/\/[^\s/]+$/.test(app) ? app : "https://www.helm.events") + "/integrations";
}
export function authUrl(clientId: string, redirect: string, state: string, challenge: string): string {
  const u = new URL("https://accounts.google.com/o/oauth2/v2/auth");
  u.search = new URLSearchParams({ client_id: clientId, redirect_uri: redirect, response_type: "code", scope: "openid email " + GMAIL_SCOPE,
    access_type: "offline", prompt: "consent select_account", include_granted_scopes: "false", state, code_challenge: challenge, code_challenge_method: "S256" }).toString();
  return u.toString();
}
// the address in Google's id_token (it came straight from Google over TLS in answer to our own request; issuer, audience and
// "verified" are still checked). "" = not usable
export function idEmail(idToken: unknown, clientId: string): string {
  try {
    const p = String(idToken || "").split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    const c = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(p + "=".repeat((4 - p.length % 4) % 4)), (x) => x.charCodeAt(0))));
    const ok = c.aud === clientId && (c.iss === "https://accounts.google.com" || c.iss === "accounts.google.com") && c.email_verified === true;
    return ok ? String(c.email || "") : "";
  } catch (_) { return ""; }
}

Deno.serve(async (req) => {
  const { cors, json, serverError } = responders(req);
  const log = logger("gmail-connect", req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  try {
    const ipWait = await checkLimits([["gmailc:ip:" + clientIp(req), 40, 60_000]]);
    if (ipWait) return tooMany(json, ipWait);
    const body = await readJsonCapped(req);
    const url = env("SUPABASE_URL")!, anonKey = env("SUPABASE_ANON_KEY") || "", svc = env("SUPABASE_SERVICE_ROLE_KEY") || "";
    const jwt = bearer(req);
    if (!jwt || !anonKey || jwt === anonKey) return json({ error: "sign in as the studio admin" }, 401);
    const asCaller = createClient(url, anonKey, { global: { headers: { Authorization: "Bearer " + jwt } }, auth: { persistSession: false, autoRefreshToken: false } });
    const { data: { user } } = await asCaller.auth.getUser(jwt);
    if (!user) return json({ error: "sign in as the studio admin" }, 401);
    const g = googleMail(env), action = String(body.action || "");
    if (action === "status") return json({ available: !!g });
    if (!["start", "finish", "disconnect"].includes(action)) return json({ error: "unknown action" }, 400);
    const wait = await checkLimits([["gmailc:user:" + user.id, 20, 600_000]]);
    if (wait) return tooMany(json, wait);

    const { data: orgId, error: oErr } = await asCaller.rpc("studio_mail_org", {});
    if (oErr || !orgId) return missing(oErr) ? json({ error: "apply APPLY-0477.sql first" }, 503) : json({ error: "only the studio admin can connect Gmail" }, 403);
    const org = String(orgId);
    if (!svc) return json({ error: "could not check the studio" }, 500);
    const admin = createClient(url, svc, { auth: { persistSession: false, autoRefreshToken: false } });

    if (action === "disconnect") {
      // best effort at Google (the key may already be dead); the database part always runs
      try {
        const { data: c } = await admin.rpc("studio_mail_creds", { p_org: org });
        if (c?.token) await fetchWithTimeout(REVOKE_URL, { method: "POST", redirect: "error", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: new URLSearchParams({ token: String(c.token) }).toString() });
      } catch (e) { log.error("revoke", errTag(e)); }
      const { error } = await asCaller.rpc("studio_mail_disconnect", {});
      if (error) { log.error("disconnect failed", errTag(error)); return json({ error: "could not disconnect - try again" }, 500); }
      return json({ ok: true, status: "none" });
    }

    if (!g) return json({ ok: false, code: "not_available", error: "Connecting Gmail is not switched on yet" }, 503);
    const state = String(body.state || "");
    if (!STATE.test(state)) return json({ ok: false, code: "expired", error: "that link is no longer valid - press Connect Gmail again" }, 400);

    if (action === "start") {
      const verifier = b64url(crypto.getRandomValues(new Uint8Array(48)));
      const challenge = b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier))));
      const redirect = redirectUri(req);
      const { data: ok, error } = await admin.rpc("studio_mail_state_open", { p_state: state, p_user: user.id, p_verifier: verifier, p_redirect: redirect });
      if (error) { log.error("state open failed", errTag(error)); return json({ error: "could not start - try again" }, 500); }
      if (ok !== true) return json({ ok: false, code: "expired", error: "that took too long - press Connect Gmail again" }, 409);
      return json({ ok: true, url: authUrl(g.id, redirect, state, challenge) });
    }

    // finish
    const code = String(body.code || "");
    const { data: st, error: sErr } = await admin.rpc("studio_mail_state_take", { p_state: state, p_user: user.id, p_org: org });
    if (sErr) { log.error("state take failed", errTag(sErr)); return json({ error: "could not finish - try again" }, 500); }
    if (!st || !CODE.test(code)) return json({ ok: false, code: "expired", error: "that took too long - press Connect Gmail again" }, 409);
    const r = await fetchWithTimeout(TOKEN_URL, { method: "POST", redirect: "error", headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ client_id: g.id, client_secret: g.secret, code, code_verifier: String(st.verifier), redirect_uri: String(st.redirect_uri), grant_type: "authorization_code" }).toString() });
    const t = await r.json().catch(() => null);
    if (r.status !== 200 || !t?.access_token) { log.error("code refused", r.status, { why: String(t?.error || "").replace(/[^a-z_]/g, "").slice(0, 40) }); return json({ ok: false, code: "google_refused", error: "Google did not finish the connection - press Connect Gmail again" }, 502); }
    const giveBack = async () => { try { await fetchWithTimeout(REVOKE_URL, { method: "POST", redirect: "error", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: new URLSearchParams({ token: String(t.refresh_token || t.access_token) }).toString() }); } catch (_) { /* best effort */ } };
    if (!String(t.scope || "").split(/\s+/).includes(GMAIL_SCOPE)) { await giveBack(); return json({ ok: false, code: "not_allowed_to_send", error: "The box that lets Helm send e-mail was not ticked - press Connect Gmail again and tick it" }, 409); }
    const email = idEmail(t.id_token, g.id);
    if (!email || !t.refresh_token) { await giveBack(); return json({ ok: false, code: "google_refused", error: "Google did not finish the connection - press Connect Gmail again" }, 502); }
    const { data: saved, error: vErr } = await admin.rpc("studio_mail_save", { p_org: org, p_user: user.id, p_email: email, p_token: String(t.refresh_token) });
    if (vErr || !saved) { log.error("save failed", errTag(vErr)); await giveBack(); return json({ error: "could not save the connection - try again" }, 500); }
    return json({ ok: true, status: "connected", email: saved.email });
  } catch (e) {
    if (e instanceof BodyTooLarge) return json({ error: "payload too large" }, 413);
    if (isTimeout(e)) return json({ ok: false, code: "timeout", error: "Google did not answer in time - press Connect Gmail again" }, 502);
    return serverError(e);
  }
});
