// r298-notify-flat.test.mjs - R298 (0476): the seven notification rule functions written out in one step each.
// No network, no database. The migration + APPLY file (additive, ASCII, paste-safe, nothing dropped, no grant changed),
// the seven one-step bodies (same settings as the layered ones, no call into a __pre layer, the same rules in the same
// order - re-computed here from the LAYER migrations and compared), the fixed catalog, the safety net, and the wiring.
// Behaviour (old answers = new answers on a seeded database, the safety net, the paste file): tests/db/r298-notify-flat-0476.sql.
import { readFileSync, readdirSync } from 'node:fs';
import assert from 'node:assert/strict';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const S = rd('supabase/migrations/0476_r298_notify_flat.sql'), A = rd('supabase/APPLY-0476.sql');
const MF = rd('supabase/migrations/MANIFEST'), RA = rd('scripts/db-test/run-all.sh'), GUIDE = rd('docs/ops/SENDER-EFFICIENCY.md');
const DBT = rd('tests/db/r298-notify-flat-0476.sql');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const code = (s) => s.replace(/^\s*--.*$/gm, '');
const SEVEN = ['notification_catalog()', '_notify_cat(text)', 'notify_required(text,text)', 'notify_default(uuid,text,text,text)',
  'notify_allowed(uuid,text,text,text)', 'notify_allowed_user(uuid,uuid,text,text)', 'notification_type_of(text,text)'];
// the new definition of one function, as the migration hands it to _r476_install
const def = (fn) => {
  const a = S.indexOf("public._r476_install('public." + fn + "', $new$"); assert.ok(a > 0, fn);
  const b = S.indexOf('$new$);', a); assert.ok(b > a, fn);
  return S.slice(S.indexOf('$new$', a) + 5, b);
};

await t('migration + APPLY: ASCII, paste-safe comments, no temp tables, nothing dropped / deleted, no grant given', () => {
  for (const [f, s] of [['0476', S], ['APPLY-0476', A]]) {
    assert.ok(/^[\x09\x0a\x0d\x20-\x7e]*$/.test(s), f + ' ASCII');
    assert.ok(!/\bcreate\s+(temp|temporary)\s+table\b/i.test(s), f);
    for (const l of s.split('\n').filter((x) => /^\s*--/.test(x))) assert.ok(!/['";]/.test(l), f + ' paste-safe comment: ' + l);
    assert.ok(!/\b(drop\s+(table|function|trigger|policy|index|schema)|truncate|delete\s+from|alter\s+table|create\s+(unique\s+)?index|create\s+policy)\b/i.test(code(s)), f + ': functions only');
    assert.ok(!/\bgrant\b/i.test(code(s)), f + ': no grant is given - create or replace keeps the grants of the seven');
    assert.ok(!/\b(insert\s+into|update\s+public\.)/i.test(code(s)), f + ': no row written');
  }
  assert.ok(A.includes(S.trim()), 'APPLY carries the migration unchanged');
  assert.match(A, /^-- APPLY-0476 /); assert.match(A, /\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/); assert.match(A, /\ncommit;\n$/);
  assert.equal((A.match(/^\s*\('(0[1-9]|1[0-2]) /gm) || []).length, 12, '12 check rows');
  for (const f of SEVEN) assert.ok(A.includes("to_regprocedure('public." + f + "')"), 'a check row for ' + f);
  for (const f of SEVEN) assert.ok(A.includes("is the one-step version' || public._r476_why('public." + f + "')"), 'the row of ' + f + ' names the reason when it says false');
});

await t('the seven one-step bodies: marker, same settings as the layered ones, no call into a __pre layer', () => {
  const want = {
    'notification_catalog()': /^\ncreate or replace function public\.notification_catalog\(\)\nreturns jsonb language plpgsql immutable security definer set search_path = '' as \$f\$/,
    '_notify_cat(text)': /^\ncreate or replace function public\._notify_cat\(p_type text\)\nreturns jsonb language plpgsql immutable set search_path = '' as \$f\$/,
    'notify_required(text,text)': /^\ncreate or replace function public\.notify_required\(p_type text, p_channel text\)\nreturns boolean language plpgsql immutable set search_path = '' as \$f\$/,
    'notify_default(uuid,text,text,text)': /^\ncreate or replace function public\.notify_default\(p_org uuid, p_role text, p_type text, p_channel text\)\nreturns boolean language plpgsql stable security definer set search_path = '' as \$f\$/,
    'notify_allowed(uuid,text,text,text)': /^\ncreate or replace function public\.notify_allowed\(p_org uuid, p_role text, p_type text, p_channel text\)\nreturns boolean language plpgsql stable security definer set search_path = '' as \$f\$/,
    'notify_allowed_user(uuid,uuid,text,text)': /^\ncreate or replace function public\.notify_allowed_user\(p_org uuid, p_user uuid, p_type text, p_channel text\)\nreturns boolean language plpgsql stable security definer set search_path = '' as \$f\$/,
    'notification_type_of(text,text)': /^\ncreate or replace function public\.notification_type_of\(p_kind text, p_channel text default null\)\nreturns text language plpgsql immutable security definer set search_path = '' as \$f\$/,
  };
  for (const f of SEVEN) {
    const d = def(f);
    assert.match(d, want[f], f + ': arguments / result / volatility / definer / search_path');
    assert.ok(d.includes('-- r298-0476'), f + ' marker');
    assert.ok(!/__pre[0-9]{4}\(/.test(d), f + ' calls no kept layer');
    assert.match(d, /\nend \$f\$\n$/, f);
  }
  assert.equal((S.match(/public\._r476_install\('public\./g) || []).length, 7, 'seven installs, nothing else swapped');
  // the three bodies that were only moved keep their text, letter for letter (0036)
  const m36 = rd('supabase/migrations/0036_notification_prefs.sql');
  const old = (name) => { const i = m36.indexOf('create or replace function public.' + name + '('); assert.ok(i > 0, name); const j = m36.indexOf('$$;', i); return m36.slice(m36.indexOf('$$', i) + 2, j).replace(/\s+/g, ' ').trim().replace(/;$/, ''); };
  const neu = (fn) => { const d = def(fn); return d.slice(d.indexOf('\nbegin\n') + 7, d.lastIndexOf('\nend $f$')).replace(/\s+/g, ' ').trim().replace(/^return /, '').replace(/;$/, ''); };
  assert.equal(neu('notify_required(text,text)'), old('notify_required').replace(/^select /, ''), 'notify_required: the 0036 expression');
  assert.equal(neu('notify_allowed(uuid,text,text,text)'), old('notify_allowed').replace(/^select /, ''), 'notify_allowed: the 0036 expression');
  assert.equal(neu('notify_allowed_user(uuid,uuid,text,text)'), old('notify_allowed_user').replace(/^select /, ''), 'notify_allowed_user: the 0036 expression');
  assert.equal(neu('_notify_cat(text)'), '(' + old('_notify_cat') + ')', '_notify_cat: the 0036 query as one value');
});

await t('the kind -> type rule: every layer of every migration, in order, gives the same answer as the one-step list (computed here)', () => {
  // the layers, newest first, read from the migrations that added them
  const files = readdirSync(new URL('../supabase/migrations/', import.meta.url)).filter((f) => /^\d{4}_.*\.sql$/.test(f) && f < '0476').sort();
  const layers = [];
  for (const f of files) {
    const s = rd('supabase/migrations/' + f);
    for (const m of s.matchAll(/select case when lower\(btrim\(coalesce\(p_kind, ''\)\)\) (=|in) (\([^)]*\)|'[a-z_]+')\s+then ('[a-z_]+'|lower\(btrim\(p_kind\)\))\s+else public\.notification_type_of__pre(\d{4})\(p_kind, p_channel\) end/g))
      layers.push({ file: f, kinds: [...m[2].matchAll(/'([a-z_]+)'/g)].map((x) => x[1]), to: m[3].startsWith("'") ? m[3].slice(1, -1) : null, pre: m[4] });
  }
  assert.equal(layers.length, 13, 'thirteen wrapping layers found in the migrations (0054 ... 0445): ' + layers.map((l) => l.pre).join(' '));
  assert.deepEqual(layers.map((l) => l.pre), [...layers.map((l) => l.pre)].sort(), 'read oldest first');
  const base = (k, c) => ['approval_link', 'otp', 'payment_link', 'payment_reminder', 'payment_receipt', 'advance_paid', 'payment_reconcile', 'task_assigned', 'task_reminder', 'task_due'].includes(k) ? k
    : ['payment', 'payment_received'].includes(k) ? 'payment_receipt' : ['task_accept', 'task_reject', 'task_start', 'task_complete'].includes(k) ? 'task_update'
    : k.startsWith('design_') ? 'design_update' : k.startsWith('nurture_') ? 'nurture_greeting' : k.startsWith('chat_') ? 'chat_message' : (c ?? '') === 'whatsapp' ? 'whatsapp_message' : 'other';
  const m36 = rd('supabase/migrations/0036_notification_prefs.sql');
  for (const w of ["when k like 'design\\_%' then 'design_update'", "when k like 'nurture\\_%' then 'nurture_greeting'", "when k like 'chat\\_%' then 'chat_message'", "when coalesce(p_channel, '') = 'whatsapp' then 'whatsapp_message'", "else 'other' end"])
    assert.ok(m36.includes(w) && def('notification_type_of(text,text)').includes(w), 'base rule kept: ' + w);
  const layered = (kind, c) => { const k = (kind ?? '').trim().toLowerCase(); for (const l of [...layers].reverse()) if (l.kinds.includes(k)) return l.to ?? k; return base(k, c); };
  // the one-step list, read from the new body
  const d = def('notification_type_of(text,text)');
  const whens = [...d.matchAll(/when k (?:in \(([^)]*)\)|= ('[a-z_]+')) then ('[a-z_]+'|k)\n/g)].map((m) => ({ kinds: [...(m[1] || m[2]).matchAll(/'([a-z_]+)'/g)].map((x) => x[1]), to: m[3] === 'k' ? null : m[3].slice(1, -1) }));
  assert.equal(whens.length, 6, 'six exact-word branches in the one-step body');
  assert.match(d, /declare k text := lower\(btrim\(coalesce\(p_kind, ''\)\)\);/);
  const flat = (kind, c) => { const k = (kind ?? '').trim().toLowerCase(); for (const w of whens) if (w.kinds.includes(k)) return w.to ?? k; return base(k, c); };
  const words = new Set(['', 'zz_unknown', 'design_x', 'nurture_x', 'chat_x', 'design', 'chat', 'payments']);
  for (const l of layers) for (const k of l.kinds) words.add(k);
  for (const w of whens) for (const k of w.kinds) words.add(k);
  let cmp = 0;
  for (const k of words) for (const v of [k, k.toUpperCase(), '  ' + k + ' ', k + 'x', 'x' + k]) for (const c of [null, '', 'whatsapp', 'in_app', 'sms']) { assert.equal(flat(v, c), layered(v, c), JSON.stringify([v, c])); cmp++; }
  assert.equal(flat(null, null), layered(null, null));
  assert.ok(cmp > 1000, cmp + ' comparisons');
  assert.equal(flat('payment_claimed', 'in_app'), 'payment_overdue'); assert.equal(flat('trial_reminder', null), 'billing_trial'); assert.equal(flat('Security_Alert ', null), 'security_alert');
});

await t('the default rule: the layers of the migrations in the same order, the same expressions', () => {
  const d = def('notify_default(uuid,text,text,text)').replace(/\s+/g, ' ');
  const order = ["when p_type in ('team_signin', 'wa_templates', 'plan_active', 'studio_security', 'team_safety') then coalesce(p_role = 'admin', false) and p_channel = 'in_app'",
    "when p_type in ('client_link_viewed', 'client_view_followup') then", "when p_type in ('inventory_low_stock', 'client_follow_up') then",
    "when p_type in ('pkg_selected', 'pkg_accepted', 'pkg_declined', 'pkg_payment') then", "when p_type = 'billing_trial' then coalesce(p_role = 'admin', false) and p_channel = 'in_app'",
    "when p_type = 'security_alert' and p_channel = 'in_app' then coalesce(p_role = 'admin', false)", 'when public.notify_required(p_type, p_channel) then true',
    "when p_channel = 'in_app' and coalesce((public._notify_cat(p_type) ->> 'money')::boolean, false) then", 'else true end;'].map((x) => d.indexOf(x));
  assert.ok(order.every((x, i) => x > 0 && (i === 0 || x > order[i - 1])), 'nine branches, in the order of the layers: ' + order.join(' '));
  // each admin-only layer of the migrations says exactly what the merged first branch says
  for (const [f, ty] of [['0383_r205_signin_notice.sql', 'team_signin'], ['0354_r156_wa_template_jobs.sql', 'wa_templates'], ['0329_r121_trial_edge_fixes.sql', 'plan_active'],
    ['0285_r35_payment_details_safety.sql', 'studio_security'], ['0283_r33_team_safety.sql', 'team_safety'], ['0058_trial_reminders.sql', 'billing_trial']])
    assert.ok(rd('supabase/migrations/' + f).replace(/\s+/g, ' ').includes("when p_type = '" + ty + "' then coalesce(p_role = 'admin', false) and p_channel = 'in_app'"), f + ' layer text');
  for (const [f, frag] of [['0261_client_link_views.sql', "ra.can_view and ra.area = 'quotes')"], ['0078_comms_automation.sql', "ra.area = case when p_type = 'inventory_low_stock' then 'inventory' else 'quotes' end)"],
    ['0069_package_flow.sql', "ra.area = case when p_type = 'pkg_payment' then 'pkg_payments' else 'pkg_review' end)"], ['0036_notification_prefs.sql', "ra.area = 'finance' and ra.can_view)"]])
    assert.ok(rd('supabase/migrations/' + f).replace(/\s+/g, ' ').includes(frag) && d.includes(frag), f + ': ' + frag);
});

await t('the catalog: one fixed list of 32 types, each once, every field present', () => {
  const d = def('notification_catalog()');
  const j = JSON.parse(d.slice(d.indexOf('$cat$') + 5, d.lastIndexOf('$cat$')));
  assert.equal(j.length, 32);
  assert.deepEqual(j.map((e) => e.type), ['approval_link', 'otp', 'whatsapp_message', 'nurture_greeting', 'design_update', 'task_assigned', 'task_update', 'task_reminder', 'task_due',
    'payment_link', 'payment_reminder', 'payment_receipt', 'advance_paid', 'payment_reconcile', 'chat_message', 'other', 'security_alert', 'billing_trial', 'pkg_selected', 'pkg_accepted',
    'pkg_declined', 'pkg_payment', 'inventory_low_stock', 'client_follow_up', 'client_link_viewed', 'client_view_followup', 'payment_overdue', 'team_safety', 'studio_security', 'plan_active',
    'wa_templates', 'team_signin'], 'the order the layers built');
  for (const e of j) {
    assert.deepEqual(Object.keys(e).sort(), ['audience', 'channels', 'description', 'gated', 'group', 'label', 'money', 'required', 'type'], e.type);
    assert.ok(Array.isArray(e.channels) && e.channels.includes('in_app') && e.required.every((c) => e.channels.includes(c)) && e.gated.every((c) => e.channels.includes(c)), e.type);
    assert.equal(typeof e.money, 'boolean');
  }
  assert.match(d, /\]\$cat\$::jsonb;\nend \$f\$\n$/);
});

await t('the safety net: compared with the live body before it stays, any difference undone; helpers server only', () => {
  const i = S.indexOf('create or replace function public._r476_install(p_fn text, p_new text)'); assert.ok(i > 0);
  const inst = S.slice(i, S.indexOf('end $$;', i));
  const order = ["if position('r298-0476' in coalesce((select p.prosrc from pg_catalog.pg_proc p where p.oid = v_oid), '')) > 0 then return 'already'; end if;",
    'v_u := public._r476_unknown(p_fn);', "if v_u is not null then", "return 'unchanged';", 'perform public._r476_keep(p_fn);', 'execute p_new;', 'execute public._r476_diff_sql(p_fn) into v_bad;',
    "if coalesce(v_bad, 1) <> 0 then raise exception", 'exception when others then', "return 'flat';"].map((x) => inst.indexOf(x));
  assert.equal((inst.match(/return 'unchanged';/g) || []).length, 2, 'unchanged for an unknown layer and for a differing answer');
  assert.ok(inst.lastIndexOf("return 'unchanged';") > inst.indexOf('exception when others then'));
  assert.ok(order.every((x, k) => x > 0 && (k === 0 || x > order[k - 1])), 'already -> known bodies only -> keep -> new body -> compare -> raise on a difference -> undone, unchanged: ' + order.join(' '));
  const reg = S.slice(S.indexOf('create or replace function public._r476_diff_sql(p_fn text)'), S.indexOf('create or replace function public._r476_same(p_fn text)'));
  for (const f of SEVEN) {
    const name = f.slice(0, f.indexOf('('));
    assert.ok(reg.includes("when 'public." + f + "' then $q$"), 'a comparison for ' + f);
    assert.ok(new RegExp('public\\.' + name + '\\([^)]*\\)(::text)? (is distinct from|=) public\\.' + name + '__pre0476\\(').test(reg), name + ' compared with its kept body');
  }
  assert.match(reg, /public\.notification_catalog\(\)::text = public\.notification_catalog__pre0476\(\)::text/, 'the catalog also as text');
  const keep = S.slice(S.indexOf('create or replace function public._r476_keep(p_fn text)'), S.indexOf('-- the check lists'));
  assert.match(keep, /execute format\('revoke all on function %s from public', v_pre\);/);
  assert.match(keep, /foreach r in array array\['anon', 'authenticated', 'service_role'\] loop/);
  const helpers = ['_r476_keep(text)', '_r476_kinds()', '_r476_channels()', '_r476_types()', '_r476_types_core()', '_r476_orgs()', '_r476_roles()', '_r476_people()',
    '_r476_known_list()', '_r476_unknown(text)', '_r476_why(text)', '_r476_diff_sql(text)', '_r476_same(text)', '_r476_install(text,text)'];
  // the known bodies: 44 layers (name + md5), every one of the seven with its live body first, the layer names are real migrations
  const kl = S.slice(S.indexOf('create or replace function public._r476_known_list()'), S.indexOf('create or replace function public._r476_unknown(p_fn text)'));
  const known = [...kl.matchAll(/^\s+\('(public\.[a-z_]+\([a-z,]*\))', '(public\.[a-z_0-9]+\([a-z,]*\))', '([0-9a-f]{32})'\),?$/gm)].map((m) => ({ fn: m[1], layer: m[2], md5: m[3] }));
  assert.equal(known.length, 44); assert.equal(new Set(known.map((k) => k.layer)).size, 44);
  for (const f of SEVEN) assert.ok(known.some((k) => k.fn === 'public.' + f && k.layer === 'public.' + f), 'the live body of ' + f + ' is on the list');
  assert.deepEqual([...new Set(known.map((k) => k.fn))].sort(), SEVEN.map((f) => 'public.' + f).sort());
  for (const k of known) { const m = k.layer.match(/__pre(\d{4})\(/); if (m) assert.ok(readdirSync(new URL('../supabase/migrations/', import.meta.url)).some((f) => f.startsWith(m[1] + '_')), k.layer + ': a real migration'); }
  assert.match(S, /and not exists \(select 1 from pg_catalog\.pg_proc p where p\.oid = to_regprocedure\(k\.layer\) and md5\(p\.prosrc\) = k\.body_md5\)/, 'a layer counts as known only with exactly that text');
  for (const h of helpers) { assert.ok(S.includes("'public." + h + "'"), h + ' in the revoke list'); assert.ok(S.includes('create or replace function public.' + h.slice(0, h.indexOf('(')) + '('), h); }
  assert.equal((S.match(/^create or replace function public\._r476_/gm) || []).length, helpers.length, 'fourteen helpers, all revoked');
  for (const m of S.matchAll(/^create or replace function public\._r476_[a-z_]+\([^)]*\)\nreturns [^\n]*/gm)) { assert.match(m[0], /set search_path = ''/, m[0]); assert.ok(!/security definer/.test(m[0]), 'helpers run as the caller: ' + m[0]); }
  const kinds = S.slice(S.indexOf('create or replace function public._r476_kinds()'), S.indexOf('create or replace function public._r476_channels()'));
  assert.match(kinds, /where p\.proname like 'notification\\_type\\_of%'/, 'kind words are read from every layer on that database');
  assert.match(kinds, /select distinct n\.kind from public\.notifications n/, '... and from the stored notifications');
  assert.match(S, /if to_regprocedure\(f\) is null then raise exception 'STOP 0476: % is missing/, 'preflight');
});

await t('wiring: MANIFEST (0476 last), the DB suite EARLY in run-all + APPLY twice, the guide, the release lists, the test list', () => {
  const a = MF.indexOf('forward  supabase/migrations/0476_r298_notify_flat.sql');
  assert.ok(a > MF.indexOf('forward  supabase/migrations/0475_r297_dispatch_kick.sql'));
  const r = RA.indexOf('run "r298-notify-flat-0476" "R298-NOTIFY-FLAT-0476: ALL PASS \\(21/21\\)" psql -q -f tests/db/r298-notify-flat-0476.sql');
  assert.ok(r > RA.indexOf('run "r235-order-after-0402"') && r < RA.indexOf('run "r249-money-once-0431"'), 'early: on the freshly migrated bodies');
  assert.match(RA, /run "r298-apply-0476" "APPLY-0476: ALL OK"[^\n]*\[ "\$n" = 12 \]/);
  assert.match(DBT, /R298-NOTIFY-FLAT-0476: ALL PASS \(%\/%\)/); assert.equal((DBT.match(/pg_temp\.res\('\d\d/g) || []).length, 21, '21 checks in the DB suite');
  assert.ok(!/\bdelete\s+from\b|\btruncate\b|\bdrop\s+(table|function)\b/i.test(code(DBT)), 'the DB suite deletes nothing either');
  for (const w of ['APPLY-0476.sql', '12 rows, all true', '__pre0476', 'notification_type_of', 'synthetic data, not live']) assert.ok(GUIDE.includes(w), 'owner guide names ' + w);
  for (const f of ['test/release-1019.test.mjs', 'test/release-1020.test.mjs']) assert.ok(rd(f).includes("'0475', '0476'"), f);
  assert.ok(JSON.parse(rd('package.json')).scripts.test.includes('node test/r298-notify-flat.test.mjs'));
});

if (process.exitCode) console.error('r298-notify-flat: FAILED'); else console.log('r298-notify-flat: ' + n + ' passed');
