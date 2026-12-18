# Email compliance (Helm)

What Helm does so its e-mail meets the **Gmail / Yahoo bulk-sender rules**, **CAN-SPAM** (US),
**GDPR / UK GDPR** and the **India DPDP Act 2023**, plus the DNS steps only the owner can do.
Code: `supabase/functions/_shared/email-compliance.mjs`, `supabase/functions/_shared/optional-mail.ts`,
`supabase/functions/email-unsubscribe`, `public/unsubscribe.html`, migrations `0165_email_unsubscribe.sql` (paste
`supabase/APPLY-0165.sql`) and `0464_r284_email_unsubscribe.sql` (paste `supabase/APPLY-0464.sql`).

> This is engineering guidance, not legal advice. Have the privacy policy and marketing consent
> wording reviewed by a lawyer before launch.

## 1. Rules we follow

| Rule | Source | What Helm does |
|---|---|---|
| SPF **and** DKIM on the sending domain, DMARC record (at least `p=none`), From aligned with SPF or DKIM | Gmail + Yahoo (all senders > 5,000/day; SPF or DKIM for everyone) | Owner DNS steps in section 4. Mail is sent *from* a helm.events address; the studio name is only the display name ("Sparkle via Helm Events" with EMAIL_BRAND_MODE=studio) and the studio address is Reply-To (business e-mail, else the studio owner's - never the sending address, R107), so alignment holds. |
| One-click unsubscribe for marketing/promotional mail: `List-Unsubscribe` (mailto + https) and `List-Unsubscribe-Post: List-Unsubscribe=One-Click` (RFC 8058), plus a visible link; honour within 2 days | Gmail + Yahoo | Every non-transactional e-mail has both headers and a visible "Unsubscribe" link. The opt-out is recorded instantly and the senders skip that address from then on. |
| Spam-complaint rate under 0.3% (aim for under 0.1%) | Gmail + Yahoo | Only people who have a relationship with the studio get mail; follow-ups are switched off by default per studio; opt-outs are instant. Watch the rate in Postmaster Tools (section 5). |
| Valid From / Reply-To, no header tricks, honest subjects | Gmail, CAN-SPAM | `cleanName` strips CR/LF/quotes from display names; subjects are plain descriptions ("Your Helm free trial ends tomorrow", "Following up - <event>"). No "Re:"/"Fwd:" fakery. |
| Postal address in commercial mail; opt-out honoured within 10 business days; opt-out link works for 30 days | CAN-SPAM | Footer shows "Helm Events, <postal address>" (env `HELM_POSTAL_ADDRESS`). Opt-outs are honoured immediately; an unsubscribe link never expires for opting out (HMAC token); only "Undo" through a link closes after 30 days. |
| Marketing needs consent (or soft opt-in for existing customers), state purpose, easy withdrawal, privacy link | GDPR / UK GDPR + PECR, DPDP s.6 (consent, withdrawal as easy as giving) | Footer states *why* the recipient got the mail and links Privacy. Withdrawal = one click, no login. Re-subscribe is offered on the same page. |
| Transactional mail is exempt from unsubscribe | CAN-SPAM "transactional or relationship", Gmail | Sign-in codes, invites, approval/booklet links, receipts, billing, security notices, plan activation and trial-deletion warnings carry the footer **without** an unsubscribe link (some with "Manage e-mail preferences"). |
| Proof of consent / withdrawal; personal data minimised | GDPR Art. 7(1), DPDP s.6(10) | Every opt-out / opt-in is kept in `email_consent_events` (who, which sender + topic, when, how). Unsubscribe links carry no address (v2); the page shows only a masked hint. |

**Design (R301).** A message that has no HTML document of its own gets the Helm card in the shared mailer
(`_shared/email-from-text.mjs`), laid out from its own plain text - the wording is never changed. Text typed by other people
(a form message, a reason) is shown in a quoted box and its links stay plain text. Security alerts keep the rule "no web
address at all" (no links, no logo picture). Switch back: edge secret `HELM_PLAIN_EMAILS=true`.

## 2. Classification of every e-mail Helm sends (R284: must-send vs optional)

**Must-send** (Transactional / relationship, or a notice the law requires about the person's data): no unsubscribe link,
no `List-Unsubscribe` header - the person needs it for a service they use. Where the reader is a Helm account holder,
the footer also has **Manage e-mail preferences** (`/dashboard#email-preferences` opens Account settings -> E-mail
preferences). **Optional** (Non-transactional): visible **Unsubscribe** link + RFC 8058 one-click headers, and the sender
checks the opt-out right before sending (opted out -> the row is marked `skipped`, never retried, and the reason is noted
in `email_optout_skips`). The code copy of this table is `EMAIL_CATALOG` in `supabase/functions/_shared/email-compliance.mjs`
(`test/r284-unsubscribe.test.mjs` keeps the two in step).

| E-mail | Sent by | Class | Topic | Footer extras |
|---|---|---|---|---|
| Sign-up confirmation, magic link, password reset, change e-mail, re-authentication | Supabase Auth templates | Must-send | - | - |
| Team invitation | `invite-mailer` | Must-send | - | - |
| Approval / booklet / invitation-site / payment links to a client | `client-mailer`, `comms-dispatch` | Must-send | - | - |
| One-time code to approve an event | `send-otp` | Must-send | - | - |
| Package chosen (client + staff notices) | `pkg-client-notify` | Must-send | - | - |
| Payment received / needs attention | `razorpay-webhook` | Must-send | - | - |
| Client payment reminder, quote-expiry reminder | `comms-dispatch` | **Optional** | `reminders` (that studio) | "Stop these e-mails" + one-click (R311 / 0491; a database without 0491 sends as before, without the link) |
| Subscription renews soon / payment past due | `billing-reminder` | Must-send | - | Manage e-mail preferences |
| Security alerts, studio security notices, team safety | `security-alert-mailer`, `comms-dispatch` | Must-send | - | none (alerts carry no links) |
| Plan activated | `comms-dispatch` (Helm notices) | Must-send | - | Manage e-mail preferences |
| Trial data deletion warnings (30 / 7 / 1 days) | `comms-dispatch` (trial retention) | Must-send | - | Manage e-mail preferences |
| Staff task / shift / run-sheet / delivery / vendor / vendor-bill / can't-work / enquiry-reply e-mails | `comms-dispatch` | Must-send | - | - |
| Upgrade ask, close request / decision, studio name change, HQ staff changes, sales requests + thank-you, suggestions | `comms-dispatch` (Helm notices) | Must-send | - | - |
| Integrations "send test" | `integrations-test` | Must-send | - | - |
| System alert to the Helm HQ address (System health stays red) | `ops-alert` | Must-send | - | - |
| Welcome to Helm / you joined a studio | `comms-dispatch` welcome lane, `welcome-mailer` | **Optional** | `welcome` (Helm) | Unsubscribe + one-click |
| Free-trial reminders (ends in 7 / 3 / 1 days, ended; day 5 / 7 / 8) | `comms-dispatch`, `billing-reminder` | **Optional** | `trial` (Helm) | Unsubscribe + one-click |
| Trial follow-ups after the trial ended (day 0 / 2 / 7 / 14) | `comms-dispatch` (trial retention) | **Optional** | `trial` (Helm) | Unsubscribe + one-click |
| Inbox e-mail digest / instant important unread items | `comms-dispatch` (Helm notices) | **Optional** | `activity` (Helm) | Unsubscribe + one-click |
| A studio's sales follow-up to an enquiry | `comms-dispatch` | **Optional** | `follow_up` (that studio) | Unsubscribe + one-click |
| A studio's greetings (birthday, anniversary ...) | `notifications` (no real sender yet) | **Optional** | `greetings` (that studio) | stored `suppressed` when opted out |
| WhatsApp messages | `send-whatsapp`, `wa-*` | Not e-mail | - | STOP handled by 0155 |

Optional senders **fail closed**: no valid unsubscribe token = nothing is sent (welcome: released and tried again on the
next run inside its 48-hour window; the others: `skipped`, reason `no_link`).

## 3. How unsubscribe works (0165 + R284 / 0464)

1. **Topics.** Each optional e-mail has a topic (table above). An opt-out is per address + sender (a studio, or Helm =
   the zero uuid) + topic (`email_optout_topics`). The 0165 row (`email_optouts`) still means "nothing optional from this
   sender at all" and is honoured for every topic. Rows are flipped in place, never deleted.
2. **Links carry no address.** The sender asks `email_unsub_link(org, address, topic)` (service role) -> `{ opted_out, token }`;
   the follow-up lane uses `comms_outbox_unsub2(id)`. The token is `v2.<32 hex random id>.<64 hex HMAC>`: the id points at
   one row of `email_unsub_links`, the HMAC (key `email_unsub_secret`, never readable over the API) covers id + sender +
   address + topic. A token cannot be guessed, forged, or moved to another address or topic. Old `v1.` links (0165, the
   address hex-encoded) already in inboxes keep working; no new ones are made once 0464 is applied.
3. The e-mail gets a visible link `https://www.helm.events/unsubscribe?t=<token>` and the headers
   `List-Unsubscribe: <mailto:unsubscribe@helm.events?subject=unsubscribe>, <https://<project>.supabase.co/functions/v1/email-unsubscribe?t=<token>>`
   and `List-Unsubscribe-Post: List-Unsubscribe=One-Click`. (The https target is the Supabase function, not the
   www page: a POST to a static Vercel page is refused, and RFC 8058 needs a URL that accepts the POST.)
4. Gmail/Yahoo "Unsubscribe" button -> POST to `email-unsubscribe` -> `email_unsub2_set(token, true, 'one_click')`
   (v1: `email_unsub_set`). A GET never changes anything (link scanners), it redirects to the page.
5. `/unsubscribe` page (`public/unsubscribe.html` + `unsubscribe.js`, noindex, no inline script): works signed out. It calls
   `public_email_prefs_get` / `public_email_prefs_set` (anon key, the token is the only key; rate-limited in the database:
   60 per network and 20 per token per 10 minutes). It shows sender, what will stop and the MASKED address, one
   **Unsubscribe** button, the confirmation and **Undo**. Undo through a link works for 30 days after the opt-out; after
   that only from Account settings (a forwarded old e-mail cannot quietly opt someone back in).
6. **Account settings -> E-mail preferences** (signed in): `my_email_prefs()` / `set_my_email_pref(topic, opted_out)` for
   the person's own sign-in address and Helm's own topics (trial, welcome, activity) or all of them.
7. **Consent record.** Every opt-out / opt-in from every path (page, one-click, settings, the 0165 functions) appends a row to
   `email_consent_events` (address, sender, topic, in / out, source `link` / `one_click` / `settings` / `mailto` / `admin`,
   time). Opt-outs made before 0464 got one first row when 0464 was applied. The app can neither read nor change it.
8. Insert gates: a follow-up / greeting to an address that left that topic is stored `skipped` / `suppressed` (0165 +
   0464 triggers); every sender re-checks right before sending.
9. `unsubscribe@helm.events` (mailto) must be a real mailbox; process requests by hand within 2 days
   (or use the page link). Set `UNSUB_MAILTO` to change it.

## 4. OWNER: DNS for helm.events

Do these at the DNS host of helm.events. One SPF record only per name (merge, don't add a second).
Check with `dig +short TXT helm.events`, `dig +short TXT _dmarc.helm.events`, or MXToolbox.

### Now: Gmail / Google Workspace SMTP (`SMTP_HOST=smtp.gmail.com`)
A personal `@gmail.com` sender can never align with helm.events. Send from a **Google Workspace
mailbox on helm.events** (e.g. `mail@helm.events`) with an App Password; set `SMTP_FROM` to it.

| Type | Name | Value |
|---|---|---|
| MX | `helm.events` | Google Workspace MX (`smtp.google.com`, priority 1) |
| TXT (SPF) | `helm.events` | `v=spf1 include:_spf.google.com ~all` |
| TXT (DKIM) | `google._domainkey.helm.events` | the key from Admin console -> Apps -> Gmail -> Authenticate email -> Generate (2048-bit), then click **Start authentication** |
| TXT (DMARC) | `_dmarc.helm.events` | `v=DMARC1; p=none; rua=mailto:dmarc@helm.events; adkim=r; aspf=r; pct=100` |

### Later: Resend (`RESEND_API_KEY`, `RESEND_FROM="Helm <mail@helm.events>"`)
Add the domain in Resend -> Domains; it shows the exact values (region-specific). Typically:

| Type | Name | Value |
|---|---|---|
| TXT (DKIM) | `resend._domainkey.helm.events` | `p=...` (from Resend) |
| MX | `send.helm.events` | `feedback-smtp.<region>.amazonses.com` priority 10 |
| TXT (SPF) | `send.helm.events` | `v=spf1 include:amazonses.com ~all` |

Keep the root SPF for Google as above (Resend uses the `send.` subdomain for bounces, so DMARC
aligns through DKIM on helm.events). The same `_dmarc` record covers both.

### DMARC rollout
1. Start `p=none` with `rua` reports for 2-4 weeks; confirm all real mail passes SPF/DKIM aligned.
2. Then `v=DMARC1; p=quarantine; pct=25; rua=mailto:dmarc@helm.events; adkim=r; aspf=r`, raise `pct` to 100.
3. Optionally `p=reject` once reports are clean for a month.

### Edge secrets / env (owner, when going live)
`HELM_POSTAL_ADDRESS="Helm Events, <street>, <city> <PIN>, India"` (shown in every footer; until set,
a visible placeholder is used), `UNSUB_MAILTO` (default `unsubscribe@helm.events`), `APP_URL`.
Deploy `supabase functions deploy email-unsubscribe --no-verify-jwt`. Run `supabase/APPLY-0165.sql`
on staging then production (VERIFY rows must all be `true`), then `supabase/APPLY-0464.sql` (R284; every check row `true`)
and redeploy `email-unsubscribe`, `comms-dispatch`, `billing-reminder` (and `welcome-mailer` if it is deployed), all `--no-verify-jwt`. The Supabase Auth templates now carry the postal address
(Mindspace IT Park, Madhapur, Hyderabad, Telangana 500081; override at runtime with HELM_POSTAL_ADDRESS) - re-paste all six.

## 5. OWNER: Gmail Postmaster Tools
1. Go to https://postmaster.google.com, sign in with a Google account, add domain `helm.events`.
2. Verify with the TXT record it shows (`google-site-verification=...` on `helm.events`).
3. After some volume, watch **Spam rate** (keep < 0.1%, never reach 0.3%), **Authentication**
   (SPF/DKIM/DMARC 100%), **Compliance status** (one-click unsubscribe, alignment).
4. Yahoo: register at https://senders.yahooinc.com (Complaint Feedback Loop) once volume grows.
