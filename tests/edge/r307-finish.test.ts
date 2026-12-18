// R307 (0486): a subscription payment that is not in rupees is kept for Helm HQ (never dropped, never booked), and the
// checkout refuses a plan in another currency. Mocked DB + providers, no network.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, jsonResponse, loadHandler, post, resetSupaMock, supaLog, fetchLog, captureConsoleError } from "./harness.ts";
const g = globalThis as any;
const SUB = "../../supabase/functions/razorpay-subscription-webhook/index.ts";
const PAY = "../../supabase/functions/create-payment-link/index.ts";
const ORG = "a0000000-0000-4000-8000-0000000000a1", SECRET = "whsec_sub_test";
const ENV = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_RAZORPAY_SUBSCRIPTIONS_ENABLED: "true", RAZORPAY_SUBSCRIPTION_WEBHOOK_SECRET: SECRET };
async function signed(pay: Record<string, unknown>) {
  const now = Math.floor(Date.now() / 1000);
  const raw = JSON.stringify({ event: "subscription.charged", created_at: now, payload: {
    subscription: { entity: { id: "sub_ABC123", current_start: now - 100, current_end: now + 2592000, notes: { org_id: ORG } } },
    payment: { entity: { id: "pay_USD789", amount: 4900, currency: "USD", status: "captured", created_at: now, ...pay } } } });
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = [...new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw)))].map((b) => b.toString(16).padStart(2, "0")).join("");
  return new Request("https://fn.local/", { method: "POST", headers: { "x-razorpay-signature": sig }, body: raw });
}
async function run(pay: Record<string, unknown>, owner: string | null, add: unknown) {
  resetSupaMock();
  g.__supaResolver = (t: string) => t === "studio_subscriptions" ? { data: owner ? { org_id: owner } : null, error: null } : { data: null, error: null };
  g.__supaRpc = (n: string) => n === "hq_payment_review_add" ? add : { data: { result: "settled" }, error: null };
  const r = setEnv(ENV), f = installFetch(() => { throw new Error("no fetch expected"); }); let res: Response;
  try { await captureConsoleError(async () => { res = await (await loadHandler(SUB))(await signed(pay)); }); return { status: res!.status, rpcs: supaLog().filter((l: any) => l.rpc) }; }
  finally { f(); r(); }
}
const OK = { data: { result: "recorded" }, error: null };

Deno.test("sub-webhook: a USD payment is kept for HQ and answered 200, nothing is settled", async () => {
  const o = await run({}, ORG, OK);
  assertEquals(o.status, 200); assertEquals(o.rpcs.map((x: any) => x.rpc), ["hq_payment_review_add"]);
  const a = o.rpcs[0].args; assertEquals([a.p_provider_payment_id, a.p_studio, a.p_amount_minor, a.p_currency, a.p_provider_subscription_id], ["pay_USD789", ORG, 4900, "USD", "sub_ABC123"]);
});
Deno.test("sub-webhook: USD for a subscription Helm does not know is kept too", async () => {
  const o = await run({}, null, OK); assertEquals(o.status, 200); assertEquals(o.rpcs[0].rpc, "hq_payment_review_add"); assertEquals(o.rpcs[0].args.p_studio, null);
});
Deno.test("sub-webhook: not saved -> 500, so Razorpay sends it again", async () => {
  assertEquals((await run({}, ORG, { data: null, error: { code: "PGRST202", message: "missing" } })).status, 500);
});
Deno.test("sub-webhook: a USD payment that is not captured is still ignored, rupees still settle", async () => {
  const a = await run({ status: "authorized" }, ORG, OK); assertEquals([a.status, a.rpcs.length], [200, 0]);
  const b = await run({ currency: "INR" }, ORG, OK); assertEquals([b.status, b.rpcs[0].rpc], [200, "hq_settle_provider_payment"]);
});
Deno.test("create-payment-link: Razorpay gets the amount due now and the instalment name", async () => {
  resetSupaMock();
  g.__supaRpc = (n: string) => n === "payment_link_begin" ? { data: { action: "create", payment_id: "11111111-1111-4111-8111-111111111111", quote_id: ORG, code: "A-1", amount: 40000, balance: 118000, label: "Advance <b>",
    expire_by: 1900000000, supersede: [], client: {} }, error: null } : { data: n === "payment_link_attach" ? true : null, error: null };
  const r = setEnv({ SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "k", RAZORPAY_KEY_ID: "rzp_test_id", RAZORPAY_KEY_SECRET: "rzp_test_secret", APP_URL: "https://www.helm.events" });
  const f = installFetch(() => jsonResponse({ id: "plink_ABC123", short_url: "https://rzp.io/i/abc123" }));
  try {
    const res = await (await loadHandler(PAY))(post({ token: "a0000000-0000-4000-8000-0000000000aa" })); assertEquals(res.status, 200);
    const b = JSON.parse(String(fetchLog()[0].init?.body ?? (fetchLog()[0] as any).body)); assertEquals(b.amount, 4000000); assert(b.description.startsWith("Event A-1 - Advance") && !b.description.includes("<"));
  } finally { f(); r(); }
});
