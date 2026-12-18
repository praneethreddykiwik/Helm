// R312 (row 53): a client who replies STOP to a studio's WhatsApp number is recorded for THAT studio's number
// (wa_set_opt_out with the number id Meta sends; the database maps it to the studio), START undoes it, ordinary
// replies are never stored. Dormant (404) while the two Meta secrets are missing, so nothing runs while WhatsApp is off.
// No outside calls: fetch is blocked, the database is the mock.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, loadHandler, resetSupaMock, supaLog } from "./harness.ts";

const FN = "../../supabase/functions/wa-webhook/index.ts";
const g = globalThis as any;
const SECRET = "app_secret_test";
const ENV = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
  WHATSAPP_APP_SECRET: SECRET, WHATSAPP_WEBHOOK_VERIFY_TOKEN: "verify_test", HELM_DURABLE_RATE_LIMIT: "off" };

function reply(text: string, from = "919800000001", phoneId = "1234567890") {
  return { object: "whatsapp_business_account", entry: [{ id: "555000111", changes: [{ field: "messages", value: {
    metadata: { phone_number_id: phoneId }, messages: [{ from, id: "wamid.T" + text.length, timestamp: "1765000000", type: "text", text: { body: text } }] } }] }] };
}
async function signed(body: unknown, secret = SECRET): Promise<Request> {
  const raw = JSON.stringify(body);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = [...new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw)))].map((b) => b.toString(16).padStart(2, "0")).join("");
  return new Request("https://fn.local/", { method: "POST", headers: { "x-hub-signature-256": "sha256=" + sig }, body: raw });
}
const optCalls = () => supaLog().filter((e) => e.rpc === "wa_set_opt_out");

async function run(env: Record<string, string>, req: () => Promise<Request> | Request) {
  resetSupaMock(); g.__supaRpc = (name: string) => name === "wa_set_opt_out" ? { data: { result: "recorded" }, error: null } : { data: null, error: null };
  const rEnv = setEnv(env); const rF = installFetch(() => { throw new Error("no outside calls"); });
  try { const h = await loadHandler(FN); return await h(await req()); } finally { rF(); rEnv(); }
}

Deno.test("r312 wa STOP: WhatsApp off (secrets missing) -> 404, nothing recorded", async () => {
  const res = await run({ SUPABASE_URL: ENV.SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY: ENV.SUPABASE_SERVICE_ROLE_KEY, WHATSAPP_APP_SECRET: "", WHATSAPP_WEBHOOK_VERIFY_TOKEN: "" }, () => signed(reply("STOP")));
  assertEquals(res.status, 404); assertEquals(optCalls().length, 0);
});

Deno.test("r312 wa STOP: a STOP reply opts that number out for the studio number it was sent to", async () => {
  const res = await run(ENV, () => signed(reply("  Stop ")));
  assertEquals(res.status, 200);
  const c = optCalls(); assertEquals(c.length, 1);
  assertEquals(c[0].args.p_opted_out, true); assertEquals(c[0].args.p_phone, "919800000001"); assertEquals(c[0].args.p_phone_number_id, "1234567890");
  assert(c[0].args.p_event_at, "Meta's message time is passed, so a late START cannot undo a newer STOP");
});

Deno.test("r312 wa STOP: START opts back in; an ordinary reply is not stored", async () => {
  await run(ENV, () => signed(reply("start")));
  assertEquals(optCalls().length, 1); assertEquals(optCalls()[0].args.p_opted_out, false);
  await run(ENV, () => signed(reply("please stop by at 5")));
  assertEquals(supaLog().filter((e) => e.rpc).length, 0);
});

Deno.test("r312 wa STOP: a forged message (bad signature) -> 401, nothing recorded", async () => {
  const res = await run(ENV, () => signed(reply("STOP"), "wrong"));
  assertEquals(res.status, 401); assertEquals(optCalls().length, 0);
});
