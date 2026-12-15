#!/usr/bin/env bash
# run-all.sh — rebuild a disposable PG17 cluster, apply the canonical migrations,
# load the two-tenant fixture, and run every DB behavioral suite. Exit non-zero on
# any failure. Local-only; never touches staging/production.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
export LC_ALL=C LANG=C
# Use the Homebrew PG17 bin for local dev if present; in CI, psql is already on PATH.
PGBIN="${PGBIN:-/opt/homebrew/opt/postgresql@17/bin}"; [ -d "$PGBIN" ] && export PATH="$PGBIN:$PATH"
# Connection: honour an externally-provided PG* (e.g. a CI postgres:17 service);
# otherwise fall back to the local disposable cluster on 127.0.0.1:55439.
if [ -z "${PGHOST:-}" ]; then
  export HELM_PG_PORT="${HELM_PG_PORT:-55439}"
  export HELM_PG_SCRATCH="${HELM_PG_SCRATCH:-/tmp/helm-pgcluster}"
  export PGHOST=127.0.0.1 PGPORT="$HELM_PG_PORT" PGUSER="$(whoami)"
  if ! pg_isready -q 2>/dev/null; then
    bash scripts/db-test/cluster.sh init >/dev/null 2>&1 || true
    bash scripts/db-test/cluster.sh start >/dev/null 2>&1 || true
  fi
fi
export PGDATABASE=helm_runall
# R195: run every session in UTC, like the CI postgres:17 service and Supabase. A Mac's local cluster otherwise uses the
# machine's zone (e.g. America/Chicago) and suites that mix UTC dates with studio (India) dates fail only locally
# (trial-retention-0184 #39 at some hours of the day). Override with PGTZ=... to test another zone on purpose.
export PGTZ="${PGTZ:-UTC}"
# 0164: fixture/setup statements run as a superuser with no API claims, which the DB treats as a
# direct (system) change and keeps quiet. Suites expect normal sends, so pin the override off;
# system-quiet-0164.sql clears it to test the real detection.
# 0290: the older suites run as if every message were inside the studio send window; r41-send-window-0290.sql turns it on
# 0383: fixtures / suites write auth.users.last_sign_in_at by hand - not sign-ins; r205-signin-notice-0383.sql turns the notices on
# 0342: the older suites expect a failed send to be retried at once and to give up after 5 tries; r143-outbox-backoff-0342.sql turns the backoff on
# 0397: the older suites edit layouts / tasks / run-sheets of events on their event day as signed-in users; r227-plan-lock-0397.sql turns the plan lock on
# 0400: the older suites still create Event coordinator / Designer people (and expect Crew refused by 0398); helm.r400_remove=off makes 0400 a no-op on this cluster - r232-remove-role-traces-0400.sh runs APPLY-0400 for real (last)
# 0404: fixtures / older suites delete refunds, claims, cost lines and milestones as signed-in users; helm.money_void_gate=off keeps those deletes working here - r239-money-safety-0404.sql turns the guard on
# 0296: fixtures / cleanups delete events and vendors as the superuser; the older suites run with the purge mark on
# (it never helps a delete made AS anon / authenticated). r55-no-hard-delete-0296.sql + the 0184 re-run below turn it off.
export PGOPTIONS="${PGOPTIONS:-} -c helm.maintenance=off -c helm.allow_hq_mfa_lockout=on -c helm.send_window=off -c helm.allow_purge=on -c helm.r125_gate=off -c helm.r397_plan_lock=off -c helm.signin_notice=off -c helm.retry_backoff=off -c helm.money_void_gate=off -c helm.retired_role_gate=off -c helm.r400_remove=off"   # 0249: fixtures turn hq_require_mfa on with fake operators; r21-security-0249.sql turns the guard back on
dropdb --if-exists helm_runall >/dev/null 2>&1; createdb helm_runall
psql -q -v ON_ERROR_STOP=1 -f supabase/test-harness/00-supabase-shim.sql >/dev/null 2>&1

fail=0
echo "== clean install =="; bash scripts/db-migrate.sh --apply 2>&1 | grep -oE "applied=[0-9]+ skipped=[0-9]+" || fail=1
echo "== idempotent 2nd run =="; R2="$(bash scripts/db-migrate.sh --apply 2>&1 | grep -oE 'applied=[0-9]+')"; echo "$R2"; [ "$R2" = "applied=0" ] || { echo "NOT idempotent"; fail=1; }
# R150: the owner's prod checker (CHECK-PROD-MIGRATIONS.sql, generated from MANIFEST) on this fully migrated DB must find
# every migration: no "missing" / "partial" row. A new migration that fails here makes something conditionally / with dynamic
# SQL the parser misreads -> fix it in supabase/check-prod-overrides.json ("ignore" / "add"), then node scripts/gen-check-prod.mjs
echo "== prod migration checker (fresh DB) =="; CHK="$(psql -X -q -A -t -F '|' -v ON_ERROR_STOP=1 -f supabase/CHECK-PROD-MIGRATIONS.sql 2>&1)" || { echo "$CHK" | tail -3; fail=1; }
echo "$CHK" | awk -F'|' '{c[$2]++} END {for (s in c) printf "%s=%d ", s, c[s]; print ""}'
if echo "$CHK" | grep -qE '^[^|]+\|(missing|partial)\|'; then echo "  ✗ prod checker:"; echo "$CHK" | grep -E '^[^|]+\|(missing|partial)\|' | head -5; fail=1; else echo "  ✓ prod checker: no missing / partial"; fi
# R233 (log-noise guard): the browser's ANON_RPCS list (store-api.js answers every other function sent signed-out with 401
# locally) must hold every function anon may run on this fresh database, and every function the browser calls must exist.
# Before the fixtures + suites: some suites commit grant changes.
echo "== r233 anon RPC list (fresh DB) =="; R233="$(bash tests/db/r233-anon-rpcs.sh 2>&1)"; if echo "$R233" | grep -q "R233-ANON-RPCS: ALL PASS"; then echo "  ✓ r233-anon-rpcs"; else echo "  ✗ r233-anon-rpcs"; echo "$R233" | tail -4; fail=1; fi
psql -q -v ON_ERROR_STOP=1 -f supabase/test-harness/10-fixtures.sql >/dev/null 2>&1

reseed() { psql -q -v ON_ERROR_STOP=1 -f supabase/test-harness/10-fixtures.sql >/dev/null 2>&1; }
# R240: the marker is searched in a here-string, not "echo | grep -q": under pipefail, grep -q stopping at the first match
# while echo is still writing a long output made echo die of SIGPIPE (141), and a suite that printed its ALL PASS line
# was marked failed (seen on r22-closure-0254: 68/68 printed, marked failed)
run() { local name="$1" marker="$2"; shift 2; reseed; local out; out="$("$@" 2>&1)"; if grep -qE "$marker" <<<"$out"; then echo "  ✓ $name"; else echo "  ✗ $name"; echo "$out" | tail -3; fail=1; fi; }
echo "== behavioral suites =="
# r235 (0401) FIRST (one transaction, rolled back; needs the freshly migrated bodies - later suites re-apply older ones): the bell / badge / Home unread look at the last 90 days - every answer identical before / after for the window (12 people of every role, both kept bodies swapped back in), older rows left out of the bell but kept on the Inbox page, the window copy = the live rule (tripwire), Inbox details only for the page shown; request keys (assign tasks crew / vendor, Remind -> Bell): the same key = the first answer, nothing created / sent twice, different values refused, no key = the old call; seven jobs lock_timeout=10s; time zone copy complete; rolled back
run "r235-db-load-0401" "R235-DB-LOAD-0401: ALL PASS \(31/31\)" psql -q -f tests/db/r235-db-load-0401.sql
# r235: APPLY-0401 the way the owner pastes it (one transaction, lock_timeout 5s, statement_timeout 5min) on the migrated DB - every check row ok, a second paste changes nothing
run "r235-apply-0401" "APPLY-0401: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0401.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" -eq 10 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0401: ALL OK ($n, twice)"'
# r235: the REAL order on staging / production (0400 + 0402 already applied, then APPLY-0401 twice): own DB, every check row of both APPLYs true, 0402's objects unchanged, per-function statement_timeout never fires / lock_timeout does
run "r235-order-after-0402" "R235-ORDER-AFTER-0402: PASS" bash tests/db/r235-order-after-0402.sh
# r249 (0431-0433) EARLY (needs the freshly migrated money / job / chat bodies - later suites re-apply older ones): the event money parts in ONE call (event_money_bundle) byte-identical to their own calls for admin / Finance manager / no-Finance role / other studio on the R212 seed, one cost ledger per bundle (was one per call), the memory off outside it; quiet jobs answer their kept bodies' zero answers without loading them, every row / studio a kept body would act for passes the cheap check (sweep), with work the same rows are written; chat_my_mentions identical (4 people x 5 limits), the bell's newest-messages read walks the new index, chat_reactions out of Realtime only; applied twice, rolled back
run "r249-money-once-0431" "R249-MONEY-ONCE-0431: ALL PASS \(13/13\)" psql -q -f tests/db/r249-money-once-0431.sql
run "r249-cron-quiet-0432" "R249-CRON-QUIET-0432: ALL PASS \(10/10\)" psql -q -f tests/db/r249-cron-quiet-0432.sql
run "r249-read-speed-0433" "R249-READ-SPEED-0433: ALL PASS \(5/5\)" psql -q -f tests/db/r249-read-speed-0433.sql
# r249: APPLY-0431 .. APPLY-0433 the way the owner pastes them (one transaction each, lock_timeout 5s), twice, on the migrated DB - every check row ok
run "r249-apply-0431-0433" "APPLY-0431-0433: ALL OK" bash -c 'for k in 1 2; do for f in 0431 0432 0433; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-$f.sql 2>&1)" || { echo "$f: $(echo "$out" | tail -3)"; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$f:"; echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" -ge 4 ] || { echo "$f: only $n check rows"; exit 1; }; done; done; echo "APPLY-0431-0433: ALL OK (twice)"'
# r249: the REAL order (Phase 9 0423-0425 on hold, R248 0430 maybe not pasted yet): prod order without them, APPLY-0431 .. 0433 twice (all true, data untouched, jobs run, checker finds 0431-0433), then 0423-0425 later + 0431-0433 again all true; own DB, dropped
run "r249-apply-order-0431" "R249-APPLY-ORDER-0431: PASS" bash tests/db/r249-apply-order-0431.sh
# r252 (0434) EARLY (needs the freshly migrated reminder chain): "You can start now" - bell / e-mail line / WhatsApp once per waiting task + completion, cancelled, chain, two on one, nobody / vendor / unreachable / deactivated, turned down, trial = bell only, sample / switch / system / read-only / other studio = nothing, plan lock, worker link, broken queues never block the status change, claims as comms-dispatch reads them, late earlier task once, 0367 / 0369 held, 0364 / 0369 from the release, 0396 wording, settings, worker page; applied twice, rolled back
run "r252-start-now-0434" "R252-START-NOW-0434: ALL PASS \(69/69\)" psql -q -f tests/db/r252-start-now-0434.sql
run "r252-apply-0434" "APPLY-0434: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0434.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 14 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0434: ALL OK (twice)"'
# r252 (0435) EARLY (needs the freshly migrated money / reminder / approval bodies - later suites re-apply older ones): payment plan - 4-payment built-in, the planner's own plan (preview, sums to the paisa, refusals, rights, read-only / trial / frozen / closed), re-split, nothing sent / overdue before the approval, approval-day dates (hand-changed left alone), booked by advance + later approval once, stage at most Confirmed, advance override + history + rights, a witness that no paid row / receipt ever changes; applied twice, rolled back
run "r252-payment-plan-0435" "R252-PAYMENT-PLAN-0435: ALL PASS \(85/85\)" psql -q -f tests/db/r252-payment-plan-0435.sql
run "r252-apply-0435" "APPLY-0435: ALL OK" bash -c 'm() { psql -X -q -A -t -c "select md5(concat((select string_agg(to_jsonb(x)::text, chr(124) order by x.id) from public.payment_milestones x), (select string_agg(to_jsonb(x)::text, chr(124) order by x.id) from public.quote_payments x), (select string_agg(to_jsonb(x)::text, chr(124) order by x.id) from public.quotes x)))"; }; a="$(m)"; for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0435.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 14 ] || { echo "only $n check rows"; exit 1; }; done; [ "$a" = "$(m)" ] || { echo "a money row changed"; exit 1; }; echo "APPLY-0435: ALL OK (twice)"'
run "r252-payment-plan-race-0435" "R252-PAYMENT-PLAN-RACE-0435: ALL PASS" bash tests/db/r252-payment-plan-race-0435.sh
# r253 (0436) EARLY, after 0434 (its suite above re-applies 0434; this one applies 0436 twice first): every way a task becomes done tells the waiting person once, e-mail facts + stale lines, rework = hold (once per rejection, done again = start / go on), trial / sample / switch / closed / read-only / other studio / inactive staff, broken queues never block, department supervisor's check + every refusal, waits_for on the four task pages; rolled back
run "r253-start-now-mail-0436" "R253-START-NOW-MAIL-0436: ALL PASS \(90/90\)" psql -q -f tests/db/r253-start-now-mail-0436.sql
run "r253-apply-0436" "APPLY-0436: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0436.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 15 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0436: ALL OK (twice)"'
# r253: the order the owner may really paste in: 0434, 0436, then an older file again (0434), then 0436 again - and 0436 without 0435
run "r253-order-0436" "R253-ORDER-0436: PASS" bash tests/db/r253-order-0436.sh
# r254 (0437) EARLY, after 0436 (its suites above re-apply 0434 - 0436; this one applies 0437 first): making a link keeps paid / approved, validity reminder skips confirmed (queue + send), live date on the approval page with the pricing byte-identical, arrived_at / left_at through every move, one row per booking, rejection reason for every role; rolled back
run "r254-e2e-fixes-0437" "R254-E2E-FIXES-0437: ALL PASS \(49/49\)" psql -q -f tests/db/r254-e2e-fixes-0437.sql
run "r254-apply-0437" "APPLY-0437: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0437.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 11 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0437: ALL OK (twice)"'
run "r254-order-0437" "R254-ORDER-0437: PASS" bash tests/db/r254-order-0437.sh
# r254 (0438) EARLY, after 0437 (applies 0438 first): the picked step - switch off by default, every way a task is made, auto on / off / back, restore + sample copy untouched, step calls atomic + keyed, set_task_step (skips, rights, studio, locked plan refuses all, log, no message), crew_time_clashes (edges, ends, chains, midnight, DST, rights, names, 60, junk; read only); rolled back
run "r254-task-steps-0438" "R254-TASK-STEPS-0438: ALL PASS \(70/70\)" psql -q -f tests/db/r254-task-steps-0438.sql
run "r254-apply-0438" "APPLY-0438: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0438.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 11 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0438: ALL OK (twice)"'
run "r254-order-0438" "R254-ORDER-0438: PASS" bash tests/db/r254-order-0438.sh
# r255 (0440) after 0438 (applies 0440 twice): change notices that are due / urgent are never pushed back, "accepted for you by the office", a deactivated login gets no new work, extras on the day (rights, studio isolation, no money)
run "r255-tasks-crew-0440" "R255-TASKS-CREW-0440: ALL PASS \(37/37\)" psql -q -f tests/db/r255-tasks-crew-0440.sql
# r256 (0441) after 0440 (applies 0441 twice): on a locked event a layout version / current version / hall size is saved, the task plan, run-sheet, Venue opens + Ready by are still refused; a closed event still refuses a layout; an unlock on the event day holds (also before the automatic lock), one from an earlier day does not; auto_at + relocks; rights, studio, anon; kept bodies; the one-line undo; no stored row changed
run "r256-layout-lock-0441" "R256-LAYOUT-LOCK-0441: ALL PASS \(24/24\)" psql -q -f tests/db/r256-layout-lock-0441.sql
run "r256-apply-0441" "APPLY-0441: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0441.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 10 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0441: ALL OK (twice)"'
# r257 (0442) after 0441 (applies 0442 twice; r256-apply-0441 above puts the 0441 bodies back first): the event-day lock refuses nothing, a closed event still refuses plan changes, the checklist (ticks with who + when, own lines, history, rights, studio isolation), the one-line switch
run "r257-no-lock-checklist-0442" "R257-NO-LOCK-CHECKLIST-0442: ALL PASS \(34/34\)" psql -q -f tests/db/r257-no-lock-checklist-0442.sql
run "r257-apply-0442" "APPLY-0442: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0442.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 14 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0442: ALL OK (twice)"'
# r257 (0443) after 0441 / 0442 (applies 0443 twice): the studio on its own link pages (never another studio, safe logo only), reminders ask for what is left, "Receipt recorded", who checked a person in, when check-in opens; privileges, kept bodies, no stored row changed; then APPLY-0443 the way the owner pastes it, twice
run "r257-owner-film-0443" "R257-OWNER-FILM-0443: ALL PASS \(28/28\)" psql -q -f tests/db/r257-owner-film-0443.sql
run "r257-apply-0443" "APPLY-0443: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0443.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 12 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0443: ALL OK (twice)"'
# r258 (0444) after 0442 (applies 0444 twice): Wrap-up's vendor answers (all / not / with a problem + note, n of m, Undo as a row, somebody faster, same press twice), stock notes, rights, studio isolation, bookings untouched; then APPLY-0444 the way the owner pastes it, twice
run "r258-wrap-records-0444" "R258-WRAP-RECORDS-0444: ALL PASS \(20/20\)" psql -q -f tests/db/r258-wrap-records-0444.sql
run "r258-apply-0444" "APPLY-0444: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0444.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 7 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0444: ALL OK (twice)"'
# r258 (0445) after 0443 (applies 0445 twice): the studio is reminded (working day before, due day, every 3 days late, its time, once, what is left, only Finance edit, stops), client reminders by hand with a preview that queues nothing, the client link step (own code table, never an approval, a notice and never money); then APPLY-0445 the way the owner pastes it, twice
run "r258-payment-followup-0445" "R258-PAYMENT-FOLLOWUP-0445: ALL PASS \(85/85\)" psql -q -f tests/db/r258-payment-followup-0445.sql
run "r258-apply-0445" "APPLY-0445: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0445.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 12 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0445: ALL OK (twice)"'
# r258 (0446) after 0445 (applies 0446 twice): one page of 10 of every Quotes tab = the old reads (same rows, same order, exact total) on 60 more quotes; search / type / dates / Deleted switch, clamps, In progress = my_open_quotes, studio isolation + rights; then APPLY-0446 the way the owner pastes it, twice
run "r258-quotes-page-0446" "R258-QUOTES-PAGE-0446: ALL PASS \(43/43\)" psql -q -f tests/db/r258-quotes-page-0446.sql
run "r258-apply-0446" "APPLY-0446: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0446.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 4 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0446: ALL OK (twice)"'
# r259 (0447) after 0446 (applies 0447 twice): one vendor flow - products + agreed price, the vendor's answer (available / not, per product or one total, fewer, file), auto-confirm at the agreed price, approve / ask to change / decline, stale answers, invoice lines that must add up, invoice e-mails once per slot + every stop, invoice-only requests, rights, isolation, trial, anon; then APPLY-0447 the way the owner pastes it, twice; two real sessions at once
run "r259-vendor-flow-0447" "R259-VENDOR-FLOW-0447: ALL PASS \(94/94\)" psql -q -f tests/db/r259-vendor-flow-0447.sql
run "r259-vendor-race-0447" "R259-VENDOR-RACE-0447: ALL PASS" bash tests/db/r259-vendor-race-0447.sh
run "r259-apply-0447" "APPLY-0447: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0447.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 12 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0447: ALL OK (twice)"'
# r260 (0448) after 0444 (applies 0448 twice): vendor items checked in and out (list from the booking, the need or the 0447 products), missing / damaged + note, n of m, added items, the one question without a list, Undo as a row, somebody faster, same press twice, Wrap-up answer worked out from the items, rights, studio isolation, closed / trial, nothing else touched; then APPLY-0448 the way the owner pastes it, twice
run "r260-vendor-items-0448" "R260-VENDOR-ITEMS-0448: ALL PASS \(33/33\)" psql -q -f tests/db/r260-vendor-items-0448.sql
run "r260-apply-0448" "APPLY-0448: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0448.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0448: ALL OK (twice)"'
# r261 (0450) after 0448 (applies 0450 twice): what a vendor charges for missing / broken items (asked, agreed = one bill of its own, already in their invoice, taken back), counted once in the ledger beside every other bill / typed line, paying a vendor without a bill, settled_reason, rights, studio isolation, closed / frozen; then APPLY-0450 the way the owner pastes it, twice
run "r261-vendor-money-0450" "R261-VENDOR-MONEY-0450: ALL PASS \(36/36\)" psql -q -f tests/db/r261-vendor-money-0450.sql
run "r261-apply-0450" "APPLY-0450: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0450.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0450: ALL OK (twice)"'
# r261 (0451) after 0448 (applies 0451 twice): marked complete on the event day may be closed that day; a future event, a balance, another studio still refused; then APPLY-0451 the way the owner pastes it, twice
run "r261-close-same-day-0451" "R261-CLOSE-SAME-DAY-0451: ALL PASS \(12/12\)" psql -q -f tests/db/r261-close-same-day-0451.sql
run "r261-apply-0451" "APPLY-0451: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0451.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 5 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0451: ALL OK (twice)"'
# r262 (0452) after 0447 (applies 0452 twice): a vendor invoice keeps the approved price, quantities, charges and total; then APPLY-0452 the way the owner pastes it, twice
run "r262-invoice-price-0452" "R262-INVOICE-PRICE-0452: ALL PASS \(16/16\)" psql -q -f tests/db/r262-invoice-price-0452.sql
run "r262-apply-0452" "APPLY-0452: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0452.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 4 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0452: ALL OK (twice)"'
# r268 (0453): the crew check-in wait is paused; APPLY-0453 the way the owner pastes it, twice
run "r268-apply-0453" "APPLY-0453: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0453.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 3 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0453: ALL OK (twice)"'
# r271 (0454): Settings > Links going out - the list (own studio, no tokens), turn off each kind (the public link then refuses), back on / new link, admins only, applied twice, rolled back; then APPLY-0454 the way the owner pastes it, twice
run "r271-links-0454" "R271-LINKS-0454: ALL PASS \(69/69\)" psql -q -f tests/db/r271-links-0454.sql
run "r271-apply-0454" "APPLY-0454: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0454.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 6 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0454: ALL OK (twice)"'
# r271 (0455): once a vendor is paid every page says paid (closure checklist, P&L, Who owes what, money header, vendor step), part payments the exact rest; stock still out = only what is still out; then APPLY-0455 the way the owner pastes it, twice
run "r271-vendor-paid-0455" "R271-VENDOR-PAID-0455: ALL PASS \(22/22\)" psql -q -f tests/db/r271-vendor-paid-0455.sql
run "r271-apply-0455" "APPLY-0455: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0455.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 5 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0455: ALL OK (twice)"'
# r275 (0459): Helm HQ is told about every new studio (free trial / pay now / Google) + the first paid plan (upgraded); masked owner e-mail + phone, live details, read / unread per HQ person, Sales yes / Viewer / studio / anon no, never blocks a sign-up; applied twice, rolled back; then APPLY-0459 the way the owner pastes it, twice
run "r275-hq-signup-0459" "R275-HQ-SIGNUP-0459: ALL PASS \(30/30\)" psql -q -f tests/db/r275-hq-signup-0459.sql
run "r275-apply-0459" "APPLY-0459: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0459.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0459: ALL OK (twice)"'
# r280 (0460): event tomorrow reminders to vendors + crew - OFF by default, Automations switch (Settings edit) + settings validation; the hourly tick: studio hour the day before only, one per vendor / crew member per channel, declined / asked / cancelled / replaced vendors + cancelled / refused / outsourced tasks + deactivated staff never, one team bell + chat line, WhatsApp only with the studio number (vendors only when ticked); trial / demo / cancelled / closed / other studio never, moved date again; the claim (facts, no prices, event type for vendors, fresh links, re-checks with reasons, attempts), mark once / retry, status line counts only, tenant guard; applied twice, rolled back; then APPLY-0460 the way the owner pastes it, twice
run "r280-eve-reminders-0460" "R280-EVE-REMINDERS-0460: ALL PASS \(51/51\)" psql -q -f tests/db/r280-eve-reminders-0460.sql
run "r280-apply-0460" "APPLY-0460: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0460.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 10 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0460: ALL OK (twice)"'
# r282 (0461): Helm HQ -> Studios -> Free-trial deletion - the list (switch off: not scheduled yet + the date it would get; switch on: scheduled, deletion date, days left, 30-day warning + e-mail state), search by name / link, filters, one studio, no e-mail / phone; Owner holds with a reason (HQ log + run log, survives the hourly check), Admin releases (>= 30 days again); refusals; a by-hand deletion shows rows / files / by hand; Sales reads but can't hold; Viewer / studio admin / non-HQ / aal1 / anon refused; nothing deleted; applied twice, rolled back; then APPLY-0461 the way the owner pastes it, twice
run "r282-hq-trial-deletion-0461" "R282-HQ-TRIAL-DELETION-0461: ALL PASS \(36/36\)" psql -q -f tests/db/r282-hq-trial-deletion-0461.sql
run "r282-apply-0461" "APPLY-0461: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0461.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 6 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0461: ALL OK (twice)"'
# r282 (0462): the HQ bell names each new studio (free trial / paid plan) and asks about once a minute; Overview -> Today (unread sign-ups, trials ending within 3 days, deletions due within 7 days); one search box (name, link, city, e-mail - says why, never returns the address); Sales yes, Viewer / studio / non-HQ / aal1 / anon no; read only (no table changes, views logged); then APPLY-0462 the way the owner pastes it, twice
run "r282-hq-today-0462" "R282-HQ-TODAY-0462: ALL PASS \(28/28\)" psql -q -f tests/db/r282-hq-today-0462.sql
run "r282-apply-0462" "APPLY-0462: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0462.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 6 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0462: ALL OK (twice)"'
# r282 (0463): free-trial files clean-up - trial_retention_files_due lists ONLY files of a studio whose trial data is already deleted (switch on, status deleted, _trial_retention_block = already_deleted), in the 7 studio-upload buckets, first folder exactly the studio id: a running trial / paid / later-paid (active) / sample master / 00000000 template / fixture studio, helm-manual / upload-quarantine / other buckets, look-alike / nested / capital / bare names never; switch off = nothing; anon / signed-in / studio admin / HQ owner refused; trial_retention_files_mark changes only the three new columns on deleted rows; cleaned studios re-checked at most daily; trial_retention_files_mark_empty records due studios with no file left (0 left, checked now; same filters, switch off = 0, service role only, removes nothing); HQ row removed / left / last check; no table loses a row; applied twice, rolled back; then APPLY-0463 the way the owner pastes it, twice
run "r282-trial-files-0463" "R282-TRIAL-FILES-0463: ALL PASS \(39/39\)" psql -q -f tests/db/r282-trial-files-0463.sql
run "r282-apply-0463" "APPLY-0463: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0463.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 6 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0463: ALL OK (twice)"'
# r284 (0464): e-mail unsubscribe per address + topic - v2 links carry no address (HMAC over id + sender + address + topic: forged / unknown / moved-to-another-address tokens refused), public page RPCs (anon, token only, masked address, rate-limited per token), undo only within 30 days, v1 (0165) links still work, append-only consent record from every path, follow-up / greeting insert gates + skip notes (no address), senders told (email_topic_opted_out, comms_outbox_unsub2), Helm vs studio topics, anon / signed-in cannot run service calls or read tables, Account settings = own address only; applied twice, rolled back; then APPLY-0464 the way the owner pastes it, twice
run "r284-unsubscribe-0464" "R284-UNSUBSCRIBE-0464: ALL PASS \(43/43\)" psql -q -f tests/db/r284-unsubscribe-0464.sql
run "r284-apply-0464" "APPLY-0464: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0464.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 9 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0464: ALL OK (twice)"'
# r284 (0465): team-chat files deleted automatically, studio opt-in - Off by default; admin only (staff / anon / another studio no); confirm + 7-day grace + audit row + security event + admins-only bell; longer keeps the date, shorter starts a new grace, Off stops at once; chat_file_retention_due lists ONLY chat-media objects of the own studio folder referenced by one live photo / voice message older than the cutoff (boundaries both sides), never another studio / bucket / look-alike / nested / capital / dots / bare / shared key / deleted / text / card / sample studio / suspended / held / emergency stop; record planned re-checks (forged refused), removed only when Storage no longer has it, failed listed again, re-runs change nothing; job calls service role only; signed-in people cannot write the removed columns; no table loses a row; applied twice, rolled back; then APPLY-0465 the way the owner pastes it, twice
run "r284-chat-retention-0465" "R284-CHAT-RETENTION-0465: ALL PASS \(44/44\)" psql -q -f tests/db/r284-chat-retention-0465.sql
run "r284-apply-0465" "APPLY-0465: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0465.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0465: ALL OK (twice)"'
# r284 (0466): WhatsApp phone verification + optional WhatsApp two-step behind ONE HQ switch (OFF): off = nothing works, Owner-only switch, 5-minute codes, tries / lock / expiry, per-account + per-number limits, cross-account isolation, HQ + deactivated refused, hash-only send log, applied twice; then APPLY-0466 the way the owner pastes it, twice
run "r284-phone-otp-0466" "R284-PHONE-OTP-0466: ALL PASS \(42/42\)" psql -q -f tests/db/r284-phone-otp-0466.sql
run "r284-apply-0466" "APPLY-0466: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0466.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0466: ALL OK (twice)"'
# r284 (0467): the per-role user manual - HQ switch OFF by default (nobody), preview studios, ON; chapters from the studio's own Roles & access matrix (sales / planner / admin; no-access fallback and unknown roles get nothing), hidden chapter logged, watermark (name, studio, time, ref) baked into the HTML, free trial = short manual, rate limit + HQ flags (never blocks normal reading), reading log for the studio admin of that studio only, HQ Owner / Sales / Viewer / studio / anon, revisions, trial retention lists; applied twice, rolled back; then APPLY-0467 the way the owner pastes it, twice
run "r284-manual-0467" "R284-MANUAL-0467: ALL PASS \(45/45\)" psql -q -f tests/db/r284-manual-0467.sql
run "r284-apply-0467" "APPLY-0467: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0467.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0467: ALL OK (twice)"'
# r284 (0468) EARLY (needs the freshly migrated guest bodies - later suites re-apply 0284 / 0334 / 0341): the optional invitation passcode - off = every guest door unchanged, on = invitation / link state / RSVP / reveal / photos refused without the server-signed proof, right / wrong passcode, only wrong tries count (30 per network per invitation per 15 min, then slowed to one a minute, never locked, one bell; 250 per invitation per hour from all networks, then every caller slowed the same way, proof holders untouched), hash + Vault copy the studio can show (none without Vault), change = old proofs + share-link passcodes dead, studio isolation, audit, the sender reads the current passcode, new link, address hiding, re-run after 0284 / 0334; applied twice, rolled back; then APPLY-0468 the way the owner pastes it, twice
run "r284-invite-passcode-0468" "R284-INVITE-PASSCODE-0468: ALL PASS \(87/87\)" psql -q -f tests/db/r284-invite-passcode-0468.sql
run "r284-apply-0468" "APPLY-0468: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0468.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 10 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0468: ALL OK (twice)"'
# r289 (0469) after the 0467 suites (they paste 0467 again): ONE manual - the 50 v6 chapters as edition v6 (parts, areas, admin only), the 13 0467 chapters kept byte-identical and hidden by edition, trial short manual = the 7 agreed chapters, role scoping, server watermark, pictures only as the figure token (no img), limit through the wrapper, device / network marks as hashes only, shared_login flag after a 3rd device or network in 60 minutes (one per hour, never a lock-out, HQ list only), anon / kept bodies refused, trial purge list, edition back to r284, 0467 re-paste then 0469 re-wraps; applied twice, rolled back; then APPLY-0469 the way the owner pastes it, twice; then the real production order (everything up to 0468, APPLY-0469 twice, data untouched, prod checker finds 0469)
run "r289-manual-unified-0469" "R289-MANUAL-UNIFIED-0469: ALL PASS \(29/29\)" psql -q -f tests/db/r289-manual-unified-0469.sql
run "r289-apply-0469" "APPLY-0469: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0469.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 8 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0469: ALL OK (twice)"'
run "r289-apply-order-0469" "R289-APPLY-ORDER-0469: PASS" bash tests/db/r289-apply-order-0469.sh
# r291 (0470): HQ reads the full user-manual reading log - Owner reads every studio newest first (studio, link, person, masked e-mail, role, chapter, result, trial, no chapter text), pages + clamps, filters studio / person / result / days (no wildcards), unknown result refused, one hq.view audit row, nothing written to the log, HQ Sales / Viewer / studio admin / anon refused; applied twice, rolled back; then APPLY-0470 the way the owner pastes it, twice
run "r291-hq-manual-reads-0470" "R291-HQ-MANUAL-READS-0470: ALL PASS \(23/23\)" psql -q -f tests/db/r291-hq-manual-reads-0470.sql
run "r291-apply-0470" "APPLY-0470: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0470.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 5 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0470: ALL OK (twice)"'
# r292 (0471): a SEPARATE free-trial manual - 14 trial chapters (edition v6t, audience trial), the 50 v6 kept (trial + after shown to nobody), paid studios read only the paid manual, trial (and ended never-paid trial) studios only the trial manual role-filtered, other edition = not_for_you logged hidden, watermark, HQ counts, switch / preview, anon refused, server-only helpers, higher revision only; applied twice, rolled back
run "r303-lead-pick" "R303-LEAD-PICK: ALL PASS \(11/11\)" psql -q -f tests/db/r303-lead-pick.sql
run "r292-trial-manual-0471" "R292-TRIAL-MANUAL-0471: ALL PASS \(22/22\)" psql -q -f tests/db/r292-trial-manual-0471.sql
run "r292-apply-0471" "APPLY-0471: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0471.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 6 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0471: ALL OK ($n, twice)"'
# r294 (0472): HQ Overview - Database and server - the HQ Owner (two-step) gets database size, connections / max and the 10 biggest tables (numbers only), aal1 HQ / studio admin / anon refused, nothing written; applied twice, rolled back; then APPLY-0472 the way the owner pastes it, twice
run "r294-hq-system-db-stats-0472" "R294-HQ-SYSTEM-DB-STATS-0472: ALL PASS \(8/8\)" psql -q -f tests/db/r294-hq-system-db-stats-0472.sql
run "r294-apply-0472" "APPLY-0472: ALL OK" bash -c 'for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0472.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 4 ] || { echo "only $n check rows"; exit 1; }; done; echo "APPLY-0472: ALL OK (twice)"'
# R284 review: PRECHECK-R284.sql (read only, the owner pastes it before APPLY-0459..0468) on the migrated DB - 0458 applied, 0459 whole,
# every exact-text anchor that APPLY-0459 / 0460 / 0465 / 0467 / 0468 edit in place found exactly once; 11 rows, all true; changes nothing
run "r284-precheck" "PRECHECK-R284: ALL OK" bash -c 'out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/PRECHECK-R284.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; if echo "$out" | grep -qE "\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" = 11 ] || { echo "only $n rows"; exit 1; }; echo "PRECHECK-R284: ALL OK"'
# r241 (0407 + 0408) EARLY (needs the freshly migrated add_quote_version / quotes triggers - later suites re-apply older bodies and commit grant changes): layout save conflict - a save on a STALE base writes nothing and answers newer_version (no money, no layout), "save mine as a new version" appends and keeps every older version byte-identical, old pages (no base) keep working and are counted (no person / studio / content), rights (no Quotes / Layouts edit, another studio, anon) refused, the 0397 plan lock still refuses; quotes.meta_rev moves only on a real detail change (not a layout save, a same-value write, a stage move, a hand-set value), a stale counter changes 0 rows, trigger runs last; applied twice, rolled back
run "r241-concurrent-edits-0407" "R241-CONCURRENT-EDITS-0407: ALL PASS \(21/21\)" psql -q -f tests/db/r241-concurrent-edits-0407.sql
# r241: TWO real sessions save the same event at the same moment - the old numbering reproduces duplicate key 23505, the 0407 lock makes the second wait and get the next number, the checked call answers the second with the conflict (nothing written), the lock never holds up another event
run "r241-qv-race-0407" "R241-QV-RACE-0407: PASS" bash tests/db/r241-qv-race-0407.sh
# r241: the REAL production order (every MANIFEST entry up to 0403 in, then APPLY-0407 + APPLY-0408 pasted twice, no harness switches): every check row true, data untouched, prod checker reports both present, the calls work signed in; own DB, dropped
run "r241-apply-order-0407" "R241-APPLY-ORDER-0407: PASS" bash tests/db/r241-apply-order-0407.sh
# 0156 first: later suites re-apply older migrations over the 0156 wrappers
run "audit-p2-0156"      "AUDIT-P2-0156: ALL PASS \(77/77\)" psql -q -f tests/db/audit-p2-0156.sql
# before anything that re-applies older migrations (0011/0012/0015/0025/0026) over the 0071/0072 bodies
# 0260 early (later suites commit grant changes it probes); it re-applies itself twice (re-run safe), rolled back
run "r23-cancel-links-0260" "R23-CANCEL-LINKS-0260: ALL PASS \(40/40\)" psql -q -f tests/db/r23-cancel-links-0260.sql
# r188 (0371): crew settings + inbox settings each read by their own function - the prod bug reproduced (callers on _r23_cfg with the 0266 body live: day off saved, staff link lists none, crew switches null), then fixed (0371 twice): days off listed, availability / self check-in switches respected, saved crew settings come back, inbox settings save + read, an old 0265 / 0266 body put back breaks neither, owner / grants / definer / search_path kept; rolled back. Early: later suites commit grant changes (anon loses the crew link RPCs) that 16b probes
run "r188-r23-cfg-split-0371" "R188-R23-CFG-0371: ALL PASS \(19/19\)" psql -q -f tests/db/r188-r23-cfg-split-0371.sql
# r218 (audit C, 0390): two vendor payments with the SAME key at the same moment = one payout + "already recorded" (before: a duplicate-key error for a payment that was saved)
run "r218-vendor-pay-race-0390" "R218-VENDOR-PAY-RACE \(vendor_bill_pay\): PASS" bash tests/db/r218-vendor-pay-same-key-race.sh vendor_bill_pay
run "r218-vendor-payout-race-0390" "R218-VENDOR-PAY-RACE \(record_vendor_payout\): PASS" bash tests/db/r218-vendor-pay-same-key-race.sh record_vendor_payout
# audit B (0391) EARLY (later suites re-apply 0032, which narrows the organizations mass-assign guard back to plan / created_by): whole-database access-control invariants - RLS on every table, no bare-true write policy, studio tables scoped, anon holds no table privilege, no dead signed-in privilege (0391 revokes the last), secret tables closed + hashes only, every definer pins search_path, anon runs only the allow-listed public / token endpoints, auth hooks for supabase_auth_admin only, views security_invoker, cross-studio / bare sign-up / self-escalation refused; 0391 applied twice, rolled back
run "b-auth-invariants-0391" "B-AUTH-INVARIANTS-0391: ALL PASS \(19/19\)" psql -q -f tests/db/b-auth-invariants-0391.sql
run "pending-fixes"      "PENDING-FIXES: ALL PASS \(30/30\)" psql -q -f tests/db/pending-fixes.sql
run "inv-fixes"          "INV-FIXES: ALL PASS \(24/24\)" psql -q -f tests/db/inv-fixes.sql
run "checkout-shortage-0105" "CHECKOUT-SHORTAGE-0105: ALL PASS \(24/24\)" psql -q -f tests/db/checkout-shortage-0105.sql
run "chat-admin-fixes"   "CHAT-ADMIN-FIXES: ALL PASS \(21/21\)" psql -q -f tests/db/chat-admin-fixes.sql
run "ui-fixes"           "UI-FIXES: ALL PASS \(27/27\)" psql -q -f tests/db/ui-fixes.sql
run "wa-proposal-0151"   "WA-PROPOSAL-0151: ALL PASS \(24/24\)" psql -q -f tests/db/wa-proposal-0151.sql
run "audit-medium-0155"  "AUDIT-MEDIUM-0155: ALL PASS \(37/37\)" psql -q -f tests/db/audit-medium-0155.sql
run "mfa-verify-hook-0158" "MFA-VERIFY-HOOK-0158: ALL PASS \(15/15\)" psql -q -f tests/db/mfa-verify-hook-0158.sql
run "r21-reserved-domain-0248" "R21-RESERVED-DOMAIN-0248: ALL PASS \(42/42\)" psql -q -f tests/db/r21-reserved-domain-0248.sql
run "r21-security-0249" "R21-SECURITY-0249: ALL PASS \(29/29\)" psql -q -f tests/db/r21-security-0249.sql
run "r22-mfa-reset-0253" "R22-MFA-RESET-0253: ALL PASS \(30/30\)" psql -q -f tests/db/r22-mfa-reset-0253.sql
run "privacy-pin-0157"   "PRIVACY-PIN-0157: ALL PASS \(30/30\)" psql -q -f tests/db/privacy-pin-0157.sql
run "direct-studio-0159" "DIRECT-STUDIO-0159: ALL PASS \(30/30\)" psql -q -f tests/db/direct-studio-0159.sql
run "r22-create-studio-0255" "R22-CREATE-STUDIO-0255: ALL PASS \(46/46\)" psql -q -f tests/db/r22-create-studio-0255.sql
# early: later suites re-apply 0032 / 0156 / 0200 over the 0262 verify_and_consent / comms_outbox_claim wrappers
run "r23-quote-validity-0262" "R23-QUOTE-VALIDITY-0262: ALL PASS \(69/69\)" psql -q -f tests/db/r23-quote-validity-0262.sql
# r84 (0307): one approval per quote - an older unused approval code cannot approve a second time; other open codes expire on a successful verify; re-approval still works; re-applies itself twice, rolled back (runs right after 0262: later suites re-apply OLDER verify_and_consent layers)
run "r84-otp-single-use-0307" "R84-OTP-SINGLE-USE-0307: ALL PASS \(9/9\)" psql -q -f tests/db/r84-otp-single-use-0307.sql
# r109 (0319): "Confirm & approve" works when the approval link is opened in a browser signed in to ANOTHER studio (consent org = quote org); paid + trial x e-mail + WhatsApp x total 0 / > 0; old behaviour reproduced (42501); rolled back
run "r109-otp-verify-org-0319" "R109-OTP-VERIFY-ORG-0319: ALL PASS \(41/41\)" psql -q -f tests/db/r109-otp-verify-org-0319.sql
# r113 (0322): free-trial client approval = TEST MODE - no real code for a trial (active / ended) on any path, only 000000 approves (consent test_mode, audit approval.test_mode), 0318 still refuses unpriced, paid unchanged; re-applies itself twice, rolled back
run "r113-trial-test-mode-0322" "R113-TRIAL-TEST-MODE-0322: ALL PASS \(28/28\)" psql -q -f tests/db/r113-trial-test-mode-0322.sql
# r114 (0323): free trial = full SIMULATION - no trial e-mail to a client on any path (gate off, no slot of any kind, booklet send skipped), simulated client payment = test rows only (never quote_payments / milestones), red banner answer for approve / booklet / invitation pages, paid unchanged; re-applies itself twice, rolled back
run "r114-trial-sim-0323" "R114-TRIAL-SIM-0323: ALL PASS \(35/35\)" psql -q -f tests/db/r114-trial-sim-0323.sql
# r116 (0324): read-only public_trial_sim_payments(kind, ref) - the client portal / booklet show a trial studio's TEST payments (milestone id, amount, TEST receipt); writes nothing; paid -> {simulation:false}; unknown / revoked / expired -> null; re-applies itself twice, rolled back
run "r116-trial-sim-reads-0324" "R116-TRIAL-SIM-READS-0324: ALL PASS \(12/12\)" psql -q -f tests/db/r116-trial-sim-reads-0324.sql
# r117 (0325): trial terms version trial-2026-11-01 ("nothing is sent to clients": owner re-accepts once, old agreements kept, nobody locked out, paid never asked) + public_trial_simulation_for_proposal(token) -> {simulation} only (null for unknown / unpublished / expired / archived / cancelled / deleted); re-applies itself twice, rolled back
run "r117-trial-terms-proposal-0325" "R117-TRIAL-TERMS-PROPOSAL-0325: ALL PASS \(21/21\)" psql -q -f tests/db/r117-trial-terms-proposal-0325.sql
# r118 (0326): the HQ "Studio owner" card + backfill flags send every e-mail masked; Show = hq_reveal('member', id, 'email') (role check + hq.reveal row); Sales reads + reveals, Viewer / studio admin / anon refused; kept __pre0326 copies; re-applies itself twice, rolled back
run "r118-hq-owner-masked-0326" "R118-HQ-OWNER-MASKED-0326: ALL PASS \(17/17\)" psql -q -f tests/db/r118-hq-owner-masked-0326.sql
# r119 (0327): welcome e-mails live-safe - switch off by default (nothing handed out, stale rows still closed), only rows queued in the last 48 h (>= 2 min old), re-checks (deleted studio / ended trial / not a member / deactivated / second owner welcome), trial + trial_ends_at + safe marker, no double claim; billing_reminder_recheck (send / stale / paid_since / trial_over / gone); service role only, kept __pre0327 has no privilege; re-applies itself twice, rolled back
run "r119-welcome-0327" "R119-WELCOME-0327: ALL PASS \(23/23\)" psql -q -f tests/db/r119-welcome-0327.sql
# r120 (0328): HQ "Activate plan" tells the studio (one admin-only bell row + one plan_active e-mail per plan period, owner + admins only, replay adds nothing, paid studio was_trial false, never blocks the activation); "Extend trial" needs a fresh two-step code (HQ_REAUTH, nothing changed; rename not asked); event_activity marks trial-preview link lines only; kept __pre0328 bodies have no privilege; re-applies itself twice, rolled back
run "r120-hq-notify-0328" "R120-HQ-NOTIFY-0328: ALL PASS \(23/23\)" psql -q -f tests/db/r120-hq-notify-0328.sql
# r121 (0329): an invitation of an ended-trial studio is paused (preview trial_paused + owner + sentence, accept refused, row untouched, e-mail skipped, sign-up not offered, works again once unlocked); trial reminder + retention e-mails to the CURRENT owner after a transfer; client invitations refused in a trial (insert / role switch, no e-mail; staff + paid unchanged); rename + business details need a fresh two-step code; plan_active bell kind (catalog, admin-only, muted separately, old trial_reminder row still dedupes); re-applies itself twice, rolled back
run "r121-trial-edge-0329" "R121-TRIAL-EDGE-0329: ALL PASS \(36/36\)" psql -q -f tests/db/r121-trial-edge-0329.sql
# r122 (0330): HQ code-review fixes - suspend + reactivate of a no-subscription studio never yields an endless trial (payment gate kept), change-by-hand needs a reason / never a trial / active needs a period end, no raw PII in HQ log rows (masked on read for older rows), consent keys refused from HQ, overview / billing write nothing, paid refresh on the studio day, gates before look-ups (owner recovery, rename), member reveal = studio members, 3+ char e-mail search, IP switch kept, payment replay + currency refused, Paid to Helm per currency; old behaviour reproduced via __pre0330; re-applies itself twice, rolled back
run "r122-hq-review-0330" "R122-HQ-REVIEW-0330: ALL PASS \(58/58\)" psql -q -f tests/db/r122-hq-review-0330.sql
# r86 (0308): "Complete your profile" saves for a member of an ended trial studio; the Staff sync is skipped; crew_members stays read-only
run "r86-profile-trial-gate-0308" "R86-PROFILE-TRIAL-0308: ALL PASS \(10/10\)" psql -q -f tests/db/r86-profile-trial-gate-0308.sql
# r92 (0311): crew task lifecycle on the server - accept / reject final, reassign locked once accepted, QC only from pending, audit rows; re-applies itself twice, rolled back (early: later suites re-apply OLDER worker_respond / reassign_task / verify_task layers)
run "r92-task-lifecycle-0311" "R92-TASK-LIFECYCLE-0311: ALL PASS \(28/28\)" psql -q -f tests/db/r92-task-lifecycle-0311.sql
# r96 (0312): the office cancels a crew task with a reason (Staff edit, assigned / accepted / in_progress only), open-shift place freed, cancel columns guarded; re-applies itself twice, rolled back
run "r96-cancel-task-0312" "R96-CANCEL-TASK-0312: ALL PASS \(27/27\)" psql -q -f tests/db/r96-cancel-task-0312.sql
# r97 (0313): layout_rules limits checked by the database (only changed keys; inserts re-check only the R97 keys), custom event types under RLS; rolled back
run "r97-layout-rules-0313" "R97-LAYOUT-RULES-0313: ALL PASS \(24/24\)" psql -q -f tests/db/r97-layout-rules-0313.sql
# r103 (0314): "Complete your profile" saves for the owner of a studio waiting for its first payment; business writes + other people's profiles stay blocked; Staff sync skipped until paid; re-applies itself twice, rolled back
run "r103-profile-payment-0314" "R103-PROFILE-PAYMENT-0314: ALL PASS \(13/13\)" psql -q -f tests/db/r103-profile-payment-gate-0314.sql
# r105 (0315): sign-up "Contact sales" saves a sales request for the account with NO studio (no waiting-for-payment studio); duplicates folded; rolled back
run "r105-signup-sales-0315" "R105-SIGNUP-SALES-0315: ALL PASS \(21/21\)" psql -q -f tests/db/r105-signup-sales-0315.sql
# r108 (0318): a client cannot approve a quote with no price (total 0 / missing) - HL409 friendly message, no consent, code not used up; priced quote approves; public_quote_ready {priced, studio}; re-applies itself twice, rolled back
run "r108-unpriced-approval-0318" "R108-UNPRICED-APPROVAL-0318: ALL PASS \(13/13\)" psql -q -f tests/db/r108-unpriced-approval-0318.sql
# r106 (0316): trial studios cannot save 2D / 3D client pictures; ONE trial e-mail counter (links + approval codes + reminders); "ends today" for trials ending 00:00-00:07 IST; friendly own_trial invite refusal; re-applies itself twice, rolled back (early: later suites re-apply 0120 / 0212 / 0241 bodies)
run "r106-trial-gaps-0316" "R106-TRIAL-GAPS-0316: ALL PASS \(32/32\)" psql -q -f tests/db/r106-trial-gaps-0316.sql
# r112 (0321): a re-priced sent / approved quote keeps a new Q-version (never silent); payment schedule outstanding = closure balance; mismatch flag (template schedules); open payments re-split on re-approval / by Finance edit (audited, paid rows untouched, hand-made schedules left alone); re-applies itself twice, rolled back
run "r112-reprice-money-0321" "R112-REPRICE-MONEY-0321: ALL PASS \(25/25\)" psql -q -f tests/db/r112-reprice-money-0321.sql
run "crew-schedule-0161" "CREW-SCHEDULE-0161: ALL PASS \(14/14\)" psql -q -f tests/db/crew-schedule-0161.sql
run "insights"           "INSIGHTS: ALL PASS \(19/19\)" psql -q -f tests/db/insights.sql
run "r3-sync-reprice"    "R3-SYNC-REPRICE: ALL PASS \(22/22\)" psql -q -f tests/db/r3-sync-reprice.sql
run "comms-automation"   "COMMS-AUTOMATION: ALL PASS \(54/54\)" psql -q -f tests/db/comms-automation.sql
run "country-templates-0092" "COUNTRY-TEMPLATES-0092: ALL PASS \(12/12\)" psql -q -f tests/db/country-templates-0092.sql
run "country-terms-0093"  "COUNTRY-TERMS-0093: ALL PASS \(6/6\)" psql -q -f tests/db/country-terms-0093.sql
run "per-currency-0094" "PER-CURRENCY-0094: ALL PASS \(12/12\)" psql -q -f tests/db/per-currency-0094.sql
run "client-due-0160"  "CLIENT-DUE-0160: ALL PASS \(9/9\)" psql -q -f tests/db/client-due-0160.sql
run "quote-status-0189" "QUOTE-STATUS-0189: ALL PASS \(19/19\)" psql -q -f tests/db/quote-status-0189.sql
run "photo-render-0095" "PHOTO-RENDER-0095: ALL PASS \(21/21\)" psql -q -f tests/db/photo-render-0095.sql
# early: later suites re-apply 0027 / 0052 / 0093 over the 0097 demo gate wrappers
run "trial-demo-0097"   "TRIAL-DEMO-0097: ALL PASS \(51/51\)" psql -q -f tests/db/trial-demo-0097.sql
run "demo-seed-0100"   "DEMO-SEED-0100: ALL PASS \(18/18\)" psql -q -f tests/db/demo-seed-0100.sql
run "uae-demo-0102"    "UAE-DEMO-0102: ALL PASS \(17/17\)" psql -q -f tests/db/uae-demo-0102.sql
run "e2e-usability-0101" "E2E-USABILITY-0101: ALL PASS \(23/23\)" psql -q -f tests/db/e2e-usability-0101.sql
run "r4-sql-fixes"       "R4-SQL-FIXES: ALL PASS \(26/26\)" psql -q -f tests/db/r4-sql-fixes.sql
# first: later suites re-apply older migrations (e.g. rescore2 → 0032) over the entry points
run "audit-run2"         "AUDIT-RUN2: ALL PASS"            bash -c "cd tests/db && psql -q -f audit-run2.sql"
run "d6-money-freeze"    "D6-MONEY-FREEZE: ALL PASS \(49/49\)" bash -c "cd tests/db && psql -q -f d6-money-freeze.sql"
run "matrix-seed-revert" "MATRIX-SEED-REVERT: ALL PASS \(13/13\)" psql -q -f tests/db/matrix-seed-revert.sql
run "mfa-enforce"        "MFA-ENFORCE: ALL PASS"           bash -c "cd tests/db && psql -q -f mfa-enforce.sql"
run "contract-coverage"  "CONTRACT-COVERAGE: 100%"         node tests/db/contract-coverage.mjs
run "pricing-parity"     "14 parity case\(s\) passed, 0 failed" node tests/db/pricing-parity.mjs
run "auth-matrix"        "AUTH-MATRIX: ALL PASS"           psql -q -f tests/db/auth-matrix.sql
run "rpc-authz-matrix"   "RPC-AUTHZ-MATRIX: ALL PASS"      psql -q -f tests/db/rpc-authz-matrix.sql
run "tenant-attack"      "TENANT-ATTACK: ALL PASS"         psql -q -f tests/db/tenant-attack.sql
run "g4-coverage"        "G4-COVERAGE: ALL expected"       psql -q -f tests/db/g4-coverage.sql
run "grants-matrix"      "GRANTS-MATRIX: ALL PASS"         psql -q -f tests/db/grants-matrix.sql
run "token-otp"          "TOKEN-OTP: ALL PASS"             psql -q -f tests/db/token-otp.sql
run "worker-token"       "WORKER-TOKEN: ALL PASS"          psql -q -f tests/db/worker-token.sql
# before rescore2: that suite re-applies 0032, whose anon allowlist predates 0038's link RPCs
run "worker-evidence"    "WORKER-EVIDENCE: ALL PASS \(38/38\)" psql -q -f tests/db/worker-evidence.sql
# before rescore2 too: its 0032 re-apply resets the anon allowlist (public_get_booklet is a 0065 link RPC)
run "client-booklet"     "CLIENT-BOOKLET: ALL PASS \(44/44\)" psql -q -f tests/db/client-booklet.sql
run "booklet-tax"        "BOOKLET-TAX: ALL PASS \(14/14\)" psql -q -f tests/db/booklet-tax.sql
run "country-tax-0089"   "COUNTRY-TAX-0089: ALL PASS \(16/16\)" psql -q -f tests/db/country-tax-0089.sql
run "quote-currency-0091" "QUOTE-CURRENCY-0091: ALL PASS \(6/6\)" psql -q -f tests/db/quote-currency-0091.sql
run "portal-currency-0090" "PORTAL-CURRENCY-0090: ALL PASS \(7/7\)" psql -q -f tests/db/portal-currency-0090.sql
run "booklet-images"     "BOOKLET-IMAGES: ALL PASS \(25/25\)" psql -q -f tests/db/booklet-images.sql
run "r7-polish"          "R7-POLISH: ALL PASS \(18/18\)" psql -q -f tests/db/r7-polish.sql
run "venues"            "VENUES: ALL PASS \(27/27\)" psql -q -f tests/db/venues.sql
run "venue4-0104"       "VENUE4-0104: ALL PASS \(11/11\)" psql -q -f tests/db/venue4-0104.sql
run "studio-templates"  "STUDIO-TEMPLATES: ALL PASS \(26/26\)" psql -q -f tests/db/studio-templates-0096.sql
run "staff-roles-0106"  "STAFF-ROLES-0106: ALL PASS \(20/20\)" psql -q -f tests/db/staff-roles-0106.sql
run "item-specs"         "ITEM-SPECS: ALL PASS \(30/30\)" psql -q -f tests/db/item-specs.sql
run "smart-import"       "SMART-IMPORT: ALL PASS \(30/30\)" psql -q -f tests/db/smart-import.sql
run "item-spec-parity"   "item-spec-parity: 9 parity case\(s\) passed, 0 failed" node tests/db/item-spec-parity.mjs
# right after client-booklet: later suites re-apply 0036/0048/0054/0058 over the 0069 wrappers
run "pkg-flow"           "PKG-FLOW: ALL PASS \(104/104\)" psql -q -f tests/db/pkg-flow.sql
run "pretty-urls"        "PRETTY-URLS: ALL PASS \(35/35\)" psql -q -f tests/db/pretty-urls.sql
run "advisor-hardening"  "ADVISOR-HARDENING: ALL PASS"     psql -q -f tests/db/advisor-hardening.sql
run "storage-policy"     "STORAGE-POLICY: ALL PASS"        psql -q -f tests/db/storage-policy.sql
run "upload-hardening"   "UPLOAD-HARDENING: ALL PASS \(20/20\)" psql -q -f tests/db/upload-hardening.sql
run "db-gates-0049"     "DB-GATES-0049: ALL PASS \(52/52\)" psql -q -f tests/db/db-gates-0049.sql
run "lifecycle-reapproval-0052" "LIFECYCLE-REAPPROVAL-0052: ALL PASS \(49/49\)" psql -q -f tests/db/lifecycle-reapproval-0052.sql
run "event-stages-0198" "EVENT-STAGES-0198: ALL PASS \(63/63\)" psql -q -f tests/db/event-stages-0198.sql
run "password-lockout"   "PASSWORD-LOCKOUT: ALL PASS \(34/34\)" psql -q -f tests/db/password-lockout.sql
run "notification-mutes" "NOTIFICATION-MUTES: ALL PASS \(17/17\)" psql -q -f tests/db/notification-mutes.sql
run "notification-task-ref" "NOTIFICATION-TASK-REF: ALL PASS \(12/12\)" psql -q -f tests/db/notification-task-ref.sql
# before security-alerts / notification-prefs: they re-apply 0054 / 0036 over the 0058 catalog wrappers
run "trial-reminders"    "TRIAL-REMINDERS: ALL PASS \(36/36\)" psql -q -f tests/db/trial-reminders.sql
# before notification-prefs: that suite re-applies 0036 (which resets the 0054 catalog wrapper)
run "security-alerts"    "SECURITY-ALERTS: ALL PASS \(48/48\)" psql -q -f tests/db/security-alerts.sql
run "r21-security-notices-0250" "R21-SECURITY-NOTICES-0250: ALL PASS \(35/35\)" psql -q -f tests/db/r21-security-notices-0250.sql
run "upload-quarantine"  "UPLOAD-QUARANTINE: ALL PASS \(21/21\)" psql -q -f tests/db/upload-quarantine.sql
run "chat-rls"           "CHAT-RLS: ALL PASS"              psql -q -f tests/db/chat-rls.sql
run "studio-links"       "STUDIO-LINKS: ALL PASS"          psql -q -f tests/db/studio-links.sql
run "r23-studio-name-0257" "R23-STUDIO-NAME-0257: ALL PASS \(41/41\)" psql -q -f tests/db/r23-studio-name-0257.sql
run "privilege-escalation" "PRIVILEGE-ESCALATION: ALL PASS"  psql -q -f tests/db/privilege-escalation.sql
run "link-windows"       "LINK-WINDOWS: ALL PASS"          psql -q -f tests/db/link-windows.sql
run "link-autoexpire"    "LINK-AUTOEXPIRE: ALL PASS \(45/45\)" psql -q -f tests/db/link-autoexpire.sql
run "link-expiry-archive" "LINK-EXPIRY-ARCHIVE: ALL PASS \(66/66\)" psql -q -f tests/db/link-expiry-archive.sql
run "injection-guards"   "INJECTION-GUARDS: ALL PASS"      psql -q -f tests/db/injection-guards.sql
run "write-path-lockdown" "WRITE-PATH-LOCKDOWN: ALL PASS"  psql -q -f tests/db/write-path-lockdown.sql
run "business-logic"     "BUSINESS-LOGIC: ALL PASS"        psql -q -f tests/db/business-logic.sql
run "uploads-payments"   "UPLOADS-PAYMENTS: ALL PASS"     psql -q -f tests/db/uploads-payments.sql
run "platform-admin"     "PLATFORM-ADMIN: ALL PASS \(33/33\)" psql -q -f tests/db/platform-admin.sql
run "hq-subscriptions"   "HQ-SUBSCRIPTIONS: ALL PASS \(80/80\)" psql -q -f tests/db/hq-subscriptions.sql
run "hq-mfa-optional"   "HQ-MFA-OPTIONAL: ALL PASS \(17/17\)" psql -q -f tests/db/hq-mfa-optional.sql
run "auth-hardening"     "AUTH-HARDENING: ALL PASS \(41/41\)" psql -q -f tests/db/auth-hardening.sql
run "auth-limits"        "AUTH-LIMITS: ALL PASS \(21/21\)" psql -q -f tests/db/auth-limits.sql
run "payment-matrix"     "PAYMENT-MATRIX: ALL PASS"        psql -q -f tests/db/payment-matrix.sql
run "checkout-overissue" "CHECKOUT-OVERISSUE: ALL PASS"    psql -q -f tests/db/checkout-overissue.sql
run "rescore2-fixes"     "RESCORE2-FIXES: ALL PASS \(33/33\)" psql -q -f tests/db/rescore2-fixes.sql
run "rescore3-fixes"     "RESCORE3-FIXES: ALL PASS \(26/26\)" psql -q -f tests/db/rescore3-fixes.sql
run "display-names"      "DISPLAY-NAMES: ALL PASS \(38/38\)" psql -q -f tests/db/display-names.sql
run "event-groups"       "EVENT-GROUPS: ALL PASS \(37/37\)" psql -q -f tests/db/event-groups.sql
run "event-groups-race"  "EVENT-GROUP-RACE: PASS"          bash tests/db/event-groups-race.sh
run "event-group-people-0194" "EVENT-GROUP-PEOPLE-0194: ALL PASS \(23/23\)" psql -q -f tests/db/event-group-people-0194.sql
run "notification-prefs" "NOTIFICATION-PREFS: ALL PASS \(47/47\)" psql -q -f tests/db/notification-prefs.sql
run "member-profile"     "MEMBER-PROFILE: ALL PASS \(81/81\)" psql -q -f tests/db/member-profile.sql
run "phone-verify"       "PHONE-VERIFY: ALL PASS \(40/40\)" psql -q -f tests/db/phone-verify.sql
run "getting-started"    "GETTING-STARTED: ALL PASS \(40/40\)" psql -q -f tests/db/getting-started.sql
run "studio-avatars"    "STUDIO-AVATARS: ALL PASS \(20/20\)" psql -q -f tests/db/studio-avatars.sql
run "onboarding-checkout" "ONBOARDING-CHECKOUT: ALL PASS \(47/47\)" psql -q -f tests/db/onboarding-checkout.sql
run "welcome-email"      "WELCOME-EMAIL: ALL PASS \(31/31\)" psql -q -f tests/db/welcome-email.sql
run "studio-search"      "STUDIO-SEARCH: ALL PASS \(52/52\)" psql -q -f tests/db/studio-search.sql
run "client-360"         "CLIENT-360: ALL PASS \(48/48\)"  psql -q -f tests/db/client-360.sql
run "saved-views"        "SAVED-VIEWS: ALL PASS \(28/28\)" psql -q -f tests/db/saved-views.sql
run "system-quiet-0164"  "SYSTEM-QUIET-0164: ALL PASS \(18/18\)" psql -q -f tests/db/system-quiet-0164.sql
run "trial-sandbox-0166" "TRIAL-SANDBOX-0166: ALL PASS \(51/51\)" psql -q -f tests/db/trial-sandbox-0166.sql
run "trial-manifest-0167" "TRIAL-MANIFEST-0167: ALL PASS \(51/51\)" psql -q -f tests/db/trial-manifest-0167.sql
run "trial-india-0177"   "TRIAL-INDIA-0177: ALL PASS \(17/17\)" psql -q -f tests/db/trial-india-0177.sql
run "trial-data-0168" "TRIAL-DATA-0168: ALL PASS \(17/17\)" psql -q -f tests/db/trial-data-0168.sql
run "trial-data-0169" "TRIAL-DATA-0169: ALL PASS \(24/24\)" psql -q -f tests/db/trial-data-0169.sql
run "trial-data-0170" "TRIAL-DATA-0170: ALL PASS \(16/16\)" psql -q -f tests/db/trial-data-0170.sql
run "trial-data-0171" "TRIAL-DATA-0171: ALL PASS \(16/16\)" psql -q -f tests/db/trial-data-0171.sql
run "trial-lockdown-0173" "TRIAL-LOCKDOWN-0173: ALL PASS \(34/34\)" psql -q -f tests/db/trial-lockdown-0173.sql
run "trial-seed-0174" "TRIAL-SEED-0174: ALL PASS \(12/12\)" psql -q -f tests/db/trial-seed-0174.sql
run "trial-layout-0175" "TRIAL-LAYOUT-0175: ALL PASS \(6/6\)" psql -q -f tests/db/trial-layout-0175.sql
run "trial-client-flow-0176" "TRIAL-CLIENT-FLOW-0176: ALL PASS \(18/18\)" psql -q -f tests/db/trial-client-flow-0176.sql
run "trial-no-send-0179" "TRIAL-NO-SEND-0179: ALL PASS \(41/41\)" psql -q -f tests/db/trial-no-send-0179.sql
run "trial-signup-0180" "TRIAL-SIGNUP-0180: ALL PASS \(33/33\)" psql -q -f tests/db/trial-signup-0180.sql
run "trial-guards-0181" "TRIAL-GUARDS-0181: ALL PASS \(60/60\)" psql -q -f tests/db/trial-guards-0181.sql
run "trial-prices-0182" "TRIAL-PRICES-0182: ALL PASS \(21/21\)" psql -q -f tests/db/trial-prices-0182.sql
run "trial-expiry-0183" "TRIAL-EXPIRY-0183: ALL PASS \(61/61\)" psql -q -f tests/db/trial-expiry-0183.sql
run "trial-retention-0184" "TRIAL-RETENTION-0184: ALL PASS \(51/51\)" psql -q -f tests/db/trial-retention-0184.sql
run "trial-upgrade-0185" "TRIAL-UPGRADE-0185: ALL PASS \(45/45\)" psql -q -f tests/db/trial-upgrade-0185.sql
run "trial-extension-0186" "TRIAL-EXTENSION-0186: ALL PASS \(55/55\)" psql -q -f tests/db/trial-extension-0186.sql
run "trial-outbound-0187" "TRIAL-OUTBOUND-0187: ALL PASS \(17/17\)" psql -q -f tests/db/trial-outbound-0187.sql
run "trial-clone-0190" "TRIAL-CLONE-0190: ALL PASS \(24/24\)" psql -q -f tests/db/trial-clone-0190.sql
run "release-integration-0201" "RELEASE-INTEGRATION-0201: ALL PASS \(11/11\)" psql -q -f tests/db/release-integration-0201.sql
run "trial-requirements-0202" "TRIAL-REQUIREMENTS-0202: ALL PASS \(17/17\)" psql -q -f tests/db/trial-requirements-0202.sql
run "menu-pkg-0192"    "MENU-PKG-0192: ALL PASS \(41/41\)" psql -q -f tests/db/menu-pkg-0192.sql
run "menu-lock-trial" "MENU-LOCK-TRIAL: ALL PASS \(17/17\)" psql -q -f tests/db/menu-lock-trial.sql
run "invite-share-0195" "INVITE-SHARE-0195: ALL PASS \(40/40\)" psql -q -f tests/db/invite-share-0195.sql
run "booklet-send-0200" "BOOKLET-SEND-0200: ALL PASS \(40/40\)" psql -q -f tests/db/booklet-send-0200.sql
run "budget-plan-0196" "BUDGET-PLAN-0196: ALL PASS \(14/14\)" psql -q -f tests/db/budget-plan-0196.sql
run "budget-single-source-0199" "BUDGET-SINGLE-SOURCE-0199: ALL PASS \(32/32\)" psql -q -f tests/db/budget-single-source-0199.sql
run "capacity-shortage-0197" "CAPACITY-SHORTAGE-0197: ALL PASS \(39/39\)" psql -q -f tests/db/capacity-shortage-0197.sql
run "trial-gates-0203" "TRIAL-GATES-0203: ALL PASS \(46/46\)" psql -q -f tests/db/trial-gates-0203.sql
run "anon-grant-tidy-0204" "ANON-GRANT-TIDY-0204: ALL PASS \(28/28\)" psql -q -f tests/db/anon-grant-tidy-0204.sql
run "invite-accept-0205" "INVITE-ACCEPT-0205: ALL PASS \(40/40\)" psql -q -f tests/db/invite-accept-0205.sql
run "flow-progress-0206" "FLOW-PROGRESS-0206: ALL PASS \(46/46\)" psql -q -f tests/db/flow-progress-0206.sql
run "trial-terms-0207" "TRIAL-TERMS-0207: ALL PASS \(39/39\)" psql -q -f tests/db/trial-terms-0207.sql
run "empty-draft-0208" "EMPTY-DRAFT-0208: ALL PASS \(13/13\)" psql -q -f tests/db/empty-draft-0208.sql
run "signup-invite-0210" "SIGNUP-INVITE-0210: ALL PASS \(39/39\)" psql -q -f tests/db/signup-invite-0210.sql
run "trial-quotes-0211" "TRIAL-QUOTES-0211: ALL PASS \(27/27\)" psql -q -f tests/db/trial-quotes-0211.sql
run "trial-email-0212" "TRIAL-EMAIL-0212: ALL PASS \(46/46\)" psql -q -f tests/db/trial-email-0212.sql
run "start-blank-0220" "START-BLANK-0220: ALL PASS \(48/48\)" psql -q -f tests/db/start-blank-0220.sql
run "trial-dates-0223" "TRIAL-DATES-0223: ALL PASS \(23/23\)" psql -q -f tests/db/trial-dates-0223.sql
run "trial-unify-0236" "TRIAL-UNIFY-0236: ALL PASS \(38/38\)" psql -q -f tests/db/trial-unify-0236.sql
run "trial-seed-0237" "TRIAL-SEED-0237: ALL PASS \(27/27\)" psql -q -f tests/db/trial-seed-0237.sql
# 0238 after every suite that re-applies 0211 / 0173 / 0181 (it re-applies 0236 + 0211 itself, then 0238)
run "trial-quotes-cap-0238" "TRIAL-QUOTES-CAP-0238: ALL PASS \(28/28\)" psql -q -f tests/db/trial-quotes-cap-0238.sql
run "sample-layouts-0213" "SAMPLE-LAYOUTS-0213: ALL PASS \(16/16\)" psql -q -f tests/db/sample-layouts-0213.sql
run "trial-seed-0222" "TRIAL-SEED-0222: ALL PASS \(18/18\)" psql -q -f tests/db/trial-seed-0222.sql
# 0251 re-applies itself twice (existing trial / paid studios are made after the clean install; re-run safe)
run "r21-political-0251" "R21-POLITICAL-0251: ALL PASS \(9/9\)" psql -q -f tests/db/r21-political-0251.sql
# 0239 re-applies itself (the fixture studios are made after the clean install; also proves a re-run is safe)
run "r20-business-0239" "R20-BUSINESS-0239: ALL PASS \(34/34\)" psql -q -f tests/db/r20-business-0239.sql
run "insights-costs-0240" "INSIGHTS-COSTS-0240: ALL PASS \(18/18\)" psql -q -f tests/db/insights-costs-0240.sql
run "r21-target-margin-0242" "R21-TARGET-MARGIN-0242: ALL PASS \(23/23\)" psql -q -f tests/db/r21-target-margin-0242.sql
# 0241 re-applies itself (fixture studios are made after the clean install; also proves a re-run is safe)
run "r21-reminders-0241" "R21-REMINDERS-0241: ALL PASS \(69/69\)" psql -q -f tests/db/r21-reminders-0241.sql
# 0246 re-applies itself (fixture events are made after the clean install; proves a re-run is safe)
run "r21-money-0246" "R21-MONEY-0246: ALL PASS \(32/32\)" psql -q -f tests/db/r21-money-0246.sql
# 0252 re-applies 0246 (proves the old skip) then 0252 twice (re-run safe)
run "r22-money-0252" "R22-MONEY-0252: ALL PASS \(17/17\)" psql -q -f tests/db/r22-money-0252.sql
# 0254 re-applies itself (fixture events are made after the clean install; proves a re-run is safe)
run "r22-closure-0254" "R22-CLOSURE-0254: ALL PASS \(68/68\)" psql -q -f tests/db/r22-closure-0254.sql
# 0256 re-applies itself twice (fixture events are made after the clean install; proves a re-run is safe)
run "r23-vendors-0256" "R23-VENDORS-0256: ALL PASS \(77/77\)" psql -q -f tests/db/r23-vendors-0256.sql
run "r23-payment-schedules-0264" "R23-PAYMENT-SCHEDULES-0264: ALL PASS \(71/71\)" psql -q -f tests/db/r23-payment-schedules-0264.sql
# 0265 re-applies itself twice (re-run safe); after every suite that re-applies 0132 / 0246 / 0252 (it replaces the 0252 ledger body)
run "r23-crew-0265" "R23-CREW-0265: ALL PASS \(61/61\)" psql -q -f tests/db/r23-crew-0265.sql
# 0261 re-applies itself (after 0254, whose bell_feed / event_activity it wraps; proves a re-run is safe)
run "r23-link-views-0261" "R23-LINK-VIEWS-0261: ALL PASS \(62/62\)" psql -q -f tests/db/r23-link-views-0261.sql
# 0266 re-applies itself (after r22-closure, which re-applies 0254 over the bell_feed wrapper)
run "r23-inbox-0266" "R23-INBOX-0266: ALL PASS \(67/67\)" psql -q -f tests/db/r23-inbox-0266.sql
# 0263 re-applies itself (fixture quotes are made after the clean install; proves the backfill re-run adds nothing)
run "r23-state-machine-0263" "R23-STATE-MACHINE-0263: ALL PASS \(48/48\)" psql -q -f tests/db/r23-state-machine-0263.sql
# r24 stock: re-applies itself twice (after r22-closure-0254, which re-applies the 0254 body), rolled back
run "r24-stock-0268" "R24-STOCK-0268: ALL PASS \(47/47\)" psql -q -f tests/db/r24-stock-0268.sql
# 0269 re-applies itself twice (fixture events are made after the clean install; proves a re-run is safe)
run "r24-automation-0269" "R24-AUTOMATION-0269: ALL PASS \(66/66\)" psql -q -f tests/db/r24-automation-0269.sql
# 0244 re-applies itself twice (re-run safe) after every suite that re-applies 0045 / 0183 / 0185
run "r21-trial-paid-0244" "R21-TRIAL-PAID-0244: ALL PASS \(56/56\)" psql -q -f tests/db/r21-trial-paid-0244.sql
# 0271 re-applies itself twice (re-run safe) after 0244 / 0266 (the outbox kind check + claim it extends)
run "r24-contact-0271" "R24-CONTACT-0271: ALL PASS \(54/54\)" psql -q -f tests/db/r24-contact-0271.sql
# r25 HQ: read-only numbers, re-applies itself twice (re-run safe), rolled back
run "r25-hq-metrics-0272" "R25-HQ-METRICS-0272: ALL PASS \(23/23\)" psql -q -f tests/db/r25-hq-metrics-0272.sql
# 0273 re-applies itself (after every suite that re-applies 0056's _checkout_currency), rolled back
run "r25-currency-0273" "R25-CURRENCY-0273: ALL PASS \(35/35\)" psql -q -f tests/db/r25-currency-0273.sql
# 0274 re-applies itself (twice + twice more: re-run with the marker, then a simulated first run), rolled back
run "r25-automations-0274" "R25-AUTOMATIONS-0274: ALL PASS \(30/30\)" psql -q -f tests/db/r25-automations-0274.sql
run "r26-captcha-0276" "R26-CAPTCHA-0276: ALL PASS \(30/30\)" psql -q -f tests/db/r26-captcha-0276.sql
# 0277 re-applies itself (later suites may re-apply 0263 / 0271 bodies), rolled back
run "r27-hq-staff-0277" "R27-HQ-STAFF-0277: ALL PASS \(58/58\)" psql -q -f tests/db/r27-hq-staff-0277.sql
# 0279 re-applies itself twice (re-run safe), after every suite that re-applies 0045 / 0244 / 0273 / 0277, rolled back
run "r29-referrals-0279" "R29-REFERRALS-0279: ALL PASS \(91/91\)" psql -q -f tests/db/r29-referrals-0279.sql
# 0281 re-applies itself (earlier suites re-apply the 0026 / 0069 / 0269 / 0271 bodies), rolled back
run "r31-client-ip-0281" "R31-CLIENT-IP-0281: ALL PASS \(16/16\)" psql -q -f tests/db/r31-client-ip-0281.sql
# 0282 re-applies itself twice (earlier suites re-apply the 0049 / 0126 / 0155 / 0166 / 0264 bodies), rolled back
run "r32-security-0282" "R32-SECURITY-0282: ALL PASS \(51/51\)" psql -q -f tests/db/r32-security-0282.sql
# R32b (review round 2): price decrease after confirmation, change request below paid, close requests + close_owed,
# payments after closing, seats (joining / lapsed subscriptions), admin_create_user refusals counted
run "r32b-round2-0282" "R32B-ROUND2-0282: ALL PASS \(35/35\)" psql -q -f tests/db/r32b-round2-0282.sql
# 0283 re-applies itself twice (earlier suites re-apply the 0184 / 0266 / 0282 bodies), rolled back
run "r33-team-safety-0283" "R33-TEAM-SAFETY-0283: ALL PASS \(87/87\)" psql -q -f tests/db/r33-team-safety-0283.sql
# 0285 re-applies itself twice (re-run safe; later than every suite that re-applies 0264 / 0150 / 0117), rolled back
run "r35-paysafe-0285" "R35-PAYSAFE-0285: ALL PASS \(100/100\)" psql -q -f tests/db/r35-paysafe-0285.sql
# 0291 re-applies itself twice (re-run safe), rolled back
run "r44-two-step-0291" "R44-TWO-STEP-0291: ALL PASS \(22/22\)" psql -q -f tests/db/r44-two-step-0291.sql
# 0284 re-applies itself twice + once more at the end (re-run safe; after rescore2, which resets anon EXECUTE), rolled back
run "r34-invite-0284" "R34-INVITE-0284: ALL PASS \(59/59\)" psql -q -f tests/db/r34-invite-0284.sql
# r47 (0292): my_pending re-issued (prod 500 = statement timeout); re-applies itself twice (earlier suites re-apply 0036), rolled back
run "r47-my-pending-0292" "R47-MY-PENDING-0292: ALL PASS \(24/24\)" psql -q -f tests/db/r47-my-pending-0292.sql
# r52 (0293): dashboard unread = bell badge = inbox per person (row read / Done / snooze / mutes / role rules / 0261 link-view rule) + the catalog read once per layer; re-applies itself twice, rolled back
run "r52-notif-clear-0293" "R52-NOTIF-CLEAR-0293: ALL PASS \(35/35\)" psql -q -f tests/db/r52-notif-clear-0293.sql
# r54 (0295): studio data export owner / admin only, no secret-like keys at any depth, audited, export_org_data closed; re-applies itself twice (earlier suites re-apply 0033 / 0173), rolled back
run "r54-export-lockdown-0295" "R54-EXPORT-LOCKDOWN-0295: ALL PASS \(24/24\)" psql -q -f tests/db/r54-export-lockdown-0295.sql
# r59 (0300): Settings / money / chat audit fixes; re-applies itself twice (after every suite that re-applies 0045 / 0061 / 0157 / 0164 / 0181 / 0256 / 0283 / 0285), rolled back
run "r59-audit-0300" "R59-AUDIT-0300: ALL PASS \(56/56\)" psql -q -f tests/db/r59-audit-0300.sql
# r61 (0302): quote "Valid until" Undo (same checks as Extend, logged, exact date + source back) + link_until; re-applies itself twice (the 0262 suite re-applies 0262 over it), rolled back
run "r61-qv-undo-0302" "R61-QV-UNDO-0302: ALL PASS \(30/30\)" psql -q -f tests/db/r61-quote-validity-undo-0302.sql
# r57 (0298): HQ masking + hq_reveal, partner codes billing.write, mfa reset role-first, referral oracle, credit cap, trusted caller address, sign-up staff check, team list, invitations token columns; re-applies itself twice (earlier suites re-apply 0271 / 0276 / 0279 / 0280), rolled back
run "r57-hq-auth-0298" "R57-HQ-AUTH-0298: ALL PASS \(56/56\)" psql -q -f tests/db/r57-hq-auth-0298.sql
# 0287 re-applies itself twice (re-run safe; after every suite that re-applies 0069 / 0120 / 0181 / 0239 / 0268), rolled back
run "r37-studio-tz-0287" "R37-STUDIO-TZ-0287: ALL PASS \(36/36\)" psql -q -f tests/db/r37-studio-tz-0287.sql
# 0290 re-applies itself twice (re-run safe; after every suite that re-applies 0256 vendor_request_claim), turns the hold on
# (run-all keeps it off for the older suites), checks fixed moments under 6 session zones, rolled back
run "r41-send-window-0290" "R41-SEND-WINDOW-0290: ALL PASS \(37/37\)" psql -q -f tests/db/r41-send-window-0290.sql
# r42 HQ v2: 0278 (hq_log_reveal) + 0280 (public prices, my session, studio credits) re-apply themselves twice, rolled back
run "r42-hq-v2-0278-0280" "R42-HQ-V2: ALL PASS \(38/38\)" psql -q -f tests/db/r42-hq-v2-0278-0280.sql
# 0288 re-applies itself twice + after a 0053 re-run (the hook wrapper goes back on top), rolled back; after r27 (it re-applies 0277)
run "r39-staff-google-0288" "R39-STAFF-GOOGLE-0288: ALL PASS \(49/49\)" psql -q -f tests/db/r39-staff-google-0288.sql
# r55 (0296): no accidental hard deletes (events, versions, invitation sites, crew tasks, vendors, staff, stock, packages; studios
# skipped + logged; TRUNCATE refused); re-applies itself twice, purge mark off, rolled back
run "r55-no-hard-delete-0296" "R55-NO-HARD-DELETE-0296: ALL PASS \(33/33\)" psql -q -f tests/db/r55-no-hard-delete-0296.sql
# r55: the real 0184 trial purge again, with the 0296 guard live and NO purge mark (it deletes with its own helm.trial_purge_org)
run "trial-retention-0184-r55-guard" "TRIAL-RETENTION-0184: ALL PASS \(51/51\)" env PGOPTIONS="$PGOPTIONS -c helm.allow_purge=off" psql -q -f tests/db/trial-retention-0184.sql
# r56 (0297): client links answer an allow-list, no rate rows for random tokens, purge, client_mailer_check; re-applies itself twice
# (earlier suites re-apply 0042 / 0052 / 0090 / 0095 / 0260 / 0262 over these wrappers), rolled back
run "r56-client-links-0297" "R56-CLIENT-LINKS-0297: ALL PASS \(40/40\)" psql -q -f tests/db/r56-client-links-0297.sql
# r58 (0299): staff pay / crew-link tokens / inventory cost columns, crew-link task rules, greeting studio name, crew-link shifts,
# run-sheet person match + crew scope, event-group card + members, inbox event names; re-applies itself 3x (earlier suites
# re-apply 0012 / 0035 / 0132 / 0265 / 0266 bodies), rolled back; last so no later suite re-grants the table columns
run "r58-crew-events-0299" "R58-CREW-EVENTS-0299: ALL PASS \(70/70\)" psql -q -f tests/db/r58-crew-events-0299.sql
# r60 (0301): anon table privileges on 60 studio tables, kept upload-guard copies, layouts_quarantined_count HQ only, forged studio / owner on layouts + saved_views refused; re-creates the prod grants, re-applies itself twice, rolled back
run "r60-db-hardening-0301" "R60-DB-HARDENING-0301: ALL PASS \(49/49\)" psql -q -f tests/db/r60-db-hardening-0301.sql
# r67 (0304): two SECURITY DEFINER functions hardened to an EMPTY search_path (save_quotation_version, password_change_required); behavior proven identical to the kept *__pre0304 copies; re-applies itself twice (re-run safe), rolled back
run "r67-definer-searchpath-0304" "R67-DEFINER-SEARCHPATH-0304: ALL PASS \(11/11\)" psql -q -f tests/db/r67-definer-searchpath-0304.sql
# r82 (0306): referral PILOT list - on for a pilot studio only while the switch is off; non-pilot / partner codes "unknown"; pilot code attaches + shows on the page; 14-day hold kept; *__pre0306 kept; re-applies itself twice, rolled back
run "r82-referral-pilot-0306" "R82-REFERRAL-PILOT-0306: ALL PASS \(14/14\)" psql -q -f tests/db/r82-referral-pilot-0306.sql
# r87 (0309): referral_attach in pilot mode answers "unknown" for a real non-pilot / partner code like a missing code (no oracle); pilot code attaches; switch off/on unchanged; re-applies itself twice, rolled back
run "r87-referral-attach-unknown-0309" "R87-REFERRAL-ATTACH-UNKNOWN-0309: ALL PASS \(8/8\)" psql -q -f tests/db/r87-referral-attach-unknown-0309.sql
# r110 (0320): trial leads made from a quote are not lead slots; billing currency follows the country until the first payment (+ one-time USD -> INR fix); chat_directory sign-up name; re-applies 0236 / 0238 then itself twice, rolled back
run "r110-trial-polish-0320" "R110-TRIAL-POLISH-0320: ALL PASS \(24/24\)" psql -q -f tests/db/r110-trial-polish-0320.sql
# r123a (0332): HQ "Where you're logged in" - only my own sign-ins (another HQ person never sees mine), masked IP + Cloudflare location recorded at most once a minute (never the full IP), device names, paging, sign out one / all other devices (current kept + still works, refresh tokens revoked, signed-out sign-in refused HQ_SESSION_ENDED, no fresh code, HQ log, no e-mail), anon / non-HQ / aal1 refused, team list device + location; runs late (r27 / r42 re-apply 0277 / 0280 bodies), re-applies itself twice, rolled back
run "r123a-hq-devices-0332" "R123A-HQ-DEVICES-0332: ALL PASS \(32/32\)" psql -q -f tests/db/r123a-hq-devices-0332.sql
# r124 (0333): trial follow-up e-mails - no old studio on the first run, offsets + catch-up day, once per kind, stops on plan / suspension / unsubscribe / later end, current owner, deletion off + on, send window, 2-day rule, privileges; re-applies 0329 then itself three times (earlier suites re-apply 0184 / 0329 over it), rolled back
run "r124-trial-followups-0333" "R124-TRIAL-FOLLOWUPS-0333: ALL PASS \(49/49\)" psql -q -f tests/db/r124-trial-followups-0333.sql
# r125 (0334): free trial - no link leaves Helm. The older suites run with the gate off (PGOPTIONS above); this one turns it on: outsider refusal per page (active + ended, 3 kinds of visitor, same answer as a random token), no link can be created (functions + triggers), members-only preview / test approval / simulated payment leave no token, paid studios unchanged, upgrade unlocks; re-applies itself twice, rolled back
run "r125-trial-lockdown-0334" "R125-TRIAL-LOCKDOWN-0334: ALL PASS \(104/104\)" psql -q -f tests/db/r125-trial-lockdown-0334.sql
# r125: a new trial with the gate ON (every older suite runs it off): the sample studio still clones in full, links included (refused like any trial link)
run "trial-clone-0190-r125-gate" "TRIAL-CLONE-0190: ALL PASS \(24/24\)" env PGOPTIONS="$PGOPTIONS -c helm.r125_gate=on" psql -q -f tests/db/trial-clone-0190.sql
run "trial-seed-0174-r125-gate" "TRIAL-SEED-0174: ALL PASS \(12/12\)" env PGOPTIONS="$PGOPTIONS -c helm.r125_gate=on" psql -q -f tests/db/trial-seed-0174.sql
# r126 (0335): HQ walkthrough fixes - one studio count (sample master left out), client logins out of People / search / Show, one trial day, job history says why, activity log names the studio, removed staff out of readiness, gates unchanged; re-applies itself twice, rolled back
run "r126-hq-fixes-0335" "R126-HQ-FIXES-0335: ALL PASS \(39/39\)" psql -q -f tests/db/r126-hq-fixes-0335.sql
# r128 (0336): the open security list - crew limit address, counter purge, contact change cancels an unapproved link, shown-total check, trial preview + snapshot
run "r128-security-fixes-0336" "R128-SECURITY-FIXES-0336: ALL PASS \(43/43\)" psql -q -f tests/db/r128-security-fixes-0336.sql
# r129 (0337): each studio sends from its own WhatsApp number - admin-only connect, check result, template states, member "ready", approval page wa, Disconnect frees the number + removes the token; re-applies itself twice, rolled back
run "r129-studio-whatsapp-0337" "R129-STUDIO-WHATSAPP-0337: ALL PASS \(42/42\)" psql -q -f tests/db/r129-studio-whatsapp-0337.sql
# r130 (0338): WhatsApp task reminders - settings, per-task times, the 12:30 example (10/5/3, done at 12:26), missed times, late x3 + office, hold while waiting, new person / time, studio switch, assigned / open-shift fields, Meta ticks forward only, Live Status summary; re-applies itself twice, rolled back
run "r130-task-reminders-0338" "R130-TASK-REMINDERS-0338: ALL PASS \(40/40\)" psql -q -f tests/db/r130-task-reminders-0338.sql
run "r170-staff-email-0361" "R170-STAFF-EMAIL-0361: ALL PASS \(44/44\)" psql -q -f tests/db/r170-staff-email-0361.sql
# r171 (0362): reminder e-mails at 10 / 5 min / the start time (once each, none for a done task), too-late guard on before-the-start reminder e-mails, Send on WhatsApp (not set up / queued / once per 10 min / vendor / closed / other studio / anon)
run "r171-staff-reminders-0362" "R171-STAFF-REMINDERS-0362: ALL PASS \(25/25\)" psql -q -f tests/db/r171-staff-reminders-0362.sql
# r172 (0363): permanent staff task link (made once, other studio / anon refused, own tasks only, New link stops the old one, deactivated stops) + change notices (office edits collect into one notice per person per event, 5 quiet min / 15 max, worker + system quiet, reassign tells the old person, event date / venue / cancelled, switch off) + claim with the permanent link
run "r172-update-notices-0363" "R172-UPDATE-NOTICES-0363: ALL PASS \(41/41\)" psql -q -f tests/db/r172-update-notices-0363.sql
# r173 (0364): reminders at an exact clock time (saved own studio + Staff edit only; after-start / 24 h / past / no start / 8 max refused; once each; same moment as a minutes-before reminder not twice; missed by 10+ min skipped) + e-mail-only reminders for a task with no phone number (never WhatsApp) + timer wrapped once
run "r173-task-timing-0364" "R173-TASK-TIMING-0364: ALL PASS \(25/25\)" psql -q -f tests/db/r173-task-timing-0364.sql
# r174 (0365): crew_schedule task day in the studio time zone (01:30 India is that India day) + live_events_today (every status counted, late tasks listed, latest activity, own studio only, hours capped) + crew_unavailable_conflicts (work given on a day marked cannot work, own studio, 92-day cap) + anon refused
run "r174-event-day-board-0365" "R174-EVENT-DAY-BOARD-0365: ALL PASS \(19/19\)" psql -q -f tests/db/r174-event-day-board-0365.sql
# r174b (0366): chat online status - member_presence closed to the app (RLS, no grants), anon refused, touch at most once per 2 minutes, presence_list own studio only (never me, never another studio), "Show when I am online" off = hidden
run "r174b-presence-0366" "R174B-PRESENCE-0366: ALL PASS \(15/15\)" psql -q -f tests/db/r174b-presence-0366.sql
# r179 (0367): special tasks get reminders (10 + 5 min before even with no reminder times, never twice with the normal timer; "not started yet" every 5 min up to 6, none once started; not-special tasks unchanged) + the permanent link page gives each event its id + timer / link page wrapped once
run "r179-special-reminders-0367" "R179-SPECIAL-REMINDERS-0367: ALL PASS \(20/20\)" psql -q -f tests/db/r179-special-reminders-0367.sql
# r184 (0368): Event day monitor timeline - event_task_log closed to the app, one row per task change (given out, given to someone else, new time, special, accepted/started/done) and per check-in/out, a failing log write never blocks the change, event_activity own studio office only, merges older step times / check-ins / sent e-mails without doubles
run "r184-event-activity-0368" "R184-EVENT-ACTIVITY-0368: ALL PASS \(23/23\)" psql -q -f tests/db/r184-event-activity-0368.sql
# r186 (0369): special tasks not started climb a ladder - worker + coordinator at the start, + manager at 5 min, + admin / owner at 10 min (studio setting); each person each step once, stops when started, bell only for that step's people, e-mail claim gives the monitor link, event lead counts as coordinator, missed steps never sent late, Settings get / set, free trial = bell only, Activity timeline shows the steps; wraps kept once, re-run safe, rolled back
run "r186-escalation-0369" "R186-ESCALATION-0369: ALL PASS \(41/41\)" psql -q -f tests/db/r186-escalation-0369.sql
# r187 (0370): a day marked cannot work is a request - grandfathered rows approved and untouched, buffer on the server in the studio time zone (today .. +6 refused with the friendly sentence, +7 allowed, studio setting 0..60), pending -> bell + e-mail to admin / manager (never sales, in-app only on a free trial), owner / admin / Staff editors decide (other studio / anon refused), approve keeps the day off / turn down frees it, the staff member sees it on both links until OK got it (time recorded), office grid approves at once inside the buffer, assign warning / range / conflicts carry pending vs approved, claim re-checks; re-applies itself twice, rolled back
run "r187-cantwork-approval-0370" "R187-CANTWORK-APPROVAL-0370: ALL PASS \(39/39\)" psql -q -f tests/db/r187-cantwork-approval-0370.sql
# r189 (0372): Money phase 1 "Lock the money" - frozen P&L at every close (v1, late adjustment v2, re-open + close v3, never edited, never blocks the close, Freeze now), corrections as new rows, Confirm attendance (check-in suggestion, one tap, overtime / half day / allowance only when switched on, pay admin only), client TDS settles the balance + the payment schedule + Form 16A, big-gap / Unplanned flags, cancelled events + GST / TDS by month, safe defaults keep today's numbers, tenant isolation, crew / no-finance refused; re-applies itself twice, rolled back
run "r189-money-lock-0372" "R189-MONEY-LOCK-0372: ALL PASS \(48/48\)" psql -q -f tests/db/r189-money-lock-0372.sql
# r190 (0373): vendor bills finish - TDS off the payout as its own payout row (bill settled, old sums agree, never twice), cash over the limit = warning only, Finance + own studio only, typed advances -> payout rows (added only, never counted twice, advance locked), photo / PDF added later, a bill after close = late adjustment (admins by default, reason, only that bill passes the 0152 guard), pay after close, due reminders (3 days before / on the day / every 3 days overdue, from 9:00, never twice, paid never, bell only for the payers, e-mail rows re-checked at claim, one named payer, vendor reminder off by default), free trial = bell only, settings admin only, due list + GST 150 days + TDS report, trial purge / keep lists; re-applies itself twice, rolled back
run "r190-vendor-bills-0373" "R190-VENDOR-BILLS-0373: ALL PASS \(48/48\)" psql -q -f tests/db/r190-vendor-bills-0373.sql
# r191 (0374): inventory upgrade + multi-day stock - consumables (left over back, the rest used, a normal cost), photo proof (studio setting, new call only), part-return (rest stays out, old call counts it), found / repair as new rows (loss credited, repair cost Finance only), damage decision Finance only (charge = one pending Recover from client, P&L credit once processed), warehouse never sees amounts, settings insert-only + portal flag Finance edit, client portal charges only when on, stock windows + buffer days + overlap list, stock still out from a finished event counts later, old ledger unchanged, other studio nothing, item costs Finance only unless the studio allows stock staff; re-run safe, rolled back
run "r191-inventory-0374" "R191-INVENTORY-0374: ALL PASS \(53/53\)" psql -q -f tests/db/r191-inventory-0374.sql
# r193 (0375): booklet reads answer nothing (null / {} / ok false) for another studio's / a deleted / an unknown event instead of P0002 (HTTP 500); signed out / no quotes view / view-only edit call still 42501; writes still refuse; grants, definer, search_path, markers; helper server-only; re-applies itself twice, rolled back
run "r193-booklet-soft-0375" "R193-BOOKLET-SOFT-0375: ALL PASS \(14/14\)" psql -q -f tests/db/r193-booklet-soft-0375.sql
# r206 (0384): API statement timeouts - event_timesheet answers jsonb-equal to the old body for every event of a seeded studio (1500 staff, 200 events x 50 tasks, shifts, claims, arrivals, multi-day check-ins), same refusals (signed out / no staff view / another studio), under half the page reads of the old body, inside a runtime budget; the five new indexes fit their queries (Recent activity of a small studio next to a busy one); runsheet_group_status unchanged and cheap; re-applies itself twice, rolled back
run "r206-api-timeouts-0384" "R206-API-TIMEOUTS-0384: ALL PASS \(21/21\)" psql -q -f tests/db/r206-api-timeouts-0384.sql
# r208 (0385): Assign & send tasks - before / after per default role on a pre-0385 studio (nobody loses the task gate, only the Supervisor gains it, one row per studio, second run writes nothing), supervisor assigns / reassigns / times / special / reminders / cancel / e-mail / WhatsApp / links, still refused for open shifts, days off, new links, availability, crew + task rows (RLS unchanged), money and another studio; the switch decides once saved, needs Staff - Can see, never crew; matrix saves it with an audit row; new-studio template; patched bodies + grants; re-applies itself twice, rolled back
run "r208-task-assign-0385" "R208-TASK-ASSIGN-0385: ALL PASS \(37/37\)" psql -q -f tests/db/r208-task-assign-0385.sql
# r197 (0376): one-glance event money header - Finance view only (anon / no-finance refused, other studio / unknown event null), reading writes nothing, numbers = the ledger + _vb_event_pnl, cash (quoted / received / balance), target not set = 25 %, studio target + amber band move the light, categories + big-gap flag + 2 reasons, per-person crew pay admin-only, Needs attention max 3 red first, closed = frozen v1 (a later rate change is a live note), margin_band money rule (range, audit, Settings edit), kept 0372 bodies server only, target default 25; re-applies itself twice, rolled back
run "r197-money-header-0376" "R197-MONEY-HEADER-0376: ALL PASS \(22/22\)" psql -q -f tests/db/r197-money-header-0376.sql
# r198 (0377): cash in & out + who owes what - Finance view only (anon / no-finance refused, other studio / unknown event null), reading writes nothing, came in = the header's Received, the payment plan capped at the balance + overdue + next instalment, payouts / open bills by due date / part paid / vendor TDS not cash, claims paid / approved / waiting, crew wages (per person admin-only, manager one total), totals = entries, running cash left, cash left = profit + GST to pay + stock lost - client TDS + vendor TDS + the rest exactly, client TDS + refunds, closed + frozen keeps the frozen crew lines; re-applies itself twice, rolled back
run "r198-money-cash-0377" "R198-MONEY-CASH-0377: ALL PASS \(19/19\)" psql -q -f tests/db/r198-money-cash-0377.sql
# r199 (0378): Users & invites account status - admin / Users edit only (anon, no Users edit, Users view only refused), own studio only (A never sees B), last sign-in / never / invitation login without a password / temporary password, deactivated + date, joined via an invitation + who invited, open invites newest per e-mail, expired flagged, revoked / accepted / already-a-member left out, e-mail sent + status, no secrets, reading writes nothing; question 6: a deactivated staff record re-added with the same e-mail + phone is taken (no unique rule), the phone of a linked account refused 23505 even when deactivated; re-applies itself twice, rolled back
run "r199-team-status-0378" "R199-TEAM-STATUS-0378: ALL PASS \(21/21\)" psql -q -f tests/db/r199-team-status-0378.sql
# r202 (0379): Users & invites sign-in help - Send sign-in link (admin / Users edit, own studio, not yourself, not deactivated, once per 10 min per person, a failed send lifts the wait only for the caller, activity log) + New temporary password (admins only, a never-signed-in Add user login of this studio, the login takes the new one and the old stops working, must still be changed, once per 10 min, no take-over after a first sign-in, other studio refused, password never in the log), account status + signin_link_at + can_new_temp (0378 keys kept), log table closed + emptied by the free-trial purge, nothing deleted; re-applies itself twice, rolled back
run "r202-signin-help-0379" "R202-SIGNIN-HELP-0379: ALL PASS \(22/22\)" psql -q -f tests/db/r202-signin-help-0379.sql
# r203 (0381): HQ-only TEST STUDIO switch for the r35 two-step rule - off (no row / false) -> inviting an Admin without two-step refused R35_SETUP_2STEP; on for studio A -> skipped for A only (B still refused), a flagged account still refused; studio admins / anon cannot read or set it (table, guard trigger, HQ call, helper); HQ Owner switches it off through hq_set_test_studio (note, HQ audit row); every change logged, log append-only; my_test_studio() for the banner; re-applies itself twice, rolled back
run "r203-test-studio-0381" "R203-TEST-STUDIO-0381: ALL PASS \(27/27\)" psql -q -f tests/db/r203-test-studio-0381.sql
# r205 (0383): teammate sign-in notices - a real sign-in (new session + last_sign_in_at) -> one bell row for the owner + admins only (never the person, never studio B), "Name (Role) signed in [for the first time] - h:mm AM - Browser on System" in the studio clock, audit auth.sign_in; token refresh ignored; 10-minute rule; first of the studio day (default) / every / off; only roles (crew off by default); HQ / helm.events / deactivated / sample studio never; invited person joining = first time; a broken notice never blocks the sign-in; fallback ping no-op while the trigger is on; settings admin-only + validated + audited; RLS; catalog type; grants; rolled back
run "r205-signin-notice-0383" "R205-SIGNIN-NOTICE-0383: ALL PASS \(39/39\)" psql -q -f tests/db/r205-signin-notice-0383.sql
# r210 (0386): a role change reaches every copy of the role in the same transaction - prod report reproduced with 0386 off (profiles.role = manager but the old "Admin" invitation still open + saying Admin, staff record + login details still Admin), then: that studio's open invitations for the e-mail closed (accepted by them, activity log, any letter case / spaces), staff record + login details follow (a job title never touched), another studio's invitation untouched, the old invitation link answers "already" without making them Admin, a 24-hour admin change applies the same way, a moved login unlinked from the old studio's staff record (row kept); one login = one studio (Add user refuses an address of another studio in any case / spaces); re-applies 0386 twice, rolled back
run "r210-role-sync-0386" "R210-ROLE-SYNC-0386: ALL PASS \(16/16\)" psql -q -f tests/db/r210-role-sync-0386.sql
# r212 (0387): event money reads fast - header + cash view build the cost ledger once (was twice), the ledger asks its category helper once per row; on 40 seeded busy events (open, frozen, legacy, a studio that does not freeze) every header / cash / business_pnl answer (admin, Finance manager, other studio) and every ledger + P&L is byte-identical to the old chain swapped back in; ledger calls per header 2 -> 1; access, definer, search_path, grants unchanged, kept __pre0387 bodies server only, nothing written; re-applies itself twice, rolled back
run "r212-money-speed-0387" "R212-MONEY-SPEED-0387: ALL PASS \(12/12\)" psql -q -f tests/db/r212-money-speed-0387.sql
# r213 (0388): bell / badge / pending speed - every answer identical before / after (17 people of three studios x bell 10 / 100 / default, my_pending, inbox x4, _r23_visible, _r23_rows, _r23_counts; the kept __pre0388 bodies put back = the old answers), no other studio's rows, notify-list kinds only for the people on them, money / price / closure rules, back-from-snooze / Done / muted rows exercised, definer / search_path / grants / markers, tripwire (_r23_visible still built on _r388_vis), 0383 re-run then 0388 re-run restores the 0388 body; re-applies itself, rolled back
run "r213-bell-speed-0388" "R213-BELL-SPEED-0388: ALL PASS \(14/14\)" psql -q -f tests/db/r213-bell-speed-0388.sql
# r217 (0389): page_bootstrap() = the old separate startup calls for every role (admin, manager, planner, coordinator, supervisor, operations, quality, designer, sales, crew, worker, client) in both studios, a planner with custom switches, another studio never gets this studio's rows / settings, deactivated member + must-change-password = the old calls, anon refused, a user-less token refused, read-only (no transaction id), definer + empty search_path, re-applying 0389 twice changes no other function; rolled back
run "r217-page-bootstrap-0389" "R217-PAGE-BOOTSTRAP-0389: ALL PASS \(34/34\)" psql -q -f tests/db/r217-page-bootstrap-0389.sql
# audit D (0393): Leads / Quotes newest-first list indexes - a small studio next to 200 busy ones: the old ordered path walks every studio (10,000+ rows dropped), the new index reads the page only; same ids in the same order on every path; isolation kept; rolled back
run "audit-d-list-indexes-0393" "AUDIT-D-LIST-INDEXES-0393: ALL PASS \(11/11\)" psql -q -f tests/db/audit-d-list-indexes-0393.sql
# r136 (0340): a lead Helm creates / updates by itself from a saved quote is marked in the audit log (_via quote_sync + quote id, person stays the actor), marker gone after the sync, 0199 sync unchanged, maintenance tag kept; re-applies itself, no audit row changed, rolled back
run "r136-audit-via-0340" "R136-AUDIT-VIA-0340: ALL PASS \(18/18\)" psql -q -f tests/db/r136-audit-via-0340.sql
# r139 (0341): per-network limits on the approval link (240), client portal (240) and invitation (600) per 10 minutes - same answers as before, call N+1 from one network refused with a clean 22023 sentence, other networks / no address / read-only calls never blocked, kept __pre0341 copies with no app privilege, crew links untouched (0154), _tl173_trial_locked closed to anon; re-applies itself twice, rolled back
run "r139-token-limits-0341" "R139-TOKEN-LIMITS-0341: ALL PASS \(25/25\)" psql -q -f tests/db/r139-token-limits-0341.sql
# r143 (0342): a failed send waits 1/2/4/8/16/30/60 min before the next try (claim skips it meanwhile, send window still holds it), 8 tries on every message queue (package codes 5), expiry + 10 min lease unchanged, task / run-sheet / delivery reminders + codes unchanged; WhatsApp STOP / START newest wins, replay ignored, old 3-argument call works; re-applies itself twice, rolled back
run "r143-outbox-backoff-0342" "R143-OUTBOX-BACKOFF-0342: ALL PASS \(55/55\)" psql -q -f tests/db/r143-outbox-backoff-0342.sql
# r148 (0343): RLS speed-up - per-query helpers (has_area / current_org_id / auth.uid / is_admin ...) in 265 policies written as (select ...); same rows + same UPDATE / DELETE / INSERT outcome + same per-row answer pre vs 0343 for admin / manager / sales / coordinator / crew / client / outsider / other studio / anon, nothing left bare, InitPlan in EXPLAIN, faster; re-applies itself (pre -> 0343, second run no change, drift left alone), rolled back
run "r148-rls-initplan-0343" "R148-RLS-INITPLAN-0343: ALL PASS \(21/21\)" psql -q -f tests/db/r148-rls-initplan-0343.sql
# r149 (0344): 34 missing indexes (row-security org_id tables, quote -> lead sync, Live Status, every-minute task reminders, outboxes, booking links) all there + valid + used by the planner; comms_outbox_unsub back with the 0165 body, service role only, ok / opted_out / token as comms-dispatch reads them; a prod-like database without it is fixed by 0344 alone; re-applies itself 3x (no index, function or row count changed), rolled back
run "r149-indexes-0344" "R149-INDEXES-0344: ALL PASS \(20/20\)" psql -q -f tests/db/r149-indexes-0344.sql
# r153 (0345): prod catch-up - a production-shaped database (PROD-DIAG-1111 gaps rebuilt in the test transaction) brought in line with canonical by 0345 applied twice: same triggers / bodies / grants as canonical, exactly one pricing trigger, nothing duplicated, kept __pre0345 bodies without privilege; overpayment / approval link end date / code limit / plan-save area check / return_reservation behaviour; duplicate inventory names -> index skipped, rows untouched; no-op on canonical; rolled back
run "r153-prod-catchup-0345" "R153-PROD-CATCHUP-0345: ALL PASS \(19/19\)" psql -q -f tests/db/r153-prod-catchup-0345.sql
# r154c (0350): Continue quote list - every open quote of mine until Confirmed (building / quotation saved / locked / sent), not only the newest; approved / paid / cancelled / confirmed / shelved / sample data out; Hide hides only (quote untouched); other studio sees nothing; view-only = can_edit false; 0206 list unchanged; rolled back
run "r154c-open-quotes-0350" "R154C-OPEN-QUOTES-0350: ALL PASS \(21/21\)" psql -q -f tests/db/r154c-open-quotes-0350.sql
# r161 (0356): Continue quotes newest activity first - the newest of the last save, anyone last flow step and my last step, ties by created time; a teammate step moves a quote up in MY list; the 0350 body kept, nobody may run it; my_unfinished_quotes untouched
run "r161-open-quotes-order-0356" "R161-OPEN-QUOTES-ORDER-0356: ALL PASS \(14/14\)" psql -q -f tests/db/r161-open-quotes-order-0356.sql
# r163 (0357): bell / inbox / pending - the notification type once per (kind, channel) pair; new _r23_visible + bell_feed__pre0042 answer row for row what the kept bodies answer (admin, sales, mutes, odd kinds), faster; my_open_quotes answers exactly as the 0356 body with the step count only where needed; kept bodies without privilege; re-applies itself, rolled back
run "r163-bell-type-once-0357" "R163-BELL-TYPE-ONCE-0357: ALL PASS \(16/16\)" psql -q -f tests/db/r163-bell-type-once-0357.sql
# r163 (0358): notification_catalog = the 0354 list built once per request (prefs pages same answer, faster); _r23_tz = the 0266 answer for 11 kinds of zone + missing studio, faster; kept bodies + names copy private; re-applies itself, rolled back
run "r163-catalog-tz-0358" "R163-CATALOG-TZ-0358: ALL PASS \(9/9\)" psql -q -f tests/db/r163-catalog-tz-0358.sql
# r154 (0346): studio Settings save refused with 42501 "permission denied for function _r23_slug_skeleton" (prod 12 Nov) - reproduced with the 0257 grants (row not updatable in place -> look-alike index entry); after 0346 the saves go through, other studio / anon still change nothing, link lock holds, helper body untouched, anon + PUBLIC still without EXECUTE, no public index on a function signed-in users cannot run; re-applies itself twice, rolled back
run "r154-slug-skeleton-0346" "R154-SLUG-SKELETON-0346: ALL PASS \(16/16\)" psql -q -f tests/db/r154-slug-skeleton-0346.sql
# r154h (0353): WhatsApp IDs kept without the token - the old body refused them (typed IDs lost), now the studio admin saves + reads them back (token_saved yes / no, never the token); members / other studio / anon refused; bad IDs + one number per studio; with a token as before; same IDs keep connected, new IDs need the check, paused stays paused; after Disconnect; re-applies itself twice, rolled back
run "r154h-wa-details-0353" "R154H-WA-DETAILS-0353: ALL PASS \(35/35\)" psql -q -f tests/db/r154h-wa-details-0353.sql
# r154e (0351): Suggestion box v2 - admin / sales / crew send (server records the studio), own list + studio-shared rows only (never who), +1 kept (never deleted), another studio sees nothing, anon refused, 20 a day per person on every route, HQ list masked + Planned / Not now + reply (audited), sender reads + marks the reply; re-applies itself, rolled back
run "r154e-suggestion-box-0351" "R154E-SUGGESTION-BOX-0351: ALL PASS \(50/50\)" psql -q -f tests/db/r154e-suggestion-box-0351.sql
# r154f (0352): sign-up staff check + sign-in Google-only hint - same answers as the kept bodies, 20 asks per 10 minutes per network and per address then false (fail closed, the answer the pages treat as no), another network / address unaffected, no address = one shared bucket, counter that cannot be written = false, address stored only as a hash, kept __pre0352 copies with no app privilege, anon + signed-in can still call; re-applies itself twice, rolled back
run "r154f-email-probe-0352" "R154F-EMAIL-PROBE-0352: ALL PASS \(21/21\)" psql -q -f tests/db/r154f-email-probe-0352.sql
# r156 (0354): WhatsApp templates in the background - idempotent enqueue, claim within the hourly Meta budget (leased rows never twice), retry with a growing wait / 8 tries / clean Meta error (no link, no token) / rate-limit pause, sync (category change, older templates), ONE bell notice per round (admins only), Fix and resubmit (admin, own studio, rejected / failed only), row security (admins read own rows, nobody writes), health notice once per set, sender variant, cron kick without secrets; re-applies itself twice, rolled back
run "r156-wa-template-jobs-0354" "R156-WA-TEMPLATE-JOBS-0354: ALL PASS \(48/48\)" psql -q -f tests/db/r156-wa-template-jobs-0354.sql
# audit E (0394): menu packages write to the Audit log through the shared tg_audit trigger - add / price change / no-change save / other studio sees nothing / re-apply; rolled back
run "e-menu-audit-0394" "E-MENU-AUDIT-0394: ALL PASS \(10/10\)" psql -q -f tests/db/e-menu-audit-0394.sql
# r226 (0396): event day plan - Venue opens / Ready by, Day-before ticks (who + when, untick kept), task durations + the backward schedule (buffer through "needs first", a loop never hangs), learned durations, alert settings (Controls edit), the 5-minute bell job (starts in 1 hour + latest-start red alerts, once, only the people named, switch off = nothing), Remind -> Bell (login only, once per 5 min), other studio / no Staff access refused, re-apply keeps everything; rolled back
run "r226-event-day-plan-0396" "R226-EVENT-DAY-PLAN-0396: ALL PASS \(32/32\)" psql -q -f tests/db/r226-event-day-plan-0396.sql
# r227 (0397): the event-day plan lock - lock only once confirmed, lock = Quotes edit / Assign & send, unlock = Quotes edit + a reason; a locked event refuses layout versions / hall size / task plan / run-sheet / Venue opens + Ready by at the database and still allows task status, reassigning, notes, reminders, Day-before ticks, issues, stage moves and an open-shift claim; lock + unlock recorded (who, when, why) in the activity trail; automatic lock (Event Day stage, the studio clock, never cancelled; an early unlock stops counting on the day); other studio / anon refused; the floor plan answer has no money; re-apply keeps everything; rolled back
run "r227-plan-lock-0397" "R227-PLAN-LOCK-0397: ALL PASS \(36/36\)" psql -q -f tests/db/r227-plan-lock-0397.sql
# r229 (0398): retired roles - Event coordinator / Designer / Crew refused for NEW assignment (invite, Add user, role change, any signed-in write), other roles work, existing holders unaffected, an invite sent before 0398 honoured, database / service role / HQ unaffected, open coordinator / designer invites cancelled with a copy, no new role_access rows for them, role lists without them; guard ON here (off for the older suites via PGOPTIONS); rolled back
run "r229-retire-roles-0398" "R229-RETIRE-ROLES-0398: ALL PASS \(22/22\)" psql -q -f tests/db/r229-retire-roles-0398.sql
# r229: the owner-run DELETE-0398-RETIRED-ROLE-USERS.sql, both steps, without the harness switches (like the SQL editor): lists exactly the coordinator + designer, stops without / with a wrong number, deletes only them with copies, history kept (pointers emptied), admin / planner / crew survive, role_access of the two roles removed. NOT rolled back - runs last
run "r229-delete-retired-users-0398" "R229-DELETE-0398: PASS" bash tests/db/r229-delete-retired-users-0398.sh
# r230 (0399): one supervisor per event + department - assign / same person again (nothing new) / replace / clear (row kept), history + Audit log, ONE bell notice per new supervisor (only they see it), refused without "Assign & send tasks", wrong person / department refused, another studio blocked, the 0396 latest-start + 0369 escalation bell rows of that department's tasks also reach the supervisor (never doubled, office reminders untouched), re-apply keeps everything; rolled back
run "r230-dept-supervisors-0399" "R230-DEPT-SUPERVISORS-0399: ALL PASS \(25/25\)" psql -q -f tests/db/r230-dept-supervisors-0399.sql
# r236 (0402): ops health - mailer cron jobs in code (missing secret = not created + why, a hand-made job never changed, another job calling the function blocks a second, kick reads the Vault secret and FAILS without it, adopt by hand only, re-apply changes no job), heartbeat (counts only), send ledger (a sent-but-unmarked message is never sent twice; notes closed, not deleted), growing wait + 8 tries on the 7 staff / reminder queues (off switch keeps the old 5 / no wait), ops_health (HQ only; 18 queues; stale / missing / paused jobs; 401 red; dormant amber; heartbeat; read-only); rolled back
run "r236-ops-health-0402" "R236-OPS-HEALTH-0402: ALL PASS \(49/49\)" psql -q -f tests/db/r236-ops-health-0402.sql
# r236: APPLY-0402 the way the owner pastes it (one transaction, lock_timeout 5s) on the migrated DB - every check row ok, nothing created twice
run "r236-apply-0402" "APPLY-0402: ALL OK" bash -c 'out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0402.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t\|")"; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f\|"; then echo "$out" | grep -E "\|f\|"; else [ "$n" -ge 15 ] && echo "APPLY-0402: ALL OK ($n)"; fi'
# r239 (0404): money safety - applied twice (no row rewritten, no existing reader changed), Void = the delete's effect on every total (P&L, ledger, close gate) with the row kept + who / when / why, voided rows frozen, signed-in hard delete refused (guard ON here), void rules = the old delete rules, roles + studios, one form = one row (request keys), Undo paid = a minus receipt linked to the original (totals back to before, one reversal, refunds never above what is left paid, admin only when closed / frozen, 0110 cap holds), credit on account (ledger never over the invoice, the extra is not revenue, apply / split / refund / replay), Freeze now (figures unchanged, the closed-event lock, payments still go in, admin + reason, logged), keyed corrections + TDS, grants; rolled back
run "r239-money-safety-0404" "R239-MONEY-SAFETY-0404: ALL PASS \(60/60\)" psql -q -f tests/db/r239-money-safety-0404.sql
# r239: APPLY-0404 the way the owner pastes it (one transaction, lock_timeout 5s), TWICE, on the migrated DB - every check row ok both times
run "r239-apply-0404" "APPLY-0404: ALL OK" bash -c 'for i in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0404.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$" || [ "$n" -ne 12 ]; then echo "$out" | grep -E "\|f$"; exit 1; fi; done; echo "APPLY-0404: ALL OK ($n, pasted twice)"'
# r239: the REAL production order - every migration up to 0400, then APPLY-0402, APPLY-0403, APPLY-0401 pasted (0401 last), then APPLY-0404 pasted twice: every check row ok both times, the second paste changes nothing, 0401 untouched, and the 0404 suite passes there (own database, dropped)
run "r239-order-prod-0404" "R239-ORDER-PROD-0404: PASS" bash tests/db/r239-order-prod-0404.sh
run "concurrency-overpay" "REJECTED .*overlap proven"      bash tests/db/concurrency-overpay.sh
run "concurrency-otp"    "OTP-CONCURRENCY: PASS"           bash tests/db/concurrency-otp.sh
# r238 (0403): "I am 18 or older" recorded per person (signed-in only, server time + Terms version, first answer kept, table closed to the app) + no e-mail without an ending for a NEW login / e-mail change / pending change / invitation / staff e-mail (plain message, 22023 email_no_tld), old rows never blocked (status, sign-in fields, other columns, same e-mail), unusual endings pass; applied twice, rolled back
run "r238-signup-safety-0403" "R238-SIGNUP-SAFETY-0403: ALL PASS \(23/23\)" psql -q -f tests/db/r238-signup-safety-0403.sql
# r238: APPLY-0403 the way the owner pastes it (one transaction, lock_timeout 5s) on the migrated DB - every check row ok
run "r238-apply-0403" "APPLY-0403: ALL OK" bash -c 'out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0403.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t\|")"; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f\|"; then echo "$out" | grep -E "\|f\|"; else [ "$n" -ge 8 ] && echo "APPLY-0403: ALL OK ($n)"; fi'
# r240 (0405): Insights overview - signed in + Insights area + own studio only, Leads / Quotes / Finance parts hidden without their area, previous period of the same shape, funnel / source / month counts, next 30 days with task load, packages, cancellation reasons, overdue = the dashboard overdue list row for row (every row counted, ageing), payment timing, read-only, applied twice; rolled back
run "r240-insights-overview-0405" "R240-INSIGHTS-0405: ALL PASS \(20/20\)" psql -q -f tests/db/r240-insights-overview-0405.sql
# r240: APPLY-0405 the way the owner pastes it (one transaction, lock_timeout 5s) on the migrated DB - every check row ok
run "r240-apply-0405" "APPLY-0405: ALL OK" bash -c 'out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0405.sql 2>&1)" || { echo "$out" | tail -3; exit 1; }; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t\|")"; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f\|"; then echo "$out" | grep -E "\|f\|"; else [ "$n" -ge 5 ] && echo "APPLY-0405: ALL OK ($n)"; fi'
# r242 (0409-0412, fix plan Phase 5): cron stagger (only jobs exactly as the migration made them move, schedule only; hand-changed / owner / mailer jobs untouched; same interval; undo), package-code wake (never blocks the insert, one call per 20 s, switch / test switch off), ledger lanes for the other mailers, Helm-wide render cap (kill switch, studio day, Helm day / month / cost, plain message + hint, HQ bell at 80 %), HQ switches (HQ only, never a secret value / job text), schema version (signed-in, numbers only); applied twice, rolled back
run "r242-p5-jobs-0409-0412" "R242-P5-JOBS-0409-0412: ALL PASS \(48/48\)" psql -q -f tests/db/r242-p5-jobs-0409-0412.sql
# r242: APPLY-0409 .. APPLY-0412 the way the owner pastes them (one transaction each, lock_timeout 5s), twice, on the migrated DB - every check row ok
run "r242-apply-0409-0412" "APPLY-0409-0412: ALL OK" bash -c 'for k in 1 2; do for f in 0409 0410 0411 0412; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-$f.sql 2>&1)" || { echo "$f: $(echo "$out" | tail -3)"; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f\|"; then echo "$f:"; echo "$out" | grep -E "\|f\|"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t\|")"; [ "$n" -ge 4 ] || { echo "$f: only $n check rows"; exit 1; }; done; done; echo "APPLY-0409-0412: ALL OK (twice)"'
# r242: the REAL order on staging / production (everything up to 0403 in + a production-like job list, then APPLY-0409..0412 pasted twice; APPLY-0402 re-run then APPLY-0410 again): own DB, every check row true, hand-made jobs byte-for-byte the same, 0402 / 0403 objects unchanged
run "r242-p5-order" "R242-P5-ORDER: PASS" bash tests/db/r242-p5-order.sh
# r245 (0413-0415, fix plan Phase 6 "Account and team safety"): ACC-05 login delete guard on auth.users (dashboard role + SQL editor refused for a used studio-member login; owner flag for THIS login / on, trial purge of that studio, 0296 purge mark, DELETE-0398 order, never-used invitation / no-studio logins pass; a bug fails open), ACC-03 / ACC-04 HQ account checks (People access only, unconfirmed > N days, same phone / same name + similar e-mail, masked, changes nothing), ACC-18 / ACC-24 HQ promote + deactivate (HQ Owner + aal2 + reason, client / deactivated / owner / last admin refused, the 0283 path, never deletes, 5 a day); applied twice, rolled back
run "r245-p6-account-safety-0413-0415" "R245-P6-ACCOUNT-SAFETY-0413-0415: ALL PASS \(40/40\)" psql -q -f tests/db/r245-p6-account-safety-0413-0415.sql
# r245: APPLY-0413 .. APPLY-0415 the way the owner pastes them (one transaction each, lock_timeout 5s), twice, on the migrated DB - every check row ok
run "r245-apply-0413-0415" "APPLY-0413-0415: ALL OK" bash -c 'for k in 1 2; do for f in 0413 0414 0415; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-$f.sql 2>&1)" || { echo "$f: $(echo "$out" | tail -3)"; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f\|"; then echo "$f:"; echo "$out" | grep -E "\|f\|"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t\|")"; [ "$n" -eq 4 ] || { echo "$f: only $n check rows"; exit 1; }; done; done; echo "APPLY-0413-0415: ALL OK (twice)"'
# r245: the REAL staging / production order with Phase 9 ON HOLD (owner, 20 Nov): every MANIFEST entry except 0413-0415 and 0423-0425, then APPLY-0413 .. APPLY-0415 pasted twice (no harness switches) - every check row true, prod checker: 0413-0415 present and only 0423-0425 not, the guard refuses a member-login delete
run "r245-apply-order-0413" "R245-APPLY-ORDER-0413: PASS" bash tests/db/r245-apply-order-0413.sh
# r246 (0423-0425, fix plan Phase 9): pricing differential per country (IN / AE / US corpus with 0423 on and off: India byte-identical, D8 bodies + answers unchanged, a NEW subtotal-only quote with no rate = UAE 5 / US 0 / studio override, an already-priced quote never re-priced, the quote's own taxCountry wins), multi-day events (event_end_date rules, the last day follows the first day, ledger: one-day = kept body byte for byte, multi-day planned crew wage x days), NOT VALID text limits (long refused, at-limit saved, an old longer row stays + saves, its column skipped + reported), stored quotes unchanged by a re-run; rolled back
run "r246-p9-data-model-0423-0425" "R246-P9-DATA-0423-0425: ALL PASS \(32/32\)" psql -q -f tests/db/r246-p9-data-model-0423-0425.sql
# r246: APPLY-0423 .. APPLY-0425 the way the owner pastes them (one transaction each, lock_timeout 5s), twice, on the migrated DB - every check row ok, stored quotes byte-identical before / after
run "r246-apply-0423-0425" "APPLY-0423-0425: ALL OK" bash -c 'q0="$(psql -X -q -A -t -c "select md5(coalesce(string_agg(to_jsonb(q)::text, chr(124) order by q.id), chr(45))) from public.quotes q")"; for k in 1 2; do for f in 0423 0424 0425; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-$f.sql 2>&1)" || { echo "$f: $(echo "$out" | tail -3)"; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f\|"; then echo "$f:"; echo "$out" | grep -E "\|f\|"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t\|")"; [ "$n" -ge 3 ] || { echo "$f: only $n check rows"; exit 1; }; done; done; q1="$(psql -X -q -A -t -c "select md5(coalesce(string_agg(to_jsonb(q)::text, chr(124) order by q.id), chr(45))) from public.quotes q")"; [ "$q0" = "$q1" ] || { echo "stored quotes changed"; exit 1; }; echo "APPLY-0423-0425: ALL OK (twice, quotes unchanged)"'
# r247 (0427-0429, fix plan Phase 10): layout live signals (one small row per event + kind, no layout data, own studio only, read-only for the app, quote_versions kept), 10 MB NOT VALID size cap, stock-photo upload rate (100 / 10 min) + the name guard knows the stock key, storage meter (own studio, numbers only) + one bell at 80 % a week, upload trigger at most hourly, report timing budgets (3-month pieces, the year, pieces = one call); applied twice, rolled back
run "r247-p10-scale-0427-0429" "R247-P10-SCALE-0427-0429: ALL PASS \(36/36\)" psql -q -f tests/db/r247-p10-scale-0427-0429.sql
# r247: APPLY-0427 .. APPLY-0429 the way the owner pastes them (one transaction each, lock_timeout 5s), twice, on the migrated DB - every check row ok
run "r247-apply-0427-0429" "APPLY-0427-0429: ALL OK" bash -c 'for k in 1 2; do for f in 0427 0428 0429; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-$f.sql 2>&1)" || { echo "$f: $(echo "$out" | tail -3)"; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$f:"; echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" -ge 4 ] || { echo "$f: only $n check rows"; exit 1; }; done; done; echo "APPLY-0427-0429: ALL OK (twice)"'
# r247: owner 20 Nov - Phase 9 (0423-0425) is ON HOLD on staging / production: the prod order WITHOUT 0423-0425 (every other MANIFEST entry up to 0425 in, no harness switches), then APPLY-0427 .. APPLY-0429 pasted twice - every check row true, 0424 objects (event_end_date, _r21_cost_lines__pre0424) still absent, data untouched, checker finds 0427-0429; then APPLY-0423 .. 0425 later + 0427-0429 again all true; own DB, dropped
run "r247-order-without-0423" "R247-ORDER-WITHOUT-0423: PASS" bash tests/db/r247-apply-order-without-0423.sh
# r248 (0430): floor-plan products on the Inventory page - link table (row security, read-only for the app, writes only through layout_link_set / layout_link_remove: Inventory edit, own active item, same type + item = same row, removing keeps the row, 20 per type), needs math on the LATEST version (objects + seats per type, several links per item, rounded up per link, garbage ignored, unlinked listed), held / free on the 0374 stock days / to borrow, same-day events + the shortfall if all go ahead, overview (next 30 days, range rules, own studio), reading changes no reservation, a 9.9 MB plan in well under 2 s, inventory_demand (the page startup read) = the per-row numbers, own studio only; applied twice, rolled back
run "r248-layout-stock-0430" "R248-LAYOUT-STOCK-0430: ALL PASS \(45/45\)" psql -q -f tests/db/r248-layout-stock-0430.sql
# r248: APPLY-0430 the way the owner pastes it (one transaction, lock_timeout 5s), twice, on the migrated DB - every check row ok, reservations byte-identical before / after
run "r248-apply-0430" "APPLY-0430: ALL OK" bash -c 'r0="$(psql -X -q -A -t -c "select md5(coalesce(string_agg(to_jsonb(r)::text, chr(124) order by r.id), chr(45))) from public.inventory_reservations r")"; for k in 1 2; do out="$(psql -X -q -A -t -F "|" -v ON_ERROR_STOP=1 -f supabase/APPLY-0430.sql 2>&1)" || { echo "$(echo "$out" | tail -3)"; exit 1; }; if echo "$out" | grep -qE "^[0-9]{2} [^|]*\|f$"; then echo "$out" | grep -E "\|f$"; exit 1; fi; n="$(echo "$out" | grep -cE "^[0-9]{2} [^|]*\|t$")"; [ "$n" -eq 7 ] || { echo "only $n check rows"; exit 1; }; done; r1="$(psql -X -q -A -t -c "select md5(coalesce(string_agg(to_jsonb(r)::text, chr(124) order by r.id), chr(45))) from public.inventory_reservations r")"; [ "$r0" = "$r1" ] || { echo "reservations changed"; exit 1; }; echo "APPLY-0430: ALL OK ($n, twice, reservations unchanged)"'
# r232 (0400): APPLY-0400 the way the owner runs it (after DELETE-0398, no harness switches): the safety gate stops it while a coordinator / designer login, an owner holding one or a waiting admin change to one is left (nothing changed); then every coordinator / designer trace is removed (role_access, invitations + e-mail rows, notification settings, settings lists, staff role words, trial sample data, escalation step name, functions, constraints refuse them), copies in _r398_backup, Crew available again; every other role behaves exactly as before (tests/db/r232-probe-0400.sql before vs after); a second run is a no-op. NOT rolled back - runs last
run "r232-remove-role-traces-0400" "R232-REMOVE-ROLE-TRACES-0400: PASS" bash tests/db/r232-remove-role-traces-0400.sh

echo "----------------------------------------"
if [ "$fail" = 0 ]; then echo "DB SUITES: ALL GREEN"; else echo "DB SUITES: FAILURES ABOVE"; exit 1; fi
