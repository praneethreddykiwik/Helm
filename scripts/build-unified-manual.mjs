#!/usr/bin/env node
/* ============================================================================
 * build-unified-manual.mjs - R289 (0469): the FULL v6 user manual as database chapters (the 0467 per-role system).
 *
 *   node scripts/build-unified-manual.mjs          rewrite the newest content migration (scripts/manual-release.mjs: 0490) + its APPLY file
 *   node scripts/build-unified-manual.mjs --check  exit 1 if either file is out of date (CI)
 * 0469 itself is RELEASED and frozen - this script never writes it again (R307).
 *
 * Source: docs/manual/USER-MANUAL.html - the v6 manual exactly as scripts/build-manual.mjs assembles it from the
 * docs/manual/sections/*.md + r2N-*.md chapters and the hand-written core chapters. Edit those sources, run
 * build-manual.mjs, then this script. One database chapter per <section class="mch"> (its <h2 id> = the key):
 *   - part      = the page part it sits in (Start here, Leads & sales, ...), shown as a group in the contents list
 *   - areas     = the h2 data-areas (Roles & access areas); "admin" there = studio admin only (admin_only)
 *   - in_trial  = TRIAL below (the short free-trial manual)
 *   - pictures  = NEVER an <img>: <img class="screen" src="screenshots/NAME.webp" alt> (+ the <p class="cap"> after it)
 *                 and the "Screenshot to add" boxes become <figure class="mshot" data-shot="NAME" data-alt="..."> with an
 *                 optional <figcaption>. public/manual.js swaps the token for an <img> with a short-lived signed URL
 *                 from the private bucket helm-manual/screenshots/NAME.webp. Any other <img> fails the build.
 *   - links     = href="#id" to another chapter, renamed with KEYMAP (every target must be a chapter)
 * Keys that the 0467 chapters already use are renamed (KEYMAP) - the primary key is shared.
 * Output: ASCII only (other characters become HTML entities, titles plain text), no script / handler / style, every text
 * inside $$ quotes. A content change after 0469 is released = raise REV and ship the generated lines in a NEW migration.
 * ========================================================================== */
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PARTS } from './build-manual.mjs';
import { ascii } from './build-role-manual.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SRC = join(ROOT, 'docs/manual/USER-MANUAL.html');
const CHECK = process.argv.includes('--check');

// 1 = 0469 (frozen). 2 = 0487 (R307, 17 Dec 2026). 3 = 0489 (R309, new Settings page)
export const REV = 4;
// the 0467 chapter keys (manual_chapters.key is the primary key) - a v6 chapter with the same id gets a new key
export const R284_KEYS = ['start', 'daily', 'where', 'leads', 'quotes', 'planning', 'resources', 'eventday', 'money', 'crew', 'settings', 'admin', 'faq'];
export const KEYMAP = { leads: 'leads-crm', resources: 'covering-event', eventday: 'event-day', faq: 'help-faq' };
// the short free-trial manual (owner, 11 Dec): getting started, your day, getting around, leads, quotes, FAQ
export const TRIAL = ['intro', 'trial', 'around', 'dashboard', 'leads-crm', 'quote', 'help-faq'];

const decode = (s) => String(s).replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
// a plain-text, ASCII title (the page shows it as text, never as HTML)
export const plainTitle = (h) => decode(h.replace(/<[^>]+>/g, '')).replace(/\s*→\s*/g, ' -> ').replace(/[—–]/g, '-')
  .replace(/[‘’]/g, "'").replace(/[“”]/g, '"').replace(/[^\x20-\x7e]/g, '').replace(/\s+/g, ' ').trim();
const attr = (tag, name) => { const m = new RegExp('\\s' + name + '="([^"]*)"').exec(tag); return m ? m[1] : null; };
const SHOT_RE = /^[a-z0-9][a-z0-9-]{0,59}$/;

export function pictures(html, where) {
  let h = html.replace(/<img\b[^>]*>(\s*<p class="cap">([\s\S]*?)<\/p>)?/g, (m, _c, cap) => {
    const tag = /<img\b[^>]*>/.exec(m)[0];
    const src = attr(tag, 'src') || '';
    const sm = /^screenshots\/([a-z0-9-]+)\.webp$/.exec(src);
    if (!sm || !SHOT_RE.test(sm[1])) throw new Error(where + ': picture not from screenshots/*.webp: ' + src);
    return `<figure class="mshot" data-shot="${sm[1]}" data-alt="${attr(tag, 'alt') || ''}">` + (cap ? `<figcaption>${cap.trim()}</figcaption>` : '') + '</figure>';
  });
  h = h.replace(/<div class="shot-todo"[^>]*>[\s\S]*?<\/div>/g, (m) => {
    const name = String(attr(m, 'data-shot') || '').replace(/\.(webp|png|jpe?g)$/i, '');
    if (!SHOT_RE.test(name)) throw new Error(where + ': bad screenshot name ' + name);
    return `<figure class="mshot" data-shot="${name}" data-alt="${attr(m, 'data-alt') || ''}"></figure>`;
  });
  if (/<img\b/i.test(h)) throw new Error(where + ': an <img> is left - only the figure token is allowed');
  return h;
}

export function chapters(src = readFileSync(SRC, 'utf8')) {
  const starts = [...src.matchAll(/<div class="part" id="part-([\w-]+)"/g)].map((m) => ({ key: m[1], at: m.index }));
  if (!starts.length) throw new Error('no parts found in USER-MANUAL.html');
  const out = [];
  starts.forEach((p, i) => {
    const end = i + 1 < starts.length ? starts[i + 1].at : src.indexOf('<footer', p.at);
    const chunk = src.slice(p.at, end).replace(/<!--[\s\S]*?-->/g, '');
    const part = PARTS.find(([k]) => k === p.key);
    const label = part ? decode(part[1]) : p.key;
    for (const m of chunk.matchAll(/<section class="mch\b[^>]*>([\s\S]*?)<\/section>/g)) {
      const inner = m[1];
      const hm = /<h2 id="([\w-]+)"([^>]*)>([\s\S]*?)<\/h2>/.exec(inner);
      if (!hm) throw new Error('a chapter without <h2 id> in part ' + p.key);
      const id = hm[1];
      const key = KEYMAP[id] || id;
      if (R284_KEYS.includes(key)) throw new Error('chapter key ' + key + ' is a 0467 key - add it to KEYMAP');
      if (!/^[a-z][a-z0-9_-]{1,39}$/.test(key)) throw new Error('bad chapter key ' + key);
      const areasAll = String(attr(hm[2], 'data-areas') || '').split(',').map((x) => x.trim()).filter(Boolean);
      for (const a of areasAll) if (!/^[a-z_]{2,40}$/.test(a)) throw new Error(key + ': bad area ' + a);
      const body = inner.slice(hm.index + hm[0].length).split('\n').map((l) => l.replace(/^\s+/, '')).join('\n').trim();
      out.push({ id, key, part: label, title: plainTitle(hm[3]), areas: areasAll.filter((a) => a !== 'admin'),
        admin: areasAll.includes('admin'), body: pictures(body, key) });
    }
  });
  const ids = new Map(out.map((c) => [c.id, c.key]));
  const seen = new Set();
  out.forEach((c, n) => {
    if (seen.has(c.key)) throw new Error('duplicate chapter key ' + c.key); seen.add(c.key);
    c.order = (n + 1) * 10;
    c.trial = TRIAL.includes(c.key);
    c.body = c.body.replace(/href="#([\w-]+)"/g, (_, t) => { if (!ids.has(t)) throw new Error(c.key + ': link to #' + t + ' is not a chapter'); return `href="#${ids.get(t)}"`; });
    c.html = ascii(c.body);
    if (/<script|<style|<iframe|<img|\son[a-z]+=|\sstyle=|javascript:/i.test(c.html)) throw new Error(c.key + ': unsafe HTML');
    if (c.html.includes('$$') || c.title.includes('$$')) throw new Error(c.key + ': $$ is not allowed');
    if (c.html.length > 60000 || !c.title || c.title.length > 120) throw new Error(c.key + ': too long / no title');
  });
  for (const t of TRIAL) if (!seen.has(t)) throw new Error('trial chapter ' + t + ' not found');
  return out;
}

const arr = (a) => (a.length ? 'array[' + a.map((x) => "'" + x + "'").join(', ') + ']::text[]' : 'array[]::text[]');
export function seedSql(list) {
  return 'select count(*) as chapters_checked from (values\n' + list.map((c) =>
    `(public._r469_chapter_put('${c.key}', $$${c.title}$$, ${c.order}, ${arr(c.areas)}, ${c.admin}, ${c.trial}, ${REV}, $$${ascii(c.part)}$$,\n$$${c.html}$$))`).join(',\n') + '\n) v(k);';
}

// who reads what (tests / the report): mirrors _r467_visible for the v6 edition
export function chaptersFor(list, role, viewable, trial) {
  const r0 = role === 'worker' ? 'crew' : role;
  if (!['admin', 'manager', 'planner', 'sales', 'supervisor', 'quality', 'operations', 'crew'].includes(r0)) return [];
  return list.filter((c) => (!trial || c.trial) && (r0 === 'admin' || (!c.admin && (!c.areas.length || c.areas.some((a) => viewable.includes(a))))))
    .map((c) => c.key);
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  import('./manual-release.mjs').then(({ writeRelease }) => writeRelease(CHECK, 'build-unified-manual'));   // it imports this file back - no top-level await
}
