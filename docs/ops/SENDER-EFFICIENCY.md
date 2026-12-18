# Message sender efficiency (R296 + R297) and the bell (R298)

Why: `comms-dispatch` used to run every minute and ask about 20 queues "anything to send?" each time. On a quiet
project that was about 70% of all API requests. Four phases fix that. Each one is OFF or inert until you switch it on,
and each has a one-line way back.

| Phase | What it does | SQL | Needs a deploy | How to switch back |
|---|---|---|---|---|
| A | The sender asks ONE question ("which queues have a message waiting?") and opens only those. Every 10 minutes it still opens every queue. | 0473 | `comms-dispatch` | edge secret `COMMS_FULL_SWEEP_MIN=1` |
| B | A gate in the database calls the sender only when a message is waiting, and at least every 10 minutes. | 0475 | no | `select public.comms_kick_mode('off');` or `select public.comms_kick_release();` |
| C | Browser tabs in the background stop re-checking. | - | - | already in the app, nothing to do |
| D | A red HQ System health that stays red is e-mailed to the HQ alert address by its own small sender. | 0474 | `ops-alert` | `select public.ops_alert_set(false);` |

Do them in this order on each project (staging first): **A, then D, then B**. D is the safety net for B.

## Phase A (0473)

1. Paste `APPLY-0473.sql` - 5 rows, all true.
2. Deploy `comms-dispatch` (with `--no-verify-jwt`).
3. Check: `select last_status, last_run_at, detail from public.ops_heartbeat where name = 'comms-dispatch';`
   `detail` shows `full_run` (1 = this run opened every queue) and `lanes_due`.

## Phase D (0474) - the alert

1. Deploy `ops-alert` (with `--no-verify-jwt`) and set its edge secret `HELM_OPS_ALERT_SECRET` (any long random value).
2. Put the SAME value in the database Vault as `helm_ops_alert_secret`. The Vault must also hold
   `helm_functions_base_url` (`https://<project-ref>.supabase.co/functions/v1`) - it is there already if the other
   mailer jobs were created by 0402.
3. Paste `APPLY-0474.sql` - 5 rows, all true. It adds the timer job `helm_ops_alert` (every 5 minutes) only when it is
   missing and both Vault secrets are there. Pasted before step 2? Paste it again afterwards.
4. Look: `select public.ops_alert_report();` - `timer_job` is not null, `vault_secret_set` is true.
5. Switch on: `select public.ops_alert_set(true);`
   Other address or waits: `select public.ops_alert_set(true, 'you@example.com', 10, 6);`
   (address, minutes red before the first e-mail 5..240, hours between e-mails 1..72).

What you get: one e-mail when System health has been red for 10 minutes, with the red lines and a link to HQ. Not again
for 6 hours unless you change the wait. Nothing is sent while it is off. If the e-mail provider itself is down, no
e-mail can go out - HQ System health still shows it.

## Phase B (0475) - the gate

Nothing happens when you paste the file. Each step below is one line, and each can be undone.

1. Paste `APPLY-0475.sql` - 5 rows, all true.
2. Adopt: `select public.comms_kick_adopt();`
   The timer job keeps its name, schedule and active flag; only its command becomes the gate. The command it had
   before is kept and is exactly what the gate runs when it passes a call on. Mode is `off` = every run is passed on,
   as before. Check a message still arrives.
3. Shadow: `select public.comms_kick_mode('shadow');`
   Still every run is passed on. The gate only counts how often it would have skipped. Leave it for a few days, then
   look: `select public.comms_kick_report();` - `would_skip` against `runs`.
4. On: `select public.comms_kick_mode('on');`
   Now a run with nothing waiting is skipped. The sender is still called at least every 10 minutes
   (`select public.comms_kick_mode('on', 5);` for 5; 2..12 allowed - HQ turns red after 15 minutes without a run).

Back: `select public.comms_kick_mode('off');` (every run passed on again) or `select public.comms_kick_release();`
(the job gets its old command back, exactly).

HQ System health stays green with the gate on: the job is still active and runs every minute, and the sender's last run
is never older than the floor. A job that is not adopted but runs the gate command fails loudly (HQ - Scheduled jobs).

## The bell and the notification rules (R298, 0476)

Separate from the sender: the bell (`bell_feed`) was the slowest call of the app on live (317 ms on average, never under
124 ms). The time was not in any table. It was in seven small rule functions that had grown one layer per round (the kind
of a notification -> its type went through 14 function calls, the list of types was put together from 15 layers once per
request and then read again from a text copy on every look-up, "who gets a type by default" went through 11) and that
one bell call asks a few hundred times.

0476 writes each of the seven out in one step: `notification_catalog`, `_notify_cat`, `notify_required`,
`notify_default`, `notify_allowed`, `notify_allowed_user`, `notification_type_of`. Who sees what does not change.

Measured on a local test studio (3,000 notifications; synthetic data, not live): bell 53 ms -> 17 ms, Home pending count
31 ms -> 9 ms, inbox page 45 ms -> 17 ms. The same pages read by the database (same buffers) - only the work per row is less.

1. Paste `APPLY-0476.sql` (staging first, then live when told). It can take up to half a minute.
2. 12 rows, all true.

The safety net runs on every database. A rule is swapped only if (a) the rule that is live there, and every older layer
under it, has exactly the text the file knows, and (b) the new rule answers exactly like the live one over a long check
list built on that database. If either fails, that rule is left as it was and its row (01 to 07) says false and names
the reason - the app is still correct, that rule is just not faster. Send Claude that row.

Way back, per rule: the rule that was live is kept as `<name>__pre0476`; a one-line `create or replace` from it puts it
back. No table, row, index, policy or grant is touched by 0476.

No deploy, no switch, nothing to turn on.

## Rules for later changes

- A new queue in `comms-dispatch` needs: a lane in `comms-dispatch/due-plan.mjs`, the same row in the lists of 0473
  (`comms_dispatch_due`) and 0475 (`_r475_anything_due`) through a new migration, and the tests name it
  (`test/r296-dispatch-due.test.mjs`, `test/r297-sender-phases.test.mjs`, the two DB suites).
- A new notification type or kind is added the usual way (keep the body as `__preNNNN`, wrap it): one layer on top of
  the one-step bodies of 0476. Every few rounds the layers can be written out in one step again the same way
  (`tests/db/r298-notify-flat-0476.sql` shows how old and new are compared).
- The lists use each claim's own rule WITHOUT timing rules: they may say "waiting" too often, never too rarely.
