// R304 (0477): the studio's own Gmail - _shared/studio-mail.ts, mailer.ts opts.own and the gmail-connect function.
// Mocked Supabase + mocked Google. NO real e-mail is sent, no real account is touched.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { captureConsoleError, fetchLog, installFetch, jsonResponse, loadHandler, post, resetSupaMock, setEnv } from "./harness.ts";
import { brokenNotice, GMAIL_SCOPE, googleMail, sendFailure, SEND_URL, studioMailer, tokenFailure, TOKEN_URL } from "../../supabase/functions/_shared/studio-mail.ts";
import { sendMail } from "../../supabase/functions/_shared/mailer.ts";

const FN = "../../supabase/functions/gmail-connect/index.ts";
// deno-lint-ignore no-explicit-any
const g = globalThis as any;
const ORG = "a0000000-0000-4000-8000-000000000001", ROW = "b0000000-0000-4000-8000-0000000000b1", STATE = "ab".repeat(32);
const ID = "123456-abc.apps.googleusercontent.com";
const GOOGLE = { GOOGLE_MAIL_CLIENT_ID: ID, GOOGLE_MAIL_CLIENT_SECRET: "client-secret-value" };
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_ANON_KEY: "anon", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_DURABLE_RATE_LIMIT: "off", APP_URL: "https://www.helm.events" };
const SMTP = { SMTP_HOST: "smtp.x", SMTP_USER: "mail@helm.events", SMTP_PASS: "pw" };
const envOf = (m: Record<string, string>) => (k: string) => m[k];
const b64 = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const idToken = (o: Record<string, unknown> = {}) => "h." + b64({ iss: "https://accounts.google.com", aud: ID, email: "bookings@studio.in", email_verified: true, ...o }) + ".s";

// a pretend database: which studios are connected, and what was marked
function fakeAdmin(o: { orgs?: string[]; notify?: boolean } = {}) {
  const calls: { name: string; args: Record<string, unknown> }[] = [], reads: string[] = [];
  return { calls, reads, rpc: (name: string, args: Record<string, unknown>) => { calls.push({ name, args });
      if (name === "studio_mail_orgs") return Promise.resolve({ data: o.orgs ?? [ORG], error: null });
      if (name === "studio_mail_creds") return Promise.resolve({ data: { org_id: ORG, email: "bookings@studio.in", name: "Rao \"Events\"", connected_at: "2026-12-15T10:00:00Z", token: "REFRESH-KEY-123" }, error: null });
      if (name === "studio_mail_mark") return Promise.resolve({ data: { result: args.p_result, notify: !!o.notify && args.p_result === "broken", to: o.notify ? "owner@studio.in" : null, email: "bookings@studio.in" }, error: null });
      return Promise.resolve({ data: null, error: null }); },
    from: (t: string) => { reads.push(t); return { select: () => ({ eq: () => ({ maybeSingle: () => Promise.resolve({ data: { org_id: ORG }, error: null }) }) }) }; } };
}
type Net = { url: string; init: RequestInit };
function net(send: () => Response | Promise<Response>, token: () => Response = () => jsonResponse({ access_token: "ACCESS-1" })) {
  const log: Net[] = [];
  const fetcher = ((url: string | URL, init: RequestInit = {}) => { log.push({ url: String(url), init }); return Promise.resolve().then(() => String(url) === TOKEN_URL ? token() : send()); }) as typeof import("../../supabase/functions/_shared/http.ts").fetchWithTimeout;
  return { log, fetcher };
}
const msg = { to: "client@example.com", subject: "Your quote ₹", text: "Hello\nOpen it: https://helm.events/p", studio: "Rao Events", replyTo: "office@studio.in" };
async function send(admin: ReturnType<typeof fakeAdmin>, n: ReturnType<typeof net>, env: Record<string, string> = { ...GOOGLE, ...SMTP }) {
  // deno-lint-ignore no-explicit-any
  const helm: any[] = [], told: any[] = [];
  const m = studioMailer(admin, { env: envOf(env), fetcher: n.fetcher, onBroken: (x) => { told.push(x); return Promise.resolve(); } });
  const own = await m.of(ORG);
  const r = await sendMail(msg, { env: envOf(env), prefer: "smtp", own, smtp: (_c, x) => { helm.push(x); return Promise.resolve(); } });
  return { r, helm, told, m, own };
}
const decode = (init: RequestInit) => { const raw = JSON.parse(String(init.body)).raw as string; return new TextDecoder().decode(Uint8Array.from(atob(raw.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0))); };

Deno.test("accepted: goes out from the studio's address with its name, reply-to kept, nothing from Helm, marked ok", async () => {
  const a = fakeAdmin(), n = net(() => jsonResponse({ id: "1" })), x = await send(a, n);
  assertEquals([x.r.status, x.r.provider, x.r.from, x.helm.length], ["sent", "gmail", "bookings@studio.in", 0]);
  assertEquals(n.log.map((l) => l.url), [TOKEN_URL, SEND_URL]);
  const raw = decode(n.log[1].init);
  assert(/^From: "Rao Events" <bookings@studio\.in>\r$/m.test(raw), raw.slice(0, 200));
  assert(/^To: <client@example\.com>\r$/m.test(raw)); assert(/^Reply-To: <office@studio\.in>\r$/m.test(raw)); assert(/^Subject: =\?UTF-8\?/m.test(raw));
  assert(raw.includes("multipart/alternative"), "the designed e-mail, as from Helm");
  assert(!raw.includes("mail@helm.events"));
  assertEquals(a.calls.at(-1)!.args.p_result, "ok");
});
Deno.test("one key exchange for many e-mails of one run", async () => {
  const n = net(() => jsonResponse({ id: "1" })), x = await send(fakeAdmin(), n);
  await x.own!.send({ from: "a@b.in", to: "c@d.in", subject: "s", text: "t" });
  assertEquals(n.log.filter((l) => l.url === TOKEN_URL).length, 1);
});
Deno.test("key refused by Google: broken + one notice, the SAME e-mail goes out from Helm's address", async () => {
  const a = fakeAdmin({ notify: true }), n = net(() => jsonResponse({}), () => jsonResponse({ error: "invalid_grant" }, 400));
  const { result: x, logs } = await captureConsoleError(() => send(a, n));
  assertEquals([x.r.status, x.r.provider, x.helm.length], ["sent", "smtp", 1]);
  assertEquals(x.helm[0].from, '"Helm Events" <mail@helm.events>'); assertEquals(x.helm[0].replyTo, "office@studio.in");
  assertEquals(x.told, [{ to: "owner@studio.in", email: "bookings@studio.in", why: "access_removed" }]);
  assertEquals(n.log.length, 1, "Gmail itself is never called");
  assert(!/REFRESH-KEY|client-secret|ACCESS-1|studio\.in|example\.com/.test(logs.join("\n")), "no key or address in the logs");
});
Deno.test("sending limit: pause + Helm's address; Gmail is not asked again in this run", async () => {
  const a = fakeAdmin(), n = net(() => jsonResponse({ error: { code: 429, errors: [{ reason: "rateLimitExceeded" }] } }, 429));
  const { result: x } = await captureConsoleError(() => send(a, n));
  assertEquals([x.r.provider, x.helm.length, a.calls.at(-1)!.args.p_result], ["smtp", 1, "wait"]);
  const before = n.log.length; assertEquals(await x.own!.send({ from: "a@b.in", to: "c@d.in", subject: "s", text: "t" }), "refused"); assertEquals(n.log.length, before);
});
Deno.test("Gmail gives NO answer: never sent a second time from Helm's address (the queue tries again later)", async () => {
  const { result: x } = await captureConsoleError(() => send(fakeAdmin(), net(() => { throw new DOMException("late", "TimeoutError"); })));
  assertEquals([x.r.status, x.r.provider, x.helm.length], ["failed", "gmail", 0]);
});
Deno.test("Google is down before anything was sent: Helm's address, the mailbox stays connected", async () => {
  const a = fakeAdmin();
  const { result: x } = await captureConsoleError(() => send(a, net(() => jsonResponse({}), () => { throw new Error("network"); })));
  assertEquals([x.r.provider, x.helm.length, a.calls.some((c) => c.name === "studio_mail_mark")], ["smtp", 1, false]);
});
Deno.test("works when Helm has no mail provider of its own; a refusal is then a failure, not a silent skip", async () => {
  assertEquals((await send(fakeAdmin(), net(() => jsonResponse({ id: "1" })), GOOGLE)).r.status, "sent");
  const { result: x } = await captureConsoleError(() => send(fakeAdmin(), net(() => jsonResponse({}, 403)), GOOGLE)); assertEquals(x.r.status, "failed");
});
Deno.test("no Google secrets = no database call; nobody connected = one call, no row is read; unknown studio = Helm", async () => {
  const a = fakeAdmin(); assertEquals(await studioMailer(a, { env: envOf(SMTP) }).ofRow("comms_outbox", ROW), null); assertEquals([a.calls.length, a.reads.length], [0, 0]);
  const b = fakeAdmin({ orgs: [] }), m = studioMailer(b, { env: envOf(GOOGLE) });
  for (let i = 0; i < 3; i++) assertEquals(await m.ofRow("comms_outbox", ROW), null);
  assertEquals([b.calls.length, b.reads.length], [1, 0]);
  const c = fakeAdmin(); assertEquals((await studioMailer(c, { env: envOf(GOOGLE) }).ofRow("comms_outbox", ROW))!.email, "bookings@studio.in");
  assertEquals(await studioMailer(fakeAdmin({ orgs: ["c0000000-0000-4000-8000-000000000001"] }), { env: envOf(GOOGLE) }).of(ORG), null);
});
Deno.test("what Google's answers mean", () => {
  assertEquals(tokenFailure(400, { error: "invalid_grant" }), { broken: true, why: "access_removed" });
  assertEquals(tokenFailure(401, { error: "invalid_client" }).broken, false, "Helm's own set-up problem never breaks a studio");
  assertEquals(sendFailure(403, { error: { errors: [{ reason: "insufficientPermissions" }] } }).kind, "broken");
  assertEquals(sendFailure(403, { error: { errors: [{ reason: "domainPolicy" }] } }), { kind: "broken", why: "domain_policy" });
  assertEquals(sendFailure(403, { error: { errors: [{ reason: "accessNotConfigured" }] } }).kind, "refused");
  assertEquals(sendFailure(400, { error: { status: "FAILED_PRECONDITION" } }).why, "no_mailbox");
  assertEquals(sendFailure(503, null).kind, "refused"); assertEquals(sendFailure(429, null).kind, "wait");
  assertEquals(googleMail(envOf({ GOOGLE_MAIL_CLIENT_ID: "nonsense", GOOGLE_MAIL_CLIENT_SECRET: "x".repeat(20) })), null);
  const b = brokenNotice("bookings@studio.in", "https://www.helm.events/"); assert(b.text.includes("https://www.helm.events/integrations\n"));
});

/* ---- gmail-connect ---- */
const auth = { Authorization: "Bearer user-jwt", Origin: "https://www.helm.events" };
// deno-lint-ignore no-explicit-any
function db(o: { admin?: boolean; open?: boolean; take?: any; save?: any } = {}) {
  resetSupaMock(); const calls: { name: string; args: Record<string, unknown> }[] = [];
  g.__supaGetUser = (jwt: string) => ({ data: { user: jwt === "user-jwt" ? { id: "u1" } : null } });
  g.__supaRpc = (name: string, args: Record<string, unknown>) => { calls.push({ name, args });
    if (name === "studio_mail_org") return o.admin === false ? { data: null, error: { code: "42501" } } : { data: ORG, error: null };
    if (name === "studio_mail_state_open") return { data: o.open !== false, error: null };
    if (name === "studio_mail_state_take") return { data: o.take === undefined ? { verifier: "V".repeat(64), redirect_uri: "https://www.helm.events/integrations" } : o.take, error: null };
    if (name === "studio_mail_save") return { data: { ok: true, email: args.p_email }, error: null };
    if (name === "studio_mail_creds") return { data: { token: "REFRESH-KEY-123" }, error: null };
    return { data: { ok: true }, error: null }; };
  return calls;
}
// deno-lint-ignore no-explicit-any
const call = async (body: unknown, h: Record<string, string> = auth): Promise<{ s: number; j: any }> => { const r = await (await loadHandler(FN))(post(body, h)); return { s: r.status, j: await r.json() }; };

Deno.test("gmail-connect: not signed in, not an admin, not switched on", async () => {
  setEnv({ ...BASE, ...GOOGLE }); db(); installFetch(() => jsonResponse({}));
  assertEquals((await call({ action: "start", state: STATE }, { Origin: "https://www.helm.events" })).s, 401);
  db({ admin: false }); assertEquals((await call({ action: "start", state: STATE })).s, 403);
  db(); assertEquals((await call({ action: "status" })).j, { available: true });
  setEnv(BASE); db(); assertEquals((await call({ action: "status" })).j, { available: false });
  assertEquals((await call({ action: "start", state: STATE })).j.code, "not_available"); assertEquals(fetchLog().length, 0);
});
Deno.test("gmail-connect start: Google's page, SEND permission only, PKCE, back to our own /integrations; the verifier is never told", async () => {
  setEnv({ ...BASE, ...GOOGLE }); const calls = db(); installFetch(() => jsonResponse({}));
  const r = await call({ action: "start", state: STATE }), u = new URL(r.j.url), q = u.searchParams;
  assertEquals(u.origin + u.pathname, "https://accounts.google.com/o/oauth2/v2/auth");
  assertEquals(q.get("scope"), "openid email " + GMAIL_SCOPE); assertEquals(q.get("redirect_uri"), "https://www.helm.events/integrations");
  assertEquals([q.get("state"), q.get("code_challenge_method"), q.get("access_type"), q.get("include_granted_scopes")], [STATE, "S256", "offline", "false"]);
  const v = String(calls.find((c) => c.name === "studio_mail_state_open")!.args.p_verifier);
  assert(v.length >= 43 && !JSON.stringify(r.j).includes(v) && !JSON.stringify(r.j).includes("client-secret"));
  const evil = await call({ action: "start", state: STATE }, { ...auth, Origin: "https://evil.example" });
  if (evil.j.url) assertEquals(new URL(evil.j.url).searchParams.get("redirect_uri"), "https://www.helm.events/integrations", "never a stranger's address");
  db({ open: false }); assertEquals((await call({ action: "start", state: STATE })).j.code, "expired");
});
Deno.test("gmail-connect finish: the key is saved, never returned", async () => {
  setEnv({ ...BASE, ...GOOGLE }); const calls = db();
  installFetch(() => jsonResponse({ access_token: "ACCESS-1", refresh_token: "REFRESH-KEY-123", scope: "openid email " + GMAIL_SCOPE, id_token: idToken() }));
  const { result: r, logs } = await captureConsoleError(() => call({ action: "finish", state: STATE, code: "4/0AbCdEfGhIjKl" }));
  assertEquals(r.j, { ok: true, status: "connected", email: "bookings@studio.in" });
  const s = calls.find((c) => c.name === "studio_mail_save")!.args; assertEquals([s.p_org, s.p_user, s.p_token], [ORG, "u1", "REFRESH-KEY-123"]);
  const sent = new URLSearchParams(String((fetchLog()[0] as unknown as { body?: unknown; init?: RequestInit }).init?.body ?? (fetchLog()[0] as unknown as { body?: unknown }).body));
  assertEquals([sent.get("code_verifier"), sent.get("grant_type")], ["V".repeat(64), "authorization_code"]);
  assert(!/REFRESH-KEY|ACCESS-1|4\/0AbC/.test(logs.join("\n")));
});
Deno.test("gmail-connect finish: used ticket, unticked box, wrong audience, unverified address, no key = nothing saved", async () => {
  const ok = { access_token: "A", refresh_token: "REFRESH-KEY-123", scope: "openid email " + GMAIL_SCOPE, id_token: idToken() };
  const cases: [string, unknown, unknown][] = [
    ["expired", null, ok], ["not_allowed_to_send", undefined, { ...ok, scope: "openid email" }], ["google_refused", undefined, { ...ok, id_token: idToken({ aud: "other" }) }],
    ["google_refused", undefined, { ...ok, id_token: idToken({ email_verified: false }) }], ["google_refused", undefined, { ...ok, refresh_token: undefined }]];
  for (const [code, take, answer] of cases) {
    setEnv({ ...BASE, ...GOOGLE }); const calls = db({ take }); installFetch(() => jsonResponse(answer));
    const { result: r } = await captureConsoleError(() => call({ action: "finish", state: STATE, code: "4/0AbCdEfGhIjKl" }));
    assertEquals([r.j.code, calls.some((c) => c.name === "studio_mail_save")], [code, false], code);
  }
});
Deno.test("gmail-connect disconnect: given back to Google, then removed; a Google error does not stop it", async () => {
  setEnv({ ...BASE, ...GOOGLE }); const calls = db(); installFetch(() => { throw new Error("down"); });
  const { result: r } = await captureConsoleError(() => call({ action: "disconnect" }));
  assertEquals(r.j, { ok: true, status: "none" }); assert(calls.some((c) => c.name === "studio_mail_disconnect"));
});
