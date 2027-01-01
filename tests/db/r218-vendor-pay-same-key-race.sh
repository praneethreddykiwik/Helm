#!/usr/bin/env bash
# r218 (audit C, reliability): two vendor payments with the SAME idempotency key at the same time (two tabs, or a retry
# while the first request is still running) must give ONE payout and a normal "already recorded" answer for the second -
# never a database error. Session A pays and holds its transaction 3 s; session B sends the same key once A is in its pause.
# Local disposable PG only (PGHOST/PGPORT/PGDATABASE from the caller). Fake data only; cleans up its own rows.
set -uo pipefail
export LC_ALL=C LANG=C
# R332 (same as r252 / r259 in R331): session B used to start a fixed 0.6 s after session A. On a busy machine A was
# sometimes not even connected by then, B ran first and the check was about nothing. held() waits (up to 30 s) until
# session A is inside its pg_sleep (wait event PgSleep: its statement is done, its transaction and locks still open), so
# B always comes second while A still holds everything. A holds 3 s (was 2 s). A session that never gets there = FAIL.
heldfail=0
held() { local i; for i in $(seq 1 600); do
  [ "$(psql -X -q -A -t -c "select exists (select 1 from pg_stat_activity where application_name = '$1' and state = 'active' and wait_event = 'PgSleep')" 2>/dev/null)" = t ] && return 0
  sleep 0.05; done; echo "  (session $1 never reached its pause)"; heldfail=1; return 1; }
ORG='a0000000-0000-4000-8000-000000000001'; Q='a0000000-0000-4000-8000-00000000da01'
BILL='a0000000-0000-4000-8000-0000000e3921'; KEY="r218-race-$$"
FN="${1:-vendor_bill_pay}"   # vendor_bill_pay (r190 page) or record_vendor_payout (older page)
# later suites re-apply 0373 / 0156 over the patched bodies: put the 0390 line back first (safe to run twice)
psql -q -v ON_ERROR_STOP=1 -f supabase/migrations/0390_r218_vendor_pay_same_key.sql >/dev/null 2>&1 || { echo "0390 did not apply"; exit 1; }
# r234: remember quote A's state and put it back at the end - this script COMMITS (two real sessions), and a leaked
# status = 'confirmed' made later suites' follow-up claims skip (audit-medium-0155 #23 got [] in run-all.sh)
PREV=$(psql -q -t -A -c "select coalesce(status, '') || '|' || coalesce(deleted_at::text, '') || '|' || coalesce(is_demo::text, '') from public.quotes where id = '$Q'")
psql -q -v ON_ERROR_STOP=1 >/dev/null <<SQL
update public.quotes set deleted_at = null, status = 'confirmed', is_demo = false where id = '$Q';
delete from public.event_closure where quote_id = '$Q';
delete from public.vendor_payouts where bill_id = '$BILL';
insert into public.vendor_bills (id, org_id, quote_id, bill_no, bill_date, amount)
  values ('$BILL', '$ORG', '$Q', 'R218-RACE', current_date, 10000) on conflict (id) do nothing;
SQL
CALL_A="select public.$FN('$BILL', 4000, $( [ "$FN" = vendor_bill_pay ] && echo "0, null," ) current_date, 'bank', null, '$KEY')"
( PGAPPNAME=r218_race_a psql -q -t -A -v ON_ERROR_STOP=1 <<SQL 2>&1 | sed 's/^/A: /'
begin;
select auth.login_as((select id from auth.users where email = 'a_admin@a.test'));
$CALL_A;
select pg_sleep(3);
commit;
SQL
) &
APID=$!
held r218_race_a
B_OUT=$(psql -q -t -A <<SQL 2>&1
begin;
select auth.login_as((select id from auth.users where email = 'a_admin@a.test'));
$CALL_A;
commit;
SQL
)
wait $APID
echo "B: $B_OUT"
N=$(psql -q -t -A -c "select count(*) from public.vendor_payouts where bill_id = '$BILL'")
echo "payout rows for the bill: $N"
psql -q -c "delete from public.vendor_payouts where bill_id = '$BILL'; delete from public.vendor_bills where id = '$BILL';" >/dev/null 2>&1 || true
IFS='|' read -r P_ST P_DEL P_DEMO <<<"$PREV"
[ -n "$PREV" ] && psql -q -v ON_ERROR_STOP=1 -c "update public.quotes set status = nullif('$P_ST', ''), deleted_at = nullif('$P_DEL', '')::timestamptz, is_demo = nullif('$P_DEMO', '')::boolean where id = '$Q';" >/dev/null 2>&1 || true
if [ "$N" = "1" ] && echo "$B_OUT" | grep -q '"duplicate": *true' && [ "$heldfail" = 0 ]; then echo "R218-VENDOR-PAY-RACE ($FN): PASS"; else echo "R218-VENDOR-PAY-RACE ($FN): FAIL"; fi
