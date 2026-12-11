# R280 - Crew monitor: who is free or busy, when (PLAN ONLY - nothing built)

Owner ask (2 Dec 2026): "see which crew member is free or busy at what time, so free people can be given tasks, and warn about
time clashes." Some of this already exists. This plan lists what is there (with file / line references on `main` at 0689f4493),
what is missing, and a phased design. Nothing here is built; every step waits for the owner's go.

## 1. What exists today

| Piece | Where | What it does | Limits |
|---|---|---|---|
| Task times | `event_tasks.planned_start`, `planned_end`, `duration_min` (base + 0364) | A task can have a start, an end or a length | Many tasks have no time; `planned_end` is rarely filled |
| Time-clash rule (SQL) | `supabase/migrations/0438_r254_task_steps.sql:239` `crew_time_clashes(items, exclude)` | Same person, in-house, assigned / accepted / in progress, overlapping `[start, end)` across ALL live events of the studio; end = planned_end, else duration, else 1 hour "about"; a task that waits for the other is no clash; max 60 items, 5 clashes each; Staff view | Only asked for the items being assigned / moved. No "list every clash" view |
| Time-clash rule (page) | `public/task-clash.js` (whole file, 155 lines), used by `public/ops.html:817-823` (`askTime`) | Asks "Assign anyway?" - never blocks. Same rule as the SQL. `HelmTaskClash.people()` gives the sheet "same time: Sharma wedding 5-7 pm" | Only on Tasks & Crew while assigning / changing time |
| Index | `0438:45` `ix_event_tasks_crew_start_0438 (crew_id, planned_start)` | Makes a per-person time lookup cheap | - |
| Free / Busy / Day off words | `public/ops-board.js:140-160` (`availWord`) | In the assign picker: "Free that day", "Busy elsewhere - CODE", "Day off", "Asked for the day off" | DAY level only (any task that day = busy), not hours |
| Day-level clash | `public/store-api.js:9104` `calendar.wouldClash` | "already assigned on DATE to EVENT" / can't-work day | Day level; reads `quotes.list()` on the page |
| Can't-work days | `0265_crew_availability_shifts_checkin.sql:76` `crew_availability` (+ `0370` approval: pending / approved) + `crew_availability_range` (`0265:772`) | Crew mark days off from their link; office approves | Whole days only (no "free after 4 PM") |
| Can't-work clash chip | `public/ops-board.js:60-94, 321-375` | Chips "Same time" and "Can't-work clash" + a warn tag on the task | One event at a time |
| Timeline view | `public/ops-board.js:946+` (Timeline: lanes per section, Now line) | One event, lanes = departments | Not per person, not across events |
| Crew schedule calendar | `public/crew-schedule.js` + `crew_schedule(from, to, staff)` (`0161`, hardened `0163:12`) | Day / Week / Month; "All crew" week = people x days grid; time grid by shift start-end | Shows bookings, not FREE gaps; no clash marks; no "assign here" |
| Event-day board / monitor | `0365_r174_event_day_board.sql`, `public/monitor.js`, People tab | Each person's tasks + check-in on the day | One event |
| Open shifts | `0265` `open_shifts` + claims | Free staff can take a posted shift | Not linked to free / busy hours |

## 2. What is missing

1. A **person x hour** view: for a day (and the days of an event), who is busy when, across all events, and where the free gaps are.
2. **Free-person suggestions** when assigning: "free 2 PM - 6 PM, 0 tasks that day" ranked first, instead of a flat list with day words.
3. A **studio-wide clash list**: every person with two overlapping works (and works on a can't-work day), not only the one being assigned.
4. **Part-day availability** (optional): "can't work before 4 PM".
5. **"Free now"** after a task is done (optional): the person shows as free on the event-day board until their next task.

## 3. Why this does not repeat the reverted Phase 10b (memory: deferred-time-aware-calendar)

Phase 10b (677e108, reverted in ff7646b) added `quotes.start_time` / `end_time` and turned the CALENDAR'S EVENT clash into a
time-window clash; events without times were silently "not clashing", the owner asked to go back to date-only.

This plan is different on purpose:
- It works on **tasks**, which already carry times (the 0438 rule is live and accepted), not on event start / end.
- It **never changes the existing event / venue / vendor clash rules** in the calendar (still date-only + the venue buffer from 4120766).
- No time = "time not set" shown as its own state ("on the event, time not set"), never "free" and never silently dropped.
- It **only warns** (Assign anyway), never blocks - the same as R254.
- No new columns on `quotes`. Additive only, and every part can be switched off by not loading the page piece.

## 4. Design

### 4.1 Data (additive; one optional table)
- No change to `event_tasks` (times already there). Optional backfill: none (never rewrite stored rows).
- Optional phase 4 table `crew_unavailable_hours (id, org_id, crew_id, day, from_time, to_time, note, source, approval)` - the part-day
  version of `crew_availability`, same RLS (`org_id = current_org_id()` + `has_area('staff', ...)`), studio read-only guard, trial
  retention purge entry, tenant guard. Only if the owner wants part-day availability (open question 3).

### 4.2 Server (SECURITY DEFINER RPCs, own studio only, `search_path = ''`)
- `crew_busy_grid(p_from timestamptz, p_to timestamptz, p_crew uuid[] default null)` -> per person: blocks `{start, end, about, kind: task |
  dayoff | asked_off, quote code, title (only with quotes / calendar view, like 0438 v_names), status}`. Window max 7 days, max 200 people,
  max 2000 blocks; reads `event_tasks` via the 0438 index, `crew_availability`, live events only (the 0438 filters). Staff view.
- `crew_free_for(p_start, p_end, p_quote, p_department default null)` -> people ranked: free for the whole window and no can't-work
  day first, then "free part of it", then busy; with "tasks that day", "next task at". Uses the same `_r438_end` rule.
- `crew_clash_list(p_from date, p_to date)` -> every overlapping pair (same rule) + work on a can't-work day, max 200 rows. Staff view.
- All three are read-only `stable` functions. No triggers, no realtime, no stored results.

### 4.3 Pages
- **Tasks & Crew (ops.html)**: a 4th view "People timeline" next to the existing Timeline: one row per person who has work that day (or
  everyone, toggle), hours across, blocks coloured by event (this event / other event / day off), gaps = free. Phone: per-person agenda.
- **Assign sheet**: the person list sorted by `crew_free_for` for the task's time: "Free 2-6 PM", "Busy 3-5 PM (Sharma wedding)",
  "Day off". Picking a busy person still asks (existing `HelmTaskClash.give`).
- **Event-day monitor (monitor.html) People tab**: "Free now until 5 PM" / "Next: Stage lights 5 PM" (phase 5, optional).
- **Team schedule (crew-schedule.js)**: in Week / Day, a light "free" fill between bookings and a red mark on overlapping blocks.
- **Attention card**: the existing "two works at the same time" line gets a "Show all clashes this week" link to `crew_clash_list`.
- `public/page-tours.js`: one step per new view (rule: every feature PR updates tours).

### 4.4 Performance (prod is Nano and memory-starved - memory: parked-memory-and-hq-health)
- No Supabase Realtime for this (no new channel, no publication change). Reads on open + the existing 30 s ops-board refresh only while
  the view is on screen; results cached per window for 60 s in the page (the task-clash.js `board` pattern).
- One RPC per view (no N+1), window capped, uses `ix_event_tasks_crew_start_0438`; `EXPLAIN` checked on a copy with 10k tasks before
  shipping (tests/db pattern of r249-read-speed-0433).
- No cron job, nothing stored.

### 4.5 Security / tenant safety
- Every RPC: `auth.uid()` + `current_org_id()` + `has_area('staff', 'view')`; event names only with quotes / calendar view (0438 rule);
  never phone, e-mail, wage or client data. Crew role: own row only (as `crew_schedule` does). anon: nothing.
- Trial studios: read-only views work (they are inside Helm), nothing is sent.

## 5. Phases (each its own branch + PR, local first, owner go before push)
1. **Read model**: `crew_busy_grid` + `crew_clash_list` (SQL 046x + APPLY + CHECK) + DB tests (overlap edges: end = start, no time,
   chain, cancelled event, other studio, day off, 7-day cap). No page yet.
2. **People timeline** view on Tasks & Crew + phone agenda + tour step + node tests.
3. **Free-first assign list** (`crew_free_for`) in the assign sheet; existing clash question unchanged.
4. **Clash list** link from the Attention card + Team schedule marks.
5. *(optional)* Part-day availability table + crew-link input + office approval (reuses 0370 flow).
6. *(optional)* "Free now / next task" on the monitor People tab.

## 6. Tests
- tests/db: one suite per phase (pattern of r280-eve-reminders-0460.sql): rights (Staff view yes, no area / other studio / anon no),
  overlap rule identical to `crew_time_clashes` on the same fixtures, caps, no PII in answers, applied twice, APPLY twice.
- node: pure helpers (lane packing, free-gap maths in the studio time zone incl. midnight + DST zones), DOM by createElement only.
- Playwright smoke (local preview only) for the new view on desktop + phone width.

## 7. Risks
- Tasks without times make people look free: shown as "time not set" (separate grey row), and the free list says "has untimed work that day".
- `planned_end` empty: the 1-hour "about" rule from 0438 is used and shown with "~".
- Big studios: caps + 7-day window; "everyone" toggle off by default.
- Owner confusion between event clash (calendar, date-only) and person clash (time): wording keeps them apart ("Same time" vs "Same day").

## 8. Open questions for the owner
1. Free list: only people with no work that day first, or anyone free for the task's hours (even if busy earlier)? (Suggested: hours.)
2. Should a task with no end time count as 1 hour (today's rule) or until the next task of that person?
3. Do crew need part-day "can't work before / after" (phase 5), or are whole days enough?
4. "Free now" on the event day: show to crew themselves too, or office only?
5. Should a clash ever BLOCK (e.g. a special task), or always only ask (today's rule)?
6. Which roles may see other events' names in the timeline (today: quotes / calendar view)?
