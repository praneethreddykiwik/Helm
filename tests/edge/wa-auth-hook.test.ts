// wa-auth-hook - R284 (0466): Supabase Auth Send SMS hook -> WhatsApp two-step code from Helm's own number.
// Mocked Meta Graph + mocked Supabase. Proves: no secret / bad or old signature -> refused before parsing; only "mfa";
// the database gate decides (off / not allowed / too many); template not approved -> nothing sent; the code is never in
// a response or a log line; a good call sends exactly one template message to the factor's number.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { captureConsoleError, installFetch, jsonResponse, loadHandler, resetSupaMock, setEnv, supaLog } from "./harness.ts";

const FN = "../../supabase/functions/wa-auth-hook/index.ts";
const g = globalThis as any;
const KEY_B64 = btoa("helm-test-hook-secret-0123456789");
const SECRET = "v1,whsec_" + KEY_B64;
const UID = "a0000000-0000-4000-8000-000000000001";
const CODE = "482913";
const CONFIGURED = {
  SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
  WHATSAPP_TOKEN: "meta-secret-token", WHATSAPP_PHONE_ID: "123456", WHATSAPP_WABA_ID: "987654321",
  SEND_SMS_HOOK_SECRET: SECRET,
};
const payload = (over: Record<string, unknown> = {}) => ({
  user: { id: UID, phone: "", email: "a@a.test" }, sms: { otp: CODE, phone: "919800000001", sms_type: "mfa", ...over },
});
async function signed(body: unknown, opts: { ts?: number; key?: string; id?: string } = {}) {
  const raw = JSON.stringify(body), id = opts.id || "msg_1", ts = String(opts.ts ?? Math.floor(Date.now() / 1000));
  const k = await crypto.subtle.importKey("raw", Uint8Array.from(atob(opts.key || KEY_B64), (c) => c.charCodeAt(0)), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(id + "." + ts + "." + raw)))));
  return new Request("https://fn.local/", { method: "POST", body: raw,
    headers: { "Content-Type": "application/json", "webhook-id": id, "webhook-timestamp": ts, "webhook-signature": "v1," + sig } });
}
let TEMPLATE_STATUS = "APPROVED";
const meta = () => { const sent: any[] = []; const r = installFetch((url, init) => {
  assert(url.startsWith("https://graph.facebook.com/"), "only Meta Graph may be called");
  if ((init?.method || "GET") === "GET") return jsonResponse({ data: [{ name: "helm_auth_code", language: "en", status: TEMPLATE_STATUS }] });
  sent.push(JSON.parse(String(init?.body))); return jsonResponse({ messages: [{ id: "wamid.1" }] }); }); return { sent, restore: r }; };
const gateSays = (res: any) => { g.__supaRpc = (name: string) => name === "phone_mfa_send_gate" ? res : ({ data: null, error: null }); };

Deno.test("wa-auth-hook: a signed mfa call sends ONE template message to the factor's number, answers {} (no code)", async () => {
  resetSupaMock(); gateSays({ data: { ok: true, phone: "+919800000001" }, error: null });
  const rEnv = setEnv(CONFIGURED); const m = meta();
  try {
    const h = await loadHandler(FN);
    const { result: res, logs } = await captureConsoleError(async () => await h(await signed(payload())));
    assertEquals(res.status, 200);
    const txt = await res.text();
    assertEquals(txt, "{}");
    assertEquals(m.sent.length, 1);
    assertEquals(m.sent[0].to, "919800000001");
    assertEquals(m.sent[0].template.name, "helm_auth_code");
    assertEquals(m.sent[0].template.components[0].parameters[0].text, CODE);
    const gate = supaLog().find((e) => e.rpc === "phone_mfa_send_gate");
    assertEquals(gate.args, { p_user: UID, p_phone: "+919800000001" });
    assertEquals(gate.key, "service-role-secret");
    assert(!logs.join(" ").includes(CODE), "the code is never logged");
  } finally { m.restore(); rEnv(); }
});

Deno.test("wa-auth-hook: no hook secret -> 503, nothing read or sent", async () => {
  resetSupaMock(); gateSays({ data: { ok: true }, error: null });
  const rEnv = setEnv({ ...CONFIGURED, SEND_SMS_HOOK_SECRET: "" }); const m = meta();
  try {
    const h = await loadHandler(FN);
    assertEquals((await h(await signed(payload()))).status, 503);
    assertEquals(m.sent.length, 0); assertEquals(supaLog().length, 0);
  } finally { m.restore(); rEnv(); }
});

Deno.test("wa-auth-hook: wrong key, an old timestamp or a changed body -> 401, nothing read or sent", async () => {
  resetSupaMock(); gateSays({ data: { ok: true }, error: null });
  const rEnv = setEnv(CONFIGURED); const m = meta();
  try {
    const h = await loadHandler(FN);
    assertEquals((await h(await signed(payload(), { key: btoa("another-secret-entirely-xxxxxx") }))).status, 401);
    assertEquals((await h(await signed(payload(), { ts: Math.floor(Date.now() / 1000) - 3600 }))).status, 401);
    const good = await signed(payload());
    const tampered = new Request("https://fn.local/", { method: "POST", headers: good.headers, body: JSON.stringify(payload({ phone: "447700900123" })) });
    assertEquals((await h(tampered)).status, 401);
    const unsigned = new Request("https://fn.local/", { method: "POST", body: JSON.stringify(payload()) });
    assertEquals((await h(unsigned)).status, 401);
    assertEquals(m.sent.length, 0); assertEquals(supaLog().length, 0);
  } finally { m.restore(); rEnv(); }
});

Deno.test("wa-auth-hook: anything but the two-step factor (phone sign-in, phone change) is refused", async () => {
  resetSupaMock(); gateSays({ data: { ok: true }, error: null });
  const rEnv = setEnv(CONFIGURED); const m = meta();
  try {
    const h = await loadHandler(FN);
    for (const t of ["", "otp", "phone_change", "signup"]) assertEquals((await h(await signed(payload({ sms_type: t })))).status, 403, t);
    assertEquals((await h(await signed(payload({ otp: "12" })))).status, 400);
    assertEquals(m.sent.length, 0); assertEquals(supaLog().length, 0);
  } finally { m.restore(); rEnv(); }
});

Deno.test("wa-auth-hook: the database gate decides - switch off 503, not allowed 403, too many 429; nothing sent", async () => {
  for (const [code, status] of [["HL503", 503], ["42501", 403], ["HL429", 429]] as const) {
    resetSupaMock(); gateSays({ data: null, error: { code, message: "x" } });
    const rEnv = setEnv(CONFIGURED); const m = meta();
    try {
      const h = await loadHandler(FN);
      const res = await h(await signed(payload()));
      assertEquals(res.status, status, code);
      assert(!(await res.text()).includes(CODE));
      assertEquals(m.sent.length, 0, code);
    } finally { m.restore(); rEnv(); }
  }
});

Deno.test("wa-auth-hook: template not approved or sender not configured -> 503, the gate is not even asked", async () => {
  resetSupaMock(); gateSays({ data: { ok: true }, error: null }); TEMPLATE_STATUS = "REJECTED";
  let rEnv = setEnv(CONFIGURED); let m = meta();
  try {
    const h = await loadHandler(FN);
    assertEquals((await h(await signed(payload()))).status, 503);
    assertEquals(m.sent.length, 0);
    assert(!supaLog().some((e) => e.rpc === "phone_mfa_send_gate"), "no send is counted for a template that can't go out");
  } finally { TEMPLATE_STATUS = "APPROVED"; m.restore(); rEnv(); }
  resetSupaMock(); gateSays({ data: { ok: true }, error: null });
  rEnv = setEnv({ ...CONFIGURED, WHATSAPP_WABA_ID: "" }); m = meta();
  try {
    const h = await loadHandler(FN);
    assertEquals((await h(await signed(payload()))).status, 503);
    assertEquals(m.sent.length, 0);
  } finally { m.restore(); rEnv(); }
});

Deno.test("wa-auth-hook: Meta refusing the send -> 502, code not in the answer", async () => {
  resetSupaMock(); gateSays({ data: { ok: true }, error: null });
  const rEnv = setEnv(CONFIGURED);
  const restore = installFetch((url, init) => (init?.method || "GET") === "GET"
    ? jsonResponse({ data: [{ name: "helm_auth_code", language: "en", status: "APPROVED" }] }) : jsonResponse({ error: { code: 131026 } }, 400));
  try {
    const h = await loadHandler(FN);
    const res = await h(await signed(payload()));
    assertEquals(res.status, 502);
    assert(!(await res.text()).includes(CODE));
  } finally { restore(); rEnv(); }
});
