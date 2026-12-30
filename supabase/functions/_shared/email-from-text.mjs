// email-from-text.mjs - R301 (owner: "the client email is not looking good"): the Helm card for every e-mail that had no design
// of its own. The mailer calls it when a message has no full HTML document. Input = the plain text of the message, so the two
// parts can never say different things: nothing is added to the wording, it is only laid out. Pure (no I/O).
//   "Hi X,"                     -> greeting            "- a / - b"         -> list
//   "Label: value" (2+ lines)   -> a small table       "Reason:" + lines   -> a quoted box
//   "Do this: https://<helm>/x" -> text + ONE button (the first link); later links stay links
// SAFETY: everything is escaped. Only links of Helm's own address (o.app) become buttons / links - an address written by a
// stranger in a form stays plain text. o.quotes = texts written by other people: kept whole in a quoted box, never read as layout.
// o.footer.html without any link (security alerts: no links at all) -> the whole e-mail is made without links.
import * as L from "./email-layout.mjs";
const e = L.escHtml, C = L.C, F = L.FONT;
const arrows = (s) => s.replace(/ *-&gt; */g, " &rarr; ");
const row = (inner, pad, extra = "") => `<tr><td class="body" style="padding:${pad};font-family:${F};font-size:15px;line-height:24px;color:${C.body};${L.WRAP}${extra}">${inner}</td></tr>`;   // R326: long words / addresses wrap on phones

// what the button says, by the page it opens (first match; the path comes from our own code, never from a person)
const LABELS = [
  [/^\/checkout/, "Choose a plan"], [/^\/signup/, "Start your free trial"], [/^\/login/, "Sign in to Helm"], [/^\/inbox#settings/, "E-mail settings"],
  [/^\/inbox/, "Open your inbox"], [/^\/hq/, "Open Helm HQ"], [/^\/portal/, "Open your payment page"], [/^\/approve|\/quote\//, "Review your quote"],
  [/booklet/, "Open your booklet"], [/^\/i\/|invit/, "Open your invitation"], [/^\/delivery/, "Give an update"], [/^\/work/, "Open my tasks"],
  [/^\/runsheet/, "Open the run-sheet"], [/^\/command/, "Open the event board"], [/^\/closure/, "Open the Closure page"], [/^\/vendor/, "Open your booking"],
  [/^\/integrations/, "Open Integrations"], [/^\/control|^\/settings|\/settings$/, "Open Settings"], [/dashboard/, "Open your studio"],
];
export function buttonLabel(path) { const hit = LABELS.find(([re]) => re.test(path)); return hit ? hit[1] : "Open in Helm"; }

const originOf = (app) => { const m = /^(https?:\/\/[a-z0-9.-]+(?::\d{1,5})?)/i.exec(String(app || "")); return (m ? m[1] : L.SITE).toLowerCase(); };
const GREET = /^(hi|hello|dear)\b[^\n]{0,100},$/i, SIGN = /^(- ?The Helm team|Thank you,|Thanks,|Regards,|Warm regards,)/i;
const MAIL = /^[^\s@<>"',;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$/;
const PAIR = /^([A-Z0-9][^:\n]{0,40}?):\s+(\S[^\n]*)$/, ITEM = /^\s*- (\S.*)$/, STEP = /^\s*\d{1,2}\. (\S.*)$/;

const list = (items, tag) => row(`<${tag} style="margin:0;padding:0 0 0 20px;">${items.map((t) => `<li style="margin:0 0 6px;">${t}</li>`).join("")}</${tag}>`, "0 0 18px");
const quoted = (t) => `<tr><td style="padding:0 0 22px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td bgcolor="${C.brandSoft}" style="background:${C.brandSoft};border-left:3px solid ${C.accentEdge};border-radius:0 10px 10px 0;padding:14px 18px;font-family:${F};font-size:15px;line-height:23px;color:${C.ink};word-break:break-word;">${e(t).replace(/\n/g, "<br>")}</td></tr></table></td></tr>`;
const smallHead = (t) => row(L.strong(arrows(e(t))), "0 0 8px");
const eyebrow = (studio) => `<tr><td style="padding:0 0 14px;"><span style="display:inline-block;background:${C.brandSoft};color:${C.brand};font-family:${F};font-size:12px;line-height:16px;font-weight:700;letter-spacing:.04em;border-radius:99px;padding:5px 12px;">${e(studio)}</span></td></tr>`;

/** o: { studio (null = Helm itself), app (Helm's own address), footer: { html }, quotes: string[] } -> a full HTML document */
export function designFromText(subject, text, o = {}) {
  const origin = originOf(o.app), foot = String((o.footer && o.footer.html) || ""), links = !foot || /<a\s/i.test(foot);
  const own = new RegExp("(?:" + [...new Set([origin, L.SITE])].map((x) => x.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|") + ")(?:[/?#][^\\s<>\"'()]*[^\\s<>\"'().,;:!?]|/)?(?![a-z0-9.@-])", "gi");
  const hasOwn = (t) => { own.lastIndex = 0; const r = own.test(t); own.lastIndex = 0; return r; };
  let src = String(text || "").replace(/[-]/g, "").replace(/\r/g, "");
  const kept = [];
  for (const q of Array.isArray(o.quotes) ? o.quotes : []) {
    const t = String(q || ""); if (!t) continue;
    const at = src.lastIndexOf(":\n" + t); if (at < 0) continue;
    src = src.slice(0, at + 2) + "" + kept.length + "" + src.slice(at + 2 + t.length); kept.push(t);
  }
  let button = false;
  const inline = (t) => {                                  // escaped text; our own links become links
    let out = "", last = 0; own.lastIndex = 0;
    if (links) for (let m; (m = own.exec(t));) { out += arrows(e(t.slice(last, m.index))) + L.link(e(m[0]), e(m[0].replace(/^https?:\/\/(www\.)?/i, "").split("?")[0].slice(0, 60))); last = m.index + m[0].length; }
    return out + arrows(e(t.slice(last)));
  };
  const withLink = (t) => {                                // a line / paragraph that leads to one of our pages -> lead + button
    own.lastIndex = 0; const m = links ? own.exec(t) : null; if (!m) return "";
    const url = m[0], path = url.replace(/^https?:\/\/[^/?#]+/i, "") || "/", before = t.slice(0, m.index), after = t.slice(m.index + url.length);
    own.lastIndex = m.index + url.length; if (own.exec(t)) return "";
    let lead = before, label = /^plan and billing/i.test(before.trim()) ? "Open plan and billing" : buttonLabel(path);
    const paren = /^(?:([\s\S]*)\n)?([^\n]{2,40}) \($/.exec(before);       // "Open billing (https://...)" = a link with its own words
    if (paren && /^\)/.test(after)) { lead = paren[1] || ""; label = paren[2].trim(); }
    else if (after.trim() && !/^\s*\(([^()\n]{1,60})\)\.?$/.test(after)) return "";
    lead = lead.trim().replace(/\s*:$/, "");
    const tail = (/\(([^()\n]{1,60})\)/.exec(paren && /^\)/.test(after) ? "" : after) || [])[1] || "";
    const same = lead.toLowerCase().replace(/[^a-z ]/g, "") === label.toLowerCase().replace(/[^a-z ]/g, "");
    if (button) return row((same || !lead ? "" : inline(lead).replace(/\n/g, "<br>") + ": ") + L.link(e(url), e(label)), "0 0 16px");
    button = true;
    if (lead && !same && !/[.!?:]$/.test(lead)) lead += ":";
    return (lead && !same ? row(inline(lead).replace(/\n/g, "<br>"), "0 0 14px") : "") + L.button(e(url), e(label)) +
      (tail ? row(L.strong(e(tail.charAt(0).toUpperCase() + tail.slice(1))), "0 0 16px") : "") + L.fallback(e(url));
  };
  const clean = (s) => String(s || "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
  const paras = src.split(/\n{2,}/).map((p) => p.replace(/^\n+|\s+$/g, "")).filter(Boolean);
  if (paras.length > 1 && clean(paras[0]) === clean(subject)) paras.shift();   // the mail began with its own title
  let html = "", pre = "";
  for (let i = 0; i < paras.length; i++) {
    let lines = paras[i].split("\n");
    if (GREET.test(lines[0])) { html += row(inline(lines[0]), "0 0 12px"); lines = lines.slice(1); if (!lines.length) continue; }
    const p = lines.join("\n"), q = /^(\d+)$/;
    if (!pre && !SIGN.test(p)) pre = p.replace(/https?:\/\/\S+/g, "").replace(/[-]/g, "").replace(/\s+/g, " ").replace(/[:(\s]+$/, "").slice(0, 140);
    if (i === paras.length - 1 && SIGN.test(p) && lines.length <= 2) { html += row(inline(lines.map((x) => x.replace(/^- ?/, "")).join("\n")).replace(/\n/g, "<br>"), "0 0 18px", `color:${C.ink};font-weight:600;`); continue; }
    // "(a remark)" under a table stays a small line below it
    const remark = lines.length >= 3 && /^\([^\n]+\)$/.test(lines[lines.length - 1]) ? lines.pop() : "";
    if (lines.length >= 2 && lines.every((l) => PAIR.test(l)) && !hasOwn(p)) {
      html += L.facts(lines.map((l) => { const m = PAIR.exec(l), v = m[2].trim(), mail = links && MAIL.test(v);
        return [e(m[1].trim()), v === "-" ? `<span style="color:${C.faint};font-weight:400;">Not given</span>` : mail ? L.link("mailto:" + e(v), e(v)) : arrows(e(v))]; })) + (remark ? row(inline(remark), "0 0 18px", `font-size:13px;line-height:20px;color:${C.muted};`) : "");
      continue;
    }
    if (remark) lines.push(remark);
    // runs of the same kind of line inside one paragraph
    let buf = [];
    const flush = () => { if (!buf.length) return; const t = buf.join("\n"); buf = []; html += withLink(t) || row(inline(t).replace(/\n/g, "<br>"), "0 0 18px"); };
    for (let k = 0; k < lines.length; k++) {
      const kind = ITEM.test(lines[k]) && !SIGN.test(lines[k]) ? ITEM : STEP.test(lines[k]) ? STEP : null;
      const isQ = q.exec(lines[k]);
      if (isQ) { const h = buf.pop(); flush(); if (h) html += smallHead(h); html += kept[+isQ[1]] === "-" ? row("Not given", "0 0 18px") : quoted(kept[+isQ[1]]); continue; }
      if (!kind) { buf.push(lines[k]); continue; }
      const head = buf.length === 1 && /:$/.test(buf[0]) ? buf.pop() : ""; flush(); if (head) html += smallHead(head);
      const items = []; while (k < lines.length && kind.test(lines[k])) { const t = kind.exec(lines[k++])[1], l = kind === ITEM && /^([A-Z][^:\n]{1,40}): (?=\S)/.exec(t); items.push(l ? L.strong(e(l[1]) + ":") + " " + inline(t.slice(l[0].length)) : inline(t)); } k--;
      html += list(items, kind === ITEM ? "ul" : "ol");
    }
    if (buf.length >= 2 && /:$/.test(buf[0]) && buf[0].length <= 40 && !hasOwn(buf.join("\n"))) { html += smallHead(buf[0]) + (buf.slice(1).join("\n").trim() === "-" ? row("Not given", "0 0 18px") : quoted(buf.slice(1).join("\n"))); buf = []; }
    flush();
  }
  const studio = String(o.studio || "").replace(/\s+/g, " ").trim().slice(0, 80);
  const inner = (studio && studio !== "Helm" ? eyebrow(studio) : "") + L.h1(arrows(e(subject))) + html +
    (foot ? `<tr><td class="rule" style="border-top:1px solid ${C.rule};padding:0 0 0;">${foot.replace("margin:24px 0 0;", `margin:16px 0 0;font-family:${F};`)}</td></tr>` : "");
  const doc = L.layout(subject, pre, inner, { site: origin, sub: studio ? "" : undefined });
  // security alerts: not one web address in the whole document - no links, no logo picture, no namespace lines
  return links ? doc : doc.replace(/<td width="40"[\s\S]*?<\/td>\s*/i, "").replace(/<img\b[^>]*>/gi, "").replace(/<\/?a\b[^>]*>/gi, "").replace(/ xmlns(?::\w+)?="[^"]*"/g, "").replace("padding-left:12px;", "");
}
/** true when html is a whole designed document (nothing to add) */
export const isDocument = (html) => /<(?:!doctype|html|body)\b/i.test(String(html || ""));
