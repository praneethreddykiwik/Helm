# Release R284: owner steps (plain words)

Branch: `release/r284-combined`. It is these local branches merged and tested together (database changes 0459 - 0468).

| Branch | What it adds |
|---|---|
| `feat/r282-hq-trial-deletion` + `content/r282-legal-meta` (0459, 0461, 0462, 0463) | HQ is told about every new studio sign-up (bell + Requests). HQ -> Studios -> **Free-trial deletion** list (hold / release one studio). HQ Overview -> **Today** + one search box. Uploaded **files of free trials whose data was already deleted** are removed automatically by `comms-dispatch` (only while deletion is switched on). Legal pages say so |
| `feat/r283-graph-api-upgrade` | WhatsApp calls use one shared Meta Graph API version |
| `feat/r280-vendor-crew-reminders` (0460) | "Event tomorrow" reminder to confirmed vendors and crew. **OFF** for every studio until a studio switches it on (Settings -> Automations) |
| `fix/r284-onboarding-ui` | Sign-up / onboarding screen fixes |
| `feat/r284-email-unsubscribe` (0464) | Unsubscribe link + one-click unsubscribe per topic for Helm's OPTIONAL e-mails; new links carry no e-mail address (v2); old (v1) links keep working |
| `feat/r284-chat-file-retention` (0465) | A studio admin MAY choose "delete chat files older than ...". **Off** for every studio (each studio opts in) |
| `feat/r284-phone-otp` (0466) | Phone verification + optional two-step by WhatsApp code. **Built but switched OFF** (one HQ switch) |
| `feat/r284-role-manual` (0467) | A short user manual per role with protections. **Hidden** until HQ switches it on |
| `feat/r284-invite-passcode` (0468) | An OPTIONAL passcode per invitation website. **Off** for every site until a studio turns it on |
| `feat/r284-3d-upgrades`, `feat/r284-brand-logo`, `feat/r284-floor-draw` | Front end only (3D view, new logo, floor drawing) |

Do everything on **STAGING first**. Move to **PRODUCTION** only after staging looks right (step g).
Nothing here deletes database rows. The only thing that removes anything is the automatic file clean-up of free trials
whose data was **already** deleted (0463) - read step (d) before you deploy `comms-dispatch` on production.

Order: **(a) precheck, (b) database + checker, (c) email-unsubscribe first, (d) file check, (e) website,
(f) the other functions, (g) production, (h) what stays off, (i) if something goes wrong.**

---

## (a) Precheck (read only)

1. Supabase -> pick the project (staging first) -> **SQL Editor -> New query**.
2. Paste the whole of `supabase/PRECHECK-R284.sql` -> **Run**. It changes nothing.
3. Every row must say `ok = true` (11 rows):
   - `01` 0458 is applied;
   - `02` 0459 "not applied yet" (or "already applied" if you are running it again);
   - `03` - `11` every spot the release edits in place is there exactly once.
4. Any `false`: stop, copy the result and send it to Claude. Do not paste the APPLY files.

## (b) Database: paste APPLY-0459 ... APPLY-0468 in order, then the checker

Paste each file whole, one at a time, **in this order**, and press Run:

`APPLY-0459.sql`, `APPLY-0460.sql`, `APPLY-0461.sql`, `APPLY-0462.sql`, `APPLY-0463.sql`, `APPLY-0464.sql`,
`APPLY-0465.sql`, `APPLY-0466.sql`, `APPLY-0467.sql`, `APPLY-0468.sql`

- The last result grid of each file is its check: **every row must say true**.
- Each file is safe to run twice. If one stops with `STOP ...`, nothing of that file was kept (it runs in one
  transaction): copy the message and send it to Claude.
- If you ever paste `APPLY-0461` again later and `APPLY-0463` was already run: paste `APPLY-0463` again after it.
- If you ever paste `APPLY-0284`, `APPLY-0334` or `APPLY-0341` again later: paste `APPLY-0468` again after it.

Then paste `supabase/CHECK-PROD-MIGRATIONS.sql` (read only). Every row of 0459 - 0468 must say `present`;
the summary must show **0 missing, 0 partial**.

## (c) Deploy `email-unsubscribe` FIRST

```
supabase functions deploy email-unsubscribe --no-verify-jwt --project-ref <ref>
```

- Do this **before** anything that sends the new unsubscribe links (`comms-dispatch`, `billing-reminder`,
  `welcome-mailer`). The new version understands both old (v1) and new (v2) links; the old version only v1.
- **Never roll `email-unsubscribe` back once v2 links have been sent** (that is, once the new `comms-dispatch` /
  mailers have sent anything): people could no longer unsubscribe with the link in their inbox. Fix forward instead.
- Quick test: open an old unsubscribe link from an earlier Helm e-mail - the page still opens.

## (d) Before deploying `comms-dispatch` on PRODUCTION: check the file list

The new `comms-dispatch` removes Storage files of free trials whose data is already deleted.
**Removed Storage files cannot be restored: database backups do not contain Storage files.**

In the SQL editor (read only), run both:

1. The fallback check from `supabase/TRIAL-DELETION-RUNBOOK.md`, step 4 (studios whose data is deleted but still
   have files in Storage).
2. `select count(*) from public.trial_retention_files_due(1000);`
   - With trial deletion switched **on**: the number of files the first runs will remove. To see them:
     `select org_id, bucket, count(*) from public.trial_retention_files_due(1000) group by 1, 2 order by 1, 2;`
   - With trial deletion switched **off**: `0` (nothing is removed while it is off).

Confirm every studio on the list is an ended, never-paid free trial whose files you are happy to lose. If not:
put that studio on hold (HQ -> Studios -> Free-trial deletion -> Hold) or switch deletion off
(`TRIAL-DELETION-3-SWITCH-OFF.sql`) **before** step (f). On staging this check is good practice too.

## (e) Website

Push / merge the front end of `release/r284-combined` the way you always do (staging site first). Do it **after**
step (b): the pages call the new database functions (unsubscribe page, invitation passcode, HQ lists, manual switch).
Hard-refresh once after the deploy.

## (f) Redeploy the other changed functions (exact flag for each)

These functions changed directly or through shared code (`_shared/email-compliance.mjs`, `optional-mail.ts`,
`reply-to.mjs`, `wa-studio.mjs`, `wa-auth-code.mjs`). The flag matters: `--no-verify-jwt` **overrides**
`supabase/config.toml`, so the second group must be deployed **without** it.

Group 1 - **with** `--no-verify-jwt` (they check their own secret / token in code):

```
supabase functions deploy comms-dispatch --no-verify-jwt --project-ref <ref>        # after step (d) on production
supabase functions deploy billing-reminder --no-verify-jwt --project-ref <ref>
supabase functions deploy welcome-mailer --no-verify-jwt --project-ref <ref>        # only if it is deployed on that project
supabase functions deploy client-mailer --no-verify-jwt --project-ref <ref>
supabase functions deploy invite-mailer --no-verify-jwt --project-ref <ref>
supabase functions deploy invite-signup --no-verify-jwt --project-ref <ref>
supabase functions deploy pkg-client-notify --no-verify-jwt --project-ref <ref>
supabase functions deploy security-alert-mailer --no-verify-jwt --project-ref <ref>
supabase functions deploy wa-template-worker --no-verify-jwt --project-ref <ref>
supabase functions deploy wa-auth-hook --no-verify-jwt --project-ref <ref>          # new; stays dormant (see h)
```

(`email-unsubscribe` was already deployed in step c.)

Group 2 - **WITHOUT** `--no-verify-jwt` (the Supabase gateway must check the sign-in):

```
supabase functions deploy send-phone-code --project-ref <ref>
supabase functions deploy send-whatsapp --project-ref <ref>
supabase functions deploy wa-proposal --project-ref <ref>
supabase functions deploy send-otp --project-ref <ref>
supabase functions deploy integrations-test --project-ref <ref>
supabase functions deploy wa-connect --project-ref <ref>
```

Not now: `razorpay-webhook` also uses `_shared/email-compliance.mjs`, but the change only adds new helpers it does not
use, and the Razorpay redeploy is on hold by your decision. Redeploy it when the Razorpay work resumes.

Check after deploying: `supabase functions list --project-ref <ref> -o json` - the six functions of group 2 (and the
other functions that were already "verify JWT = on") must still show `verify_jwt: true`. Or in the dashboard: Edge
Functions -> each of the six -> "Enforce JWT" is on.

## (g) Production

When staging looks right, repeat **(a) to (f)** on production, in the same order. On production step (d) is not
optional. After it: run `supabase/CHECK-PROD-MIGRATIONS.sql` once more (0 missing, 0 partial).

## (h) What stays OFF after this release, and how to switch each off in an emergency

| Feature | State after release | Emergency off |
|---|---|---|
| Phone verification + two-step by WhatsApp code (0466) | **OFF** (HQ switch, default off). Do **not** set up the Supabase Auth "Send SMS" hook yet | HQ -> Settings -> WhatsApp codes -> "Turn off" (HQ Owner, fresh two-step code). Or SQL: `update public.helm_hq_settings set phone_otp_on = false, phone_otp_changed_at = now() where id;` People whose only two-step is the WhatsApp one then cannot finish two-step until it is back on - HQ can reset their two-step |
| Per-role user manual (0467) | **Hidden** until HQ -> Settings -> User manual is switched on | HQ -> Settings -> User manual off. Or SQL: `update public.helm_manual_settings set enabled = false where id;` |
| Chat-file retention (0465) | **Off** for every studio; each studio admin opts in (7 days' wait before the first clean-up) | For all studios at once: `insert into public.helm_env_settings(key, value) values ('chat_file_cleanup_stop', 'true'::jsonb) on conflict (key) do update set value = excluded.value;` (files already removed do not come back) |
| Vendor / crew "event tomorrow" reminders (0460) | **Off** for every studio until it switches them on | `update public.eve_reminder_settings set enabled = false where enabled;` |
| Invitation passcode (0468) | **Off** for every site until a studio turns it on | The studio: Invitation Studio -> passcode off (nothing is deleted). "Change passcode" makes every old link / phone ask again |
| Free-trial file clean-up (0463) | Runs only while trial deletion is switched on | `TRIAL-DELETION-3-SWITCH-OFF.sql` (stops the data deletion AND the file removal at once) |
| New unsubscribe links (0464) | On as soon as the senders are redeployed | Do not switch off and do not roll back `email-unsubscribe` (see c). Old links keep working |

## (i) If something goes wrong (rollback per step)

- **(a) Precheck**: read only, nothing to undo.
- **(b) APPLY files**: they only add (new tables, columns, functions; some functions are kept under `..._preNNNN`
  names). Nothing to undo; a stopped file kept nothing. If a feature misbehaves, use its switch in (h). Do not drop
  anything by hand.
- **(c) email-unsubscribe**: **never roll back** once v2 links went out. Before that (no new sender deployed yet), you
  may redeploy the previous version from `origin/main`.
- **(d) File check**: read only. If the list looks wrong, do not deploy `comms-dispatch`; hold the studio or switch
  deletion off, and send the list to Claude.
- **(e) Website**: Vercel -> Deployments -> promote the previous deployment (instant). The database changes stay
  (they are switched off / unused by the old pages).
- **(f) Functions**: redeploy the previous version (check out `origin/main`, same command and the same flag). For
  `comms-dispatch`: removed Storage files do not come back; to stop removals at once use the switches in (h)
  (trial deletion off, `chat_file_cleanup_stop`). Keep `email-unsubscribe` on the new version.
- **(g) Production**: the same as above, per step.
