#!/usr/bin/env bash
# Genuine two-session overlap test for the overpayment advisory lock (0003).
# Session A opens a txn, inserts a paid row (acquires the per-quote advisory xact
# lock), holds it for 3s, commits. Session B starts once A is in its pause and tries the same
# — it MUST block on the lock until A commits, then be REJECTED (would overpay).
# Proves: real overlap (B waits), exactly one financial effect, final paid<=total.
set -uo pipefail
export PATH="/opt/homebrew/opt/postgresql@17/bin:$PATH"; export LC_ALL=C LANG=C
# R332 (same as r252 / r259 in R331): session B used to start a fixed 0.6 s after session A. On a busy machine A was
# sometimes not even connected by then, B ran first and the check was about nothing. held() waits (up to 30 s) until
# session A is inside its pg_sleep (wait event PgSleep: its statement is done, its transaction and locks still open), so
# B always comes second while A still holds everything. A holds 3 s (was 2 s). A session that never gets there = FAIL.
heldfail=0
held() { local i; for i in $(seq 1 600); do
  [ "$(psql -X -q -A -t -c "select exists (select 1 from pg_stat_activity where application_name = '$1' and state = 'active' and wait_event = 'PgSleep')" 2>/dev/null)" = t ] && return 0
  sleep 0.05; done; echo "  (session $1 never reached its pause)"; heldfail=1; return 1; }
Q='a0000000-0000-4000-8000-00000000da01'
psql -q -c "delete from public.quote_payments where quote_id='$Q';" >/dev/null

echo "== scenario 1: different idempotency keys, both ₹150k on a ₹236k quote =="
# Session A (background): hold the lock 3s
( PGAPPNAME=overpay_race_a psql -q -v ON_ERROR_STOP=1 <<SQL
begin;
insert into public.quote_payments(quote_id,provider,amount,currency,status,simulated,idempotency_key)
  values ('$Q','t',150000,'INR','paid',true,'keyA');
select pg_sleep(3);
commit;
SQL
  echo "A: committed (₹150k paid)" ) &
APID=$!
held overpay_race_a   # A holds the lock before B starts
# Session B (foreground): should block until A commits, then be rejected
B_START=$(date +%s.%N)
B_OUT=$(psql -q -v ON_ERROR_STOP=1 <<SQL 2>&1
begin;
insert into public.quote_payments(quote_id,provider,amount,currency,status,simulated,idempotency_key)
  values ('$Q','t',150000,'INR','paid',true,'keyB');
commit;
SQL
)
B_END=$(date +%s.%N)
wait $APID
B_WAIT=$(echo "$B_END - $B_START" | bc)
if echo "$B_OUT" | grep -qi "exceeds the outstanding balance" && [ "$(echo "$B_WAIT >= 1" | bc)" = 1 ] && [ "$heldfail" = 0 ]; then   # R332: and B really waited (>= 1 s)
  echo "B: REJECTED (overpay guard) after blocking ${B_WAIT}s  -> overlap proven"
else
  echo "B: UNEXPECTED (waited ${B_WAIT}s): $B_OUT"
fi
psql -q -t -c "select 'final: '||count(*)||' paid row(s), total paid='||coalesce(sum(amount),0)||' (<=236000 required)' from public.quote_payments where quote_id='$Q' and status='paid';"

echo
echo "== scenario 2: SAME idempotency key twice (expect exactly one effect) =="
psql -q -c "delete from public.quote_payments where quote_id='$Q';" >/dev/null
psql -q -v ON_ERROR_STOP=0 <<SQL >/dev/null 2>&1
insert into public.quote_payments(quote_id,provider,amount,currency,status,simulated,idempotency_key) values ('$Q','t',100000,'INR','paid',true,'dup');
insert into public.quote_payments(quote_id,provider,amount,currency,status,simulated,idempotency_key) values ('$Q','t',100000,'INR','paid',true,'dup');
SQL
psql -q -t -c "select 'same-key result: '||count(*)||' row(s) (expect 1 — unique idempotency_key), total='||coalesce(sum(amount),0) from public.quote_payments where quote_id='$Q' and status='paid';"
