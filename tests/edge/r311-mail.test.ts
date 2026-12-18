// R311 (0491): a studio's client payment / quote reminders carry "Stop these e-mails" + RFC 8058 one-click headers (topic
// "reminders", that studio only); a client who stopped them gets nothing (row skipped, reason noted); a database without
// 0491 sends exactly as before (service footer, no List-Unsubscribe). Mock-only: fake SMTP, no network, no real e-mail.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, loadHandler, resetSupaMock, captureConsoleError } from "./harness.ts";

const g = globalThis as any;
const FN = "../../supabase/functions/comms-dispatch/index.ts";
const CRON = "comms-shared-secret-xyz";
const V2 = "v2." + "a".repeat(32) + "." + "b".repeat(64);
const ID = "b0000000-0000-4000-8000-000000000001";
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
  HELM_COMMS_SECRET: CRON, APP_URL: "https://www.helm.events", SMTP_HOST: "smtp.gmail.com", SMTP_PORT: "587", SMTP_USER: "owner@gmail.com", SMTP_PASS: "gmail-app-pass" };

// ---- in-memory fake SMTP server behind Deno.connect --------------------------------------
type Sent = { from: string; rcpt: string; data: string };
function installFakeSmtp(): { sent: Sent[]; connects: { hostname: string; port: number }[]; restore: () => void } {
  const sent: Sent[] = [], connects: { hostname: string; port: number }[] = [];
  const orig = (Deno as any).connect, origTls = (Deno as any).connectTls, origStart = (Deno as any).startTls;
  const enc = new TextEncoder(), dec = new TextDecoder();
  const fake = (o: { hostname: string; port: number }) => {
    connects.push({ hostname: o.hostname, port: o.port });
    let out = "220 fake ready\r\n", inbuf = "", inData = false, cur: Sent = { from: "", rcpt: "", data: "" };
    const pump = () => {
      for (;;) {
        if (inData) {
          const end = inbuf.indexOf("\r\n.\r\n"); if (end < 0) return;
          cur.data = inbuf.slice(0, end); inbuf = inbuf.slice(end + 5); inData = false;
          sent.push(cur); cur = { from: "", rcpt: "", data: "" }; out += "250 queued\r\n"; continue;
        }
        const i = inbuf.indexOf("\r\n"); if (i < 0) return;
        const line = inbuf.slice(0, i); inbuf = inbuf.slice(i + 2);
        if (line.startsWith("EHLO")) out += "250-fake\r\n250-STARTTLS\r\n250 AUTH PLAIN\r\n";   // R32 SRV-1: port 587 upgrades first
        else if (line === "STARTTLS") out += "220 go ahead\r\n";
        else if (line.startsWith("AUTH")) out += "235 ok\r\n";
        else if (line.startsWith("MAIL FROM:")) { cur.from = line.slice(10); out += "250 ok\r\n"; }
        else if (line.startsWith("RCPT TO:")) { cur.rcpt = line.slice(8); out += "250 ok\r\n"; }
        else if (line === "DATA") { out += "354 go\r\n"; inData = true; }
        else if (line === "QUIT") out += "221 bye\r\n";
      }
    };
    return {
      read: (buf: Uint8Array) => { const b = enc.encode(out); out = ""; buf.set(b.subarray(0, buf.length)); return Promise.resolve(b.length ? Math.min(b.length, buf.length) : null); },
      write: (d: Uint8Array) => { inbuf += dec.decode(d); pump(); return Promise.resolve(d.length); },
      close: () => {},
    };
  };
  (Deno as any).connect = (o: any) => Promise.resolve(fake(o));
  (Deno as any).connectTls = (o: any) => Promise.resolve(fake(o));
  (Deno as any).startTls = (conn: any) => Promise.resolve(conn);   // the in-memory fake is already "secure"
  return { sent, connects, restore: () => { (Deno as any).connect = orig; (Deno as any).connectTls = origTls; (Deno as any).startTls = origStart; } };
}
// decode the base64 text/plain part (+ the raw headers) of a fake-server message
function partsOf(raw: string): { headers: string; text: string; html: string } {
  const [headers] = raw.split("\r\n\r\n");
  const b64s = [...raw.matchAll(/Content-Transfer-Encoding: base64\r\n\r\n([A-Za-z0-9+/=\r\n]+?)(?:\r\n--|$)/g)].map((m) => m[1].replace(/\r\n/g, ""));
  const d = (s: string) => new TextDecoder().decode(Uint8Array.from(atob(s || ""), (c) => c.charCodeAt(0)));
  return { headers, text: d(b64s[0]), html: d(b64s[1] || "") };
}


const ROW = { id: ID, purpose: "pay_reminder", channel: "email", to: "client@example.com",
  payload: { subject: "Payment reminder", text: "Hi Asha, Rs 20,000 is due on 20 Dec 2026.", studio: "Sparkle Events" } };
function wireDb(answer: any) {
  resetSupaMock();
  const marks: Record<string, string> = {}, skips: any[] = [], calls: string[] = [];
  g.__supaRpc = (name: string, args: any) => {
    calls.push(name);
    if (name === "comms_outbox_claim") return { data: [ROW], error: null };
    if (name === "comms_outbox_reminder_unsub") return answer;
    if (name === "email_optout_note_skip") { skips.push(args); return { data: true, error: null }; }
    if (name === "comms_outbox_mark") { marks[args.p_id] = args.p_status; return { data: null, error: null }; }
    return { data: [], error: null };
  };
  return { marks, skips, calls };
}
const run = async () => {
  const r = setEnv(BASE);
  try {
    const h = await loadHandler(FN);
    const { result } = await captureConsoleError(async () => await h(new Request("https://fn.local/", { method: "POST", headers: { "x-helm-cron-secret": CRON } })));
    return await result.json();
  } finally { r(); }
};

Deno.test("R311 reminder with a link: visible Stop these e-mails + one-click headers", async () => {
  const db = wireDb({ data: { ok: true, opted_out: false, token: V2 }, error: null });
  const smtp = installFakeSmtp(); const f = installFetch((url) => { throw new Error("unexpected fetch " + url); });
  try {
    const out = await run();
    assertEquals(out.sent, 1); assertEquals(db.marks[ID], "sent");
    const p = partsOf(smtp.sent[0].data);
    assert(p.text.includes("Stop these e-mails: https://www.helm.events/unsubscribe?t=" + V2), "visible link in text");
    assert(p.html.includes(">Stop these e-mails</a>"), "visible link in html");
    assert(p.headers.includes("List-Unsubscribe: <mailto:unsubscribe@helm.events?subject=unsubscribe>, <https://proj.supabase.co/functions/v1/email-unsubscribe?t=" + V2 + ">"));
    assert(p.headers.includes("List-Unsubscribe-Post: List-Unsubscribe=One-Click"));
    assert(!p.text.includes("client@example.com"), "address never in the footer");
  } finally { smtp.restore(); f.restore?.(); }
});

Deno.test("R311 client stopped this studio's reminders: nothing sent, skipped, reason noted", async () => {
  const db = wireDb({ data: { ok: true, opted_out: true, token: V2 }, error: null });
  const smtp = installFakeSmtp(); const f = installFetch((url) => { throw new Error("unexpected fetch " + url); });
  try {
    const out = await run();
    assertEquals(smtp.sent.length, 0); assertEquals(out.sent, 0);
    assertEquals(db.marks[ID], "skipped");
    assertEquals(db.skips.length, 1); assertEquals(db.skips[0].p_topic, "reminders"); assertEquals(db.skips[0].p_reason, "opted_out");
  } finally { smtp.restore(); f.restore?.(); }
});

Deno.test("R311 database without 0491: the reminder goes out as before (service footer, no headers)", async () => {
  const db = wireDb({ data: null, error: { code: "PGRST202", message: "not found" } });
  const smtp = installFakeSmtp(); const f = installFetch((url) => { throw new Error("unexpected fetch " + url); });
  try {
    const out = await run();
    assertEquals(out.sent, 1); assertEquals(db.marks[ID], "sent");
    const p = partsOf(smtp.sent[0].data);
    assert(p.text.includes("You received this because a payment is due"));
    assert(!/List-Unsubscribe/.test(p.headers)); assert(!p.text.includes("Stop these e-mails"));
  } finally { smtp.restore(); f.restore?.(); }
});
