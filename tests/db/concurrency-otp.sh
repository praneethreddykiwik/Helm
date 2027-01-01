#!/usr/bin/env bash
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
Q='a0000000-0000-4000-8000-00000000da01'; O='a0000000-0000-4000-8000-000000000001'; PH='9993334444'
psql -q -c "delete from public.quote_otps where quote_id='$Q';" >/dev/null
# pre-seed 2 so the cap (3) is one away; two concurrent inserts must yield only ONE more (total 3), not 4
psql -q -c "insert into public.quote_otps(quote_id,phone,code_hash,expires_at,org_id) select '$Q','$PH','h',now()+interval '10 min','$O' from generate_series(1,2);" >/dev/null
( PGAPPNAME=otp_race_a psql -q -v ON_ERROR_STOP=1 <<SQL
begin;
insert into public.quote_otps(quote_id,phone,code_hash,expires_at,org_id) values('$Q','$PH','h',now()+interval '10 min','$O');
select pg_sleep(3);
commit;
SQL
) & APID=$!
held otp_race_a
S=$(date +%s.%N)
B=$(psql -q -v ON_ERROR_STOP=1 -c "insert into public.quote_otps(quote_id,phone,code_hash,expires_at,org_id) values('$Q','$PH','h',now()+interval '10 min','$O');" 2>&1)
E=$(date +%s.%N); wait $APID
W=$(echo "$E - $S" | bc)
cnt=$(psql -q -t -A -c "select count(*) from public.quote_otps where quote_id='$Q' and phone='$PH';")
if echo "$B" | grep -qi "too many"; then echo "OTP-CONCURRENCY: B rejected after blocking ${W}s; final count=$cnt (expect 3, not 4) -> overlap proven"; else echo "OTP-CONCURRENCY: B result=$B final count=$cnt"; fi
OVL=$(echo "$W >= 1" | bc)   # R332: B really waited for A (at least 1 s of A's 3 s hold)
[ "$cnt" = "3" ] && [ "$OVL" = 1 ] && [ "$heldfail" = 0 ] && echo "OTP-CONCURRENCY: PASS (cap held under concurrency)" || echo "OTP-CONCURRENCY: FAIL (count=$cnt, B waited ${W}s)"
