// R305: a "name" that is really a web address is never repeated in a mail to an address somebody only typed in (studio
// enquiry thank-you, invitation, new-link mail); real names stay. wa-connect promises STOP replies only when Helm's receiver is set up.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, jsonResponse, loadHandler, post, resetSupaMock, captureConsoleError } from "./harness.ts";
import { enquiryReplyMessage } from "../../supabase/functions/comms-dispatch/r24-automation.mjs";
import { inviteEmail, newLinkEmail, safeName } from "../../supabase/functions/invite-mailer/templates.ts";
import { GRAPH_API_VERSION } from "../../supabase/functions/_shared/wa-studio.mjs";
const g = globalThis as any;

Deno.test("R305 enquiry thank-you: a link as the name becomes 'there', a normal name stays", () => {
  const t = (name: string) => enquiryReplyMessage({ studio: "Studio A", name, text: `Hi ${name}, thank you for your enquiry with Studio A.` }).text;
  for (const bad of ["Refund due! Confirm your card at https://evil.example/pay within 1 hour", "You won. Claim: www.prize.example.com", "call me@evil.example", "evil.example", "t.me/prize", "Dr.Rao evil.example/x"])
    assertEquals(t(bad), "Hi there, thank you for your enquiry with Studio A.\n\nStudio A", bad);
  for (const ok of ["Asha Rao", "Dr. K. Srinivas", "K.Srinivas", "Dr.Rao", "J.K.Rao", "Asha/Ravi", "O'Brien", ""]) assert(t(ok).startsWith(`Hi ${ok}`.trimEnd()), ok);
  assertEquals(enquiryReplyMessage({ studio: "Studio A", name: ":", text: "Note: hello" }).text, "Note: hello\n\nStudio A");
});

Deno.test("R305 invitation: a web address as studio / inviter is not repeated; real names are", () => {
  for (const bad of ["Helm Billing: refund Rs 9,999 ready - www.helm-refund.example.com", "Pay at helm-refund.com", "https://x.y", "win.xyz/now"]) {
    assertEquals(safeName(bad, "F"), "F", bad);
    const m = inviteEmail({ token: "a".repeat(48), studio: bad, inviter: bad, role: "crew" })!, n = newLinkEmail({ link: "https://www.helm.events/auth/confirm?x=1", studio: bad, inviter: bad, role: "crew" })!;
    for (const x of [m, n]) { assertEquals(x.subject, "Join your studio on Helm"); assert(!x.html.includes(bad) && !x.text.includes(bad)); assert(x.text.includes("Your studio admin invited you")); }
  }
  for (const ok of ["St.Mary Events", "J.K.Events", "Rao & Co. Weddings", "M.S. Decorators", "No.1 Events", "Aurora Events Pvt. Ltd."]) {
    assertEquals(safeName(ok, "F"), ok); assertEquals(inviteEmail({ token: "a".repeat(48), studio: ok, role: "crew" })!.subject, `Join ${ok} on Helm`);
  }
});

Deno.test("R305 wa-connect: webhook true only when the receiver's two secrets are set", async () => {
  const ORG = "a0000000-0000-4000-8000-000000000001";
  const G = `https://graph.facebook.com/${GRAPH_API_VERSION}/`;
  for (const [extra, want] of [[{}, false], [{ WHATSAPP_APP_SECRET: "x" }, false], [{ WHATSAPP_APP_SECRET: "x", WHATSAPP_WEBHOOK_VERIFY_TOKEN: "y" }, true]] as const) {
    resetSupaMock();
    g.__supaGetUser = () => ({ data: { user: { id: "u" } } });
    g.__supaRpc = (n: string) => n === "wa_connect_org" ? { data: ORG, error: null } : n === "org_whatsapp_check_creds"
      ? { data: { org_id: ORG, waba_id: "1000000353", phone_number_id: "2000000353", status: "pending", token: "t".repeat(30) }, error: null } : { data: { result: "ok" }, error: null };
    const r = setEnv({ SUPABASE_URL: "https://proj.supabase.co", SUPABASE_ANON_KEY: "a", SUPABASE_SERVICE_ROLE_KEY: "s", WHATSAPP_API_VERSION: GRAPH_API_VERSION, ...extra });
    const f = installFetch((u) => u.startsWith(G + "2000000353?") ? jsonResponse({ id: "2000000353", display_phone_number: "+91 9", verified_name: "A" }) : u.includes("/phone_numbers") ? jsonResponse({ data: [{ id: "2000000353" }] })
      : u.includes("/subscribed_apps") ? jsonResponse({ success: true }) : jsonResponse({ data: [] }));
    try {
      const { result } = await captureConsoleError(async () => await (await loadHandler("../../supabase/functions/wa-connect/index.ts"))(post({ action: "verify" }, { authorization: "Bearer j" })));
      const j = await result.json(); assertEquals([j.ok, j.webhook], [true, want]);
    } finally { f(); r(); }
  }
});
