#!/usr/bin/env bash
# r289-apply-order-0469.sh - R289: the REAL production order. Staging / production have every MANIFEST entry up to 0468; the owner
# then pastes APPLY-0469 in the SQL editor (no harness switches). This builds that state on the disposable local cluster:
#   1 a database migrated with every MANIFEST entry EXCEPT 0469, plus some reading-log rows and an HQ flag
#   2 APPLY-0469 pasted: every check row true; pasted again: every check row still true, nothing doubled
#   3 the 13 0467 chapters, the reading log and the HQ flags are untouched (same count + content digest before / after)
#   4 the later migrations (0470, 0471 ...) apply on top, and the prod checker (CHECK-PROD-MIGRATIONS.sql) then reports 0469
#     present (and nothing missing / partial)
# Own database (helm_r289order), dropped at the end. Prints R289-APPLY-ORDER-0469: PASS.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
DB=helm_r289order
export PGOPTIONS=""   # like the SQL editor: no harness switches
fail=0; ok() { if [ "$2" = "t" ]; then echo "  ok   $1"; else echo "  FAIL $1 ($2)"; fail=1; fi; }
q() { PGDATABASE=$DB psql -X -q -A -t -v ON_ERROR_STOP=1 -c "$1"; }
checks() { PGDATABASE=$DB psql -X -q -A -t -F '|' -v ON_ERROR_STOP=1 -f "$1" 2>&1; }
allok() { local out="$1" n="$2"; [ "$(grep -cE '^0[0-9] [^|]*\|t$' <<<"$out")" -eq "$n" ] && ! grep -qE '\|f$|ERROR' <<<"$out" && echo t || grep -E '\|f$|ERROR' <<<"$out" | head -3; }
dropdb --if-exists "$DB" >/dev/null 2>&1; createdb "$DB" || { echo "R289-APPLY-ORDER-0469: FAIL (createdb)"; exit 1; }
PGDATABASE=$DB psql -q -v ON_ERROR_STOP=1 -f supabase/test-harness/00-supabase-shim.sql >/dev/null 2>&1
q "create table if not exists public.helm_schema_migrations(filename text primary key, sha256 text not null, applied_at timestamptz not null default now())" >/dev/null
n=0; bad=""; later=""
# R292: entries AFTER 0469 (0470, 0471 ...) need 0469 first - they are applied after the two pastes, in MANIFEST order
while read -r scope path _; do
  [ -z "${scope:-}" ] && continue; case "$scope" in \#*) continue;; esac
  case "$path" in *0469_r289_*) continue;; esac
  num="$(basename "$path" | cut -c1-4)"; if [[ "$num" =~ ^[0-9]{4}$ ]] && [ "$num" -gt 469 ]; then later="$later $path"; continue; fi
  PGDATABASE=$DB psql -X -q -v ON_ERROR_STOP=1 -1 -f "$path" >/dev/null 2>&1 || { bad="$path"; break; }
  n=$((n+1))
done < supabase/migrations/MANIFEST
ok "production order built: $n migrations without 0469" "$( [ -z "$bad" ] && [ "$(q "select to_regclass('public.manual_read_prints') is null and to_regprocedure('public.manual_chapter__pre0469(text)') is null and (select count(*) from public.manual_chapters) = 13")" = t ] && echo t || echo "stopped at ${bad:-?}")"
PGDATABASE=$DB psql -q -v ON_ERROR_STOP=1 -f supabase/test-harness/10-fixtures.sql >/dev/null 2>&1
ORG='a0000000-0000-4000-8000-000000000001'
q "insert into public.manual_reads(org_id, user_id, chapter, role, outcome) select '$ORG', p.id, 'start', 'admin', 'ok' from public.profiles p where p.email = 'a_admin@a.test'" >/dev/null
q "insert into public.hq_manual_flags(org_id, user_id, kind, dedupe_key) select '$ORG', p.id, 'burst', 'burst:test' from public.profiles p where p.email = 'a_admin@a.test'" >/dev/null
DIG="select (select count(*) || ':' || md5(string_agg(key || '/' || title || '/' || rev || '/' || body_html || '/' || in_trial || '/' || array_to_string(areas, ','), ',' order by key)) from public.manual_chapters where key in ('start','daily','where','leads','quotes','planning','resources','eventday','money','crew','settings','admin','faq'))
  || '|' || (select count(*) || ':' || md5(coalesce(string_agg(id || '/' || chapter || '/' || outcome || '/' || opened_at, ',' order by id), '')) from public.manual_reads)
  || '|' || (select count(*) || ':' || md5(coalesce(string_agg(id || '/' || kind || '/' || detail::text, ',' order by id), '')) from public.hq_manual_flags)"
D1="$(q "$DIG")"
for k in 1 2; do ok "APPLY-0469 paste $k: all 8 check rows true" "$(allok "$(checks supabase/APPLY-0469.sql)" 8)"; done
ok "after two pastes: 50 v6 chapters, three kept __pre0469 bodies, one shared_login check" "$(q "select (select count(*) from public.manual_chapters where edition = 'v6') = 50 and (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname like '%\_\_pre0469') = 3 and (select count(*) from pg_constraint where conrelid = 'public.hq_manual_flags'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%kind%') = 1")"
D2="$(q "$DIG")"
ok "0467 chapters, reading log and HQ flags untouched (same count + content digest)" "$( [ "$D1" = "$D2" ] && echo t || echo "$D1 vs $D2")"
lbad=""; for path in $later; do PGDATABASE=$DB psql -X -q -v ON_ERROR_STOP=1 -1 -f "$path" >/dev/null 2>&1 || { lbad="$path"; break; }; done
ok "the later migrations (after 0469) apply on top" "$( [ -z "$lbad" ] && echo t || echo "$lbad")"
CHK="$(PGDATABASE=$DB psql -X -q -A -t -F '|' -v ON_ERROR_STOP=1 -f supabase/CHECK-PROD-MIGRATIONS.sql 2>&1)"
ok "prod checker: 0469 present, nothing missing / partial" "$( grep -qE '^0469_r289_manual_unified\|present\|' <<<"$CHK" && ! grep -qE '^[^|]+\|(missing|partial)\|' <<<"$CHK" && echo t || grep -E '^0469|missing|partial' <<<"$CHK" | head -3)"
dropdb --if-exists "$DB" >/dev/null 2>&1
if [ "$fail" = 0 ]; then echo "R289-APPLY-ORDER-0469: PASS"; else echo "R289-APPLY-ORDER-0469: FAIL"; exit 1; fi
