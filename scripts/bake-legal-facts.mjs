#!/usr/bin/env node
/* bake-legal-facts.mjs - r282: write the company facts from public/legal-facts.js straight into the HTML of
 * every legal page, so the facts are in the page itself (link checkers, crawlers and Meta's reviewers that do
 * not run JavaScript see "Kiwik Consulting Services", not "To be updated"). legal-facts.js still runs in the
 * browser and applies the same values, so the page looks the same either way.
 *   node scripts/bake-legal-facts.mjs          -> rewrite the pages
 *   node scripts/bake-legal-facts.mjs --check  -> exit 1 if any page is out of date (used by the test)
 * Edit facts ONLY in public/legal-facts.js, then run this script. */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ROOT = path.join(path.dirname(new URL(import.meta.url).pathname), '..', 'public');
const LF = require(path.join(ROOT, 'legal-facts.js'));
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const SPAN = /<span([^>]*?)\sdata-fact="([^"]+)"([^>]*)>([\s\S]*?)<\/span>/g;

function bake(html) {
  return html.replace(SPAN, (all, pre, key, post) => {
    const attrs = (pre + post).replace(/\sclass="lg-ph"/, '').replace(/\shidden/, '');
    const r = LF.resolve(key);
    if (r.missing) return `<span class="lg-ph"${attrs.replace(/\sclass="[^"]*"/, '')} data-fact="${key}">${esc(r.text)}</span>`;
    if (r.confirmed) return `<span${attrs} data-fact="${key}" hidden></span>`;
    if (r.email) return `<span${attrs} data-fact="${key}"><a href="mailto:${esc(r.email)}">${esc(r.email)}</a></span>`;
    return `<span${attrs} data-fact="${key}">${esc(r.text)}</span>`;
  });
}
const check = process.argv.includes('--check');
let stale = [];
for (const f of fs.readdirSync(ROOT).filter(f => f.endsWith('.html')).sort()) {
  const p = path.join(ROOT, f), html = fs.readFileSync(p, 'utf8');
  if (!html.includes('data-fact="')) continue;
  const out = bake(html);
  if (out !== html) { stale.push(f); if (!check) fs.writeFileSync(p, out); }
}
if (check) { if (stale.length) { console.error('legal facts not baked into: ' + stale.join(', ') + ' - run node scripts/bake-legal-facts.mjs'); process.exit(1); } console.log('legal facts baked: ok'); }
else console.log('baked ' + stale.length + ' page(s): ' + stale.join(', '));
