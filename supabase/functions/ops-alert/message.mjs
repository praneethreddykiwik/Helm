// message.mjs - R297 (0474): the HQ health alert e-mail. Pure: no network, no secrets.
// Input = the red lines of HQ System health (label + plain sentence, written by the database - never a name, an address
// or message text). Everything is cut, flattened to one line and HTML-escaped again here.
const esc = (s) => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
const line = (s, n) => String(s ?? "").replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, n);

export const MAX_LINES = 12;

// the red lines as [{ label, text }], cleaned (at most 12; a line without a label or a sentence is dropped)
export function alertLines(checks) {
  const out = [];
  for (const c of Array.isArray(checks) ? checks : []) {
    if (!c || typeof c !== "object") continue;
    const label = line(c.label, 80), text = line(c.text, 300);
    if (!label || !text) continue;
    out.push({ label, text });
    if (out.length >= MAX_LINES) break;
  }
  return out;
}

// "since" as "14 Dec 2026, 10:05 UTC" (or "" when it is not a date)
export function sinceText(iso) {
  const d = new Date(String(iso ?? ""));
  if (isNaN(d.getTime())) return "";
  const mon = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getUTCMonth()];
  const p = (n) => String(n).padStart(2, "0");
  return d.getUTCDate() + " " + mon + " " + d.getUTCFullYear() + ", " + p(d.getUTCHours()) + ":" + p(d.getUTCMinutes()) + " UTC";
}

// the e-mail, or null when there is nothing to say
export function alertMessage(checks, sinceIso, app) {
  const lines = alertLines(checks);
  if (!lines.length) return null;
  const since = sinceText(sinceIso);
  const origin = /^https:\/\/[A-Za-z0-9.-]{1,190}(:[0-9]{1,5})?\/?$/.test(String(app ?? "")) ? String(app).replace(/\/+$/, "") : "https://www.helm.events";
  const hq = origin + "/hq";
  const subject = "Helm system alert: " + lines[0].label + (lines.length > 1 ? " (+" + (lines.length - 1) + " more)" : "");
  const intro = "Helm System health has been red" + (since ? " since " + since : "") + ".";
  const text = intro + "\n\n" + lines.map((l) => "- " + l.label + ": " + l.text).join("\n") +
    "\n\nOpen Helm HQ - Overview - System health for the details: " + hq +
    "\nYou get this again only if it is still red after the repeat wait.";
  const html = "<p>" + esc(intro) + "</p><ul>" + lines.map((l) => "<li><b>" + esc(l.label) + ":</b> " + esc(l.text) + "</li>").join("") + "</ul>" +
    '<p>Open <a href="' + esc(hq) + '">Helm HQ &rarr; Overview &rarr; System health</a> for the details.</p>' +
    "<p>You get this again only if it is still red after the repeat wait.</p>";
  return { subject: subject.slice(0, 150), text, html };
}
