/* lead-opened.js (R303) - which leads THIS person has already opened, for the blue "not opened yet" dot on Leads.
   Kept in this browser only, per signed-in person: lead ids and nothing else (no names, no phone numbers).
   A lead counts as opened when its card, its client page or its edit form was opened, or when you added / moved it.
   Storage blocked or full = no dot is ever wrong in a harmful way: the page works the same, the dot just stays. */
(function (root) {
  "use strict";
  var KEY = "helm.leads.opened:", MAX = 1500;
  var mem = {};                                   // used when the browser refuses storage
  function uid() { try { var u = root.BPStore && root.BPStore.auth && root.BPStore.auth.user && root.BPStore.auth.user(); return u && u.id ? String(u.id) : "local"; } catch (e) { return "local"; } }
  function read() {
    var k = KEY + uid();
    try { var v = JSON.parse(root.localStorage.getItem(k) || "[]"); if (Array.isArray(v) && v.length) return v.filter(function (x) { return typeof x === "string"; }); } catch (e) {}
    return mem[k] || [];
  }
  function mark(id) {
    id = String(id == null ? "" : id); if (!id) return false;
    var l = read(); if (l.indexOf(id) !== -1) return false;
    l = l.concat(id).slice(-MAX); mem[KEY + uid()] = l;
    try { root.localStorage.setItem(KEY + uid(), JSON.stringify(l)); } catch (e) {}
    return true;
  }
  // the dot: a lead still in "New" that this person has not opened
  function isNew(lead, opened) { return !!lead && (lead.status || "new") === "new" && (opened || read()).indexOf(String(lead.id)) === -1; }
  var api = { list: read, mark: mark, isNew: isNew };
  root.HelmLeadOpened = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof window !== "undefined" ? window : globalThis);
