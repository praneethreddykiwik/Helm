---
id: runsheet-reminders
nav: Run-sheet reminders
group: eventday
order: 10
areas: runsheet, command
---
# Run-sheet reminders

The person who owns a run-sheet line is reminded before the line starts.

## Set it up on a line
1. Open the event's **Run-sheet**.
2. In **Owner**, pick a person: **Team** (someone with a Helm login), **Staff**, **Vendors**, or **Someone else (type a name)**.
3. Once an owner is picked, **🔔 Remind the owner** is ticked. Keep the studio default time, or choose 5 / 10 / 15 / 30 minutes, 1 or 2 hours before, or "At the start time". Untick it if this line needs no reminder.
4. Tick **Also post the reminder in the event group** if the whole team should see it in the event's chat.
5. Save. The line shows a small bell with when the reminder goes and who gets it, for example _🔔 15 min before + at the start → Ravi (bell, e-mail)_.

## Who gets what
| Owner | How they are reminded |
|---|---|
| Team member (has a login) | Bell in Helm, plus e-mail |
| Staff member | WhatsApp with their task link, plus e-mail if they have one |
| Vendor | WhatsApp, plus e-mail if they have one |
| Typed name | Only when the name matches one staff or team member exactly; otherwise only the event group post |

## Good to know
- Run-sheet reminders are switched on in **Settings → Automations**; the default times (up to 4) and e-mail / WhatsApp are set on the **Run-sheet reminders** card in **Settings → Team reminders**.
- A line needs a **start time**, and the event needs a **date**. Otherwise the bell says "Add a start time".
- A line after midnight is reminded on the night of the event, not the night before (see [Run-sheet](#runsheet)).
- Each reminder is sent once and never late: if Helm misses the time by more than 20 minutes, it skips it. Cancelled, closed and sample events are never reminded.
- WhatsApp goes from your studio's own WhatsApp number. In a free trial nothing is sent.

**Who can do what:** anyone with **Run-sheet edit** can set owners and reminders.
