// R293 Turnstile, made ready to switch on (dormant until the owner adds a key):
//  1. config.js: ONE block at the end holds the public site keys - production (www.helm.events / helm.events) and
//     staging (helm-v01.vercel.app / localhost). Empty = off. Any other host (previews, old aliases) never gets a key.
//  2. committed keys are EMPTY (nothing changes until the owner says so) and no secret-looking value is in the file
//  3. login.html: "Resend email" (inbox card) and "Resend confirmation link" (sign-in form) now send the check too,
//     because Supabase asks for it on resend once its CAPTCHA is on; the token is reset after each try
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const r = (f) => readFileSync(new URL("../" + f, import.meta.url), "utf8");
let n = 0;
function t(name, fn) { try { fn(); n++; } catch (e) { console.error("✗ " + name); throw e; } }

const CFG = r("public/config.js");
const LOGIN = r("public/login.html");
const KEYS_RE = /\}\)\(\{ production: "", staging: "" \}\);\s*$/;

function siteKeyFor(host, keys) {
  let src = CFG.replace(/document\.write\([^;]*;/g, "");
  if (keys) src = src.replace(KEYS_RE, "})(" + JSON.stringify(keys) + ");\n");
  const win = {};
  const ctx = { window: win, location: { hostname: host, search: "", pathname: "/" }, document: { readyState: "complete", write() {} }, console: { log() {}, warn() {}, error() {}, info() {} }, URLSearchParams };
  ctx.window = win; win.location = ctx.location; win.document = ctx.document;
  vm.runInNewContext(src, ctx);
  return win.SUPABASE_CONFIG && win.SUPABASE_CONFIG.captcha ? win.SUPABASE_CONFIG.captcha.siteKey : undefined;
}
const K = { production: "0x4AAAAAAAprodKEY_123", staging: "0x4AAAAAAAstageKEY_456" };

t("1a the one key block is at the end of config.js, keys empty, clearly marked", () => {
  assert.match(CFG, />>> TURNSTILE SITE KEYS GO HERE <<</);
  assert.match(CFG, KEYS_RE);
  assert.match(CFG, /captcha: \{ provider: "turnstile", siteKey: "",/);
});
t("1b empty keys = off on every host", () => {
  for (const h of ["www.helm.events", "helm.events", "helm-v01.vercel.app", "localhost", "helm-git-x.vercel.app"]) assert.equal(siteKeyFor(h), "", h);
});
t("1c production key only on helm.events + www", () => {
  assert.equal(siteKeyFor("www.helm.events", K), K.production);
  assert.equal(siteKeyFor("helm.events", K), K.production);
});
t("1d staging key on helm-v01 + localhost; previews and other hosts stay off", () => {
  assert.equal(siteKeyFor("helm-v01.vercel.app", K), K.staging);
  assert.equal(siteKeyFor("localhost", K), K.staging);
  assert.equal(siteKeyFor("127.0.0.1", K), K.staging);
  assert.equal(siteKeyFor("helm-git-feat-x-vk-hub.vercel.app", K), "");
  assert.equal(siteKeyFor("helm-alpha-nine.vercel.app", K), "");
  assert.equal(siteKeyFor("evil-helm.events.example", K), "");
});
t("1e staging on does not switch live on (and the other way round)", () => {
  assert.equal(siteKeyFor("www.helm.events", { production: "", staging: K.staging }), "");
  assert.equal(siteKeyFor("helm-v01.vercel.app", { production: K.production, staging: "" }), "");
});
t("2 no secret in config.js (Turnstile secrets start 0x4AAAAAAA... and are long; only the empty slots exist)", () => {
  assert.doesNotMatch(CFG, /0x4[A-Za-z0-9_-]{20,}/);
  assert.doesNotMatch(CFG, /TURNSTILE_SECRET_KEY\s*[:=]\s*["'][^"']+["']/);
});
t("3a inbox card has its own check host; resend sends the token and resets it", () => {
  assert.match(LOGIN, /<div class="captcha" id="rsCaptcha" hidden><\/div>\s*<button type="button" class="btn ghost" id="inboxResend">/);
  assert.match(LOGIN, /rsCap=HelmAuthUI\.mountCaptcha\(\$\("#rsCaptcha"\),\{action:"resend"\}\)/);
  assert.match(LOGIN, /resendSignup\(email,\{ emailRedirectTo:confirmRedirect\(\), captchaToken:capToken\(rc\) \}\)/);
  assert.match(LOGIN, /finally\{ capReset\(rc\); \}/);
  assert.match(LOGIN, /if\(capMissing\(rc\)\)\{ showErr\(errEl,/);
});
t("3b the sign-in form's resend uses the sign-in check", () => {
  assert.match(LOGIN, /doResend\(i\.value,\$\("#okmsg"\),\$\("#err"\),b,"Resend confirmation link",true\);/);
  assert.match(LOGIN, /if\(onForm\) ensureCap\(\); else if\(!rsCap/);
  assert.match(LOGIN, /const rc=onForm\? cap : rsCap;/);
});
console.log("r293-turnstile: " + n + " passed");
