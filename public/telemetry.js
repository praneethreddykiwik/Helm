/* ============================================================================
 * telemetry.js — bounded, env-aware client error reporting (OBS-01).
 * ---------------------------------------------------------------------------
 * The app is a static site talking directly to Supabase, so there is no server
 * to collect errors. This module is the INTEGRATION POINT for a browser error
 * reporter (e.g. Sentry) plus a global error/rejection capture. It is a NO-OP
 * without a DSN (the DSN lives in config.js - public by design, no secret here).
 *
 * STATUS: R45 - LIVE (errors only): public/config.js carries the DSN of the Sentry
 * project "helm"; no tracing, no replay, no profiling (plain bundle.min.js).
 *
 * Enable by setting BEFORE this script loads:
 *     window.HELM_TELEMETRY = { dsn: 'https://…', env: 'production', release: 'YYYY-MM-DD' };
 * and (optionally) loading a reporter SDK that exposes window.Sentry.
 *
 * SAFETY: never logs access tokens, the anon/JWT key, OTP codes, or full PII.
 * ========================================================================== */
(function () {
  'use strict';
  // r21: read LAZILY - config.js (which sets window.HELM_TELEMETRY) loads right AFTER this file on every page,
  // so the DSN is looked up when a report is sent / at DOMContentLoaded, not only at parse time.
  var CFG = {}, ENABLED = false;
  function refresh() {
    var c = (typeof window !== 'undefined' && window.HELM_TELEMETRY) || {};
    CFG = (c && typeof c === 'object') ? c : {};
    ENABLED = typeof CFG.dsn === 'string' && /^https:\/\/[0-9A-Za-z]{1,64}@o\d{1,20}\.ingest(\.[a-z]{2})?\.sentry\.io\/\d{1,20}$/.test(CFG.dsn)
      // r26: never from a developer's own machine (config.js sets env "development" on localhost) unless asked
      && !(CFG.env === 'development' && !CFG.allowDev);
    return ENABLED;
  }
  refresh();

  // Redact anything that looks like a token/JWT/OTP/email/phone from a string.
  // Client links carry bearer tokens in the URL itself, so these are scrubbed too
  // (audit Phase 9): the <ref> of /<studio>/<invite|quote|proposal|portal|work|booklet>/<ref>,
  // the slug of /i/<slug>, query/fragment tokens (?token= &t= #access_token= …) and
  // any bare UUID (approval / portal / crew / proposal tokens are UUIDs).
  var LINK_PATH = /(\/[a-z0-9-]{1,40}\/(?:invite|quote|proposal|portal|work|booklet)\/)[^\/?#\s"'<>]+/gi;
  var INVITE_PATH = /(\/i\/)[^\/?#\s"'<>]+/g;
  // r26: + quote / invite / lead ids, e-mail / phone / OTP / captcha pass values passed in a query
  var QUERY_TOKEN = /([?&#;](?:token|t|k|ref|slug|code|key|access_token|refresh_token|provider_token|provider_refresh_token|quote|quote_id|q|invite|lead|lead_id|pass|captcha|otp|email|phone|mobile)=)[^&#\s"'<>]*/gi;
  // r26: money - an amount with its currency (Rs / INR / USD / AED / symbols) never leaves the browser
  var MONEY = /(?:\u20b9|\bRs\.?|\bINR|\bUSD|\bAED|\bUS\$|\$|\u20ac|\u00a3)\s?\d[\d,]*(?:\.\d+)?|\b\d[\d,]*(?:\.\d+)?\s?(?:INR|USD|AED|rupees)\b/gi;
  var UUID = /\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b/gi;
  // E2E-1226 (PP-05): Indian tax ids, street addresses and people's names. Kept CONSERVATIVE so error text stays readable:
  //   GSTIN (15) before PAN (10, the GSTIN's middle); an address only when a house number is followed by a street word
  //   (Road / Street / Nagar / Colony ...) - with the town words and a 6-digit PIN after it; a name only after a person
  //   word (Client / Guest / Bride / Mr / Dear ...) as 2-4 Capitalised words, or as the value of a name / address field.
  var GSTIN = /\b\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]\b/g;
  var PAN = /\b[A-Z]{5}\d{4}[A-Z]\b/g;
  var STREET = /\b\d{1,5}[A-Za-z]?(?:[\/-]\d{1,5}[A-Za-z]?)*,?\s+(?:[A-Za-z0-9.]+\s+){0,4}(?:Road|Rd|Street|St|Lane|Ln|Marg|Nagar|Colony|Avenue|Ave|Layout|Cross|Main|Block|Sector|Hills|Enclave|Vihar|Society|Apartments?|Towers?|Residency|Circle|road|street|lane|marg|nagar|colony|layout)\b\.?(?:,?\s+[A-Z][A-Za-z]+){0,3}(?:,?\s+\d{6}\b)?/g;
  var PERSON = /\b((?:[Cc]lient|[Cc]ustomer|[Gg]uest|[Bb]ride|[Gg]room|[Hh]ost|[Cc]ontact|[Dd]ear)\s*:?\s+)[A-Z][a-z]+(?:\s+[A-Z][a-z]+){1,3}\b/g;
  var HONORIFIC = /\b((?:Mr|Mrs|Ms|Miss|Dr|Smt|Shri|Sri)\.?\s+)[A-Z][a-z]+(?:\s+[A-Z][a-z]+){0,3}\b/g;
  var PII_FIELD = /\b((?:client|full|first|last|contact|guest|host|bride|groom|couple|display)_?names?|address(?:_?line\d?)?|street|venue_?address|pan|gstin)\b(["']?\s*[:=]\s*["']?)(?!\[)[^"'\n&;}\]]{1,120}/gi;
  function redact(s) {
    if (s == null) return s;
    try {
      return String(s)
        .replace(LINK_PATH, '$1[REDACTED]')
        .replace(INVITE_PATH, '$1[REDACTED]')
        .replace(QUERY_TOKEN, '$1[REDACTED]')
        .replace(UUID, '[UUID_REDACTED]')
        .replace(/eyJ[A-Za-z0-9._-]{10,}/g, '[JWT_REDACTED]')
        .replace(/(access_token|refresh_token|apikey|api_key|authorization|bearer)["':=\s]+[^\s"'&]+/gi, '$1=[REDACTED]')
        // G (audit 2026-11-18): a bare "token=abc" / "secret: abc" / {"password":"abc"} in free text (not after ? or &)
        // kept its value. Needs an explicit = or : so "token expired" still reads normally.
        .replace(/\b(token|id_token|secret|client_secret|password|passwd|pwd|signature|sig)\b(["']?\s*[:=]\s*["']?)(?!\[)[^\s"'&,;)}\]]+/gi, '$1$2[REDACTED]')
        .replace(/\b\d{6}\b(?=.*\botp\b)/gi, '[OTP_REDACTED]')
        .replace(/(\botp\b[\s"':=]{1,3})\d{4,8}\b/gi, '$1[OTP_REDACTED]')   // R140: "otp=123456" / "OTP: 123456" (code AFTER the word)
        .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[EMAIL_REDACTED]')
        .replace(PII_FIELD, function (m, k, sep) { return k + sep + '[REDACTED]'; })   // E2E-1226 (PP-05): name / address / PAN / GSTIN fields
        .replace(GSTIN, '[GSTIN_REDACTED]')
        .replace(PAN, '[PAN_REDACTED]')
        .replace(STREET, '[ADDRESS_REDACTED]')
        .replace(PERSON, '$1[NAME_REDACTED]')
        .replace(HONORIFIC, '$1[NAME_REDACTED]')
        .replace(MONEY, '[AMOUNT_REDACTED]')
        .replace(/\b(?:\+?\d[ -]?){9,13}\d\b/g, '[PHONE_REDACTED]');
    } catch (e) { return '[unredactable]'; }
  }

  // r26: a URL FIELD (request url, navigation from/to, fetch/xhr url) loses its whole query string and
  // fragment - only an asset version "?v=N" is kept (it names the file, not a person). Free text keeps
  // ordinary queries (redact() above still scrubs token-like values in them).
  function stripUrl(u) {
    if (typeof u !== 'string') return u;
    var m = /^([^?#]*)(\?[^#]*)?(#.*)?$/.exec(u);
    if (!m) return redact(u);
    var q = m[2] && /^\?v=\d{1,9}$/.test(m[2]) ? m[2] : '';
    return redact(m[1]) + q;
  }
  var URL_KEYS = /^(url|from|to|href)$/i;
  // E2E-1226 (PP-05): a logged object's name / address / PAN / GSTIN field loses its whole value
  var PII_KEYS = /^(?:(?:client|full|first|last|contact|guest|host|bride|groom|couple|display)_?)?names?$|address|^street$|^pan$|^gstin$/i;
  // R140: console breadcrumbs keep what was logged in crumb.data.arguments (an ARRAY), and extra can hold
  // arrays / objects - so every string INSIDE them is scrubbed too (bounded: 3 levels, 20 items, 50 keys).
  function scrub(v, depth) {
    if (typeof v === 'string') return redact(v);
    if (typeof v === 'number') return redact(String(v)) === String(v) ? v : '[REDACTED]';
    if (!v || typeof v !== 'object') return v;
    if (depth >= 3) return '[object]';
    if (Array.isArray(v)) return v.slice(0, 20).map(function (x) { return scrub(x, depth + 1); });
    var o = {};
    Object.keys(v).slice(0, 50).forEach(function (k) {
      o[redact(k)] = (typeof v[k] === 'string' && URL_KEYS.test(k)) ? stripUrl(v[k]) : (typeof v[k] === 'string' && v[k] && PII_KEYS.test(k)) ? '[REDACTED]' : scrub(v[k], depth + 1);
    });
    return o;
  }
  // Breadcrumbs (navigation from/to, fetch/xhr url, console/ui messages) carry
  // URLs with client-link tokens — scrub every string field of crumb.data.
  function redactBreadcrumb(crumb) {
    try {
      if (!crumb) return crumb;
      if (crumb.message) crumb.message = redact(crumb.message);
      // E2E-1226 (PP-05): a ui.click / ui.input crumb is a CSS selector - its attribute values (aria-label, title, placeholder,
      // alt, value, name ...) carry what is on screen ("Delete Priya Sharma"); only the attribute names are kept
      if (typeof crumb.message === 'string' && /^ui\./.test(String(crumb.category || ''))) crumb.message = crumb.message.replace(/\[([\w:-]+)\s*[~|^$*]?=\s*(?:"[^"]*"|'[^']*'|[^\]]*)\]/g, '[$1]');
      if (crumb.data && typeof crumb.data === 'object') crumb.data = scrub(crumb.data, 0);   // R140: arrays / objects too
    } catch (e) {}
    return crumb;
  }
  // r26: errors that come from browser add-ons / injected scripts, never from Helm
  var EXT_URL = /(chrome|moz|safari|safari-web|ms-browser)-extension:\/\/|webkit-masked-url:|extension:\/\/|^chrome:\/\//i;
  function fromExtension(ev) {
    try {
      var vals = (ev && ev.exception && ev.exception.values) || [];
      for (var i = 0; i < vals.length; i++) {
        var fr = (vals[i] && vals[i].stacktrace && vals[i].stacktrace.frames) || [];
        for (var j = 0; j < fr.length; j++) if (fr[j] && EXT_URL.test(String(fr[j].filename || fr[j].abs_path || ''))) return true;
      }
    } catch (e) {}
    return false;
  }
  // Every URL-bearing field of a Sentry event: message, request url / query /
  // Referer header, transaction name, exception values, breadcrumbs.
  /* R233b (review): once Sentry runs, ITS handler records an unhandled rejection of a plain Supabase error object as
     "Object captured as promise rejection with keys: code, details, hint, message" (one issue for every database error).
     Name it by its code instead and split the grouping by code, like report() does. */
  function sdkPlainObject(ev) {
    try {
      var ex = ev.exception && ev.exception.values && ev.exception.values[0], ser = ev.extra && ev.extra.__serialized__;
      if (!ex || !/^Object captured as/.test(String(ex.value || '')) || !ser || typeof ser !== 'object' || ser.code == null) return;
      var code = String(ser.code).slice(0, 40);
      ex.value = '[sdk] ' + code + ' ' + String(ser.message == null ? '' : ser.message).slice(0, 300);
      ev.fingerprint = ['{{ default }}', 'sdk', code];
      ev.tags = ev.tags || {}; ev.tags.pg_code = code;
    } catch (e) {}
  }
  function redactEvent(ev) {
    try {
      if (!ev) return ev;
      if (fromExtension(ev)) return null;   // r26: drop add-on noise (Sentry: returning null = not sent)
      sdkPlainObject(ev);   // R233b: before the redaction below, so the new text is redacted too
      if (ev.message) ev.message = redact(ev.message);
      if (ev.transaction) ev.transaction = stripUrl(ev.transaction);
      // r26: no person on an event - at most an opaque id, never e-mail / name / IP
      if (ev.user) ev.user = ev.user.id ? { id: String(ev.user.id).slice(0, 64) } : undefined;
      if (ev.extra && typeof ev.extra === 'object') ev.extra = scrub(ev.extra, 0);   // R140: arrays / objects too
      if (ev.request) {
        if (ev.request.url) ev.request.url = stripUrl(ev.request.url);
        if (ev.request.data) ev.request.data = '[REDACTED]';
        if (ev.request.query_string) ev.request.query_string = '[REDACTED]';
        if (ev.request.cookies) ev.request.cookies = '[REDACTED]';
        if (ev.request.headers) {
          Object.keys(ev.request.headers).forEach(function (k) {
            if (/^(referer|referrer|authorization|cookie)$/i.test(k)) ev.request.headers[k] = '[REDACTED]';
            else if (typeof ev.request.headers[k] === 'string') ev.request.headers[k] = redact(ev.request.headers[k]);
          });
        }
      }
      if (ev.exception && ev.exception.values) ev.exception.values.forEach(function (v) {
        if (v && v.value) v.value = redact(v.value);
        // R32 CLI-02: each stack frame names the page it ran on - e.g. approve.html?token=<uuid> - so the
        // frame file / path loses its query + fragment and link tokens like every other URL field
        var fr = v && v.stacktrace && v.stacktrace.frames;
        if (Array.isArray(fr)) fr.forEach(function (f) {
          if (!f) return;
          if (typeof f.filename === 'string') f.filename = stripUrl(f.filename);
          if (typeof f.abs_path === 'string') f.abs_path = stripUrl(f.abs_path);
          if (typeof f.module === 'string') f.module = redact(f.module);
        });
      });
      var crumbs = ev.breadcrumbs && (Array.isArray(ev.breadcrumbs) ? ev.breadcrumbs : ev.breadcrumbs.values);
      if (Array.isArray(crumbs)) crumbs.forEach(redactBreadcrumb);
    } catch (e) {}
    return ev;
  }

  /* R233 (PROD-ERRORS-2026-10-29, Sentry HELM-5): a Supabase error is a plain object {code, details, hint, message}. Sent
     as it is, Sentry shows "Object captured as exception with keys: code, details, hint, message" - no stack, and every
     different database failure lands in ONE issue. A non-Error is now wrapped in a real Error named after the kind, with
     the (redacted) code + message as its text and the code as a tag, so each failure groups on its own. */
  function asError(kind, payload) {
    try {
      if (payload instanceof Error) return { err: payload, code: '' };
      var code = (payload && typeof payload === 'object' && payload.code != null) ? String(payload.code).slice(0, 40) : '';
      var msg = payload && typeof payload === 'object' ? (payload.message || payload.reason || '') : payload;
      var e = new Error('[' + kind + '] ' + (code ? code + ' ' : '') + String(redact(String(msg == null ? '' : msg)) || 'non-error value').slice(0, 300));
      e.name = kind === 'unhandledrejection' ? 'UnhandledRejection' : 'HelmError';
      if (payload && typeof payload === 'object' && typeof payload.stack === 'string') e.stack = payload.stack;
      return { err: e, code: code };
    } catch (x) { return { err: payload, code: '' }; }
  }
  function sendToSentry(kind, payload, safe) {
    var w = asError(kind, payload), ctx = { extra: safe };
    // R233b (review): Sentry groups an event that has a stack by its stack alone, and every wrapped error is made right here,
    // so without a fingerprint every database failure from one caller still lands in ONE issue. Split them by kind + code.
    if (w.code) { ctx.tags = { pg_code: w.code }; ctx.fingerprint = ['{{ default }}', String(kind || ''), w.code]; }
    window.Sentry.captureException(w.err, ctx);
  }
  function report(kind, payload) {
    refresh();
    var safe = {
      kind: kind,
      env: CFG.env || 'unknown',
      release: CFG.release || null,
      at: new Date().toISOString(),
      url: (typeof location !== 'undefined') ? redact(location.pathname) : null, // path only, never query (no PII/tokens in URL)
      message: redact(payload && (payload.message || payload.reason || payload)),
      stack: redact(payload && payload.stack),
    };
    if (!ENABLED) { if (CFG.debug) console.debug('[telemetry:noop]', safe); return; }
    try {
      if (window.Sentry && typeof window.Sentry.captureException === 'function') {
        sendToSentry(kind, payload, safe);
      } else if (pending.length < 10) {
        // r26: the SDK is still loading - keep the first few and send them once it is ready (never a
        // hand-made beacon to the DSN: that is not Sentry's format and would carry no redaction hooks)
        pending.push([kind, payload, safe]);
        loadSentry();   // R316: an error before the idle load - load the SDK now so it is sent promptly
      }
    } catch (e) { /* telemetry must never break the app */ }
  }
  var pending = [];
  function flushPending() {
    var list = pending; pending = [];
    try { list.forEach(function (p) { sendToSentry(p[0], p[1], p[2]); }); } catch (e) {}
  }
  // R45: the owner's one-click check that monitoring works - STAGING ONLY. Open the staging site with ?sentry_test=1
  // and, once Sentry is running, ONE test error is thrown (once per browser tab); it shows in Sentry -> Issues with
  // environment "staging". Does nothing on helm.events (production), previews, localhost, or without the flag.
  var STAGING_TEST_HOST = 'helm-v01.vercel.app', testErrorDone = false;
  function stagingTestError() {
    try {
      var h = String((typeof location !== 'undefined' && location.hostname) || '').toLowerCase();
      if (testErrorDone || CFG.env !== 'staging' || h !== STAGING_TEST_HOST) return;
      if (!/[?&]sentry_test=1(?:&|$)/.test(String(location.search || ''))) return;
      testErrorDone = true;
      try { if (window.sessionStorage.getItem('helm_sentry_test')) return; window.sessionStorage.setItem('helm_sentry_test', '1'); } catch (e) {}
      setTimeout(function () { throw new Error('Helm Sentry test error (staging, ?sentry_test=1) - safe to ignore'); }, 0);
    } catch (e) {}
  }
  // r26: performance tracing is capped at 10% (0 = off, the default; the plain bundle has no tracing anyway)
  function traceRate(v) { var n = Number(v); return n > 0 ? Math.min(n, 0.1) : 0; }

  // When a DSN is configured but no reporter SDK is present yet, lazy-load the Sentry
  // browser SDK and init it (redaction-aware via beforeSend). Completely NO-OP when no
  // DSN is set. The script is served from our own origin (/vendor/, covered by script-src 'self';
  // R138 - see public/vendor/README.md for how the file was made and verified).
  // connect-src allows ONLY the DSN's exact ingest host (audit run-3 client/csp: a
  // *.ingest.sentry.io wildcard lets any Sentry org receive data). scripts/gen-csp.mjs reads
  // the DSN from config.js and writes that one host into vercel.json + public/_headers.
  var SENTRY_SRC = '/vendor/sentry-10.78.0.bundle.min.js';  // R138: self-hosted copy (no outside CDN); R140: 8.55.2 -> 10.78.0
  var SENTRY_SRI = 'sha384-0hZhlJ3au+QHKyEFlFRSWB9AzzkYTyqT+obBPo2Sjxy/us6VDdbKsJ8v2+3DAqoh';
  var sentryArmed = false, sentryReady = false;
  function loadSentry() {
    refresh();
    if (sentryArmed || !ENABLED || (typeof window === 'undefined') || window.Sentry || CFG.loadSentry === false) return;
    sentryArmed = true;
    try {
      var sc = document.createElement('script');
      // Pinned, self-hosted bundle WITH Subresource Integrity (audit run-3
      // supply-chain/telemetry/sentry-cdn-script-no-sri): the browser refuses to run
      // the file unless its bytes hash to this value.
      // R140: the 10.78.0 CDN file was downloaded 2026-11-11 and matched Sentry's published sha384
      // (5/nIGpua...); only its last line ("//# sourceMappingURL=bundle.min.js.map") was removed so
      // DevTools stops asking for a map we do not ship. This hash is of that self-hosted file.
      // Changing the version means a new vendor file + this hash (public/vendor/README.md).
      sc.src = SENTRY_SRC;
      sc.integrity = SENTRY_SRI;
      sc.crossOrigin = 'anonymous';
      sc.onload = function () {
        try {
          if (window.Sentry && window.Sentry.init) {
            window.Sentry.init({
              dsn: CFG.dsn,
              environment: CFG.env || 'production',
              release: CFG.release || undefined,
              sampleRate: 1.0,                                  // every error
              // R140: SDK v9+ treats ANY defined tracesSampleRate (even 0) as "tracing on"; leave it out when off
              tracesSampleRate: traceRate(CFG.tracesSampleRate) || undefined, // undefined (off) or (0 .. 0.1]
              sendDefaultPii: false,                            // v10: also means no IP-address inference
              maxBreadcrumbs: 30,
              // r26: noise that is never a Helm bug (browser quirks, add-ons, the visitor's own network)
              ignoreErrors: ['ResizeObserver loop limit exceeded', 'ResizeObserver loop completed with undelivered notifications',
                /^Script error\.?$/, 'Non-Error promise rejection captured', /AbortError/, /The user aborted a request/,
                'Failed to fetch', 'Load failed', 'NetworkError when attempting to fetch resource.', /^Network request failed/,
                /webkit-masked-url/, /__gCrWeb/, /instantSearchSDKJSBridgeClearHighlight/],
              denyUrls: [/extensions\//i, /^chrome:\/\//i, /^chrome-extension:\/\//i, /^moz-extension:\/\//i, /^safari(-web)?-extension:\/\//i, /webkit-masked-url/i],
              beforeSend: redactEvent,
              beforeBreadcrumb: redactBreadcrumb
            });
            sentryReady = true;
            flushPending();
            stagingTestError();
          }
        } catch (e) {}
      };
      document.head.appendChild(sc);
    } catch (e) { /* never break the app */ }
  }

  // ---- user-facing error toast (via BPUI from store-api.js, when loaded) ----
  // Non-spammy: at most one "Something went wrong — Reload" toast per 10s, and
  // never for known noise (ResizeObserver loop warnings, browser-extension
  // errors, opaque cross-origin "Script error.", aborted requests).
  var lastToastAt = 0;
  var EXT_RE = /(chrome|moz|safari|safari-web|ms-browser)-extension:\/\/|webkit-masked-url:|extension:\/\//i;
  function isNoise(msg, file, stack, err) {
    var m = String(msg || '');
    if (/ResizeObserver loop/i.test(m)) return true;
    if (/^Script error\.?$/i.test(m.trim()) || (!m && !stack && !file)) return true;   // cross-origin, no detail
    if (EXT_RE.test(String(file || '')) || EXT_RE.test(String(stack || ''))) return true;
    if (err && (err.name === 'AbortError' || /aborted|The user aborted/i.test(m))) return true;
    return false;
  }
  function showErrorToast() {
    try {
      var UI = window.BPUI;
      if (!UI || typeof UI.toast !== 'function') return;
      var t = Date.now();
      if (t - lastToastAt < 10000) return;   // de-dupe within 10s
      lastToastAt = t;
      UI.toast('Something went wrong.', { type: 'err', timeout: 10000,
        action: { label: 'Reload', onClick: function () { location.reload(); } } });
    } catch (e) { /* never break the app */ }
  }

  if (typeof window !== 'undefined') {
    window.addEventListener('error', function (e) {
      var err = e && e.error, msg = (e && e.message) || (err && err.message) || '';
      if (isNoise(msg, e && e.filename, err && err.stack, err)) return;
      if (!sentryReady) report('error', err || { message: msg });   // once Sentry runs it records this itself (no double)
      showErrorToast();
    });
    window.addEventListener('unhandledrejection', function (e) {
      var r = e && e.reason, msg = r && (r.message || (typeof r === 'string' ? r : '')) || '';
      if (isNoise(msg || 'rejection', null, r && r.stack, r)) return;
      if (!sentryReady) report('unhandledrejection', r);
      showErrorToast();
    });
    window.HelmTelemetry = { report: report, redact: redact, stripUrl: stripUrl, redactEvent: redactEvent, redactBreadcrumb: redactBreadcrumb, enabled: ENABLED,
      isEnabled: function () { return refresh(); } };
    // R316 (speed): the ~90 KB SDK used to load the moment this file ran, competing with the page's own scripts and data
    // while the page opened. It now loads once the page has finished loading and the browser is idle (at most 4 s later),
    // or at once if an error happens first (report() below) - errors before that are kept in 'pending' and sent, as before.
    var whenIdle = function () { try { if (window.requestIdleCallback) window.requestIdleCallback(loadSentry, { timeout: 4000 }); else setTimeout(loadSentry, 1500); } catch (e) { loadSentry(); } };
    if (document.readyState === 'complete') whenIdle(); else window.addEventListener('load', whenIdle);
    window.addEventListener('DOMContentLoaded', function () { try { refresh(); window.HelmTelemetry.enabled = ENABLED; } catch (e) {} });   // the DSN from config.js, read at the same moment as before
  }
})();
