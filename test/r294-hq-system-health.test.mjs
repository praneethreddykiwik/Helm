// r294-hq-system-health.test.mjs - R294 (0472) HQ Overview "Database & server": no network, no database.
// The pure metrics helpers (Prometheus parse, levels, summary), the edge function's guards (JWT, HQ check AS the caller before
// any metric is read, off until HELM_HQ_HEALTH=on, the project's own host, no key in an answer), the migration + APPLY
// (additive, ASCII, paste-safe, HQ gate, signed-in only) and the HQ card. The database side: tests/db/r294-hq-system-db-stats-0472.sql.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SH = await import(new URL('../supabase/functions/_shared/sys-health.mjs', import.meta.url));
const FN = rd('supabase/functions/hq-system-health/index.ts'), CFG = rd('supabase/config.toml');
const SQL = rd('supabase/migrations/0472_r294_hq_system_db_stats.sql'), APPLY = rd('supabase/APPLY-0472.sql'), MF = rd('supabase/migrations/MANIFEST');
const J = rd('public/hq.js'), H = rd('public/hq.html'), ST = rd('public/store-api.js'), RA = rd('scripts/db-test/run-all.sh'), DEMO = rd('public/hq-demo.js');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

const SCRAPE = `# HELP node_memory_MemTotal_bytes Memory information field MemTotal_bytes.
# TYPE node_memory_MemTotal_bytes gauge
node_memory_MemTotal_bytes 5.36870912e+08
node_memory_MemAvailable_bytes 9.663676416e+07
node_memory_SwapTotal_bytes 1073741824
node_memory_SwapFree_bytes 268435456
node_load1 0.5
node_cpu_seconds_total{cpu="0",mode="idle"} 1000
node_cpu_seconds_total{cpu="0",mode="user"} 10
node_cpu_seconds_total{cpu="1",mode="idle"} 1000
node_filesystem_size_bytes{device="/dev/nvme1n1",fstype="ext4",mountpoint="/data"} 8589934592
node_filesystem_avail_bytes{device="/dev/nvme1n1",fstype="ext4",mountpoint="/data"} 7516192768
node_filesystem_size_bytes{device="/dev/root",fstype="ext4",mountpoint="/"} 1e10
node_boot_time_seconds 1700000000
node_time_seconds 1700864000
pg_stat_database_num_backends{datname="postgres",server="localhost:5432"} 19
pg_settings_max_connections{server="localhost:5432"} 60
some_other_metric{a="b"} 42
broken line here
`;

await t('parse: keeps only the needed gauges, labels read, comments / unknown / broken lines skipped', () => {
  const p = SH.parseProm(SCRAPE);
  assert.equal(p.node_memory_MemTotal_bytes[0].value, 536870912);
  assert.equal(p.node_filesystem_size_bytes.length, 2);
  assert.equal(p.node_filesystem_size_bytes[0].labels.mountpoint, '/data');
  assert.equal(p.some_other_metric, undefined);
  assert.deepEqual(SH.parseProm(''), {}); assert.deepEqual(SH.parseProm(null), {});
});
await t('levels: green / amber / red at the agreed limits; unknown when there is no number; worst of a list', () => {
  assert.equal(SH.level('memory', 79.9), 'green'); assert.equal(SH.level('memory', 80), 'amber'); assert.equal(SH.level('memory', 90), 'red');
  assert.equal(SH.level('disk', 74), 'green'); assert.equal(SH.level('disk', 75), 'amber');
  assert.equal(SH.level('swap', 59), 'green'); assert.equal(SH.level('swap', 60), 'amber');
  assert.equal(SH.level('cpu', null), 'unknown'); assert.equal(SH.level('cpu', NaN), 'unknown');
  assert.equal(SH.worst(['green', 'amber', 'unknown']), 'amber'); assert.equal(SH.worst(['green', 'red']), 'red');
  assert.equal(SH.worst(['unknown']), 'unknown'); assert.equal(SH.worst([]), 'unknown');
});
await t('summary: memory 82% amber, swap 75% amber, CPU load 25% on 2 cores, /data disk 12.5%, connections from the DB answer', () => {
  const db = { connections: 24, max_connections: 60, db_bytes: 64e6, tables: [{ name: 'public.audit_log', bytes: 9, rows: 3, extra: 'x' }] };
  const s = SH.summarize(SH.parseProm(SCRAPE), db);
  assert.equal(s.items.memory.pct, 82); assert.equal(s.items.memory.level, 'amber');
  assert.equal(s.items.swap.pct, 75); assert.equal(s.items.swap.level, 'amber');
  assert.equal(s.items.cpu.cores, 2); assert.equal(s.items.cpu.pct, 25); assert.equal(s.items.cpu.level, 'green');
  assert.equal(s.items.disk.pct, 12.5); assert.equal(s.items.disk.total_bytes, 8589934592);
  assert.deepEqual([s.items.connections.used, s.items.connections.max, s.items.connections.pct], [24, 60, 40]);
  assert.equal(s.overall, 'amber'); assert.equal(s.uptime_s, 864000); assert.equal(s.db_bytes, 64e6);
  assert.deepEqual(s.tables, [{ name: 'public.audit_log', bytes: 9, rows: 3 }], 'tables: name / bytes / rows only');
  const s2 = SH.summarize(SH.parseProm(SCRAPE), null);
  assert.deepEqual([s2.items.connections.used, s2.items.connections.max], [19, 60], 'without the DB answer: from the scrape');
  const e = SH.summarize({}, null);
  assert.equal(e.overall, 'unknown'); assert.equal(e.items.memory.pct, null); assert.deepEqual(e.tables, []);
  assert.equal(SH.bytesText(1536), '1.5 KB'); assert.equal(SH.bytesText(-1), '—');
});
await t('edge function: JWT checked by the gateway + getUser; the HQ check AS the caller before any metric; off until HELM_HQ_HEALTH=on', () => {
  assert.match(CFG, /\[functions\.hq-system-health\][^\n]*\nverify_jwt = true/);
  assert.match(FN, /asCaller\.auth\.getUser\(jwt\)/);
  const gate = FN.indexOf('asCaller.rpc("hq_system_db_stats"'), on = FN.indexOf('env("HELM_HQ_HEALTH")'), read = FN.indexOf('await readMetrics(');
  assert.ok(gate > 0 && on > gate && read > on, 'order: HQ check, switch, then the metrics');
  assert.match(FN, /return json\(\{ error: "Helm HQ only" \}, 403\);/);
  assert.match(FN, /if \(env\("HELM_HQ_HEALTH"\)\.toLowerCase\(\) !== "on"\) return json\(\{ ok: true, setup: "off"/);
  assert.match(FN, /checkLimits\(\[\["hqhealth:user:" \+ user\.id, 20, 60_000\]\]\)/);
  assert.match(FN, /const CACHE_MS = 60_000;/);
});
await t('edge function: the project own host only (no hard-coded project), https, no redirects, deadline; never answers a key or the raw scrape', () => {
  assert.ok(!/nqltzgiwznphugcfhmbm|xizehqgeyjcfpzrdymly/.test(FN), 'no hard-coded project ref');
  assert.match(FN, /\/\\\.supabase\\\.\(co\|in\)\$\/\.test\(host\.hostname\)/);
  assert.match(FN, /`https:\/\/\$\{host\.hostname\}\/customer\/v1\/privileged\/metrics`/);
  assert.match(FN, /fetchWithTimeout\(target, \{ redirect: "error"/);
  const answers = FN.match(/return json\([^\n]*/g) || [];
  assert.ok(answers.length >= 6);
  for (const a of answers) assert.ok(!/\bkey\b\s*[,})]|SERVICE_ROLE|text\b/.test(a.replace(/setup: "key"/, '')), 'no key / scrape in: ' + a);
});
await t('migration + APPLY: ASCII, additive, HQ gate, signed-in only, marker; APPLY = the migration + 4 checks; MANIFEST + suite', () => {
  for (const [f, s] of [['0472', SQL], ['APPLY-0472', APPLY]]) assert.ok(/^[\x09\x0a\x0d\x20-\x7e]*$/.test(s), f + ' ASCII');
  assert.ok(!/^\s*(drop|truncate|delete\s+from|alter\s+table)\b/im.test(SQL), 'nothing dropped / deleted / altered');
  assert.ok(!/\bcreate\s+(temp|temporary)\s+table\b/i.test(SQL + APPLY));
  for (const l of (SQL + APPLY).split('\n').filter((x) => /^\s*--/.test(x))) assert.ok(!/['";]/.test(l), 'paste-safe comment: ' + l);
  assert.match(SQL, /perform public\._hq27_require\(public\._hq27_read_perm\('hq_metrics'\), false\);/);
  assert.match(SQL, /grant execute on function public\.hq_system_db_stats\(\) to authenticated/);
  assert.match(SQL, /'marker', 'r294-0472'/);
  assert.ok(APPLY.includes(SQL.trim()), 'APPLY carries the migration unchanged');
  assert.equal((APPLY.match(/^\s*\('0[1-4] /gm) || []).length, 4);
  assert.match(MF, /forward  supabase\/migrations\/0472_r294_hq_system_db_stats\.sql/);
  assert.match(RA, /run "r294-hq-system-db-stats-0472" "R294-HQ-SYSTEM-DB-STATS-0472: ALL PASS \\\(8\/8\\\)"/);
  assert.match(RA, /run "r294-apply-0472"/);
});
await t('HQ card: own card in the Overview stack, loaded after the Overview (never holds it up), set-up states in plain words, demo data', () => {
  assert.match(H, /<section class="card" id="srvCard" aria-labelledby="hSrv">/);
  assert.ok(H.indexOf('id="srvCard"') > H.indexOf('id="hHealth"') && H.indexOf('id="srvCard"') < H.indexOf('id="hcSign"'));
  assert.match(J, /loadServer\(\)\.catch\(function \(\) \{\}\);/);
  assert.match(ST, /hqHealth: \(\) => \(supa && fnUrl\("hq-system-health"\) \? callFn\("hq-system-health", \{\}\)/);
  assert.match(DEMO, /hqHealth: function \(\)/); assert.match(DEMO, /hq_system_db_stats: function \(\)/);
  const cx = { String, Number, isFinite, Math };
  vm.createContext(cx);
  const src = (name) => { const i = J.indexOf('function ' + name + '('); let d = 0; const j = J.indexOf('{', i); for (let k = j; k < J.length; k++) { if (J[k] === '{') d++; else if (J[k] === '}') { d--; if (d === 0) return J.slice(i, k + 1); } } };
  vm.runInContext(['srvSetupText', 'srvTone', 'srvBytes', 'srvPct'].map(src).join('\n') + '\nthis.a = srvSetupText; this.b = srvTone; this.c = srvBytes; this.d = srvPct;', cx);
  assert.equal(cx.a('on'), '');
  assert.match(cx.a('off'), /not set up yet - the owner turns them on with the edge secret HELM_HQ_HEALTH = on/);
  assert.match(cx.a('deploy'), /deploy the edge function hq-system-health/);
  assert.equal(cx.a('sql'), 'Appears after SQL 0472 is run.');
  assert.match(cx.a('error', 'key'), /the metrics key was refused/);
  assert.equal(cx.b('red'), 'bad'); assert.equal(cx.b('amber'), 'warn'); assert.equal(cx.b('green'), 'good'); assert.equal(cx.b('unknown'), '');
  assert.equal(cx.c(1048576), '1.0 MB'); assert.equal(cx.c(null), '—'); assert.equal(cx.d(82.44), '82%'); assert.equal(cx.d(null), '—');
});

console.log(`r294-hq-system-health: ${n} checks passed`);
