#!/usr/bin/env node
/* ============================================================================
 * build-role-manual.mjs - R284 (0467): the per-role user manual, one Markdown file per chapter.
 *
 *   node scripts/build-role-manual.mjs          rewrite the chapter block of the migration + supabase/APPLY-0467.sql
 *   node scripts/build-role-manual.mjs --check  exit 1 if either file is out of date (CI)
 *
 * Sources: docs/manual/roles/*.md (the safe Markdown subset of scripts/build-manual.mjs). Front matter:
 *   key: leads            chapter id (a-z, 0-9, _ -)
 *   order: 40             position in the contents list
 *   areas: leads, crm     Roles & access areas - a role that can open NONE of them does not get the chapter
 *   roles: crew           only these roles (the studio admin always reads everything)
 *   admin: yes            studio admin only
 *   trial: yes            part of the short free-trial manual
 *   rev: 1                raise it when the text changes: the database only takes a HIGHER revision
 * The chapters are stored in the database (public.manual_chapters) by the migration - never a public file, never the
 * storage bucket. A content change = edit the .md, raise rev, run this script, ship it as a NEW migration (copy the
 * generated select lines) - the 0467 block itself only changes before 0467 is released.
 * Output is ASCII only (other characters become HTML entities), never holds a script / handler, and every text sits
 * inside $$ quotes (the SQL editor never sees a lone quote).
 * ========================================================================== */
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { md } from './build-manual.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SRC = join(ROOT, 'docs/manual/roles');
const MIG = join(ROOT, 'supabase/migrations/0467_r284_role_manual.sql');
const APPLY = join(ROOT, 'supabase/APPLY-0467.sql');
const CHECK = process.argv.includes('--check');
const ROLES = ['admin', 'manager', 'planner', 'sales', 'supervisor', 'quality', 'operations', 'crew'];

export const ascii = (s) => String(s).replace(/[^\x00-\x7f]/gu, (c) => '&#' + c.codePointAt(0) + ';').replace(/'/g, '&#39;');

export function parseChapter(file, text) {
  const t = text.replace(/\r\n?/g, '\n');
  const fm = /^---\n([\s\S]*?)\n---\n?/.exec(t);
  if (!fm) throw new Error(file + ': front matter missing');
  const meta = {};
  for (const line of fm[1].split('\n')) { const m = /^([\w-]+):\s*(.*)$/.exec(line); if (m) meta[m[1].toLowerCase()] = m[2].trim(); }
  const body = t.slice(fm[0].length);
  const h1 = /^#\s+(.+)$/m.exec(body);
  const list = (v) => String(v || '').split(/[,\s]+/).map((x) => x.trim()).filter(Boolean);
  const yes = (v) => /^(yes|true|1)$/i.test(String(v || ''));
  const c = { file, key: meta.key, title: h1 ? h1[1].trim() : '', order: Number(meta.order || 500), areas: list(meta.areas),
    roles: list(meta.roles), admin: yes(meta.admin), trial: yes(meta.trial), rev: Number(meta.rev || 1), body };
  if (!/^[a-z][a-z0-9_-]{1,39}$/.test(c.key || '')) throw new Error(file + ': bad key');
  if (!c.title || c.title.length > 120) throw new Error(file + ': title (# line) missing or too long');
  if (!Number.isInteger(c.rev) || c.rev < 1) throw new Error(file + ': rev must be a whole number >= 1');
  for (const a of [...c.areas, ...c.roles]) if (!/^[a-z_]{2,40}$/.test(a)) throw new Error(file + ': bad area / role ' + a);
  for (const r of c.roles) if (!ROLES.includes(r)) throw new Error(file + ': unknown role ' + r);
  c.html = ascii(md(body));
  c.titleText = ascii(c.title);
  if (/<script|<style|<iframe|\son[a-z]+=|javascript:/i.test(c.html)) throw new Error(file + ': unsafe HTML');
  if (c.html.includes('$$') || c.titleText.includes('$$')) throw new Error(file + ': $$ is not allowed in a chapter');
  if (c.html.length > 60000) throw new Error(file + ': chapter too long');
  return c;
}

export function collect(dir = SRC) {
  const all = readdirSync(dir).filter((f) => /\.md$/.test(f)).sort().map((f) => parseChapter(f, readFileSync(join(dir, f), 'utf8')));
  const seen = new Set();
  for (const c of all) { if (seen.has(c.key)) throw new Error('duplicate chapter key ' + c.key); seen.add(c.key); }
  return all.sort((a, b) => a.order - b.order || a.key.localeCompare(b.key));
}

const arr = (a) => (a.length ? 'array[' + a.map((x) => "'" + x + "'").join(', ') + ']::text[]' : 'array[]::text[]');
export function seedSql(chapters) {
  return 'select count(*) as chapters_checked from (values\n' + chapters.map((c) => `(public._r467_chapter_put('${c.key}', $$${c.titleText}$$, ${c.order}, ${arr(c.areas)}, ${arr(c.roles)}, ${c.admin}, ${c.trial}, ${c.rev},\n$$${c.html}$$))`).join(',\n') + '\n) v(k);';
}

// who reads what (for the report / tests): the DEFAULT access matrix is the studio's to change
export function chaptersFor(chapters, role, viewable, trial) {
  const r0 = role === 'worker' ? 'crew' : role;
  return chapters.filter((c) => {
    if (!ROLES.includes(r0)) return false;   // only the team roles - the no-access fallback role / unknown roles read nothing
    if (trial && !c.trial) return false;
    if (role === 'admin') return true;
    if (c.admin) return false;
    if (c.roles.length && !c.roles.includes(role === 'worker' ? 'crew' : role)) return false;
    if (c.areas.length) return c.areas.some((a) => viewable.includes(a));
    return true;
  }).map((c) => c.key);
}

const HEAD = `-- APPLY-0467 (R284: the per-role user manual - watermark, no print, short trial manual, reading log + limit - HIDDEN until HQ turns it on). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste after 0459 (it does not depend on 0460-0466).
-- Same content as supabase/migrations/0467_r284_role_manual.sql. The last result lists one row per check - every ok must be true.
-- Nothing is shown to any studio by this paste: the manual switch stays OFF until HQ - Settings - User manual turns it on.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
`;
const CHECKS = `
-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 four tables exist, RLS on', to_regclass('public.helm_manual_settings') is not null and to_regclass('public.manual_chapters') is not null
      and to_regclass('public.manual_reads') is not null and to_regclass('public.hq_manual_flags') is not null
      and (select bool_and(c2.relrowsecurity) from pg_class c2 where c2.oid in ('public.helm_manual_settings'::regclass, 'public.manual_chapters'::regclass,
           'public.manual_reads'::regclass, 'public.hq_manual_flags'::regclass))),
  ('02 the one switch row exists', (select count(*) from public.helm_manual_settings) = 1),
  ('03 the chapters are loaded', (select count(*) from public.manual_chapters) >= __N__
      and (select count(*) from public.manual_chapters where in_trial) >= 1),
  ('04 studio calls for signed-in people only', has_function_privilege('authenticated', 'public.manual_chapter(text)', 'execute')
      and has_function_privilege('authenticated', 'public.manual_status()', 'execute') and has_function_privilege('authenticated', 'public.manual_read_log(integer,integer)', 'execute')
      and not has_function_privilege('anon', 'public.manual_chapter(text)', 'execute') and not has_function_privilege('anon', 'public.manual_status()', 'execute')),
  ('05 HQ calls check the HQ role, helpers server only', has_function_privilege('authenticated', 'public.hq_manual_set(boolean,text[])', 'execute')
      and position('settings.write' in pg_get_functiondef('public.hq_manual_set(boolean,text[])'::regprocedure)) > 0
      and not has_function_privilege('authenticated', 'public._r467_visible(text,uuid,text,boolean)', 'execute')
      and not has_function_privilege('authenticated', 'public._r467_hq_state()', 'execute')),
  ('06 chapter text and HQ flags closed to the app, reading log read by studio admins only', not has_table_privilege('authenticated', 'public.manual_chapters', 'select')
      and not has_table_privilege('anon', 'public.manual_chapters', 'select') and not has_table_privilege('authenticated', 'public.hq_manual_flags', 'select')
      and not has_table_privilege('anon', 'public.manual_reads', 'select') and not has_table_privilege('authenticated', 'public.manual_reads', 'insert')
      and exists (select 1 from pg_policies where tablename = 'manual_reads' and policyname = 'manual_reads_admin_read')),
  ('07 trial retention: reading log purged with a trial, HQ flags kept', to_regprocedure('public._tr184_purge_tables()') is null
      or ('manual_reads' = any (public._tr184_purge_tables()) and 'hq_manual_flags' = any (public._tr184_keep_tables()))),
  ('08 no chapter holds a script or handler', not exists (select 1 from public.manual_chapters where body_html ~* '<script|<iframe|javascript:|\\son[a-z]+='))
) c(item, ok);
commit;
`;

export function render(migText, chapters) {
  const re = /(-- @gen:r284-chapters\n)[\s\S]*?(-- \/@gen:r284-chapters)/;
  if (!re.test(migText)) throw new Error('marker missing in 0467: -- @gen:r284-chapters');
  const mig = migText.replace(re, (_, a, b) => a + seedSql(chapters) + '\n' + b);
  const apply = HEAD + mig.replace(/\n+$/, '\n') + CHECKS.replace('__N__', String(chapters.length));
  return { mig, apply };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const chapters = collect();
  const cur = readFileSync(MIG, 'utf8');
  const { mig, apply } = render(cur, chapters);
  let curApply = ''; try { curApply = readFileSync(APPLY, 'utf8'); } catch (e) { curApply = ''; }
  for (const [f, s] of [['0467', mig], ['APPLY-0467', apply]]) if (!/^[\x00-\x7f]*$/.test(s)) { console.error('build-role-manual: ' + f + ' is not ASCII'); process.exit(1); }
  if (CHECK) {
    if (mig !== cur || apply !== curApply) { console.error('build-role-manual: 0467 / APPLY-0467 out of date - run node scripts/build-role-manual.mjs'); process.exit(1); }
    console.log(`build-role-manual: ${chapters.length} chapters, 0467 + APPLY-0467 up to date`);
  } else {
    if (mig !== cur) writeFileSync(MIG, mig);
    if (apply !== curApply) writeFileSync(APPLY, apply);
    console.log(`build-role-manual: ${chapters.length} chapters${mig !== cur || apply !== curApply ? ' (written)' : ' (no change)'}`);
  }
}
