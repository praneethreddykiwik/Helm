// hq-system-health - R294 (0472): HQ Overview - "Database & server" card.
// Signed-in HQ staff with two-step only. Deploy WITH the JWT check (config.toml verify_jwt = true).
//
// 1. Who: the caller's own token asks hq_system_db_stats() (0472) AS the caller - the same HQ check as hq_ops_health
//    (HQ staff, two-step code, role permission, IP rules). Anything else = 403, and no metrics are read.
// 2. Server numbers: OFF until the owner sets the edge secret HELM_HQ_HEALTH=on. While off the answer is
//    { setup: "off", db } (the card says "Not set up yet"). When on, the function reads the project's Prometheus metrics
//    endpoint https://<ref>.supabase.co/customer/v1/privileged/metrics with HTTP basic auth "service_role:<key>".
//    The key is HELM_HQ_METRICS_KEY if set (a separate secret key the owner may create), else the project's own
//    SUPABASE_SERVICE_ROLE_KEY (already in every edge function). The host is the project's own SUPABASE_URL - nothing
//    is hard-coded, so a move to another project / region needs no code change.
// 3. Answer: numbers + green / amber / red levels only (memory, swap, CPU load, disk, connections, database size, the
//    10 biggest tables). Never a key, never the raw scrape. Cached 60 s per isolate; rate-limited per person and per IP.
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { bearer, errTag, responders } from "../_shared/cors.ts";
import { BodyTooLarge, checkLimits, clientIp, readJsonCapped, tooMany } from "../_shared/limits.ts";
import { fetchWithTimeout, isTimeout } from "../_shared/http.ts";
import { logger } from "../_shared/log.ts";
import { parseProm, summarize } from "../_shared/sys-health.mjs";

const env = (k: string) => Deno.env.get(k) || "";
const CACHE_MS = 60_000;
let cache: { at: number; metrics: unknown } | null = null;

async function readMetrics(url: string, key: string): Promise<{ ok: boolean; parsed?: Record<string, unknown>; code?: string }> {
  const host = new URL(url);
  if (host.protocol !== "https:" || !/\.supabase\.(co|in)$/.test(host.hostname)) return { ok: false, code: "host" };
  const target = `https://${host.hostname}/customer/v1/privileged/metrics`;
  try {
    const r = await fetchWithTimeout(target, { redirect: "error", headers: { Authorization: "Basic " + btoa("service_role:" + key) } }, 8_000);
    if (r.status === 401 || r.status === 403) return { ok: false, code: "key" };
    if (!r.ok) return { ok: false, code: "http_" + r.status };
    const text = await r.text();
    return { ok: true, parsed: parseProm(text.length > 4_000_000 ? text.slice(0, 4_000_000) : text) };
  } catch (e) {
    return { ok: false, code: isTimeout(e) ? "timeout" : "network" };
  }
}

Deno.serve(async (req) => {
  const { cors, json, serverError } = responders(req);
  const log = logger("hq-system-health", req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  try {
    const ipWait = await checkLimits([["hqhealth:ip:" + clientIp(req), 30, 60_000]]);
    if (ipWait) return tooMany(json, ipWait);
    await readJsonCapped(req);   // no fields used; the cap still applies
    const url = env("SUPABASE_URL"), anonKey = env("SUPABASE_ANON_KEY");
    const jwt = bearer(req);
    if (!url || !jwt || !anonKey || jwt === anonKey) return json({ error: "sign in to Helm HQ" }, 401);
    const asCaller = createClient(url, anonKey, { global: { headers: { Authorization: "Bearer " + jwt } }, auth: { persistSession: false, autoRefreshToken: false } });
    const { data: { user } } = await asCaller.auth.getUser(jwt);
    if (!user) return json({ error: "sign in to Helm HQ" }, 401);
    const wait = await checkLimits([["hqhealth:user:" + user.id, 20, 60_000]]);
    if (wait) return tooMany(json, wait);

    // the HQ check (two-step, role, IP) - the database decides
    const { data: db, error: dbErr } = await asCaller.rpc("hq_system_db_stats", {});
    if (dbErr) {
      if (/PGRST202|42883/.test(String(dbErr.code || ""))) return json({ ok: false, setup: "sql", error: "Run SQL 0472 first." }, 200);
      return json({ error: "Helm HQ only" }, 403);
    }

    if (env("HELM_HQ_HEALTH").toLowerCase() !== "on") return json({ ok: true, setup: "off", metrics: summarize({}, db) });

    const key = env("HELM_HQ_METRICS_KEY") || env("SUPABASE_SERVICE_ROLE_KEY");
    if (!key) return json({ ok: true, setup: "key", metrics: summarize({}, db) });
    if (!cache || Date.now() - cache.at > CACHE_MS) {
      const m = await readMetrics(url, key);
      // E2E-1226 (EDGE-04): log the code as a string (an object was logged as "?")
      if (!m.ok) { log.error("metrics read failed", String(m.code || "unknown")); return json({ ok: true, setup: "error", code: m.code, metrics: summarize({}, db) }); }
      cache = { at: Date.now(), metrics: m.parsed };
    }
    // deno-lint-ignore no-explicit-any
    return json({ ok: true, setup: "on", at: new Date(cache.at).toISOString(), metrics: summarize(cache.metrics as any, db) });
  } catch (e) {
    if (e instanceof BodyTooLarge) return json({ error: "payload too large" }, 413);
    log.error("failed", errTag(e));
    return serverError(e);
  }
});
