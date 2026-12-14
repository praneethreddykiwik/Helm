#!/usr/bin/env node
/* ============================================================================
 * build-trial-manual.mjs - R292 (0471): the FREE-TRIAL manual, its own edition of chapters (owner, 14 Dec 2026:
 * "a different manual for free and paid - the trial has limited features").
 *
 *   node scripts/build-trial-manual.mjs          rewrite the chapter block of 0471 + supabase/APPLY-0471.sql
 *   node scripts/build-trial-manual.mjs --check  exit 1 if either file is out of date (CI)
 *
 * Sources: docs/manual/trial/*.md (the safe Markdown subset of scripts/build-manual.mjs). Front matter:
 *   key: t-leads          chapter id - every trial chapter key starts with "t-"
 *   order: 100            position in the contents list
 *   part: Leads & sales   the group it is listed under
 *   areas: leads, crm     Roles & access areas - a role that can open NONE of them does not get the chapter
 *   admin: yes            studio admin only
 *   rev: 1                raise it when the text changes: the database only takes a HIGHER revision
 * Pictures: a line "@shot NAME | caption" (NAME = docs/manual/screenshots/NAME.webp, which must exist) becomes the
 * <figure class="mshot" data-shot> token that public/manual.js signs from the private bucket - never an <img>.
 * Links: [text](#t-key) to another trial chapter only.
 * ========================================================================== */
import { readFileSync, writeFileSync, readdirSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { md, esc } from './build-manual.mjs';
import { ascii } from './build-role-manual.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SRC = join(ROOT, 'docs/manual/trial');
const SHOTS = join(ROOT, 'docs/manual/screenshots');
const MIG = join(ROOT, 'supabase/migrations/0471_r292_trial_manual.sql');
const APPLY = join(ROOT, 'supabase/APPLY-0471.sql');
const CHECK = process.argv.includes('--check');
export const PARTS = ['Start here', 'Leads & sales', 'Quotes & clients', 'Planning & layouts', 'Event day', 'Money', 'Team & crew', 'Settings', 'Help'];
// the v6 chapters that only make sense during a trial - hidden from paid studios (kept, never deleted)
export const PAID_HIDDEN = ['trial', 'after'];
const SHOT_RE = /^[a-z0-9][a-z0-9-]{0,59}$/;

export function parseTrialChapter(file, text, shotExists = (n) => existsSync(join(SHOTS, n + '.webp'))) {
  const t = text.replace(/\r\n?/g, '\n');
  const fm = /^---\n([\s\S]*?)\n---\n?/.exec(t);
  if (!fm) throw new Error(file + ': front matter missing');
  const meta = {};
  for (const line of fm[1].split('\n')) { const m = /^([\w-]+):\s*(.*)$/.exec(line); if (m) meta[m[1].toLowerCase()] = m[2].trim(); }
  let body = t.slice(fm[0].length);
  const h1 = /^#\s+(.+)$/m.exec(body);
  const list = (v) => String(v || '').split(/[,\s]+/).map((x) => x.trim()).filter(Boolean);
  const c = { file, key: meta.key, title: h1 ? h1[1].trim() : '', order: Number(meta.order || 500), part: meta.part || '',
    areas: list(meta.areas), admin: /^(yes|true|1)$/i.test(String(meta.admin || '')), rev: Number(meta.rev || 1) };
  if (!/^t-[a-z0-9][a-z0-9_-]{0,37}$/.test(c.key || '')) throw new Error(file + ': key must start with t-');
  if (!PARTS.includes(c.part)) throw new Error(file + ': unknown part ' + c.part);
  if (!c.title || c.title.length > 120) throw new Error(file + ': title (# line) missing or too long');
  if (!Number.isInteger(c.order) || !Number.isInteger(c.rev) || c.rev < 1) throw new Error(file + ': order / rev must be whole numbers');
  for (const a of c.areas) if (!/^[a-z_]{2,40}$/.test(a)) throw new Error(file + ': bad area ' + a);
  const shots = [];
  body = body.replace(/^@shot\s+([^|\n]+?)\s*(?:\|\s*(.*))?$/gm, (_, name, cap) => {
    name = name.trim();
    if (!SHOT_RE.test(name) || !shotExists(name)) throw new Error(file + ': screenshot ' + name + ' does not exist');
    shots.push({ name, cap: (cap || '').trim() });
    return '@@SHOT' + (shots.length - 1) + '@@';
  });
  let html = md(body).replace(/<p>@@SHOT(\d+)@@<\/p>/g, (_, i) => {
    const s = shots[+i];
    return `<figure class="mshot" data-shot="${s.name}" data-alt="${esc(s.cap)}">` + (s.cap ? `<figcaption>${esc(s.cap)}</figcaption>` : '') + '</figure>';
  });
  if (html.includes('@@SHOT')) throw new Error(file + ': a @shot line must stand on its own');
  c.html = ascii(html);
  c.titleText = ascii(c.title);
  if (/<script|<style|<iframe|<img|\son[a-z]+=|\sstyle=|javascript:/i.test(c.html)) throw new Error(file + ': unsafe HTML');
  if (c.html.includes('$$') || c.titleText.includes('$$')) throw new Error(file + ': $$ is not allowed');
  if (c.html.length > 60000) throw new Error(file + ': chapter too long');
  return c;
}

export function collect(dir = SRC) {
  const list = readdirSync(dir).filter((f) => f.endsWith('.md')).sort().map((f) => parseTrialChapter(f, readFileSync(join(dir, f), 'utf8')));
  const keys = new Set();
  for (const c of list) { if (keys.has(c.key)) throw new Error('duplicate trial key ' + c.key); keys.add(c.key); }
  for (const c of list) for (const m of c.html.matchAll(/href="#([\w-]+)"/g)) if (!keys.has(m[1])) throw new Error(c.key + ': link to #' + m[1] + ' is not a trial chapter');
  return list.sort((a, b) => a.order - b.order || a.key.localeCompare(b.key));
}

const arr = (a) => (a.length ? 'array[' + a.map((x) => "'" + x + "'").join(', ') + ']::text[]' : 'array[]::text[]');
export function seedSql(list) {
  return 'select count(*) as trial_chapters_checked from (values\n' + list.map((c) =>
    `(public._r471_trial_put('${c.key}', $$${c.titleText}$$, ${c.order}, ${arr(c.areas)}, ${c.admin}, ${c.rev}, $$${ascii(c.part)}$$,\n$$${c.html}$$))`).join(',\n') + '\n) v(k);';
}

// who reads what (tests): the trial edition for a trial studio, mirroring _r467_visible
export function trialChaptersFor(list, role, viewable) {
  const r0 = role === 'worker' ? 'crew' : role;
  if (!['admin', 'manager', 'planner', 'sales', 'supervisor', 'quality', 'operations', 'crew'].includes(r0)) return [];
  return list.filter((c) => r0 === 'admin' || (!c.admin && (!c.areas.length || c.areas.some((a) => viewable.includes(a))))).map((c) => c.key);
}

const START = '-- @gen:r292-trial-chapters';
const END = '-- @gen:end';
export function render(text, list) {
  const a = text.indexOf(START), b = text.indexOf(END);
  if (a < 0 || b < a) throw new Error('chapter markers missing');
  return (text.slice(0, a + START.length) + '\n' + seedSql(list) + '\n' + text.slice(b))
    .replace(/= \d+ \/\*trial_n\*\//g, '= ' + list.length + ' /*trial_n*/');
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const list = collect();
  let bad = 0;
  for (const f of [MIG, APPLY]) {
    const cur = readFileSync(f, 'utf8');
    const want = render(cur, list);
    if (cur !== want) { if (CHECK) { console.error(f + ' is out of date - run node scripts/build-trial-manual.mjs'); bad = 1; } else writeFileSync(f, want); }
  }
  if (bad) process.exit(1);
  console.log((CHECK ? 'checked ' : 'wrote ') + list.length + ' trial chapters');
}
