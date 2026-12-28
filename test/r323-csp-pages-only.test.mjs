// r323-csp-pages-only.test.mjs - R323 (speed plan round 1, 24 Dec 2026): the ~9 KB Content-Security-Policy is sent with
// DOCUMENTS only. Real static files (top-level files and files in the static folders) no longer carry it - a browser ignores
// a CSP on a script / style / font / image / media response, and on the real staging site it cost ~7.5 KB per file on the
// wire (about 40% of a first visit). Every page link - including crafted ones that end in ".js" (/i/x.js,
// /<studio>/quote/<token>.js, a studio named like a folder) - keeps the full policy. Checks vercel.json on every host,
// server.js and public/_headers, and that every other header on files is unchanged (nosniff, HSTS, CORP, cache).
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync, mkdtempSync, mkdirSync, writeFileSync, cpSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(join(ROOT, p), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };

const { ASSET_EXTS, STATIC_DIRS, ROUTE_WORDS, DOC_SOURCE, isAssetPath } = require(join(ROOT, 'scripts', 'csp-hashes.cjs'));
const server = require(join(ROOT, 'server.js'));
const V = JSON.parse(read('vercel.json'));

// Vercel semantics: every matching rule applies in order, a later rule wins per header key; `has` host / query conditions
function vercelHeaders(p, host = null, query = '') {
  const out = {}, q = new URLSearchParams(query.replace(/^\?/, ''));
  for (const r of V.headers) {
    if (r.has && !r.has.every((c) => (c.type === 'host' && host && c.value === host) || (c.type === 'query' && q.has(c.key)))) continue;
    if (new RegExp('^' + r.source + '$').test(p)) for (const h of r.headers) out[h.key.toLowerCase()] = h.value;
  }
  return out;
}
// real static files: no policy
const FILES = ['/store-api.js', '/shell-b.js', '/theme.css', '/og.png', '/favicon.ico', '/manifest.webmanifest', '/vendor/supabase-js-2.119.0.min.js',
  '/vendor/sentry-10.78.0.bundle.min.js', '/fonts/g/fraunces-a9aa1b24.css', '/fonts/g/x.woff2', '/home-assets/hero.mp4', '/home-assets/poster.jpg',
  '/brand/helm-app-icon.png', '/mk/a.webp', '/invite/music/a.mp3', '/email/logo.png', '/og/og.png', '/landing/x.webp',
  '/landing/photos/wedding.webp', '/landing/photos/events.json'];
// documents - including crafted page links that end like a file, and studios named like a folder: full policy
const DOCS = ['/', '/dashboard', '/quotes.html', '/acme-events/quotes', '/acme-events/events/SMP-1003', '/login', '/checkout', '/builder', '/capture',
  '/i/abc', '/i/abc.js', '/i/a/b.css', '/acme-events/quote/tok.js', '/acme-events/work/t.css', '/acme-events/events/x.png', '/acme-events/clients/c.json',
  '/acme-events/proposal/tok.webp', '/brand/quote/tok.js', '/fonts/events/x.png', '/landing/work/t.css', '/home-assets/invite/x.mp4',
  '/logo.svg', '/brand/favicon.svg', '/robots.txt', '/docs/manual.html', '/new-folder/x.js'];
const HOSTS = [null, 'www.helm.events', 'helm.events', 'helm-v01.vercel.app', 'helm-alpha-nine.vercel.app'];

t('the rule: real static files lose the policy; every page link and anything unknown keeps it (fail-safe)', () => {
  const re = new RegExp('^' + DOC_SOURCE + '$');
  for (const p of FILES) { assert.equal(re.test(p), false, p); assert.equal(isAssetPath(p), true, p); }
  for (const p of DOCS) { assert.equal(re.test(p), true, p); assert.equal(isAssetPath(p), false, p); }
  assert.equal(isAssetPath('store-api.js?v=447'), true, 'file paths (no leading /) and query strings work too');
  assert.ok(!ASSET_EXTS.includes('svg') && !ASSET_EXTS.includes('html') && !ASSET_EXTS.includes('pdf'));
});

t('the type list is the asset ACAO rule\'s list minus svg (one list, no drift)', () => {
  const acao = V.headers.find((r) => !r.has && /^\/\(\.\*\)\\\.\(/.test(r.source) && r.headers.some((h) => h.key === 'Access-Control-Allow-Origin'));
  assert.deepEqual(/\\\.\(([^)]+)\)$/.exec(acao.source)[1].split('|').filter((e) => e !== 'svg'), ASSET_EXTS);
});

t('the static folders exist and hold no page; every studio page-link word is excluded from them', () => {
  const walk = (d) => readdirSync(d).flatMap((f) => { const p = join(d, f); return statSync(p).isDirectory() ? walk(p) : [p]; });
  for (const d of STATIC_DIRS) {
    const files = walk(join(ROOT, 'public', d));
    assert.ok(files.length > 0, d + ' exists');
    assert.ok(!files.some((f) => f.endsWith('.html')), d + ' holds no page');
  }
  // every rewrite /<studio>/<word>/<free text> names its word in ROUTE_WORDS (so /<folder>/<word>/x.js stays a page)
  const words = new Set();
  for (const r of V.rewrites || []) { const m = /^\/\(\[a-z0-9-\]\+\)\/([a-z-]+)\/\(\[\^\/\]\+\)/.exec(r.source); if (m) words.add(m[1]); }
  assert.ok(words.size >= 6, 'found the token routes');
  for (const w of words) assert.ok(ROUTE_WORDS.includes(w), 'route word ' + w + ' is in ROUTE_WORDS');
  // the free-text /i/<slug> route is not a static folder
  assert.ok(!STATIC_DIRS.includes('i'));
});

t('vercel.json: no asset-wide rule carries a policy; the base policy is the documents rule right after the catch-all', () => {
  for (const r of V.headers) if (r.source === '/(.*)') assert.ok(!r.headers.some((h) => /content-security-policy/i.test(h.key)), JSON.stringify(r.has || 'catch-all'));
  assert.equal(V.headers[0].source, '/(.*)');
  assert.equal(V.headers[1].source, DOC_SOURCE);
  assert.deepEqual(V.headers[1].headers.map((h) => h.key), ['Content-Security-Policy', 'Reporting-Endpoints']);
  const hostCsp = V.headers.filter((r) => r.has && r.has[0].type === 'host' && r.headers.some((h) => h.key === 'Content-Security-Policy'));
  assert.ok(hostCsp.length >= 1 && hostCsp.every((r) => r.source === DOC_SOURCE), 'the staging-site policy is documents-only too');
});

t('vercel.json on every host: files get no policy but keep nosniff / HSTS / CORP / cache; documents keep the full policy', () => {
  for (const host of HOSTS) {
    for (const p of FILES) {
      const h = vercelHeaders(p, host, '?v=1');
      for (const k of ['content-security-policy', 'reporting-endpoints', 'content-security-policy-report-only']) assert.equal(h[k], undefined, `${host} ${p} ${k}`);
      assert.equal(h['x-content-type-options'], 'nosniff', p);
      assert.match(h['strict-transport-security'], /max-age=63072000/, p);
      assert.equal(h['cross-origin-resource-policy'], p.startsWith('/email/') ? 'cross-origin' : 'same-origin', p);   // e-mail pictures are loaded by mail apps (unchanged)
    }
    for (const p of DOCS) assert.match(vercelHeaders(p, host)['content-security-policy'] || '', /default-src 'self'/, `${host} ${p}`);
  }
  assert.equal(vercelHeaders('/store-api.js', null, '?v=447')['cache-control'], 'public, max-age=31536000, immutable', 'versioned files stay immutable');
  assert.match(vercelHeaders('/dashboard', 'www.helm.events')['reporting-endpoints'], /hxbrxakfqoywuzdvipsd/, 'live pages still report policy problems');
  assert.match(vercelHeaders('/dashboard', 'helm-v01.vercel.app')['reporting-endpoints'], /xizehqgeyjcfpzrdymly/, 'staging pages report to staging');
});

t('server.js (local) mirrors it by the file it serves: page files keep the policy, static files lose it', () => {
  const REQ = { headers: { host: 'www.helm.events' } };
  for (const f of ['store-api.js', 'theme.css', 'vendor/supabase-js-2.119.0.min.js', 'og.png', 'fonts/g/fraunces-a9aa1b24.css']) {
    const h = server.securityHeadersFor(REQ, join(ROOT, 'public', f));
    assert.equal(h['Content-Security-Policy'], undefined, f); assert.equal(h['Reporting-Endpoints'], undefined, f);
    assert.equal(h['X-Content-Type-Options'], 'nosniff', f);
  }
  for (const f of ['dashboard.html', 'index.html', 'login.html', 'invite.html', 'approve.html', 'work.html', 'brand/favicon.svg'])
    assert.match(server.securityHeadersFor(REQ, join(ROOT, 'public', f))['Content-Security-Policy'], /default-src 'self'/, f);
});

t('public/_headers (Cloudflare semantics, unused by Vercel): detaches only in folders that can never be a studio link', () => {
  const H = read('public/_headers');
  for (const d of ['vendor', 'email', 'invite', 'mk', 'og']) assert.match(H, new RegExp('^/' + d + '/\\*\\n  ! Content-Security-Policy\\n  ! Reporting-Endpoints\\n', 'm'), d);
  for (const d of ['fonts', 'brand', 'landing', 'home-assets']) assert.ok(!new RegExp('^/' + d + '/\\*\\n  ! Content-Security-Policy', 'm').test(H), d + ' could be a studio name');
  assert.ok(!/^\/\*\.[a-z0-9]+\n  ! Content-Security-Policy/m.test(H), 'no per-type splat (it would also match page links)');
});

t('path-to-regexp v6 (Vercel): one group, every nested group is (?: or (?!, pattern not starting with "?"', () => {
  assert.ok(DOC_SOURCE.startsWith('/(') && DOC_SOURCE.endsWith(')'));
  const inner = DOC_SOURCE.slice(2, -1);
  assert.notEqual(inner[0], '?');
  for (let i = 0; i < inner.length; i++) if (inner[i] === '(' && inner[i - 1] !== '\\') assert.equal(inner[i + 1], '?', 'group at ' + i);
  assert.match(read('scripts/gen-csp.mjs'), /a \/\(\.\*\) rule carries a Content-Security-Policy - use DOC_SOURCE/, 'gen-csp refuses a policy on the catch-all');
});

t('every real file of those types that Helm ships is treated as a file (none still carries the policy)', () => {
  const pub = join(ROOT, 'public');
  const walk = (d) => readdirSync(d).flatMap((f) => { const p = join(d, f); return statSync(p).isDirectory() ? walk(p) : [p]; });
  const typed = new RegExp('\\.(?:' + ASSET_EXTS.join('|') + ')$');
  const files = walk(pub).map((f) => f.slice(pub.length + 1)).filter((r) => typed.test(r));
  assert.ok(files.length > 300, 'found the shipped files');
  const keep = files.filter((r) => !isAssetPath(r));
  assert.deepEqual(keep, [], 'add the folder to STATIC_DIRS (scripts/csp-hashes.cjs) if it holds no page, or rename a sub-folder that is a page-link word');
  // the home page photos moved out of /landing/events/ (a page-link word) - nothing points there any more
  for (const f of ['public/home.js', 'public/index.html', 'public/landing/photos/events.json']) assert.doesNotMatch(read(f), /landing\/events/, f);
});

t('the not-found page carries its own strict policy (a missing file address gets file headers, not page headers)', () => {
  const html = read('public/404.html');
  const m = /<meta charset="utf-8">\n<meta http-equiv="Content-Security-Policy" content="([^"]+)">\n/.exec(html);
  assert.ok(m, 'meta policy right after the charset, before any style or script');
  const pol = m[1];
  for (const d of ["default-src 'self'", "object-src 'none'", "base-uri 'self'", "script-src 'self'", "connect-src 'self'", "frame-src 'none'",
    "require-trusted-types-for 'script'", 'trusted-types helm default']) assert.ok(pol.includes(d), d);
  assert.doesNotMatch(pol.split(';').find((x) => x.trim().startsWith('script-src')), /unsafe-inline|unsafe-eval|https?:/, 'script-src is self only');
  assert.match(pol, /style-src 'self' 'sha256-[A-Za-z0-9+/=]{44}'/, "the page's own style block by hash");
  assert.doesNotMatch(html, /<script(?![^>]*\bsrc=)[^>]*>/, 'no inline script on the not-found page');
  // Vercel: a missing file address carries no header policy - the meta one is what protects that page
  assert.equal(vercelHeaders('/zz-missing.js', 'www.helm.events')['content-security-policy'], undefined);
  execFileSync(process.execPath, [join(ROOT, 'scripts', 'gen-csp.mjs'), '--check'], { stdio: 'pipe' });   // throws if the meta is stale
});

t('gen-csp finds the documents rules by shape and gives them the current pattern (folder list can change safely)', () => {
  const tmp = mkdtempSync(join(tmpdir(), 'r323-'));
  mkdirSync(join(tmp, 'scripts')); mkdirSync(join(tmp, 'public'));
  for (const f of ['gen-csp.mjs', 'csp-hashes.cjs']) cpSync(join(ROOT, 'scripts', f), join(tmp, 'scripts', f));
  const old = '/((?!(?:vendor/.+|[^/]+)\\.(?:js|css)$).*)';
  writeFileSync(join(tmp, 'vercel.json'), JSON.stringify({ headers: [{ source: '/(.*)', headers: [{ key: 'X-Content-Type-Options', value: 'nosniff' }] },
    { source: old, headers: [{ key: 'Content-Security-Policy', value: "default-src 'self'; script-src 'self'" }] }] }));
  writeFileSync(join(tmp, 'public', '_headers'), "/*\n  Content-Security-Policy: script-src 'self'\n");
  writeFileSync(join(tmp, 'public', 'a.html'), '<p>x</p>');
  execFileSync(process.execPath, [join(tmp, 'scripts', 'gen-csp.mjs')], { stdio: 'pipe' });
  const out = JSON.parse(readFileSync(join(tmp, 'vercel.json'), 'utf8'));
  assert.equal(out.headers[1].source, DOC_SOURCE, 'the old pattern was replaced by the current one');
  execFileSync(process.execPath, [join(tmp, 'scripts', 'gen-csp.mjs'), '--check'], { stdio: 'pipe' });
});

console.log(`\n${n} passed`);
