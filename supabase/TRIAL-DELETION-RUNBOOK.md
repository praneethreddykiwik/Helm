# Switching on free-trial data deletion (R282f)

The trial sign-up box and the legal pages promise: *trial data is kept for 60 days after the trial ends, owners get e-mails 30, 7 and 1 day before, then it is deleted.* The code for this has existed since 0184, but on prod its switch is **off**. These steps switch it on.

**You run every step yourself in the Supabase SQL editor. Claude never runs SQL on prod.**

## Before you start
- Check that daily backups are on (Supabase → Database → Backups). Deleted trial **database rows** can only come back from a backup.
- **Database backups do NOT contain Storage files** (uploaded photos, documents, chat files). A file removed from Storage by the automatic clean-up (step 4) or by hand **cannot be brought back** - not from a database backup, not by Supabase. Check the list in step 4 before the new `comms-dispatch` is deployed on prod.
- Do **staging first** (`xizehqgeyjcfpzrdymly`), then **prod** (`nqltzgiwznphugcfhmbm`).

## Steps
1. **Precheck.** Run `TRIAL-DELETION-1-PRECHECK.sql`. It is read-only.
   - Result 1: every row must say `ok = true`.
   - Result 2: the ended free trials, each with the date it would be deleted. No date is sooner than 30 days from today. If a studio must be kept, put it on hold first:
     `select public.trial_retention_set_hold('<studio id>', true, 'reason');`
2. **Switch on.** Run `TRIAL-DELETION-2-SWITCH-ON.sql`. All 4 verify rows must say `true`. Nothing is deleted that day.
3. **Next day.** Run the precheck again. Result 2 should now show real deletion dates. Over the next weeks, the owners get their 30-day e-mail, then the 7-day one, then the 1-day one.
4. **Uploaded files** (automatic since R282 / 0463). The purge deletes database rows; SQL cannot delete files in Storage. The `comms-dispatch` job (on its usual timer) now removes them: it asks `trial_retention_files_due` for the files of studios whose trial data is **already deleted** and removes exactly those, then records the result (`trial_retention_files_mark`). HQ → Studios → Free-trial deletion shows "Files: X removed automatically, Y left" and when it last checked.
   - It only ever lists a file when ALL of these hold: deletion is switched **on**; the studio's schedule says `deleted`; `_trial_retention_block` says `already_deleted` (a studio that paid at any time, is on an active plan, or is the sample master is skipped - e.g. a paid test studio marked deleted); not the `00000000-0000-4000-8000-000000000001` template; one of the 7 studio-upload buckets (booklet-snapshots, chat-media, event-docs, invite-media, member-avatars, task-proof, vendor-invoices); the file's first folder is exactly the studio id. `comms-dispatch` checks every row again before removing it.
   - Switching deletion **off** (step "Emergency stop") also stops the file removal at once.
   - Studios that are due but have **no file left** (never uploaded anything, or cleaned by hand) are recorded as "0 left, checked now" by `trial_retention_files_mark_empty` (it only writes those two columns and removes nothing), so they are looked at again at most once a day instead of on every run.
   - Needs `APPLY-0463.sql` on the database and the new `comms-dispatch` deployed. Deploy order (docs/release/RELEASE-R284-OWNER-STEPS.md): deploy `email-unsubscribe` (`--no-verify-jwt`) **first**, before `comms-dispatch` or any mailer that sends the new (v2) unsubscribe links, and never roll `email-unsubscribe` back once v2 links have gone out.
   - **Before deploying `comms-dispatch` on prod**, run the read-only fallback check below and `select count(*) from public.trial_retention_files_due(1000);` (with deletion switched on it lists the files that WILL be removed; with deletion off it returns 0). Confirm every studio on the list is an ended, never-paid free trial you are happy to lose files for. **Removed Storage files cannot be restored - database backups do not contain Storage files.**

   **Fallback check (read-only)** - studios whose data is deleted but which still have files in Storage:
   ```sql
   select s.org_id, s.files_removed, s.files_left, s.files_checked_at, count(o.*) as files_in_storage_now
     from public.trial_retention_schedule s
     join storage.objects o on split_part(o.name, '/', 1) = s.org_id::text
    where s.status = 'deleted'
    group by s.org_id, s.files_removed, s.files_left, s.files_checked_at;
   ```
   A row here that stays for more than a day: check that `comms-dispatch` is deployed and running (HQ System health) and look at its log line `trial files` (counts only). A studio that is skipped on purpose (it paid later, is active, or is the sample master) also shows here: **do not** delete those folders by hand. Delete a folder by hand in Supabase → Storage only for a studio you have checked is an ended, never-paid free trial.

## Emergency stop
Run `TRIAL-DELETION-3-SWITCH-OFF.sql`. It deletes nothing and is safe to run any time. It also stops the automatic file removal at once. Data already deleted does not come back, and files already removed from Storage do not come back (backups do not contain Storage files).

## What gets deleted, and what is kept
- **Deleted:** the workspace content (events, quotes, clients, leads, stock, vendors, staff, layouts, chat, money records), plus the audit-log copies of those rows.
- **Kept:** the studio row, logins, subscription, billing, consent and opt-out records, security records and settings.
- **Never touched:** paid studios. Paying at any time cancels the deletion.

### Safety rules built into the code
- At most 5 studios are deleted per day.
- A studio is deleted only if at least one warning e-mail really went out.
- A studio is deleted only if no other studio's data points at it.
- A failed deletion rolls back that whole studio.

## Tested locally
- On a fresh database with all 399 migrations: the precheck, switch-on and switch-off each ran twice, and no workspace row changed.
- The trial-deletion test suite passes 51/51, both with and without the accidental-delete guard.
