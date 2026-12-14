<!-- HQ-NOTES.md - R289 (11 Dec 2026): the "For Helm HQ" chapter (Part 10) was REMOVED from the studio user manual
     (docs/manual/USER-MANUAL.html) on the owner's decision - studio admins must not see it. This is a copy of its text, kept
     for a later HQ-only manual. It is NOT built into any manual (scripts/build-manual.mjs reads sections/, soon/ and r2N-*.md
     only - never this folder). -->

# Helm HQ: Today panel and free-trial deletion

> **For Helm's own operators.** HQ is Helm's internal console, not part of your studio. Studio users can skip this chapter; it explains what Helm's team does with ended trials.

HQ has these tabs: Overview, Studios (All studios / Free-trial deletion), Billing, Requests (Plan requests, Sales enquiries, Suggestions, New sign-ups, E-mail alerts), Plans & prices, People, Security & activity, HQ team, Settings, Data & privacy and Where you're logged in. Referrals & partners has its own page.

## Today: needs attention (Overview)

- One list of what needs HQ today: unread new sign-ups, trials ending within 3 days, trial deletions due within 7 days (and any that did not finish), new requests, past-due studios, failed e-mails and quiet paying studios. Otherwise it says **All clear**.
- The bell checks about once a minute and pops up with the studio name.
- One search box finds a studio by name, link, city, state, country or owner e-mail, and says why each one matched.
- **Requests → New sign-ups** lists new studios; e-mail and phone are masked, and revealing them is logged.

## Free-trial deletion (Studios → Free-trial deletion)

- **Who:** ended trials that never paid and are read-only. Their data is kept **60 days** after the last trial day. A deletion date is never sooner than 30 days after it is first set, and it only ever moves later.
- **Warnings:** 30, 7 and 1 day before the deletion date the studio admins get a bell notice and the owner an e-mail (“Your trial data is scheduled for permanent deletion on DD/MM/YYYY …”).
- **The run:** once a day at 03:43 India time, only when the master switch is on, at least one warning e-mail really went out, and the final notice is between 20 hours and 14 days old.
- **Deleted:** the studio's business records (events and quotes, leads, clients, stock, vendors, staff, venues, menus, layouts, templates, chat, notifications) and its uploaded files. **Kept:** the studio itself, logins and profiles, subscription and billing, consent and security records, settings and opt-outs.

For each studio HQ sees the last trial day, deletion date, days left, the 30 / 7 / 1 warning e-mails, the status (Scheduled / Deleting now / On hold / Deleted / Not finished / Not scheduled yet / Called off), rows deleted and files removed. **Put on hold** and **Release hold** need the Owner or Admin HQ role and a reason (5–300 characters), and are logged in Security & activity; releasing gives a new date at least 30 days away with new warnings. There is **no “delete now”**. To give a studio more time, use **Free trial → Extend trial** in its drawer. The master switch is shown read-only on the Overview **Switches** card.

## HQ switches that are off today

HQ has two switches that are **off**: **WhatsApp codes** (phone verification and an optional WhatsApp sign-in code for studio people; Owner only) and **User manual** (a shorter per-role manual for every studio, with preview studios). While the manual switch is off, studios see this manual.
