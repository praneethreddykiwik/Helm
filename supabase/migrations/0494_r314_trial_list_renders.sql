-- 0494_r314_trial_list_renders.sql - R314 (21 Dec 2026): the free-trial clean-up knows the two 0493 tables.
-- Forward-only, additive, safe to run twice. ASCII only. No table and no stored row is changed. REQUIRES 0493.
--
-- In plain words: 0493 added photo_render_topups and photo_render_hq_limits (Helm HQ's own records: extra pictures given,
-- a special limit). They were on neither list of the trial clean-up, so its report called them "unclassified". They are
-- KEPT, like photo_render_settings and hq_studio_credits. Tables on neither list were kept too, so nothing was at risk.
do $$ declare v_def text; q text := chr(39); a text := q || 'hq_security_notices' || q; t text;
begin
  if to_regprocedure('public._tr184_keep_tables()') is null then return; end if;
  foreach t in array array['photo_render_topups', 'photo_render_hq_limits'] loop
    v_def := pg_get_functiondef('public._tr184_keep_tables()'::regprocedure);
    continue when position(q || t || q in v_def) > 0;
    if (length(v_def) - length(replace(v_def, a, ''))) / length(a) <> 1 then
      raise exception '0494: _tr184_keep_tables has an unexpected body - nothing changed';
    end if;
    execute replace(v_def, a, a || ', ' || q || t || q);
  end loop;
end $$;
