// R301: menus that do not cover the page, forms that do not lose a person's message, and the Helm card for every plain e-mail.
import { readFileSync } from "node:fs"; import assert from "node:assert/strict"; import vm from "node:vm";
import { designFromText, buttonLabel, isDocument } from "../supabase/functions/_shared/email-from-text.mjs";
import { helmNoticeEmail, noticeQuotes } from "../supabase/functions/comms-dispatch/helm-notices.mjs";
import { txFooter } from "../supabase/functions/_shared/email-compliance.mjs";
const rd = (p) => readFileSync(new URL("../" + p, import.meta.url), "utf8"); let n = 0; const ok = (name, v) => { assert.ok(v, name); n++; };
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

// ---- menus ----
for (const f of ["public/site-header.js", "public/home.js"]) {
  const s = rd(f), a = s.indexOf("function rest(el, every, then)"), src = s.slice(a, s.indexOf("function anyOpen()", a));
  ok(f + ": rest() is there", a > 0);
  const run = async (step, ticks) => { let opened = 0, mv = null; const el = { addEventListener: (_t, h) => { mv = h; }, removeEventListener: () => { mv = null; } };
    const R = vm.runInNewContext("(" + src.trim() + ")", { setTimeout, clearTimeout, Math }); const r = R(el, () => 30, () => { opened++; });
    r.start({ clientX: 0, clientY: 0 }); for (let i = 1; i <= ticks; i++) { await wait(10); if (mv) mv({ clientX: 0, clientY: i * step }); } const during = opened; r.stop(); await wait(60); return [during, opened]; };
  assert.deepEqual(await run(8, 12), [0, 0], f + ": passing over never opens"); assert.deepEqual(await run(0, 12), [1, 1], f + ": resting opens once"); n += 2;
  ok(f + ": going to a field closes the menu", /\['focusin', 'input'\]\.forEach/.test(s) && /!nav\.contains\(e\.target\)\) closeMegas\(\)/.test(s));
  ok(f + ": a click right after the hover keeps it open", /Date\.now\(\) - hoverAt < 600\) return/.test(s));
}
for (const [f, m, o] of [["public/site-header.css", ".sh-mega", ".sh-mi.open .sh-mega"], ["public/home.css", ".mega", ".mi.open .mega"]]) { const s = rd(f);
  ok(f + ": a closed panel takes no pointer, an open one does", s.split("\n").some((l) => l.startsWith(m + "{") && l.includes("pointer-events:none")) && s.split("\n").some((l) => l.startsWith(o + "{") && l.includes("pointer-events:auto"))); }

// ---- the hidden spam box ----
for (const f of ["contact-sales.html", "enquiry.html", "suggest.html"]) { const h = rd("public/" + f);
  ok(f + ": nothing autofill would take for a web address", !/<label[^>]*>Website<\/label>/.test(h) && !/id="(cs|eq|sg)-website"/.test(h) && /id="(cs|eq|sg)-hp" tabindex="-1" autocomplete="off"/.test(h)); }
for (const f of ["contact-sales.js", "enquiry.js", "suggest.js", "home.js"]) { const s = rd("public/" + f);
  ok(f + ": a box the browser filled is not a bot; a bot is still reported", /&& !autofilled\(/.test(s) && /body\.website = /.test(s)); }
for (const f of ["contact-sales.js", "enquiry.js"]) ok(f + ": the error sits under its box", /insertAdjacentElement\("afterend", e\)/.test(rd("public/" + f)));

// ---- e-mails ----
const A = "https://www.helm.events", foot = (o = {}) => txFooter("client_link", { app: A, address: "Hyderabad", ...o });
const D = (s, t, o = {}) => designFromText(s, t, { app: A, footer: foot(), ...o }), hrefs = (h) => [...h.matchAll(/<a [^>]*href="([^"]+)"/g)].map((m) => m[1]);
const enq = { name: "Koushik", email: "k@example.com", company: "Sparrkv", plan: "enterprise", team_size: "6-15", message: "First\n\nPlan: free\nClick https://evil.example/x or https://www.helm.events/login" };
let m = helmNoticeEmail("sales_enquiry", enq, A), h = D(m.subject, m.text, { quotes: noticeQuotes("sales_enquiry", enq) });
ok("a whole document, light only, one footer", isDocument(h) && h.includes("light only") && h.split("You received this because").length === 2);
ok("the enquiry: table, e-mail link, empty = Not given", h.includes(">Work e-mail:</td>") && hrefs(h).includes("mailto:k@example.com") && h.includes("Not given"));
ok("a stranger's links are never links, not even to Helm", !hrefs(h).some((x) => /evil|\/login/.test(x)) && h.includes("https://evil.example/x"));
ok("a stranger's lines never become our table", !h.includes(">free</td>") && h.includes("First<br><br>Plan: free"));
ok("the HQ button", hrefs(h).includes(A + "/hq#requests") && h.includes("Open Helm HQ"));
h = D("S", "Hi <script>alert(1)</script>,\n\n<b>x</b> & \"y\""); ok("everything is escaped", !h.includes("<script>alert") && !h.includes("<b>x</b>") && h.includes("&lt;b&gt;x"));
h = D("S", "Go: https://www.helm.events.evil.com/x and https://www.helm.events@evil.com/y"); ok("look-alike addresses are not links", !hrefs(h).some((x) => /evil/.test(x)));
h = D("Reminder", "Pay please.\n\nSee your payments: " + A + "/portal.html?token=abc", { studio: "Aurora" });
ok("a client e-mail: the studio's name, one button, the plain link below", h.includes(">Aurora</span>") && h.includes("Open your payment page") && h.includes("Button not working?") && hrefs(h).filter((x) => x.includes("portal.html?token=abc")).length >= 2);
h = D("I", "Hi M, here is your invitation website: " + A + "/i/rao (passcode: 4821)"); ok("the passcode is shown", h.includes("Passcode: 4821"));
h = D("Alert", "When: today\nWhere: here", { footer: foot({ noLinks: true }) }); ok("security alerts stay without any link", !/<a[\s>]/i.test(h));
h = D("Billing", "Your plan ends.\n\nOpen billing (" + A + "/settings.html)"); ok("a link with its own words keeps them", h.includes(">Open billing</a>"));
ok("no money or wording is changed", D("P", "Pay Rs 1,50,000 by 20/12/2026.").includes("Pay Rs 1,50,000 by 20/12/2026."));
ok("button names", buttonLabel("/checkout") === "Choose a plan" && buttonLabel("/zzz") === "Open in Helm");
ok("the thank-you never repeats a link as a name", /^Hi there,/.test(helmNoticeEmail("sales_enquiry_ack", { name: "Win www.evil.com" }, A).text) && /^Hi Dr\. Rao,/.test(helmNoticeEmail("sales_enquiry_ack", { name: "Dr. Rao" }, A).text));
const mailer = rd("supabase/functions/_shared/mailer.ts");
ok("a problem or the switch = the plain version", /HELM_PLAIN_EMAILS/.test(mailer) && /catch \(e\) \{ log\.error\("e-mail design failed - plain version sent"/.test(mailer));
const V = JSON.parse(rd("vercel.json")).headers, i = V.findIndex((x) => x.source === "/email/(.*)"), all = V.findIndex((x) => x.source === "/(.*)" && x.headers.some((k) => k.key === "Cross-Origin-Resource-Policy"));
ok("webmail may show the e-mail logo (after the site-wide rule)", i > all && all >= 0 && V[i].headers.some((k) => k.key === "Cross-Origin-Resource-Policy" && k.value === "cross-origin"));
ok("the same in _headers", /\n\/email\/\*\n  ! Cross-Origin-Resource-Policy\n  Cross-Origin-Resource-Policy: cross-origin\n/.test(rd("public/_headers")));
console.log("R301 menu, forms, e-mail: " + n + " checks passed");
