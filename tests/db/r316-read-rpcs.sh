#!/usr/bin/env bash
# r316-read-rpcs.sh - R316 (speed): every name in public/store-api.js READ_RPCS_STABLE is a function that exists in the migrated
# database and is STABLE or IMMUTABLE in every overload (PostgREST then runs it in a READ ONLY transaction, so it cannot change
# data) - so sharing its answer between identical calls on a page, and not dropping the page's shared reads when it is called,
# can never hide a change. Local disposable PG only (PGHOST / PGPORT / PGDATABASE from the caller). Read only.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
names="$(awk '/const READ_RPCS_STABLE = new Set\(\[/{f=1;next} f&&/\]\);/{exit} f' public/store-api.js | grep -oE '"[a-z0-9_]+"' | tr -d '"' | sort -u)"
n="$(echo "$names" | grep -c .)"
[ "$n" -ge 100 ] || { echo "R316-READ-RPCS: FAIL (only $n names found in store-api.js)"; exit 1; }
arr="$(echo "$names" | sed "s/.*/'&'/" | paste -sd, -)"
bad="$(psql -X -q -A -t -v ON_ERROR_STOP=1 -c "
  select string_agg(x.n || ' (' || coalesce(v.vols, 'missing') || ')', ', ' order by x.n)
    from unnest(array[$arr]) x(n)
    left join (select p.proname, string_agg(distinct p.provolatile::text, '') vols from pg_proc p
                where p.pronamespace = 'public'::regnamespace group by p.proname) v on v.proname = x.n
   where v.vols is null or v.vols ~ 'v'" 2>&1)" || { echo "R316-READ-RPCS: FAIL ($bad)"; exit 1; }
if [ -n "$bad" ]; then echo "R316-READ-RPCS: FAIL - not read-only or missing: $bad"; exit 1; fi
echo "R316-READ-RPCS: PASS ($n read-only functions shared by the page)"
