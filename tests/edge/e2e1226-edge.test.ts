// E2E-1226 edge fixes. Mocked Supabase, mocked providers, no network, fake data only.
//   EDGE-02 invite-signup { email_send } (no login needed) re-sends the SAME mail key, so the link in an earlier invitation
//           e-mail keeps working; the per-address limit (3 an hour) is unchanged.
//   EDGE-01 send-phone-code: per-account, per-network and studio / no-studio daily caps run BEFORE the Helm-wide budget, so a
//           refused request never uses it up; free accounts with no studio share one pool.
//   EDGE-05 cron / webhook functions: no database write (rate_hit) before the shared secret is checked; the durable limit
//           still runs for the real caller; wa-template-worker has an in-memory limit before its secret check.
import { assert, assertEquals, assertNotEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, jsonResponse, loadHandler, post, resetSupaMock, supaLog } from "./harness.ts";
import { deriveMailKey, mintMailKey, sha256Hex } from "../../supabase/functions/invite-mailer/templates.ts";

const g = globalThis as any;
const hexOf = async (s: string) => await sha256Hex(s);

// ---------------------------------------------------------------------------------------------------------------------
// EDGE-02
// ---------------------------------------------------------------------------------------------------------------------
const SIGNUP = "../../supabase/functions/invite-signup/index.ts";
const TOK = "e".repeat(48), TOK2 = "f".repeat(48);
const SRK = "service-role-secret-for-tests-0123456789abcdef";
const SIGNUP_ENV = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: SRK,
  RESEND_API_KEY: "re_test", RESEND_FROM: "Helm <notifications@helm.events>" };
const INVITEE = "invitee.e2e1226@example.com";

function inviteDb(stored: Record<string, string>, token = TOK) {
  g.__supaResolver = (table: string) => table === "profiles" ? { data: { full_name: "Owner" }, error: null } : { data: null, error: null };
  g.__supaRpc = (name: string, args: any) => {
    if (name === "invite_open_for_email") {
      return { data: { found: true, token, studio: "Lab Studio", role: "planner", invited_by: "b0000000-0000-4000-8000-000000001226",
        expires_at: new Date(Date.now() + 86400000).toISOString() }, error: null };
    }
    if (name === "invite_mail_key_set") { stored[args.p_token] = args.p_hash; return { data: true, error: null }; }
    return { data: null, error: null };
  };
}
const keyIn = (html: string, token: string) => new RegExp("/login\\?invite=" + token + "&(?:amp;)?k=([0-9a-f]{48})").exec(html)?.[1] ?? "";

Deno.test("EDGE-02: email_send twice -> the SAME mail key; the first e-mail's key still matches what the DB keeps", async () => {
  resetSupaMock();
  const stored: Record<string, string> = {};
  inviteDb(stored);
  const r = setEnv(SIGNUP_ENV);
  const f = installFetch((url) => { if (url === "https://api.resend.com/emails") return jsonResponse({ id: "x" }); throw new Error("unexpected " + url); });
  try {
    const h = await loadHandler(SIGNUP);
    const a = await h(post({ email_send: true, email: INVITEE }));
    assertEquals(await a.json(), { ok: true, sent: true });
    const hashAfterFirst = stored[TOK];
    const b = await h(post({ email_send: true, email: INVITEE }));
    assertEquals(await b.json(), { ok: true, sent: true });
    const mails = (await import("./harness.ts")).fetchLog().map((c) => JSON.parse(String(c.init?.body)));
    assertEquals(mails.length, 2);
    const k1 = keyIn(mails[0].html, TOK), k2 = keyIn(mails[1].html, TOK);
    assert(k1 && k2, "both e-mails carry a mail key");
    assertEquals(k1, k2, "a re-send reuses the key");
    assertEquals(stored[TOK], hashAfterFirst, "the stored hash did not change");
    assertEquals(stored[TOK], await hexOf(k1), "the FIRST e-mail's key still opens the direct sign-up");
    assert(!Object.values(stored).includes(k1), "the DB keeps only the hash");
  } finally { f(); r(); }
});

Deno.test("EDGE-02: the per-address limit is unchanged (3 an hour, then 429, nothing sent)", async () => {
  resetSupaMock();
  const stored: Record<string, string> = {};
  inviteDb(stored);
  const r = setEnv(SIGNUP_ENV);
  const f = installFetch((url) => { if (url === "https://api.resend.com/emails") return jsonResponse({ id: "x" }); throw new Error("unexpected " + url); });
  try {
    const h = await loadHandler(SIGNUP);
    for (let i = 0; i < 3; i++) assertEquals((await h(post({ email_send: true, email: INVITEE }))).status, 200);
    const fourth = await h(post({ email_send: true, email: INVITEE }));
    assertEquals(fourth.status, 429);
    assertEquals((await import("./harness.ts")).fetchLog().length, 3);
  } finally { f(); r(); }
});

Deno.test("EDGE-02: the key is per invitation and needs the secret (another token / another secret -> another key)", async () => {
  const k1 = await deriveMailKey(TOK, SRK), k1b = await deriveMailKey(TOK.toUpperCase(), SRK);
  const k2 = await deriveMailKey(TOK2, SRK), k3 = await deriveMailKey(TOK, SRK + "-other");
  assert(/^[0-9a-f]{48}$/.test(k1));
  assertEquals(k1, k1b, "token case does not matter");
  assertNotEquals(k1, k2); assertNotEquals(k1, k3);
  assertNotEquals(k1, TOK.slice(0, 48), "never the token itself");
  assertEquals(await deriveMailKey(TOK, "short"), "", "no usable secret -> no derived key");
  assertEquals(await deriveMailKey("not-a-token", SRK), "");
});

Deno.test("EDGE-02: HELM_INVITE_MAIL_KEY_SECRET wins when set; no secret at all -> a random key per e-mail (as before)", async () => {
  const stored: Record<string, string> = {};
  // deno-lint-ignore no-explicit-any
  const admin: any = { rpc: (_n: string, a: any) => { stored[a.p_token] = a.p_hash; return Promise.resolve({ data: true, error: null }); } };
  let r = setEnv({ SUPABASE_SERVICE_ROLE_KEY: SRK, HELM_INVITE_MAIL_KEY_SECRET: "x".repeat(40) });
  try {
    assertEquals(await mintMailKey(admin, TOK), await deriveMailKey(TOK, "x".repeat(40)));
  } finally { r(); }
  r = setEnv({});
  try {
    const a = await mintMailKey(admin, TOK), b = await mintMailKey(admin, TOK);
    assert(/^[0-9a-f]{48}$/.test(a) && /^[0-9a-f]{48}$/.test(b));
    assertNotEquals(a, b, "without a secret the old behaviour (fresh random key) is kept");
    assertEquals(stored[TOK], await hexOf(b));
  } finally { r(); }
});

// ---------------------------------------------------------------------------------------------------------------------
// EDGE-01
// ---------------------------------------------------------------------------------------------------------------------
const PHONE = "../../supabase/functions/send-phone-code/index.ts";
const AUTH = { authorization: "Bearer user-jwt" };
const WA_ENV = {
  SUPABASE_URL: "https://proj.supabase.co", SUPABASE_ANON_KEY: "anon-key", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
  WHATSAPP_TOKEN: "meta-secret-token", WHATSAPP_PHONE_ID: "123456", WHATSAPP_WABA_ID: "987654321",
};
function phoneUser(uid: string, org: string | null) {
  g.__supaGetUser = (jwt: string) => jwt === "user-jwt" ? ({ data: { user: { id: uid, email_confirmed_at: "2026-10-01T00:00:00Z" } } }) : ({ data: { user: null } });
  g.__supaResolver = (table: string) => table === "profiles" ? ({ data: { org_id: org }, error: null }) : ({ data: null, error: null });
}
function phoneRpc(hits: string[], refuseBucket = "") {
  g.__supaRpc = (name: string, args: any) => {
    if (name === "phone_verify_status") return { data: { on: true }, error: null };
    if (name === "phone_verify_request") return { data: { code: "123456", phone: args.p_phone, expires_in: 300, resend_after: 60 }, error: null };
    if (name === "rate_hit") { hits.push(args.p_bucket); return { data: args.p_bucket === refuseBucket ? 3600 : 0, error: null }; }
    return { data: null, error: null };
  };
}
const metaMock = () => { const sent: string[] = []; const restore = installFetch((url, init) => {
  assert(url.startsWith("https://graph.facebook.com/"), "only (mocked) Meta Graph");
  if ((init?.method || "GET") === "GET") return jsonResponse({ data: [{ name: "helm_auth_code", language: "en", status: "APPROVED" }] });
  sent.push(JSON.parse(String(init?.body)).to); return jsonResponse({ messages: [{ id: "wamid.1" }] }); }); return { sent, restore }; };

Deno.test("EDGE-01: spendCaps order - account, network, studio (or the shared no-studio pool), country, Helm-wide LAST", async () => {
  const r = setEnv(WA_ENV);
  try {
    const origServe = (Deno as any).serve;
    (Deno as any).serve = () => ({ finished: Promise.resolve(), shutdown() {}, ref() {}, unref() {} });
    let mod: any;
    try { mod = await import(PHONE + "?caps=" + crypto.randomUUID()); } finally { (Deno as any).serve = origServe; }
    const { spendCaps } = mod;
    const withOrg = spendCaps({ uid: "u1", ip: "198.51.100.7", org: "c0000000-0000-4000-8000-000000001226", cc: "91", home: true });
    assertEquals(withOrg.map((x: [string]) => x[0]), ["pv:userday:u1", "pv:ipday:198.51.100.7", "pv:org:c0000000-0000-4000-8000-000000001226", "pv:cc:91", "pv:global:all"]);
    assertEquals(withOrg.map((x: [string, number]) => x[1]), [10, 30, 50, 1500, 2000]);
    const free = spendCaps({ uid: "u2", ip: "198.51.100.7", org: null, cc: "44", home: false });
    assertEquals(free.map((x: [string]) => x[0]), ["pv:userday:u2", "pv:ipday:198.51.100.7", "pv:nostudio:all", "pv:cc:44", "pv:global:all"]);
    assertEquals(free[2][1], 200); assertEquals(free[3][1], 100);
  } finally { r(); }
});

Deno.test("EDGE-01: one free account over its daily cap is refused (429) and never touches the Helm-wide budget", async () => {
  resetSupaMock(); phoneUser("free-1", null);
  const r = setEnv({ ...WA_ENV, PHONE_CODE_USER_PER_DAY: "2" }); const m = metaMock();
  const hits: string[] = []; phoneRpc(hits);
  try {
    const h = await loadHandler(PHONE);
    assertEquals((await h(post({ phone: "+919800000001" }, AUTH))).status, 200);
    assertEquals((await h(post({ phone: "+919800000002" }, AUTH))).status, 200);
    assertEquals((await h(post({ phone: "+919800000003" }, AUTH))).status, 429);
    assertEquals(m.sent.length, 2);
    assertEquals(supaLog().filter((e) => e.rpc === "phone_verify_request").length, 2, "no third code minted");
  } finally { m.restore(); r(); }
});

Deno.test("EDGE-01: many free accounts from one network hit the per-network cap before the Helm-wide one", async () => {
  resetSupaMock();
  const r = setEnv({ ...WA_ENV, PHONE_CODE_IP_PER_DAY: "3", PHONE_CODE_GLOBAL_PER_DAY: "5" }); const m = metaMock();
  const hits: string[] = []; phoneRpc(hits);
  try {
    const h = await loadHandler(PHONE);
    const codes: number[] = [];
    for (let i = 1; i <= 6; i++) { phoneUser("farm-" + i, null); codes.push((await h(post({ phone: "+91980000000" + i }, AUTH))).status); }
    assertEquals(codes, [200, 200, 200, 429, 429, 429]);
    assertEquals(m.sent.length, 3);
    // a real studio member elsewhere still gets a code: the Helm-wide budget (5) was only used 3 times
    phoneUser("member-1", "c0000000-0000-4000-8000-000000001227");
    const other = new Request("https://fn.local/", { method: "POST", headers: { "Content-Type": "application/json", ...AUTH, "cf-connecting-ip": "192.0.2.10" }, body: JSON.stringify({ phone: "+919800000099" }) });
    assertEquals((await h(other)).status, 200);
  } finally { m.restore(); r(); }
});

Deno.test("EDGE-01: accounts with no studio share one pool (other networks too); studio members are not in it", async () => {
  resetSupaMock();
  const r = setEnv({ ...WA_ENV, PHONE_CODE_NO_STUDIO_PER_DAY: "2" }); const m = metaMock();
  const hits: string[] = []; phoneRpc(hits);
  const from = (ip: string) => new Request("https://fn.local/", { method: "POST", headers: { "Content-Type": "application/json", ...AUTH, "cf-connecting-ip": ip }, body: JSON.stringify({ phone: "+919800000001" }) });
  try {
    const h = await loadHandler(PHONE);
    phoneUser("free-a", null); assertEquals((await h(from("192.0.2.1"))).status, 200);
    phoneUser("free-b", null); assertEquals((await h(from("192.0.2.2"))).status, 200);
    phoneUser("free-c", null); assertEquals((await h(from("192.0.2.3"))).status, 429);
    phoneUser("member-a", "c0000000-0000-4000-8000-000000001228"); assertEquals((await h(from("192.0.2.4"))).status, 200);
  } finally { m.restore(); r(); }
});

Deno.test("EDGE-01: durable limiter - a refused account cap stops before country / Helm-wide (no rate_hit for them); DB error fails CLOSED", async () => {
  resetSupaMock(); phoneUser("free-1", null);
  const r = setEnv({ ...WA_ENV, HELM_DURABLE_RATE_LIMIT: "on" }); const m = metaMock();
  const hits: string[] = []; phoneRpc(hits, "pv.userday");
  try {
    const h = await loadHandler(PHONE);
    assertEquals((await h(post({ phone: "+919800000001" }, AUTH))).status, 429);
    assert(hits.includes("pv.userday"));
    assert(!hits.includes("pv.global") && !hits.includes("pv.cc"), "the Helm-wide / country budget was not touched: " + hits.join(","));
    assertEquals(m.sent.length, 0);
  } finally { m.restore(); r(); }
  resetSupaMock(); phoneUser("free-2", null);
  const r2 = setEnv({ ...WA_ENV, HELM_DURABLE_RATE_LIMIT: "on" }); const m2 = metaMock();
  g.__supaRpc = (name: string) => name === "phone_verify_status" ? { data: { on: true }, error: null }
    : name === "rate_hit" ? { data: null, error: { code: "57014", message: "statement timeout" } } : { data: null, error: null };
  try {
    const h = await loadHandler(PHONE);
    const res = await h(post({ phone: "+919800000001" }, AUTH));
    assertEquals(res.status, 429, "fail-closed");
    assertEquals(m2.sent.length, 0);
    assert(!supaLog().some((e) => e.rpc === "phone_verify_request"));
  } finally { m2.restore(); r2(); }
});

Deno.test("EDGE-01: WhatsApp stays off - the HQ switch off still answers 503 before any cap or code", async () => {
  resetSupaMock(); phoneUser("u1", null);
  const r = setEnv({ ...WA_ENV, HELM_DURABLE_RATE_LIMIT: "on" }); const m = metaMock();
  g.__supaRpc = (name: string) => name === "phone_verify_status" ? { data: { on: false }, error: null } : { data: 0, error: null };
  try {
    const h = await loadHandler(PHONE);
    assertEquals((await h(post({ phone: "+919800000001" }, AUTH))).status, 503);
    assert(!supaLog().some((e) => e.rpc === "phone_verify_request"));
    assert(!supaLog().some((e) => e.rpc === "rate_hit" && String(e.args?.p_bucket).startsWith("pv.") && e.args.p_bucket !== "pv.ip"));
    assertEquals(m.sent.length, 0);
  } finally { m.restore(); r(); }
});

// ---------------------------------------------------------------------------------------------------------------------
// EDGE-05
// ---------------------------------------------------------------------------------------------------------------------
const CRON: Array<{ fn: string; secretEnv: string; on: Record<string, string>; bucket: string }> = [
  { fn: "comms-dispatch", secretEnv: "HELM_COMMS_SECRET", on: {}, bucket: "comms.ip" },
  { fn: "billing-reminder", secretEnv: "HELM_BILLING_CRON_SECRET", on: { HELM_BILLING_REMINDERS_ENABLED: "true" }, bucket: "bill.ip" },
  { fn: "ops-alert", secretEnv: "HELM_OPS_ALERT_SECRET", on: {}, bucket: "opsalert.ip" },
  { fn: "welcome-mailer", secretEnv: "HELM_WELCOME_EMAIL_SECRET", on: { HELM_WELCOME_EMAILS_ENABLED: "true" }, bucket: "welcome.ip" },
  { fn: "pkg-client-notify", secretEnv: "HELM_PKG_NOTIFY_SECRET", on: { HELM_PKG_NOTIFY_ENABLED: "true" }, bucket: "pkgnotify.ip" },
  { fn: "security-alert-mailer", secretEnv: "HELM_SECURITY_ALERT_SECRET", on: { HELM_SECURITY_ALERTS_ENABLED: "true" }, bucket: "secalert.ip" },
];
const CRON_SECRET = "cron-secret-for-tests-" + "9".repeat(20);
const cronReq = (secret?: string) => new Request("https://fn.local/", { method: "POST",
  headers: { "Content-Type": "application/json", ...(secret ? { "x-helm-cron-secret": secret } : {}) }, body: "{}" });

for (const c of CRON) {
  Deno.test(`EDGE-05 ${c.fn}: no / wrong secret -> 401 with NO database write; the real caller still meets the durable limit`, async () => {
    resetSupaMock();
    const rateHits: string[] = [];
    g.__supaRpc = (name: string, args: any) => { if (name === "rate_hit") { rateHits.push(args.p_bucket); return { data: 3600, error: null }; } return { data: null, error: null }; };
    const r = setEnv({ SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
      HELM_DURABLE_RATE_LIMIT: "on", [c.secretEnv]: CRON_SECRET, ...c.on });
    const f = installFetch((url) => { throw new Error("no fetch expected: " + url); });
    try {
      const h = await loadHandler(`../../supabase/functions/${c.fn}/index.ts`);
      assertEquals((await h(cronReq())).status, 401);
      assertEquals((await h(cronReq("wrong-" + CRON_SECRET))).status, 401);
      assertEquals(supaLog().filter((e) => e.rpc).length, 0, "no RPC at all before the secret is checked");
      const ok = await h(cronReq(CRON_SECRET));
      assertEquals(ok.status, 429, "the durable limit still applies to the secret holder");
      assertEquals(rateHits, [c.bucket]);
    } finally { f(); r(); }
  });
  Deno.test(`EDGE-05 ${c.fn}: the in-memory limit (30 a minute per network) still stops a flood before the secret check`, async () => {
    resetSupaMock();
    const r = setEnv({ SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
      [c.secretEnv]: CRON_SECRET, ...c.on });
    const f = installFetch((url) => { throw new Error("no fetch expected: " + url); });
    try {
      const h = await loadHandler(`../../supabase/functions/${c.fn}/index.ts`);
      for (let i = 0; i < 30; i++) assertEquals((await h(cronReq())).status, 401);
      assertEquals((await h(cronReq())).status, 429);
    } finally { f(); r(); }
  });
}

Deno.test("EDGE-05 wa-template-worker: an in-memory limit before the secret check; no DB call without the secret", async () => {
  resetSupaMock();
  const r = setEnv({ SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_WA_TEMPLATE_SECRET: CRON_SECRET });
  const f = installFetch((url) => { throw new Error("no fetch expected: " + url); });
  try {
    const h = await loadHandler("../../supabase/functions/wa-template-worker/index.ts");
    for (let i = 0; i < 30; i++) assertEquals((await h(cronReq())).status, 401);
    const res = await h(cronReq());
    assertEquals(res.status, 429);
    assert(Number(res.headers.get("Retry-After")) >= 1);
    assertEquals(supaLog().filter((e) => e.rpc || e.createClient !== undefined).length, 0, "no database client used");
  } finally { f(); r(); }
});
