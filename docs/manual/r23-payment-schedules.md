---
id: payment-schedules
nav: Payment plans & reminders
group: money
order: 10
areas: finance
---
# Payment plans and payment reminders

Helm splits what the client pays into a few payments (for example 30% now, 50% before the event, 20% on the day), shows them to the client, reminds your team when one is due, and marks each payment as paid when the money comes in.

## Set the studio default (Settings → Payment schedules)
1. Pick the **Default schedule**. Built in: 30 / 50 / 20 (the default), 50 / 50, 25 / 25 / 25 / 25 and 100% upfront.
2. To make your own, click **+ New schedule**. Add 1 to 10 payments. Each payment has a name, an amount (a % of the total, a fixed amount, or "Balance" = whatever is left) and a due date (days after approval, or days before / after the event). An example on ₹1,00,000 shows as you type. Click **Add schedule**.
3. **Advance**: the **Advance percentage**, and whether it is **Fixed for every quote**. Changing it on one quote then needs a reason, which is logged.
4. Enter your **UPI ID** and a short **payment note** (for example bank details). Clients see these on their page and in reminders. Changing them needs a two-step code, every admin is told, and clients see the new details only after **24 hours**.
5. **Remind my team when a client payment is due** (with a time) - see below.
6. Click **Save payment settings**. Archiving a schedule hides it; events that already use it keep their payments.

## On a quote: the payment plan
In the quote flow, the **Payment plan** card asks **How will the client pay?** - Full payment, 2, 3 or 4 payments, Custom (1 to 8) or one of your saved plans. Use **+ Add a payment**, **Make equal** and **Suggest dates**, then press **Save payment plan**. Nothing is kept until you press it. The client sees only the saved plan, on the approval page, booklet and portal.

When the client approves and no plan was saved, Helm adds your default schedule ("Payment schedule on approval", on by default in Automations). A plan that is already there is never changed. Amounts come from the quote total, including GST and approved change requests, rounded to whole rupees; the last payment takes the small difference.

## Reminders
- **To your team** - with "Remind my team when a client payment is due" on, people who can edit Finance get a bell the working day before (Sundays skipped), on the due day, then every 3 days while it is late; also by e-mail for people who chose inbox e-mails.
- **To the client** - "Payment reminders" in Settings → Automations (off until you switch it on). Timing is set in Client messages & WhatsApp: days before, on the day, then every N days while overdue, up to a maximum. Each reminder asks for the amount still left and links to the client's payment page. **Send reminder to the client** on the payment card sends one by hand (it shows the exact words first).
- **Overdue payment alert** (off by default) gives the team one bell notice when a payment is late.
- Before the client approves or the booking is confirmed there are no automatic reminders and nothing is marked overdue. **Pause automatic reminders for this event** stops them for one event.

- If the due date moves (for example the event moved), the new date gets its own reminder, once.

## Payments coming in
- **When you record a payment**, every planned payment it fully covers is marked Paid. A part payment shows as "Part paid" with the amount still left. Marking it **Paid** asks how the client paid and records only what is left.
- The client's page shows "Payment schedule" with each payment marked paid, part paid, due or overdue, and a **Pay this payment** step: a one-time code, then how to pay (your UPI ID and note), then **I have paid** with the amount and reference. That records no money - your team gets a notice and records the payment. Not in a free trial.
- Online payment through Helm is not switched on yet; the client page says so.
- To change or remove a payment, go to **Logistics → Client payments**.

## Who can do what
- Change Settings and schedules: admins, or roles that can edit Settings.
- See an event's plan: roles with Finance view. Save a plan: Finance edit. Pause reminders: Finance or Quotes edit.
- Free-trial studios never send messages to clients.
