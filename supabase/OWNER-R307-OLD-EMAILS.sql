-- OWNER-R307-OLD-EMAILS.sql - people who changed their sign-in e-mail BEFORE R305 (0484). Optional, run by the owner only.
--
-- Why: Helm keeps a copy of each person's e-mail in the team list. Security and billing notices go to that copy.
-- Since R305 the copy follows every new change by itself. People who changed their e-mail earlier still have the old one.
--
-- STEP 1 - just look. Paste this file as it is and press Run. It only reads, nothing is changed.
-- "how_many" = number of people. No rows = nobody is affected and you are done.
select count(*) over () as how_many,
       coalesce(o.name, '(no studio)') as studio,
       coalesce(nullif(btrim(p.full_name), ''), '-') as person,
       p.role,
       p.email as address_helm_uses_now,
       u.email as address_they_sign_in_with
  from public.profiles p
  join auth.users u on u.id = p.id
  left join public.organizations o on o.id = p.org_id
 where nullif(btrim(u.email), '') is not null
   and lower(btrim(u.email)) is distinct from lower(btrim(coalesce(p.email, '')))
 order by 2, 3;

-- STEP 2 - OPTIONAL, only when the list above looks right. Keep a copy of the list first (Export in the editor).
-- It copies the sign-in address over the old address, only for the people in the list. After it, their notices go to
-- the address they sign in with. Nobody's login changes. The old address stays readable in the activity log.
-- To run it: select ONLY the lines between the two arrows (without the arrows), remove the two dashes at the start of each line, and press Run.
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- with changed as (
--   update public.profiles p set email = u.email
--     from auth.users u
--    where u.id = p.id
--      and nullif(btrim(u.email), '') is not null
--      and lower(btrim(u.email)) is distinct from lower(btrim(coalesce(p.email, '')))
--   returning p.id)
-- select count(*) as people_updated from changed;
-- <<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<
-- STEP 3 - run step 1 again: it must show no rows.
