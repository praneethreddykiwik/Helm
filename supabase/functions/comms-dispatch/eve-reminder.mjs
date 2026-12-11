// eve-reminder.mjs - R280 (0460): "your event is tomorrow" to the vendors and crew of an event. Pure (no I/O); shared by
// comms-dispatch (Deno) and the node tests. One claimed eve_reminder_outbox row (eve_reminder_claim) -> the message.
//   audience "vendor": the products + quantities they confirmed (never a price), delivery time / place when set, the event TYPE
//                      (never the client title - the 0300 rule), date, start time, venue and a fresh link to their vendor page
//                      APP_URL/vendor-request?t=<64 hex> (minted by the claim, only its hash is stored)
//   audience "crew":   their open tasks with times, which ones still wait for their Accept, and their permanent task link
//                      APP_URL/work.html?staff=<64 hex>&event=<id> (or the per-event work.html?token=<uuid>)
// The host is always APP_URL, never the database. Anything unexpected -> "" and comms-dispatch marks the row skipped (fails closed).
// WhatsApp: one line for the existing helm_event_reminder template ("Event reminder from your studio: {{1}}. See you there."),
// already created in every connected studio account - no new Meta template.

export const EVE_VENDOR_TX_REASON = "a studio on Helm booked you for an event that is tomorrow";
export const EVE_CREW_TX_REASON = "you are on the staff list of this studio and have tasks at an event tomorrow";
const ORIGIN = /^https:\/\/[A-Za-z0-9.-]{1,190}(?::[0-9]{1,5})?$/;
const UUID = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
const CREW_PATH = new RegExp("^(?:work\\.html\\?staff=[0-9a-f]{64}(?:&event=" + UUID + ")?|work\\.html\\?token=" + UUID + ")$");
const TOKEN = /^[0-9a-f]{64}$/;
const DAY = /^[0-9]{1,2} [A-Z][a-z]{2} [0-9]{4}$/;
const CLOCK = /^[0-9]{1,2}:[0-9]{2} [AP]M$/;
const clip = (v, n) => String(v == null ? "" : v).replace(/[\r\n\t<>]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);
const dash = (v) => (v === "-" ? "" : v);

function originOf(origin) {
  const o = String(origin || "").replace(/\/+$/, "");
  return ORIGIN.test(o) ? o : "";
}
// "18:00" / "6:00 pm" / "6 PM" -> "6:00 PM"; anything else -> "" (a free-text time is left out rather than guessed)
export function clockText(v) {
  const s = String(v == null ? "" : v).trim();
  let m = /^([01]?[0-9]|2[0-3]):([0-5][0-9])(?::[0-5][0-9])?$/.exec(s);
  if (m) { const h = +m[1]; return ((h % 12) || 12) + ":" + m[2] + " " + (h < 12 ? "AM" : "PM"); }
  m = /^(1[0-2]|0?[1-9])(?::([0-5][0-9]))? ?([AaPp])\.?[Mm]\.?$/.exec(s);
  if (m) return (+m[1]) + ":" + (m[2] || "00") + " " + m[3].toUpperCase() + "M";
  return "";
}
export function crewLink(row, origin) {
  const o = originOf(origin), p = String((row && row.link_path) || "");
  return o && CREW_PATH.test(p) ? o + "/" + p : "";
}
export function vendorLink(token, origin) {
  const o = originOf(origin);
  return o && TOKEN.test(String(token || "")) ? o + "/vendor-request?t=" + token : "";
}
const qtyText = (q, unit) => {
  const n = Number(q);
  if (!Number.isFinite(n) || n <= 0) return "";
  return n.toLocaleString("en-IN", { maximumFractionDigits: 2 }) + (unit ? " " + clip(unit, 20) : "");
};

// the facts of one row, cleaned; null = do not send
export function eveParts(row, origin) {
  if (!row || (row.audience !== "vendor" && row.audience !== "crew")) return null;
  const studio = clip(row.studio, 80) || "your event planner", event = clip(row.event, 120), date = clip(row.date, 20);
  if (!event || !DAY.test(date)) return null;
  const time = clockText(row.time), venue = dash(clip(row.venue, 160)), name = dash(clip(row.name, 60));
  const when = date + (time ? " at " + time : "") + (venue ? ", at " + venue : "");
  if (row.audience === "crew") {
    const tasks = (Array.isArray(row.tasks) ? row.tasks : []).slice(0, 30).map((t) => ({
      title: dash(clip(t && t.title, 100)), time: CLOCK.test(clip(t && t.time, 12)) ? clip(t.time, 12) : "", pending: !!(t && t.pending),
    })).filter((t) => t.title);
    if (!tasks.length) return null;
    return { kind: "crew", studio, event, date, when, name, tasks, pending: tasks.filter((t) => t.pending).length, link: crewLink(row, origin) };
  }
  const items = (Array.isArray(row.items) ? row.items : []).slice(0, 10).map((it) => {
    const lines = (Array.isArray(it && it.lines) ? it.lines : []).slice(0, 30)
      .map((l) => ({ name: dash(clip(l && l.name, 120)), qty: qtyText(l && l.qty, l && l.unit) })).filter((l) => l.name);
    const wd = clip(it && it.when_day, 20), wt = clip(it && it.when_time, 12);
    return { what: dash(clip(it && it.what, 200)), lines, deliver: DAY.test(wd) ? wd + (CLOCK.test(wt) ? ", " + wt : "") : "",
      where: dash(clip(it && it.where, 200)), link: vendorLink(it && it.token, origin) };
  }).filter((it) => it.what || it.lines.length);
  if (!items.length || !items.some((it) => it.link)) return null;
  return { kind: "vendor", studio, event, date, when, name, items };
}

// { subject, text } for the e-mail; "" text = do not send
export function eveEmail(row, origin) {
  const p = eveParts(row, origin);
  if (!p) return { subject: "", text: "" };
  const hello = "Hello" + (p.name ? " " + p.name : "") + ",\n\n";
  if (p.kind === "crew") {
    const list = p.tasks.map((t) => "- " + t.title + (t.time ? " - " + t.time : "") + (t.pending ? " (please accept)" : "")).join("\n");
    const ask = p.pending ? (p.pending === 1 ? "1 of your tasks still waits" : p.pending + " of your tasks still wait") + " for your Accept. " : "";
    return {
      subject: "Tomorrow: " + p.event + " - please check your tasks (" + p.studio + ")",
      text: hello + p.event + " is tomorrow, " + p.when + ".\n\nYour tasks:\n" + list + "\n\n" + ask +
        "Please check your tasks again and accept any that are still pending" + (p.link ? ":\n" + p.link : " - ask the office for your task link.") +
        "\n\nThank you,\n" + p.studio,
    };
  }
  const blocks = p.items.map((it) => {
    const lines = it.lines.length ? it.lines.map((l) => "- " + l.name + (l.qty ? ": " + l.qty : "")).join("\n") : "- " + it.what;
    const del = it.deliver || it.where ? "\nDelivery: " + (it.deliver || "") + (it.deliver && it.where ? " at " : "") + (it.where || "") : "";
    return lines + del + (it.link ? "\nYour booking: " + it.link : "");
  }).join("\n\n");
  return {
    subject: "Tomorrow: " + p.event + " on " + p.date + " - your booking with " + p.studio,
    text: hello + "A reminder from " + p.studio + ": the " + p.event + " is tomorrow, " + p.when + ".\n\nWhat you confirmed:\n" + blocks +
      "\n\nPlease check the details on the link. If anything has changed, tell " + p.studio + " today.\n\nThank you,\n" + p.studio,
  };
}

// the one WhatsApp line (at most 1000 characters); "" = do not send
export function eveWhatsApp(row, origin) {
  const p = eveParts(row, origin);
  if (!p) return "";
  let s;
  if (p.kind === "crew") {
    const list = p.tasks.slice(0, 8).map((t) => t.title + (t.time ? " " + t.time : "") + (t.pending ? " (please accept)" : "")).join(", ") + (p.tasks.length > 8 ? " and " + (p.tasks.length - 8) + " more" : "");
    s = (p.name ? p.name + ", " : "") + p.event + " is tomorrow, " + p.when + ". Your tasks: " + list + ". Please check your tasks and accept any still pending" + (p.link ? ": " + p.link : "");
  } else {
    const first = p.items.find((it) => it.link) || p.items[0];
    const what = p.items.map((it) => it.lines.length ? it.lines.slice(0, 6).map((l) => l.name + (l.qty ? " x " + l.qty : "")).join(", ") : it.what).join("; ");
    s = (p.name ? p.name + ", " : "") + "the " + p.event + " is tomorrow, " + p.when + ". Your booking: " + what +
      (first.deliver || first.where ? ". Delivery: " + [first.deliver, first.where].filter(Boolean).join(" at ") : "") + ". Details: " + first.link;
  }
  return s.replace(/[\r\n\t]+/g, " ").replace(/ {4,}/g, "   ").trim().slice(0, 1000);
}
