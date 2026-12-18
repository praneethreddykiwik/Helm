#!/usr/bin/env bash
# r313-render-concurrency.sh -- R313 (0493): 16 renders of 4 pictures sent AT THE SAME TIME by one studio on the Starter
# plan (30 a month) never pass 30. Own throwaway copy of the current database (dropped at the end). Fake data only.
set -euo pipefail
SRC="${PGDATABASE:?PGDATABASE}"; DB="${SRC}_r313cc"
dropdb --if-exists "$DB" >/dev/null 2>&1 || true
createdb -T "$SRC" "$DB"
trap 'dropdb --if-exists "$DB" >/dev/null 2>&1 || true' EXIT
psql -X -q -d "$DB" -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
update public.quotes set deleted_at = null where id = 'a0000000-0000-4000-8000-00000000da01';
insert into public.studio_subscriptions(org_id, plan_id, status)
  select 'a0000000-0000-4000-8000-000000000001', id, 'active' from public.helm_plans where code = 'starter'
  on conflict (org_id) do update set plan_id = excluded.plan_id, status = 'active';
insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
  values ('admin', 'photo_render', true, true, 'a0000000-0000-4000-8000-000000000001', now())
  on conflict (role, area, org_id) do update set can_view = true, can_edit = true;
insert into public.photo_render_settings(org_id, enabled, monthly_quota, hourly_limit) values ('a0000000-0000-4000-8000-000000000001', true, 30, 500)
  on conflict (org_id) do update set monthly_quota = 30, hourly_limit = 500;
update public.helm_render_cap set renders_on = true, studio_daily_images = 1000, helm_daily_images = 1000, helm_monthly_images = 10000 where id;
delete from public.photo_render_usage where org_id = 'a0000000-0000-4000-8000-000000000001';
SQL
UID_A="$(psql -X -At -d "$DB" -c "select id from auth.users where email = 'a_admin@a.test'")"
OUT="$(mktemp -d)"
for i in $(seq 1 16); do
  psql -X -At -d "$DB" >"$OUT/$i" 2>&1 <<SQL &
select set_config('request.jwt.claims', '{"sub":"$UID_A","role":"authenticated","aal":"aal2"}', false);
set role authenticated;
select coalesce(public.photo_render_begin('a0000000-0000-4000-8000-00000000da01', 4, 'low', '1536x1024', 'gpt-image-2', 0) ->> 'usage_id', 'none');
SQL
done
wait
OK="$(grep -l -E '^[0-9a-f]{8}-' "$OUT"/* | wc -l | tr -d ' ')"
REF="$(grep -l 'render_quota\|quota reached\|photo renders for this month' "$OUT"/* | wc -l | tr -d ' ')"
USED="$(psql -X -At -d "$DB" -c "select public._photo_render_used('a0000000-0000-4000-8000-000000000001')")"
rm -rf "$OUT"
if [ "$OK" = "7" ] && [ "$REF" = "9" ] && [ "$USED" = "28" ]; then echo "R313-RENDER-CONCURRENCY: PASS (7 passed, 9 refused, 28 of 30 used)";
else echo "R313-RENDER-CONCURRENCY: FAIL (passed=$OK refused=$REF used=$USED)"; exit 1; fi
