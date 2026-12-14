// R294: HQ System health - pure helpers (no network), shared by the edge function hq-system-health and its node tests.
//
// The numbers come from the project's Prometheus-format metrics endpoint
//   https://<project-ref>.supabase.co/customer/v1/privileged/metrics   (HTTP basic auth, user "service_role")
// read by the edge function with the project's own service role key (already in every edge function, never sent to the browser).
// Only the few gauges below are kept; everything else in the scrape is ignored. Levels: green / amber / red with plain words.

// one Prometheus text line: name{labels} value [timestamp]
const LINE = /^([a-zA-Z_:][a-zA-Z0-9_:]*)(\{([^}]*)\})?\s+(-?[0-9.eE+-]+|NaN|\+Inf|-Inf)(\s+-?[0-9]+)?$/;
const LABEL = /([a-zA-Z_][a-zA-Z0-9_]*)="((?:[^"\\]|\\.)*)"/g;

// keep only what the card needs (the full scrape is a few hundred KB)
export const KEEP = new Set([
  "node_memory_MemTotal_bytes", "node_memory_MemAvailable_bytes", "node_memory_SwapTotal_bytes", "node_memory_SwapFree_bytes",
  "node_load1", "node_load5", "node_cpu_seconds_total", "node_filesystem_size_bytes", "node_filesystem_avail_bytes",
  "pg_stat_database_num_backends", "pg_settings_max_connections", "node_boot_time_seconds", "node_time_seconds",
]);

export function parseProm(text) {
  const out = {};
  for (const raw of String(text || "").split("\n")) {
    const line = raw.trim();
    if (!line || line[0] === "#") continue;
    const m = LINE.exec(line);
    if (!m || !KEEP.has(m[1])) continue;
    const labels = {};
    if (m[3]) { let l; LABEL.lastIndex = 0; while ((l = LABEL.exec(m[3]))) labels[l[1]] = l[2]; }
    const v = Number(m[4]);
    if (!Number.isFinite(v)) continue;
    (out[m[1]] = out[m[1]] || []).push({ labels, value: v });
  }
  return out;
}

const first = (p, name, pick) => { const xs = (p[name] || []).filter(pick || (() => true)); return xs.length ? xs[0].value : null; };
const pct = (a, b) => (a == null || !b ? null : Math.max(0, Math.min(100, Math.round((a / b) * 1000) / 10)));

// thresholds (percent): amber at or above the first, red at or above the second
export const LIMITS = { memory: [80, 90], swap: [60, 90], cpu: [70, 90], disk: [75, 90], connections: [70, 90] };
export function level(kind, p) {
  if (p == null || !Number.isFinite(p)) return "unknown";
  const [a, r] = LIMITS[kind] || [80, 90];
  return p >= r ? "red" : p >= a ? "amber" : "green";
}
export function worst(levels) {
  const L = (levels || []).filter((x) => x && x !== "unknown");
  return L.includes("red") ? "red" : L.includes("amber") ? "amber" : L.length ? "green" : "unknown";
}

// the data disk: /data on Supabase, else the root disk
function disk(p) {
  for (const mp of ["/data", "/"]) {
    const pick = (x) => x.labels.mountpoint === mp;
    const size = first(p, "node_filesystem_size_bytes", pick), avail = first(p, "node_filesystem_avail_bytes", pick);
    if (size) return { mount: mp, size, used: size - (avail || 0) };
  }
  return null;
}

// summarize(parsed, db) -> what the card shows. db = hq_system_db_stats() (connections / max, size, biggest tables) or null.
export function summarize(p, db) {
  p = p || {};
  const memTotal = first(p, "node_memory_MemTotal_bytes"), memAvail = first(p, "node_memory_MemAvailable_bytes");
  const swapTotal = first(p, "node_memory_SwapTotal_bytes"), swapFree = first(p, "node_memory_SwapFree_bytes");
  const cores = new Set((p.node_cpu_seconds_total || []).map((x) => x.labels.cpu).filter((c) => c != null)).size || null;
  const load1 = first(p, "node_load1");
  const d = disk(p);
  const conn = db && db.connections != null ? Number(db.connections)
    : (p.pg_stat_database_num_backends || []).reduce((s, x) => s + x.value, 0) || null;
  const maxConn = db && db.max_connections != null ? Number(db.max_connections) : first(p, "pg_settings_max_connections");
  const boot = first(p, "node_boot_time_seconds"), now = first(p, "node_time_seconds");

  const memoryPct = memTotal ? pct(memTotal - (memAvail || 0), memTotal) : null;
  const swapPct = swapTotal ? pct(swapTotal - (swapFree || 0), swapTotal) : null;
  const cpuPct = load1 != null && cores ? Math.round((load1 / cores) * 1000) / 10 : null;
  const diskPct = d ? pct(d.used, d.size) : null;
  const connPct = conn != null && maxConn ? pct(conn, maxConn) : null;

  const items = {
    memory: { pct: memoryPct, used_bytes: memTotal ? memTotal - (memAvail || 0) : null, total_bytes: memTotal, level: level("memory", memoryPct) },
    swap: { pct: swapPct, used_bytes: swapTotal ? swapTotal - (swapFree || 0) : null, total_bytes: swapTotal || null, level: swapTotal ? level("swap", swapPct) : "unknown" },
    cpu: { pct: cpuPct, load1, cores, level: level("cpu", cpuPct) },
    disk: { pct: diskPct, used_bytes: d ? d.used : null, total_bytes: d ? d.size : null, level: level("disk", diskPct) },
    connections: { pct: connPct, used: conn, max: maxConn, level: level("connections", connPct) },
  };
  return {
    overall: worst(Object.values(items).map((x) => x.level)),
    items,
    uptime_s: boot && now ? Math.max(0, Math.round(now - boot)) : null,
    db_bytes: db && db.db_bytes != null ? Number(db.db_bytes) : null,
    tables: db && Array.isArray(db.tables) ? db.tables.slice(0, 10).map((t) => ({ name: String(t.name || ""), bytes: Number(t.bytes) || 0, rows: Number(t.rows) || 0 })) : [],
  };
}

// plain words for the card
export const WORDS = { green: "All good", amber: "Check", red: "Action needed", unknown: "Not known" };
export function bytesText(b) {
  const n = Number(b);
  if (!Number.isFinite(n) || n < 0) return "—";
  const u = ["B", "KB", "MB", "GB", "TB"]; let i = 0, v = n;
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return (i === 0 ? String(Math.round(v)) : v.toFixed(v >= 100 ? 0 : 1)) + " " + u[i];
}
