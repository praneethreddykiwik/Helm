/* R308 (17 Dec 2026): the menu follows how a studio thinks: Studio, Quotes & money, Floor plans, Team, Messages & reminders, Data.
 * A card belongs to a section through classify(); hash links to one card are in CARDAT; folded parts (details, folded matrix rows)
 * open by themselves for search, links, errors and "Go to Save". Section keys are stable (saved in the browser, tours, search).
 * Settings split (preview): groups the existing cards into sub-pages with a left
 * sub-nav, a universal smart settings search (settings-search-core.js), and #section deep links. Layout-only: it never changes
 * a setting, never removes an element, and never touches the `hidden` attribute that
 * the page's own JS uses for permissions. It drives the existing tab buttons. */
(function(){
  "use strict";
  var app=document.getElementById("app"); if(!app) return;
  // icon paths (24x24, stroke) drawn with the DOM API, no HTML strings
  var IC={
    home:"M3 11l9-7 9 7M5 10v10h14V10",
    card:"M3 6h18v12H3zM3 10h18",
    link:"M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1",
    tag:"M3 12V4h8l10 10-8 8zM7.5 8.5h.01",
    menu:"M4 6h16M4 12h16M4 18h10",
    grid:"M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z",
    upload:"M12 16V4M7 9l5-5 5 5M4 20h16",
    users:"M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM2 21a7 7 0 0 1 14 0M17 11a3 3 0 1 0 0-6M22 21a6 6 0 0 0-4-5.6",
    key:"M15 7a4 4 0 1 1-3.9 5H3v4h3v-2h3v-2h2.1A4 4 0 0 1 15 7z",
    shield:"M12 3l7 3v5c0 4.5-3 7.5-7 9-4-1.5-7-4.5-7-9V6z",
    bell:"M6 8a6 6 0 0 1 12 0c0 7 3 8 3 8H3s3-1 3-8M10 20a2 2 0 0 0 4 0",
    clock:"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2",
    image:"M3 5h18v14H3zM3 16l5-5 4 4 3-3 6 6M15.5 9.5h.01",
    pin:"M12 21s-7-6.2-7-12a7 7 0 0 1 14 0c0 5.8-7 12-7 12zM12 11a2 2 0 1 0 0-4 2 2 0 0 0 0 4z",
    layout:"M3 3h18v18H3zM3 9h18M9 9v12",
    lock:"M6 11h12v10H6zM8 11V7a4 4 0 0 1 8 0v4",
    book:"M5 4h11a2 2 0 0 1 2 2v14H7a2 2 0 0 1-2-2zM5 18a2 2 0 0 1 2-2h11M9 8h5",
    chat:"M4 5h16v11H9l-5 4z",
    rules:"M9 6h11M9 12h11M9 18h11M4 6l1 1 2-2M4 12l1 1 2-2M4 18l1 1 2-2",
    ruler:"M3 8h18v8H3zM7 8v4M11 8v4M15 8v4M19 8v3",
    bolt:"M13 2L4 14h7l-1 8 9-12h-7z"
  };
  var SECTIONS=[
    {key:"general", group:"Studio", label:"General", icon:"home", hash:"#general", desc:"Your studio name, logo, contact details, country and tax, and the billing details printed on quotes.", kw:"studio account organization business logo accent currency timezone gst gstin address demo sample data trial slug control center centre admin overview"},
    {key:"billing", group:"Studio", label:"Plan & billing", icon:"card", hash:"#billing", desc:"Your Helm subscription, how full your file storage is, and how Helm bills and reaches you.", kw:"subscription plan invoice trial upgrade file storage space quota studio account primary contact secondary contact"},
    {key:"privacy", group:"Studio", label:"Hide amounts (privacy PIN)",icon:"lock",hash:"#privacy-pin",desc:"The 4-digit PIN that shows amounts again after you hide them in front of a client.", kw:"privacy pin passcode hide amounts money prices mask blur present client eye unlock 0000 change pin reset pin forgot pin"},
    {key:"pricing", group:"Quotes & money", label:"Pricing & coupons", icon:"tag", hash:"#pricing", desc:"The prices, tax and service charge every new quote starts from, your target margin and discount coupons.", kw:"price tax gst vat discount rate card coupon promo capacity object service charge target margin"},
    {key:"payments", group:"Quotes & money", label:"Payment schedules", icon:"card", hash:"#payment-schedules", desc:"The payment plan added when a client approves, the advance, and how clients pay you.", kw:"payment schedule milestone installment instalment advance balance 30 50 20 upfront deposit due date upi bank overdue plan template"},
    {key:"money", group:"Quotes & money", label:"Money rules & event stages", icon:"rules", hash:"#money-rules", desc:"How wages, tax deducted by clients and cancelled events count in your profit, and the order an event moves through its stages.", kw:"money rules wages overtime half day allowance tds margin gap frozen profit closed cancelled event stages stage history warn enforce"},
    {key:"catalog", group:"Quotes & money", label:"Menus & catalog", icon:"menu", hash:"#menu", desc:"Chairs, plates, dishes and the menu packages clients pick from.", kw:"chair plate dish catering menu package standard gold premium"},
    {key:"links", group:"Quotes & money", label:"Client links & packages",icon:"link", hash:"#client-links", desc:"How long client links and quotes stay open, and how clients choose a package.", kw:"expire expiry auto-expire link security package flow booklet quote validity valid until expires"},
    {key:"floorprices", group:"Floor plans", label:"Floor plan prices & limits", icon:"ruler", hash:"#floor-prices", desc:"What each object on a floor plan costs, and the most guests, plates, chairs and hall size any screen accepts.", kw:"floor plan object item prices price builder capacity limits maximum max guests plates chairs hall headcount tables every screen enquiry booklet"},
    {key:"rules", group:"Floor plans", label:"Layout rules", icon:"grid", hash:"#layout-rules", desc:"What the layout generator uses for each event type.", kw:"seats guests buffet bar generator event type layout reminders"},
    {key:"ltemplates",group:"Floor plans",label:"Layout templates", icon:"layout",hash:"#layout-templates",desc:"Reusable floor layouts your team can start a design from.", kw:"template floor layout"},
    {key:"venues", group:"Floor plans", label:"Venues", icon:"pin", hash:"#venues", desc:"Halls and spaces you work in, with usable area and capacity.", kw:"venue hall space"},
    {key:"renders", group:"Floor plans",label:"Photo renders", icon:"image", hash:"#renders", desc:"Monthly limits for photo-realistic renders from the builder.", kw:"render photo quota image"},
    {key:"users", group:"Team", label:"Users & invites", icon:"users", hash:"#users", desc:"Add teammates, change roles and send join links.", kw:"team member invite role user users details staff login people accounts add remove"},
    {key:"access", group:"Team", label:"Roles & access", icon:"key", hash:"#access", desc:"Choose what each role can see and edit.", kw:"access matrix permission role view edit rbac"},
    {key:"crew", group:"Team", label:"Crew & shifts", icon:"users", hash:"#crew", desc:"Crew availability, open shifts they take from their crew link, and event-day check-in that feeds actual wages.", kw:"crew staff availability unavailable day off open shift claim check in check-in check out timesheet late no-show geofence location wage hourly"},
    {key:"notify", group:"Messages & reminders",label:"Notifications", icon:"bell", hash:"#notifications", desc:"Who on the team hears about what, changes for one person, the inbox e-mail, and teammate sign-ins.", kw:"bell notification sms email override mute alert inbox digest teammate sign-ins signed in"},
    {key:"reminders",group:"Messages & reminders",label:"Team reminders",icon:"clock",hash:"#reminders",desc:"When Helm reminds your team, crew and vendors about events, tasks, the run-sheet and deliveries.", kw:"event reminder event tomorrow task reminder run-sheet runsheet delivery arrival late escalation crew vendor team"},
    {key:"messages", group:"Messages & reminders", label:"Client messages & WhatsApp", icon:"chat", hash:"#client-messages", desc:"Payment reminders and follow-ups for clients, your WhatsApp number, who opened your links, and your public enquiry form.", kw:"payment reminder client follow-up follow up whatsapp inventory stock automatic message client link views viewed enquiry inquiry form lead website auto reply first reply"},
    {key:"automations",group:"Messages & reminders",label:"Automations", icon:"bolt", hash:"#automations", desc:"Everything Helm does by itself, in one list. Switch each one on or off here.", kw:"automation automatic auto on off"},
    {key:"data", group:"Data", label:"Import & custom fields", icon:"upload",hash:"#data", desc:"Bring catalogues and clients in from Excel, and add your own fields.", kw:"excel import xlsx csv custom field"},
    {key:"outlinks", group:"Data", label:"Links going out", icon:"link", hash:"#links-going-out", need:"users", desc:"Every link your studio has sent to clients, crew, vendors and new team members. Turn off the ones you no longer want to work.", kw:"links sent shared outgoing turn off disable revoke stop crew link vendor link invitation booklet proposal approval portal delivery invite join access"},
    {key:"compliance",group:"Data", label:"Data & compliance", icon:"shield",hash:"#compliance", desc:"Download a portable archive of your studio's data, and choose how long team-chat files are kept.", kw:"gdpr dpdp export archive download privacy security chat files photos voice notes auto delete automatically retention keep old"}
  ];
  function setHash(h){ try{ history.replaceState(null,"",location.pathname+location.search+h); }catch(e){} }
  function el(tag,cls,txt){ var e=document.createElement(tag); if(cls) e.className=cls; if(txt!=null) e.textContent=txt; return e; }
  var BYKEY={}, SECHASH={}, HASH={}; SECTIONS.forEach(function(x){ BYKEY[x.key]=x; SECHASH[x.key]=x.hash; HASH[x.hash]=x.key; });
  // legacy deep links (dashboard checklist, old bookmarks) -> section
  Object.assign(HASH,{"#account":"billing","#studio":"general","#team":"users","#notify":"notify","#security":"links","#link-expiry":"links","#pricing-packages":"pricing","#target-margin":"pricing","#coupons":"pricing","#catalog":"catalog","#client-reminders":"messages","#payment-reminders":"messages","#payment-schedule":"payments","#quote-validity":"links","#whatsapp":"messages","#enquiry-form":"messages","#link-views":"messages","#team-reminders":"reminders","#event-reminders":"reminders","#event-tomorrow":"reminders","#task-reminders":"reminders","#runsheet-reminders":"reminders","#delivery-reminders":"reminders","#event-stages":"money","#item-prices":"floorprices","#capacity":"floorprices","#privacy":"privacy","#hide-amounts":"privacy","#pin":"privacy","#ltemplates":"ltemplates","#storage":"billing","#links-out":"outlinks","#chat-files":"compliance"});
  // a hash that means one card (or one part of it): the section opens and the page goes to that card once it is on screen
  var CARDAT={"#account":"accCard","#storage":"stoCard","#target-margin":"tmCard","#coupons":"couponCard","#event-stages":"smCard","#capacity":"capCard","#item-prices":"objCard","#quote-validity":"qvCard","#enquiry-form":"enqCard","#link-views":"lvCard","#event-reminders":"evrCard","#event-tomorrow":"eveCard","#task-reminders":"trmCard","#runsheet-reminders":"rsrCard","#delivery-reminders":"dlvCard","#whatsapp":"cm_wa_num","#payment-reminders":"cm_pay_email","#chat-files":"cfrCard","#tuControl":"tuControl"};
  var OLDKEY={studio:"general",team:"users",security:"links"};   // a section key saved by an older version
  function h3(c){ var h=c.querySelector("h3"); return h?h.textContent.trim():""; }
  function paneKey(c){ var p=c.closest("[id^='pane-']"); return p?p.id.slice(5):""; }
  function classify(c){
    var id=c.id||"", t=h3(c).toLowerCase(), pane=paneKey(c);
    if(id==="tdControl") return document.documentElement.classList.contains("helm-trial")?"billing":"general";
    if(id==="tuControl"||c.querySelector("#o_name")) return "general";
    if(id==="subCard"||id==="stoCard"||id==="accCard") return "billing";
    if(id==="privPinCard") return "privacy";
    if(id==="pstCard") return "payments";
    if(id==="mlkCard"||id==="smCard") return "money";
    if(id==="lxCard"||id==="pkgFlowCard"||id==="qvCard") return "links";
    if(id==="slCard") return "outlinks";   // R271 (0454): Links going out
    if(id==="menuCard"||/chair types|plate types|dishes catalog/.test(t)) return "catalog";
    if(id==="objCard"||id==="capCard") return "floorprices";
    if(/default layout rules/.test(t)) return "rules";
    if(id==="cfCard"||/import from excel/.test(t)) return "data";
    if(c.classList.contains("compliance")||id==="cfrCard") return "compliance";   // R284 (0465): chat files auto-delete
    if(/^access control/.test(t)) return "access";
    if(id==="evrCard"||id==="eveCard"||id==="trmCard"||id==="rsrCard"||id==="dlvCard") return "reminders";
    if(id==="commsCard"||id==="lvCard"||id==="enqCard") return "messages";
    if(id==="autoCard") return "automations";
    if(id==="prCard") return "renders";
    if(id==="crewCfgCard") return "crew";   // r23 (0265)
    if(pane==="users") return "users";
    if(pane==="notify") return "notify";
    if(pane==="venues"||pane==="ltemplates") return pane;
    return "pricing";
  }
  var PANES=["pricing","users","notify","venues","ltemplates"], paneEls=[];
  var cards=[];
  function collect(){
    var added=false;
    paneEls.forEach(function(pane){
      Array.prototype.forEach.call(pane.querySelectorAll(".card"),function(c){
        if(c.parentElement.closest(".card")||cards.indexOf(c)>=0) return;
        var s=classify(c); c.setAttribute("data-cs-sec",s); BYKEY[s].pane=BYKEY[s].pane||paneKey(c); cards.push(c); added=true;
      });
    });
    return added;
  }
  PANES.forEach(function(p){ var e=document.getElementById("pane-"+p); if(e) paneEls.push(e); });
  collect();
  // a section's pane is where its cards live (fallbacks for sections whose cards arrive later)
  SECTIONS.forEach(function(x){ if(!x.pane) x.pane=({reminders:"notify",messages:"notify",automations:"notify",renders:"notify",crew:"notify",notify:"notify",users:"users",access:"users",compliance:"users",venues:"venues",ltemplates:"ltemplates"})[x.key]||"pricing"; });

  // ---- layout: aside + main wrapper (moves nodes; ids/listeners intact) ----
  var main=document.createElement("div"); main.className="cs-main";
  while(app.firstChild) main.appendChild(app.firstChild);
  var aside=document.createElement("aside"); aside.className="cs-aside"; aside.setAttribute("aria-label","Settings sections");
  var sw=el("div","cs-search"), lab=el("label","sr-only","Search settings"); lab.htmlFor="csSearch";
  var qi=el("input"); qi.id="csSearch"; qi.type="search"; qi.autocomplete="off";
  qi.setAttribute("aria-controls","csResults"); qi.setAttribute("aria-keyshortcuts","Control+K Meta+K /");
  qi.setAttribute("role","combobox"); qi.setAttribute("aria-autocomplete","list"); qi.setAttribute("aria-expanded","false"); qi.spellcheck=false;
  // short placeholder: the 232px side column cut the longer "Search settings, roles, pages..." mid-word
  qi.placeholder="Search settings\u2026"; qi.title="Search settings, roles and pages"; qi.setAttribute("aria-description","Finds settings, roles and pages");
  var mac=/Mac|iPhone|iPad/.test(navigator.platform||navigator.userAgent||"");
  var rl=el("div","cs-results"); rl.id="csResults"; rl.setAttribute("role","listbox"); rl.setAttribute("aria-label","Matching settings"); rl.hidden=true;
  var live=el("div","sr-only"); live.setAttribute("role","status"); live.setAttribute("aria-live","polite"); live.id="csLive";
  sw.appendChild(lab); sw.appendChild(el("span","cs-search-ico")); sw.appendChild(qi); sw.appendChild(el("kbd","cs-kbd",mac?"\u2318K":"Ctrl K")); sw.appendChild(rl); sw.appendChild(live);
  var mlab=el("label","sr-only","Settings section"); mlab.htmlFor="csMnav";
  var msel=el("select","cs-mnav"); msel.id="csMnav";
  var nv=el("nav","cs-nav"); nv.id="csNav"; nv.setAttribute("aria-label","Settings");
  aside.appendChild(sw); aside.appendChild(mlab); aside.appendChild(msel); aside.appendChild(nv);
  // R19 help: the signed-in user manual (/manual, its Settings chapter) in a new tab - also on phones
  var help=el("div","cs-help"); help.appendChild(el("h4","cs-group-h","Help"));
  var hl=el("a","cs-help-a"); hl.id="csHelpManual"; hl.href="manual.html#control"; hl.target="_blank"; hl.rel="noopener noreferrer";
  hl.title="Open the Helm user manual in a new tab";
  // r20 coord (e): the user manual is hidden for now - the Help group only appears while config.js HELM_FEATURES.manual is true
  // r20 coord: HELM_FEATURES.manual "admin" = only the studio admin gets the Help link (role read once BPStore is up)
  // R287: "hq" shows the link again as before R284 - /manual shows the new manual when HQ has it on, else the OLD manual
  (function(){ var f=window.HELM_FEATURES&&window.HELM_FEATURES.manual; if(f===true||f==="hq"){ aside.appendChild(help); return; }
    if(f!=="admin") return;
    var B=window.BPStore; if(!B||!B.auth||typeof B.auth.role!=="function") return;
    Promise.resolve().then(function(){ return B.auth.role(); }).then(function(r){ if(r==="admin" && !help.parentNode) aside.appendChild(help); }).catch(function(){}); })();
  // page header, empty state and unsaved-changes bar live in the main column
  var head=el("div","cs-head"), hT=el("h2",null,""), hD=el("p",null,""); head.appendChild(hT); head.appendChild(hD);
  main.insertBefore(head, main.firstChild);
  // R290: Settings' own notice slot (auth-ui.js [data-hau-notes-slot]) under the section header: the two-step "Protect your
  // studio" notice sits in the page flow here instead of floating over the form fields (both screen sizes)
  var noteSlot=el("div","cs-notes"); noteSlot.setAttribute("data-hau-notes-slot",""); noteSlot.hidden=true; main.insertBefore(noteSlot, head.nextSibling);
  // R228: a section's page-level button (e.g. Users & invites -> "Invite people") sits on the right of this header. The
  // pane marks it data-cs-head-for="<section>"; it is moved here once (id + listeners intact) and shown only on its
  // own section. Its own `hidden` (permissions) is never touched - cs-off hides it on other sections.
  var hTxt=el("div","cs-head-t"), hA=el("div","cs-head-acts"); head.insertBefore(hTxt, hT); hTxt.appendChild(hT); hTxt.appendChild(hD); head.appendChild(hA);
  Array.prototype.forEach.call(main.querySelectorAll("[data-cs-head-for]"),function(b){ hA.appendChild(b); });
  function paintHeadActs(key){ Array.prototype.forEach.call(hA.children,function(b){ b.classList.toggle("cs-off", b.getAttribute("data-cs-head-for")!==key); });
    head.classList.toggle("cs-head-has-acts", Array.prototype.some.call(hA.children,function(b){ return b.getAttribute("data-cs-head-for")===key; })); }
  var empty=el("div","cs-empty","Nothing to set here for your role."); empty.hidden=true; main.appendChild(empty);
  var bar=el("div","cs-savebar"); bar.hidden=true; bar.setAttribute("role","status");
  var barTxt=el("span"), bDis=el("button","cs-ghost","Discard changes"), bGo=el("button","cs-primary","Go to Save");
  bDis.type="button"; bGo.type="button";
  bar.appendChild(el("i","cs-dot")); bar.appendChild(barTxt); bar.appendChild(bDis); bar.appendChild(bGo); main.appendChild(bar);
  var tabs=main.querySelector(".tabs"); if(tabs) app.appendChild(tabs);
  app.appendChild(aside); app.appendChild(main); app.classList.add("cs-on");
  var nav=aside.querySelector("#csNav"), q=aside.querySelector("#csSearch"), res=aside.querySelector("#csResults");

  function tabFor(pane){ return document.getElementById("tab-"+pane); }
  // 0173 free trial: studio set-up, client links, import, data export, notifications, reminders, photo renders and
  // the privacy PIN are fixed (html.helm-trial is set by trial-lock.js only when the server says "trial");
  // 0181: the studio's own layout templates too (the sample layouts stay usable in the builder)
  var TRIAL_OFF={general:1,links:1,data:1,compliance:1,notify:1,renders:1,privacy:1,ltemplates:1};   // = search-catalog.js TRIAL_OFF_SECTIONS
  // R308: cards that stay closed in the trial although their section is open (they moved next to cards the trial does have)
  var TRIAL_OFF_CARDS={accCard:1,stoCard:1,evrCard:1,eveCard:1,trmCard:1,dlvCard:1,commsCard:1,lvCard:1};
  function trial(){ return document.documentElement.classList.contains("helm-trial"); }
  function locked(k){ return trial() && !!TRIAL_OFF[k]; }
  function cardShut(c){ return !!TRIAL_OFF_CARDS[c.id] && trial(); }
  function paintCards(key){ cards.forEach(function(c){ c.classList.toggle("cs-off", c.getAttribute("data-cs-sec")!==key || cardShut(c)); }); }
  // R311: need = a tab that must be open too (tab-users opens for studio admins only): "Links going out" is admin-only
  // (studio-links.js), so other roles no longer get an empty section that said "Loading..." for 15 s
  function available(s){ if(locked(s.key)) return false; var t=tabFor(s.pane); if(s.need){ var n=tabFor(s.need); if(!n||n.hidden) return false; } return !!t && !t.hidden; }
  function firstOpen(){ for(var i=0;i<SECTIONS.length;i++){ if(available(SECTIONS[i])) return SECTIONS[i].key; } return "general"; }
  var current=null, wanted=null;
  var SVGNS="http://www.w3.org/2000/svg";
  function icon(name){
    var sv=document.createElementNS(SVGNS,"svg"); sv.setAttribute("viewBox","0 0 24 24"); sv.setAttribute("aria-hidden","true"); sv.setAttribute("class","cs-ico");
    var pa=document.createElementNS(SVGNS,"path"); pa.setAttribute("d",IC[name]||IC.home); sv.appendChild(pa); return sv;
  }
  hl.appendChild(icon("book")); hl.appendChild(el("span",null,"User manual")); hl.appendChild(el("small",null,"How each section works")); help.appendChild(hl);
  function drawNav(){
    nav.textContent=""; msel.textContent="";
    var g=null, og=null;
    SECTIONS.forEach(function(s){
      if(!available(s)) return;
      if(s.group!==(g&&g.dataset.g)){
        g=el("div","cs-group"); g.dataset.g=s.group; g.appendChild(el("h4","cs-group-h",s.group)); nav.appendChild(g);
        og=document.createElement("optgroup"); og.label=s.group; msel.appendChild(og);
      }
      var a=el("a"); a.appendChild(icon(s.icon)); a.appendChild(el("span",null,s.label)); a.href=location.pathname+SECHASH[s.key]; a.dataset.sec=s.key;
      if(s.key===current) a.setAttribute("aria-current","page");
      g.appendChild(a);
      var o=el("option",null,s.label); o.value=s.key; if(s.key===current) o.selected=true; og.appendChild(o);
    });
    paintDirty();   // keep the "unsaved" dots after a redraw
  }
  msel.addEventListener("change",function(){ goSeq++; var k=msel.value; wanted=k; setHash(SECHASH[k]); show(k); });
  function show(key, opts){
    var s=BYKEY[key]; if(!s) return;
    if(locked(key)){   // direct link to a section the free trial does not include
      // 0203: go to the first section the trial does include (once the tabs are known) and say why
      var to=firstOpen();
      if(to && to!==key && !locked(to) && available(BYKEY[to])){
        wanted=to; setHash(SECHASH[to]);
        try{ if(window.HelmTrialLock && HelmTrialLock.note) HelmTrialLock.note(s.label+" is not part of the free trial."); }catch(e){}
        show(to,opts); return;
      }
      current=key; cards.forEach(function(c){ c.classList.add("cs-off"); });
      hT.textContent=s.label; hD.textContent="Not available in the free trial."; paintHeadActs("");
      main.setAttribute("data-cs-cur",key); clearTimeout(emptyTimer); emptyTimer=null;
      empty.textContent="Not available in the free trial. Your trial comes set up with sample data, so this setting is fixed. Upgrade to change it."; empty.hidden=false;
      drawNav(); afterShow(); return;
    }
    if(!available(s)){ key=available(BYKEY.general)?"general":firstOpen(); s=BYKEY[key]; }
    if(current!==key){ clearTimeout(emptyTimer); emptyTimer=null; }
    current=key;
    var t=tabFor(s.pane); if(t && !t.classList.contains("active")) t.click();
    paintCards(key);
    hT.textContent=s.label; hD.textContent=s.desc; main.setAttribute("data-cs-cur",key); paintHeadActs(key); refreshEmpty();
    drawNav(); navInView(); clearHL(); afterShow();
    try{ localStorage.setItem("helm.cs.sec",key); }catch(e){}
    if(!(opts&&opts.noScroll)){ try{ main.scrollIntoView({block:"start"}); }catch(e){} }
  }
  // the chosen line stays visible in a menu taller than the screen (moves the menu only, never the page)
  function navInView(){
    try{
      var a=aside.querySelector('.cs-nav a[aria-current="page"]'); if(!a||aside.scrollHeight<=aside.clientHeight) return;
      var r=a.getBoundingClientRect(), b=aside.getBoundingClientRect();
      if(r.bottom>b.bottom-32) aside.scrollTop+=r.bottom-b.bottom+48; else if(r.top<b.top+8) aside.scrollTop-=b.top-r.top+32;
    }catch(e){}
  }
  // empty state: every card of this section is hidden (role-gated, or still loading)
  var emptyTimer=null;
  function setText(n,t){ if(n.textContent!==t) n.textContent=t; }
  function refreshEmpty(){
    if(locked(current)) return;
    var vis=cards.some(function(c){ return c.getAttribute("data-cs-sec")===current && !c.hidden && !cardShut(c); });
    if(empty.hidden!==vis) empty.hidden=vis;
    if(vis){ clearTimeout(emptyTimer); emptyTimer=null; return; }
    if(emptyTimer) return;
    setText(empty,"Loading\u2026");
    emptyTimer=setTimeout(function(){ setText(empty,"Nothing to set here yet. This section opens for studio admins, or once your studio has this feature switched on."); },15000);   // R290: was 4 s - on a slow connection an ADMIN saw "opens for studio admins" before the cards arrived
  }
  // cards added later (event reminders, demo card...) or revealed by their own scripts
  new MutationObserver(function(muts){
    var add=collect();
    if(add && current) paintCards(current);
    if(current) refreshEmpty();
  }).observe(app,{subtree:true,childList:true,attributes:true,attributeFilter:["hidden"]});
  nav.addEventListener("click",function(e){
    var a=e.target.closest("a[data-sec]"); if(!a) return; goSeq++;
    e.preventDefault(); wanted=a.dataset.sec; setHash(SECHASH[a.dataset.sec]); show(a.dataset.sec);
  });
  // R308: open every folded part around n (native details, folded matrix rows / panels that ask their page: data-cs-reveal)
  function reveal(n){
    for(var p=n&&n.parentElement;p&&p!==main;p=p.parentElement){ if(p.tagName==="DETAILS"&&!p.open) p.open=true; }
    var rv=n&&n.closest&&n.closest("[data-cs-reveal]"); if(rv&&rv.hidden){ try{ rv.dispatchEvent(new CustomEvent("cs:reveal",{bubbles:true})); }catch(x){} }
  }
  var goT=null, goSeq=0;
  function goCard(id){ clearTimeout(goT); var my=++goSeq, n=0;   // cards fill in late: wait up to 10 s, stop when the person goes elsewhere
    (function go(){ if(my!==goSeq) return; var e=document.getElementById(id);
      if(e&&e.offsetParent!==null){ reveal(e); try{ e.scrollIntoView({block:e.classList.contains("card")?"start":"center",behavior:"smooth"}); }catch(x){} return; }
      if(n++<40) goT=setTimeout(go,250); })(); }
  function fromHash(){ goSeq++; var at=CARDAT[location.hash], el=at&&document.getElementById(at), k=(el&&cardOf(el)&&cardOf(el).getAttribute("data-cs-sec"))||HASH[location.hash]; if(k){ show(k,{noScroll:true}); if(at) goCard(at); if(k===current&&el&&cardOf(el)&&cardShut(cardOf(el))){ try{ if(window.HelmTrialLock&&HelmTrialLock.note) HelmTrialLock.note((h3(cardOf(el))||"This setting")+" is not part of the free trial."); }catch(e){} } return true; } return false; }
  window.addEventListener("hashchange",fromHash);

  // ---- universal settings search ----
  // Smart matching lives in settings-search-core.js (window.HelmSettingsSearch): synonyms ("hide money" ->
  // Hide amounts, "gst" -> tax), typos ("whatsap", "notifcations") and word starts. It searches every setting
  // label on this page, every section, the roles in the access matrix, the user's own account items
  // (two-step sign-in, password, profile) and the related pages. ARIA combobox: arrows move, Enter opens,
  // Esc closes. The result jumps to the setting, focuses it and highlights the words that matched.
  var SSC=window.HelmSettingsSearch||null;
  var CAT=window.HelmSearchCatalog||null;
  // pages: search-catalog.js, filtered by the same gates as the sidebar (never a page this role can't open,
  // never the Integrations page while HELM_FEATURES.integrationsPage is off on live)
  var CATSEC={}; if(CAT) CAT.SECTIONS.forEach(function(x){ CATSEC[x.key]=x; });
  var PAGES=[], pagesBusy=false, pagesDone=false;
  function loadPages(){   // on first use (auth is ready by then); re-asks until the role answers
    if(pagesDone||pagesBusy||!CAT||!window.BPStore||!BPStore.auth||!BPStore.auth.user||!BPStore.auth.user()) return;
    pagesBusy=true;
    CAT.entriesFor(BPStore.auth, window.HELM_FEATURES||{}).then(function(list){
      PAGES=list.filter(function(e){ return e.kind==="page" && !/^control\.html/.test(e.href); }).map(function(e){ return {key:e.key,text:e.text,href:e.href,kw:e.keywords}; });
      pagesDone=true; pagesBusy=false; if(q.value.trim()) search();
    },function(){ pagesBusy=false; });
  }
  function openAcc(o){ try{ if(CAT&&CAT.openAccountItem) CAT.openAccountItem(o,window); else if(window.HelmAuthUI&&window.HelmAuthUI.openAccount) window.HelmAuthUI.openAccount(o); }catch(x){} }
  var ACCOUNT=(CAT?CAT.ACCOUNT:[]).map(function(a){ return {text:a.text,kw:a.kw,run:function(){ openAcc(a.open); }}; }); // every signed-in person, own account only
  ACCOUNT.push({text:"Hide or show amounts now",kw:"privacy hide money amounts present eye",run:function(){ if(window.HelmPrivacy&&window.HelmPrivacy.toggle) window.HelmPrivacy.toggle(); }});
  var GENERIC=/^(save|copy|cancel|close|remove|delete|edit|ok|done|yes|no|[^a-z0-9]{1,3})$/i;
  var KIND={setting:"Setting",section:"Section",role:"Role",page:"Page",account:"Your account"};
  function entries(){
    var out=[];
    cards.forEach(function(c){
      var sec=c.getAttribute("data-cs-sec"), s=BYKEY[sec]; if(!s||!available(s)) return;
      if(cardShut(c)) return;
      if(c.hidden && paneKey(c)!=="notify") return;   // notify-pane cards load on first open: still searchable
      var title=h3(c)||c.getAttribute("aria-label")||s.label;
      out.push({kind:"setting",el:c,card:c,text:title,sec:sec,title:title,context:s.label,keywords:s.kw});
      Array.prototype.forEach.call(c.querySelectorAll("label, h3, h4, legend, summary, .nt, .cmlbl, th[scope=row], button, [role=switch]"),function(l){
        if(l.classList.contains("ngb") || (l.tagName==="SUMMARY" && l.querySelector("h4")) || (l.tagName==="TH" && l.querySelector(".nt"))) return;   // R308: a fold's own heading is listed once, without its counts
        var tx=((l.tagName==="SUMMARY"&&l.firstChild?l.firstChild.textContent:l.textContent)||l.getAttribute("aria-label")||"").replace(/\s+/g," ").trim(); if(!tx||tx===title||tx.length>90) return;
        if(l.tagName==="BUTTON" && (l.hidden || l.closest("label") || GENERIC.test(tx))) return;   // "Save", "Copy", "×": not a setting by itself
        out.push({kind:"setting",el:l,card:c,text:tx,sec:sec,title:title,context:s.label+" "+title});
      });
    });
    if(BYKEY.access && available(BYKEY.access)) Array.prototype.forEach.call(document.querySelectorAll("#roleTabs .rtab"),function(b){
      var c=b.closest(".card"), tx=b.textContent.replace(/\s+/g," ").trim(); if(!tx) return;
      out.push({kind:"role",el:b,card:c,click:b,text:"Role: "+tx,sec:"access",title:c?h3(c):"Roles & access",context:"Roles & access",keywords:"role access permission "+(b.getAttribute("data-role")||"")});
    });
    // every section by name, description and keywords (covers rows that load on first open)
    SECTIONS.forEach(function(s){ if(!available(s)) return; out.push({kind:"section",el:null,card:null,text:s.label,sec:s.key,title:s.label,context:s.group,keywords:s.desc+" "+s.kw,alias:CATSEC[s.key]&&CATSEC[s.key].alias,boost:0.05}); });
    ACCOUNT.forEach(function(a){ out.push({kind:"account",text:a.text,context:"Your account",keywords:a.kw,run:a.run,boost:0.2}); });   // QA1026 #5: own-account items (2FA) beat cards that only share a synonym
    // QA B5: never "Studio setup", Templates, Audit log or Reports as a page hit in the free trial (checked per search:
    // the page list is loaded once, the trial answer can come later)
    PAGES.forEach(function(p){ if(trial() && CAT && CAT.trialOff && CAT.trialOff({kind:"page",key:p.key,href:p.href})) return; out.push({kind:"page",text:p.text,context:"Page",keywords:p.kw,href:p.href}); });
    return out;
  }
  function norm(s){ return SSC?SSC.normalize(s):String(s||"").toLowerCase().normalize("NFKD").replace(/[^\w\s]/g," ").replace(/\s+/g," ").trim(); }
  function plainRank(v,list){   // fallback if settings-search-core.js did not load: every word must appear
    var words=norm(v).split(" ").filter(Boolean);
    return list.filter(function(e){ var hay=norm(e.text+" "+(e.context||"")+" "+(e.keywords||"")); return words.every(function(w){ return hay.indexOf(w)>=0; }); }).slice(0,25);
  }
  var hits=[], active=-1;
  function setActive(i){
    var opts=res.querySelectorAll("[role=option]"); if(!opts.length){ active=-1; q.removeAttribute("aria-activedescendant"); return; }
    active=(i+opts.length)%opts.length;
    Array.prototype.forEach.call(opts,function(o,j){ o.setAttribute("aria-selected",j===active?"true":"false"); });
    q.setAttribute("aria-activedescendant",opts[active].id);
    try{ opts[active].scrollIntoView({block:"nearest"}); }catch(x){}
  }
  function closeRes(){ res.hidden=true; q.setAttribute("aria-expanded","false"); q.removeAttribute("aria-activedescendant"); active=-1; }
  function search(){
    var v=q.value.trim(); res.textContent=""; hits=[];
    if(!v){ closeRes(); live.textContent=""; return; }
    loadPages(); var list=entries(), seen=new Set();
    var ranked=CAT?CAT.rank(v,list,SSC,60):SSC?SSC.rank(v,list,60):plainRank(v,list);
    ranked.forEach(function(e){ var k=e.kind+"|"+e.text+"|"+(e.title||e.context||""); if(!seen.has(k)&&hits.length<25){ seen.add(k); hits.push(e); } });
    hits.forEach(function(e,i){
      var b=document.createElement("div"); b.setAttribute("role","option"); b.id="csOpt"+i; b.className="cs-opt"; b.setAttribute("aria-selected","false");
      mark(b,e.text,v);
      var where=e.kind==="setting"?BYKEY[e.sec].label+(e.text!==e.title?" › "+e.title:""):e.kind==="role"?"Roles & access":e.kind==="section"?e.context:"";
      var sm=document.createElement("small"); sm.textContent=KIND[e.kind]+(where?" · "+where:""); b.appendChild(sm);
      b.addEventListener("mousedown",function(ev){ ev.preventDefault(); });   // keep focus in the box
      b.addEventListener("click",function(){ jump(e); });
      b.addEventListener("mousemove",function(){ if(active!==i) setActive(i); });
      res.appendChild(b);
    });
    if(!hits.length){ var d=document.createElement("div"); d.className="cs-none"; d.textContent="No matching settings. Try another word, e.g. “pin”, “tax” or “invite”."; res.appendChild(d); }
    res.hidden=false; q.setAttribute("aria-expanded","true");
    live.textContent=hits.length?hits.length+(hits.length===1?" result":" results")+". Use the arrow keys, then Enter.":"No matching settings.";
    if(hits.length) setActive(0); else { active=-1; q.removeAttribute("aria-activedescendant"); }
  }
  function mark(node,text,v){
    var rs=SSC?SSC.ranges(text,v):[], pos=0;
    if(!SSC){ var low=norm(text); norm(v).split(" ").forEach(function(w){ var i=w?low.indexOf(w):-1; if(i>=0) rs.push([i,i+w.length]); }); rs.sort(function(a,b){return a[0]-b[0];}); }
    rs.forEach(function(r){ if(r[0]<pos) return; node.appendChild(document.createTextNode(text.slice(pos,r[0]))); node.appendChild(el("mark",null,text.slice(r[0],r[1]))); pos=r[1]; });
    node.appendChild(document.createTextNode(text.slice(pos)));
  }
  var hasHL=typeof CSS!=="undefined" && CSS.highlights && typeof Highlight==="function";
  function clearHL(){ if(hasHL) CSS.highlights.delete("cs-hit"); }
  function highlightIn(root,words){
    if(!hasHL||!root||!words.length) return; clearHL();
    var hl=new Highlight(), tw=document.createTreeWalker(root,NodeFilter.SHOW_TEXT), n;
    while((n=tw.nextNode())){
      var t=n.nodeValue.toLowerCase();
      words.forEach(function(w){ var i=t.indexOf(w); if(i>=0){ var r=document.createRange(); r.setStart(n,i); r.setEnd(n,i+w.length); hl.add(r); } });
    }
    CSS.highlights.set("cs-hit",hl); setTimeout(clearHL,4000);
  }
  // the words to light up inside the card: the words of the result that matched, plus what was typed
  function hitWords(e,v){
    var w=[]; (SSC?SSC.ranges(e.text,v):[]).forEach(function(r){ var x=e.text.slice(r[0],r[1]).toLowerCase(); if(x.length>1&&w.indexOf(x)<0) w.push(x); });
    norm(v).split(" ").forEach(function(x){ if(x.length>1&&w.indexOf(x)<0) w.push(x); });
    return w;
  }
  function jump(e){
    var v=q.value.trim(), words=hitWords(e,v);
    closeRes(); q.value=""; live.textContent="";
    if(e.kind==="account"){ e.run(); return; }
    if(e.kind==="page"){ location.href=e.href; return; }
    setHash(SECHASH[e.sec]); show(e.sec,{noScroll:true});
    if(!e.el){ try{ main.scrollIntoView({block:"start",behavior:"smooth"}); }catch(x){} return; }
    var node=e.el, target=node;
    if(node.tagName==="LABEL" && node.htmlFor){ var f=document.getElementById(node.htmlFor); if(f) target=f; }
    if(e.click){ try{ e.click.click(); }catch(x){} target=e.click; }
    // R228: a setting inside a folded panel (data-cs-reveal, e.g. the invite panel) asks its page to open it first
    goSeq++; reveal(node); if(target!==node) reveal(target);
    setTimeout(function(){
      try{ node.scrollIntoView({block:"center",behavior:"smooth"}); }catch(x){}
      highlightIn(e.card,words);
      var box=e.card; if(box){ box.classList.add("cs-flash"); setTimeout(function(){ box.classList.remove("cs-flash"); },1600); }
      // keyboard users land on the setting: its field, the role tab, or the heading itself (made focusable)
      if(target===node && !e.click && !/^(INPUT|SELECT|TEXTAREA|BUTTON|A)$/.test(node.tagName) && !node.hasAttribute("tabindex")) node.setAttribute("tabindex","-1");
      try{ target.focus({preventScroll:true}); }catch(x){}
    },60);
  }
  q.addEventListener("input",search);
  q.addEventListener("focus",function(){ loadPages(); if(q.value.trim()) search(); });
  q.addEventListener("keydown",function(e){
    var open=!res.hidden && hits.length>0;
    if(e.key==="Escape"){ if(!res.hidden){ e.preventDefault(); closeRes(); } else if(q.value){ e.preventDefault(); q.value=""; live.textContent=""; } return; }
    if(e.key==="ArrowDown"){ e.preventDefault(); if(res.hidden&&q.value.trim()) search(); else if(open) setActive(active+1); return; }
    if(e.key==="ArrowUp"){ if(open){ e.preventDefault(); setActive(active-1); } return; }
    if(e.key==="Home"&&open&&e.ctrlKey){ e.preventDefault(); setActive(0); return; }
    if(e.key==="End"&&open&&e.ctrlKey){ e.preventDefault(); setActive(hits.length-1); return; }
    if(e.key==="Enter"){ if(open){ e.preventDefault(); jump(hits[active>=0?active:0]); } return; }
    if(e.key==="Tab"){ closeRes(); }
  });
  document.addEventListener("click",function(e){ if(!aside.contains(e.target)) closeRes(); });
  /* capture phase + stopImmediatePropagation: the global studio search (studio-search.js) also binds Cmd/Ctrl+K on document and would open over the settings search */
  window.addEventListener("keydown",function(e){ if((e.metaKey||e.ctrlKey) && !e.altKey && !e.shiftKey && (e.key==="k"||e.key==="K") && !app.hidden && !document.querySelector(".hss-ov:not([hidden])")){ e.preventDefault(); e.stopImmediatePropagation(); q.focus(); q.select(); } },true);
  document.addEventListener("keydown",function(e){ if(e.key==="/" && !/INPUT|TEXTAREA|SELECT/.test((document.activeElement||{}).tagName||"") && !(document.activeElement&&document.activeElement.isContentEditable) && !app.hidden){ e.preventDefault(); q.focus(); } });
  // deep link from the global palette: control.html?cs=<setting text>#section -> jump to that exact field.
  // Cards load asynchronously, so retry for a few seconds until a matching entry exists.
  (function(){
    var want=""; try{ want=(new URLSearchParams(location.search).get("cs")||"").slice(0,80); }catch(x){}
    if(!want) return;
    try{ var u=new URLSearchParams(location.search); u.delete("cs"); var qs=u.toString(); history.replaceState(null,"",location.pathname+(qs?"?"+qs:"")+location.hash); }catch(x){}
    var tries=0, lw=norm(want);
    (function go(){
      var list=entries().filter(function(e){ return e.kind==="setting"||e.kind==="role"; });
      var hit=list.filter(function(e){ return e.card && !e.card.hidden && norm(e.text)===lw; })[0] || list.filter(function(e){ return e.card && !e.card.hidden && norm(e.text).indexOf(lw)===0; })[0];
      if(!hit && tries>=12){ var r=SSC?SSC.rank(want,list,1):plainRank(want,list); hit=r[0]; }
      if(hit){ q.value=want; jump(hit); return; }
      if(tries++<24) setTimeout(go,250);
    })();
  })();
  window.HelmControlSearch={ entries:entries, open:function(v){ q.value=v||""; q.focus(); search(); } };

  // ---- unsaved-changes bar, per section ----
  // A field is "changed" only when the user really changed it: its value is compared with the value it had
  // when the user first touched it (focus / pointer), so the page's own form filling after a load, browser
  // autofill and synthetic events never count, and typing a value back to what it was clears it again.
  // The bar shows only for the section on screen; other sections with unsaved edits get a dot in the nav.
  // Saving (a Save button in that card) takes the current values as the new baseline.
  var base=new WeakMap(), dirtyCards=new Set(), lastField=new WeakMap();
  var unload=(window.BPUI&&BPUI.trackDirty)?BPUI.trackDirty():null;   // shared beforeunload warning while anything is unsaved
  function cardOf(t){ var c=t&&t.closest&&t.closest("[data-cs-sec]"); return c&&cards.indexOf(c)>=0?c:null; }
  function isSave(b){ return !!b && !b.hidden && /^\s*save\b/i.test(b.textContent||""); }
  // R308: a field marked wrong inside a folded part opens that part (the message is never out of sight)
  new MutationObserver(function(ms){ ms.forEach(function(m){ if(m.target.getAttribute("aria-invalid")==="true") reveal(m.target); }); }).observe(main,{subtree:true,attributes:true,attributeFilter:["aria-invalid"]});
  function saveBtn(c,near){
    var n=near&&near.parentElement;
    while(n && c.contains(n)){ var bs=n.querySelectorAll("button"); for(var i=0;i<bs.length;i++){ if(isSave(bs[i])) return bs[i]; } if(n===c) break; n=n.parentElement; }
    var all=c.querySelectorAll("button"); for(var j=0;j<all.length;j++){ if(isSave(all[j])) return all[j]; } return null;
  }
  // a field the page saves the moment it changes (data-cs-autosave: a member's role, a person's notification choice)
  // is never "unsaved" - and so "Discard changes" can never write it back
  // R331 X1: R327 taught the shared page guard (BPUI.trackDirty) that the phone box's country SEARCH (.hp-pop) is not a form
  // value, but Settings has its own check here - typing a country search and pressing Esc still showed "Unsaved changes"
  function isField(t){ return !!t && /^(INPUT|SELECT|TEXTAREA)$/.test(t.tagName) && t!==q && t!==msel && !/^(button|submit|reset|hidden|file|image)$/i.test(t.type||"") && !(t.hasAttribute&&t.hasAttribute("data-cs-autosave")) && !(t.closest&&t.closest(".hp-pop,.uip-pop,[data-dirty-ignore]")); }
  function fval(f){
    if(f.type==="checkbox"||f.type==="radio") return f.checked?"1":"0";
    if(f.tagName==="SELECT"&&f.multiple) return Array.prototype.filter.call(f.options,function(o){ return o.selected; }).map(function(o){ return o.value; }).join("\u0001");
    return String(f.value);
  }
  function group(f){   // a radio is compared with its whole group, so picking A, then B, then A again is clean
    if(f.type!=="radio"||!f.name) return [f];
    var c=cardOf(f)||document; return Array.prototype.filter.call(c.querySelectorAll("input[type=radio]"),function(r){ return r.name===f.name; });
  }
  // The saved value of a field is what it held just before the user's first edit in its card. While a card is still
  // clean, every touch (focus / pointer / key) re-reads ALL its fields, so a value the page loaded late is never
  // taken for "saved" as a stale placeholder; from the first edit on the card's values are frozen, which also covers a
  // field the page changes as a side effect (country -> GST rate): "Discard changes" puts that one back too.
  function touch(f){ if(!isField(f)) return; var c=cardOf(f); if(!c) return;
    if(!dirtyCards.has(c)){ fieldsOf(c).forEach(function(g){ base.set(g,fval(g)); }); return; }
    group(f).forEach(function(g){ if(!base.has(g)) base.set(g,fval(g)); }); }
  function fieldsOf(n){ return Array.prototype.filter.call(n.querySelectorAll("input,select,textarea"),isField); }
  function changed(f){ return base.has(f) && base.get(f)!==fval(f); }
  function recheck(c){
    var d=!!saveBtn(c) && fieldsOf(c).some(changed);
    if(d) dirtyCards.add(c); else dirtyCards.delete(c);
  }
  function rebase(n){ fieldsOf(n).forEach(function(f){ base.set(f,fval(f)); }); }
  function dirtyIn(key){ var out=[]; dirtyCards.forEach(function(c){ if(!document.contains(c)){ dirtyCards.delete(c); return; } if(c.getAttribute("data-cs-sec")===key) out.push(c); }); return out; }
  function paintDirty(){
    if(!dirtyCards) return;   // a deep link can open a section before this part of the file has run
    var mine=current?dirtyIn(current):[];
    if(mine.length){ barTxt.textContent="Unsaved changes in "+(mine.length===1?(h3(mine[0])||"this section"):mine.length+" cards on this page"); bar.hidden=false; }
    else bar.hidden=true;
    var secs={}; dirtyCards.forEach(function(c){ secs[c.getAttribute("data-cs-sec")]=1; });
    Array.prototype.forEach.call(nav.querySelectorAll("a[data-sec]"),function(a){
      var on=!!secs[a.dataset.sec]&&a.dataset.sec!==current;
      a.classList.toggle("cs-unsaved",on); if(on) a.title="Unsaved changes in this section"; else a.removeAttribute("title");
    });
    // R308: a folded part with an unsaved edit inside says so on its own line
    Array.prototype.forEach.call(main.querySelectorAll("details.cs-has-edit"),function(d){ d.classList.remove("cs-has-edit"); });
    dirtyCards.forEach(function(c){ fieldsOf(c).filter(changed).forEach(function(f){ for(var p=f.parentElement;p&&p!==c;p=p.parentElement) if(p.tagName==="DETAILS") p.classList.add("cs-has-edit"); }); });
    if(unload){ if(dirtyCards.size) unload.mark(); else unload.clean(); }
  }
  function onTouch(e){
    var t=e.target; if(!t||!t.closest) return;
    if(t.tagName==="LABEL"&&t.control) t=t.control; else if(!isField(t)){ var l=t.closest("label"); if(l&&l.control) t=l.control; }
    touch(t);
  }
  main.addEventListener("focusin",onTouch,true); main.addEventListener("pointerdown",onTouch,true); main.addEventListener("keydown",onTouch,true);
  var editedAt=new WeakMap();
  function onEdit(e){
    if(!e.isTrusted) return; var t=e.target; if(!isField(t)) return;
    var c=cardOf(t); if(!c) return;
    editedAt.set(t,Date.now());
    if(changed(t)) lastField.set(c,t);
    recheck(c); paintDirty();
  }
  main.addEventListener("input",onEdit); main.addEventListener("change",onEdit);
  // R308: a button that fills boxes for the person ("Copy from General") counts as an edit: it sends these two around the filling
  main.addEventListener("cs:before-fill",function(e){ var c=cardOf(e.target), f=c&&fieldsOf(c)[0]; if(f) touch(f); });
  main.addEventListener("cs:after-fill",function(e){ var c=cardOf(e.target); if(c){ recheck(c); paintDirty(); } });
  // a card the page itself put back (an "Add" button that empties its inputs, a re-rendered list) is clean
  // again; this only ever CLEARS the flag - a field the page re-fills after a save never re-raises the bar
  function settle(){ var any=false; dirtyCards.forEach(function(c){ if(!document.contains(c)||!fieldsOf(c).some(changed)){ dirtyCards.delete(c); any=true; } }); if(any) paintDirty(); }
  // a failed save (an error appears right after the click) puts the edits back to "unsaved".
  // Capture phase: this runs BEFORE the button's own handler, so an error that handler writes synchronously
  // (most validation errors: BPUI.guard runs the handler up to its first await straight away) counts as new.
  function errNodes(c){ var out=Array.prototype.slice.call(c.querySelectorAll(".msg.err,[role=alert]")); MSGS.forEach(function(m){ out=out.concat(Array.prototype.slice.call(m.querySelectorAll(".err,[role=alert]"))); }); return out; }
  main.addEventListener("click",function(e){
    var b=e.target.closest&&e.target.closest("button"); if(!b) return;
    if(!isSave(b)){ if(dirtyCards.size) [0,700].forEach(function(ms){ setTimeout(settle,ms); }); return; }
    if(b.disabled||b.getAttribute("aria-busy")==="true") return;   // a save already running ignores this click (BPUI.guard)
    var c=cardOf(b); if(!c) return;
    var n=b.parentElement; while(n && n!==c && !fieldsOf(n).length) n=n.parentElement;   // the part of the card this Save belongs to
    var scope=n&&c.contains(n)?n:c, before=errNodes(c), at=Date.now(), snap=fieldsOf(scope).map(function(f){ return [f,base.has(f)?base.get(f):undefined]; });
    rebase(scope); recheck(c); paintDirty();
    [0,700,1800,4000].forEach(function(ms){ setTimeout(function(){
      if(!snap) return; var fresh=errNodes(c).filter(function(x){ return before.indexOf(x)<0; });
      if(!fresh.length){   // still fine: take values the page wrote back after saving (not ones the user typed since)
        fieldsOf(scope).forEach(function(f){ if(!(editedAt.get(f)>=at)) base.set(f,fval(f)); }); recheck(c); paintDirty(); return; }
      snap.forEach(function(p){ if(p[1]===undefined) base.delete(p[0]); else base.set(p[0],p[1]); }); snap=null; recheck(c); paintDirty();
    },ms); });
  },true);
  // B24: "Discard changes" puts every changed field back to the value it had before the user touched it (the saved
  // value), then lets the page re-run its own checks (synthetic input/change: onEdit ignores them), so a red "150%"
  // or a cleared "-5" goes back to the stored number with no error left under it. Only then is the card clean.
  function restore(c){
    var put=[];
    fieldsOf(c).forEach(function(f){ if(!changed(f)) return; var v=base.get(f);
      if(f.type==="checkbox"||f.type==="radio") f.checked=v==="1";
      else if(f.tagName==="SELECT"&&f.multiple){ var vs=v.split("\u0001"); Array.prototype.forEach.call(f.options,function(o){ o.selected=vs.indexOf(o.value)>=0; }); }
      else f.value=v;
      f.removeAttribute("data-rejected"); put.push(f); });
    put.forEach(function(f){ try{ if(f.type!=="radio"||f.checked){ f.dispatchEvent(new Event("input",{bubbles:true})); f.dispatchEvent(new Event("change",{bubbles:true})); } }catch(x){} });
    // a page handler that follows another field (country -> currency) must not leave a restored box on a new value
    put.forEach(function(f){ var v=base.get(f); if(v!==undefined && fval(f)!==v && f.type!=="checkbox" && f.type!=="radio" && !(f.tagName==="SELECT"&&f.multiple)) f.value=v; });
  }
  bDis.addEventListener("click",function(){ if(!current) return; dirtyIn(current).forEach(function(c){ restore(c); rebase(c); dirtyCards.delete(c); }); paintDirty(); });
  bGo.addEventListener("click",function(){ var d=current?dirtyIn(current)[0]:null; if(!d) return; var b=saveBtn(d,lastField.get(d)); if(!b) return; reveal(b);
    try{ b.scrollIntoView({block:"center",behavior:"smooth"}); }catch(x){} try{ b.focus({preventScroll:true}); }catch(x){}
    d.classList.add("cs-flash"); setTimeout(function(){ d.classList.remove("cs-flash"); },1600); });

  // ---- status messages belong to the section that caused them ----
  // #msg / #umsg / #nmsg sit above the cards and are shared by every section of their pane, so "Package saved."
  // (Menus) used to stay on screen on Layout rules. Each message is tagged with the section whose button was
  // used last; it only shows on that section, and leaving the section drops a success note (errors wait there).
  var actionSec=null, MSGS=["msg","umsg","nmsg"].map(function(id){ return document.getElementById(id); }).filter(Boolean);
  main.addEventListener("click",function(e){ var c=cardOf(e.target); if(c) actionSec=c.getAttribute("data-cs-sec"); },true);
  function paintMsgs(leaving){
    if(!MSGS) return;
    MSGS.forEach(function(m){
      var tag=m.getAttribute("data-cs-msg"); if(!m.firstChild){ m.removeAttribute("data-cs-msg"); m.classList.remove("cs-off"); return; }
      if(!tag){ m.classList.remove("cs-off"); return; }
      if(tag===current){ m.classList.remove("cs-off"); return; }
      if(leaving && !m.querySelector(".err,[role=alert]")){ m.textContent=""; m.removeAttribute("data-cs-msg"); m.classList.remove("cs-off"); return; }
      m.classList.add("cs-off");
    });
  }
  MSGS.forEach(function(m){
    new MutationObserver(function(){
      if(m.firstChild) m.setAttribute("data-cs-msg",actionSec||current||"");
      paintMsgs(false);
    }).observe(m,{childList:true,subtree:true,characterData:true});
  });
  var shownSec=null;
  function afterShow(){ if(!MSGS) return; var leaving=shownSec!=null&&shownSec!==current; shownSec=current; paintMsgs(leaving); settle(); paintDirty(); }

  // tabs are revealed asynchronously by role checks: redraw the nav when that happens
  if(tabs) new MutationObserver(function(){ drawNav(); if(current && !available(BYKEY[current]) && !locked(current)) show("general",{noScroll:true}); else if(!fromHash() && wanted && wanted!==current && available(BYKEY[wanted])) show(wanted,{noScroll:true}); })
    .observe(tabs,{subtree:true,attributes:true,attributeFilter:["hidden"]});

  // free trial: the demo-data card moves next to Plan & billing (General is not part of the trial)
  function onTrial(){
    var td=document.getElementById("tdControl"); if(td) td.setAttribute("data-cs-sec","billing");
    cards.forEach(function(c){ if(c.id==="tdControl") c.setAttribute("data-cs-sec","billing"); });
    if(!fromHash()) show(locked(current)||!current?firstOpen():current,{noScroll:true});
    else drawNav();
  }
  window.addEventListener("helm:trial",onTrial);
  var start="general"; try{ var st=localStorage.getItem("helm.cs.sec"); st=OLDKEY[st]||st; if(st&&BYKEY[st]) start=st; }catch(e){}
  wanted=HASH[location.hash]||start;
  if(!fromHash()) show(start,{noScroll:true});
  if(trial()) onTrial();
})();
