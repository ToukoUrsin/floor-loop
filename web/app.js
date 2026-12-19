"use strict";
const API = "/api/floorloop";
const $ = (s, el = document) => el.querySelector(s);
const esc = s => String(s ?? "").replace(/[&<>"]/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}[c]));
const fmtD = s => { const d = new Date(String(s).slice(0, 10) + "T12:00:00Z"); return isNaN(d) ? String(s ?? "") : d.toLocaleDateString("en-GB", {weekday: "short", day: "numeric", month: "short", year: d.getUTCFullYear() !== 2026 ? "numeric" : undefined, timeZone: "UTC"}); };
const fmtT = s => { const d = new Date(String(s).replace(" ", "T").slice(0, 16) + ":00Z"); return isNaN(d) ? String(s ?? "") : d.toLocaleString("en-GB", {weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone: "UTC"}); };
const fmtN = n => Number(n).toLocaleString("en-US");
const usd = n => "USD " + Math.round(n || 0).toLocaleString("en-US");
const pl = (n, a, b) => `${fmtN(n)} ${n === 1 ? a : (b || a + "s")}`;
const KIND = {order: "Order a part", supplier: "Call supplier", store: "Call store", late: "Late orders", lot: "Pull lots", damp: "Damp air", truck: "Truck"};
const STAKE = {order: "baskets the plan can't build without the order, at store prices", supplier: "late cargo at purchase price, plus the store orders waiting for a part the DC is short of",
  store: "value of the store orders", late: "value of the late orders to ship now or to confirm", lot: "stock at purchase price", damp: "stock arriving during the damp spell, at purchase price", truck: "cargo at purchase price"};
let live = false, snap = null, lines = [], filter = "all", reopenMin = 0;
const expanded = new Set();
const openRows = new Set();   // lines the reader opened   // kinds whose long tail the reader opened
const SHOW = 3;               // lines shown per kind before "Show N more"

async function get(path, ms = 6000) {
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms);
  try { const r = await fetch(path, {signal: c.signal, cache: "no-store"}); if (r.status >= 500) throw new Error(r.status); return await r.json(); }
  finally { clearTimeout(t); }
}
// the snapshot is on screen while the server wakes; a Done tapped then waits for it instead of being greyed out
function waitLive(ms = 90000) { const t0 = Date.now(); return new Promise((ok, no) => { const h = setInterval(() => { if (live) { clearInterval(h); ok(); } else if (Date.now() - t0 > ms) { clearInterval(h); no(new Error("the IRIS server didn't wake up")); } }, 250); }); }
function toast(msg) { const t = $("#toast"); t.textContent = msg; t.classList.add("on"); clearTimeout(toast.h); toast.h = setTimeout(() => t.classList.remove("on"), 3200); }
function setStatus(kind, text) { const s = $("#status"); s.className = "status " + kind; s.querySelector("span").textContent = text; }

function kv(d, name) { const k = d[name]; return k && k.values && k.values.length ? k.values : []; }
function one(d, name) { const v = kv(d, name); return v.length ? v[0].value : 0; }
function pooled(d, name) { const v = kv(d, name); let r = 0, b = 0; v.forEach(x => { r += x.details?.rawValue || 0; b += x.details?.baseValue || 0; }); return b ? (100 * r / b).toFixed(1) : null; }

function headline() {
  const open = k => lines.filter(l => l.kind === k && !l.done);
  // counts are what is left to do; the lines already done are named, so the totals on the cards below still add up
  // a line closed on an option that fixes nothing (wait, say nothing) is decided, not done: it is named apart
  const dn = k => { const d = lines.filter(l => l.kind === k && l.done), a = d.filter(accepted).length, n = d.length - a, p = [n && `${n} done`, a && `${a} closed with the risk accepted`].filter(Boolean); return p.length ? ` (${p.join(", ")})` : ""; };
  const od = open("order").length, s = open("supplier").length, st = open("store").length, lo = open("lot").length, tr = open("truck").length, dm = open("damp")[0], la = open("late")[0];
  const today = [s && `call ${pl(s, "supplier")}${dn("supplier")}`, st && `${s ? "" : "call "}${pl(st, "store")}${dn("store")}`].filter(Boolean).join(" and ");
  const parts = [od && `order ${pl(od, "part")}${dn("order")}`, today, la && la.facts.fromStock && `ship ${pl(la.facts.fromStock, "late order")}`, lo && `pull lots of ${pl(lo, "item")}${dn("lot")}`].filter(Boolean);
  const mon = [dm && "damp air", tr && `keep ${pl(tr, "truck")} wrapped${dn("truck")}`].filter(Boolean);
  $("#headline").innerHTML = (parts.length ? `Today: ${esc(parts.join(", "))}.` : "Today: nothing left to do.") + (mon.length ? ` <span class="n">Monday: ${esc(mon.join(", "))}.</span>` : "");
}

function render(d) {
  const damp = lines.find(l => l.kind === "damp");
  const rh = one(d, "FloorLoopRHAlarmTrucks"), stores = lines.filter(l => l.kind === "store" && (!l.done || accepted(l))).length;
  const tiles = [
    ["FloorLoopSuppliersToCall", one(d, "FloorLoopSuppliersToCall"), "suppliers to call", true],
    ["FloorLoopSupplierLate", pooled(d, "FloorLoopSupplierLate") + "%", (() => { const v = kv(d, "FloorLoopSupplierLate"); let r = 0, b = 0; v.forEach(x => { r += x.details?.rawValue || 0; b += x.details?.baseValue || 0; }); return `of supplier deliveries came after the agreed date (${fmtN(r)} of ${fmtN(b)})`; })(), false],
    ["FloorLoopPromisesAtRisk", one(d, "FloorLoopPromisesAtRisk"), `store orders likely to miss the date (at ${pl(stores, "store")})`, true],
    ["FloorLoopLateOrders", one(d, "FloorLoopLateOrders"), "store orders already past the date", false],
    ["FloorLoopLotsToPull", one(d, "FloorLoopLotsToPull"), "lots that must not ship", true],
    ["FloorLoopExpiringPct", pooled(d, "FloorLoopExpiringPct") + "%", "of stock can't ship: 21 days or fewer to expiry", false],
    ["FloorLoopDampAir", damp ? damp.facts.hours + " h" : "0 h", damp ? `of damp air ahead from ${fmtT(damp.facts.from)}` : "no damp spell ahead", !!(damp && !damp.done)],
    ["FloorLoopTrucksToHold", one(d, "FloorLoopTrucksToHold"), `trucks to keep wrapped Monday (an RH > 80% alarm flags ${rh})`, true],
  ];
  $("#kpis").innerHTML = tiles.map(([k, v, l, hot]) => `<div class="kpi${hot && v && v !== "0 h" ? " hot" : ""}"><div class="v">${esc(v)}</div><div class="l">${esc(l)}</div><div class="k">${k.replace("FloorLoop", "FloorLoop<wbr>")}</div></div>`).join("");
  const share = x => x.details && x.details.baseValue ? 100 * x.details.rawValue / x.details.baseValue : x.value;
  bars("#suppliers", kv(d, "FloorLoopSupplierLate").map(x => [x.label, share(x), `${x.details.rawValue} of ${x.details.baseValue} deliveries late`]).sort((a, b) => b[1] - a[1]), 60, [35, 40], undefined, v => v.toFixed(1) + "%");
  bars("#expiring", kv(d, "FloorLoopExpiringPct").filter(x => x.details.baseValue > 0).sort((a, b) => share(b) - share(a)).map(x => [x.label, share(x), `${x.details.rawValue.toLocaleString("en-US")} of ${x.details.baseValue.toLocaleString("en-US")} units`]), 100, [], 75);
  const rev = kv(d, "FloorLoopRevenue").slice().sort((a, b) => b.value - a.value);
  bars("#revenue", rev.map(x => [x.label, x.value, ""]), Math.max(1, ...rev.map(x => x.value)), [], Infinity, v => "$" + Math.round(v).toLocaleString("en-US"));
}
// ticks = [watch, warning]: a bar past watch is marked "watch", past warning "warning" (text + colour, never colour alone)
function bars(sel, rows, max, ticks, warn, fmt = v => Math.round(v) + "%") {
  $(sel).innerHTML = rows.map(([lab, v, title]) => {
    const state = ticks.length ? (v >= ticks[1] ? "warning" : v >= ticks[0] ? "watch" : "") : (v >= (warn ?? Infinity) ? "warning" : "");
    return `<div class="bar ${state}" title="${esc(title)}"><span class="lab">${esc(lab)}${ticks.length && state ? ` <em>${state}</em>` : ""}</span><span class="val">${fmt(v)}</span><span class="track"><span class="fill" style="width:${Math.min(100, 100 * v / max)}%"></span>${ticks.map(t => `<span class="tick" style="left:${100 * t / max}%"></span>`).join("")}</span></div>`;
  }).join("") + (ticks.length ? `<div class="legend"><i></i> watch and warning thresholds set on the SCO KPI</div>` : "");
}

// SCO's options for the line (action scenarios from its SCO issue analysis): the recommended one is picked; Done sends the pick
function optsHTML(l, id) {
  const a = l.analysis, o = (a && a.status === "workflow" && a.options || []).filter(x => x.feasible);
  // SCO's issue analysis of this line is still running (just raised, or reopened by Undo): say so instead of showing nothing
  if (a && !l.done && ["completed", "created", "in progress", "running custom bp", "awaiting sam run", "running sam"].includes(a.status)) return `<div class="opts" role="status"><span class="ol">Options from SCO's issue analysis</span>SCO's issue analysis is working them out\u2026</div>`;
  if (o.length < 2) return "";
  const usd = v => "USD " + Math.round(v).toLocaleString("en-US");
  // what SCO's analysis says each option costs or does: the first sentence of the scenario's supporting data (the rest on hover)
  const lead = s => String(s || "").split(/(?<=\.)\s/)[0];
  return `<div class="opts" role="radiogroup" aria-label="Options from SCO's issue analysis for this line"><span class="ol">Options from SCO's issue analysis</span>${o.map(x => `<label class="opt" title="${esc([x.description, x.data].filter(Boolean).join(" "))}"><input type="radio" name="o-${id}" value="${esc(x.n)}"${(drafts.get(id)?.option ? drafts.get(id).option === x.n : x.recommended) ? " checked" : ""}><b>${esc(x.n)}</b> <span class="on">${esc(x.name)}</span>${x.recommended ? ' <span class="c">recommended</span>' : ""}${lead(x.data) ? ` <span class="od">${esc(lead(x.data))}</span>` : !x.recommended && x.cost ? ` <span class="c">${usd(x.cost)} at stake</span>` : ""}</label>`).join("")}</div>`;
}
// when the floor closed it, on the wall clock (the list itself is the data's Friday 11 Dec 09:00)
// (relative, so it never reads as a second date next to the data's Friday 11 Dec 09:00)
const doneWhen = s => { const d = String(s), t = Date.parse(d.replace(" ", "T").slice(0, 19) + "Z"), m = Math.round((Date.now() - t) / 60000);
  if (!isNaN(t) && m >= 0 && m < 1) return "just now"; if (!isNaN(t) && m >= 1 && m < 60) return `${m} min ago`; if (!isNaN(t) && m >= 60 && m < 24 * 60) return `${Math.round(m / 60)} h ago`;
  return `on ${+d.slice(8, 10)} ${["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][+d.slice(5, 7) - 1]} at ${d.slice(11, 16)} UTC`; };
// what the pick changed in SCO's data: a purchase order to the backup, or lots on hold in SCO's inventory
const actedTxt = l => {
  const a = l.acted || [], po = a.filter(x => x.kind === "po"), hold = a.filter(x => x.kind === "hold");
  const D = "/api/SC/scdata/v1";
  return po.map(x => ` <span class="acted">Purchase order <a href="${D}/purchaseorders/${encodeURIComponent(x.po)}" target="_blank" rel="noopener">${esc(x.number)}</a> is in SCO: ${esc(poWhat(x))} from ${esc(x.supplier)}, ${usd(x.value)}, ${x.lines.length > 1 && x.lines.every(y => y.due) ? `${x.lines.length} weekly deliveries from ${esc(x.dueText)}` : `due ${esc(x.dueText)}`}.</span>`).join("")
    + hold.map(h => { const xs = h.lots || []; return ` <span class="acted">${xs.length === 1 ? "Lot" : "Lots"} ${xs.slice(0, 6).map(x => `<a href="${D}/productinventories/${encodeURIComponent(x.inventory)}" target="_blank" rel="noopener">${esc(x.lot)}</a>`).join(", ")}${xs.length > 6 ? ` and ${xs.length - 6} more` : ""} ${xs.length === 1 ? "is" : "are"} on hold in SCO's inventory.</span>`; }).join("");
};
const accepted = l => !!(l.done && (l.accepted || /accepted the risk/.test(l.sco?.note || "")));
// what was picked or typed on an open line survives a filter switch or a list refresh, until Done
const drafts = new Map();
// a line just put back with Undo shows open at once, even if a list read in the next minute still has it done
const undone = new Map();
function applyUndone(ls) {
  return ls.map(x => {
    if (!undone.has(x.key)) return x;
    if (!x.done || Date.now() - undone.get(x.key) > 60000) { undone.delete(x.key); return x; }
    const n = (x.issues || []).length;
    return {...x, done: false, accepted: false, doneAt: null, sco: {open: n, total: n}, analysis: x.analysis ? {...x.analysis, status: "created", chosen: null, options: []} : x.analysis};
  });
}
function pickedOpt(root) { const r = root.querySelector('.opts input:checked, .mopts input:checked'); return r ? r.value : ""; }
function lineHTML(l) {
  const sco = l.sco || {}, nIss = sco.total ?? (l.issues || []).length;
  const doneBy = (/: ([^)]+)\)$/.exec(sco.user || "") || [])[1];
  const doneRow = accepted(l) ? `<div class="sco risk"><b>Risk accepted${l.doneAt ? " " + esc(doneWhen(l.doneAt)) : ""}${doneBy ? " by " + esc(doneBy) : ""}: nothing was fixed, ${esc(l.atStakeText)} stays at stake.</b> SCO closed ${sco.total === 1 ? "its Issue" : `all ${sco.total} Issues`} as a decision, with the note \u201c${esc(sco.note)}\u201d. <a href="${API}/issues?line=${encodeURIComponent(l.key)}" target="_blank" rel="noopener">SCO's record</a>${actedTxt(l)} <button class="undo" type="button" data-undo="${l.key}">Undo</button></div>`
    : `<div class="sco"><b>\u2713 Done${l.doneAt ? " " + esc(doneWhen(l.doneAt)) : ""}${doneBy ? " by " + esc(doneBy) : ""}.</b> SCO closed ${sco.total === 1 ? "its Issue" : `all ${sco.total} Issues`} with the note \u201c${esc(sco.note)}\u201d. <a href="${API}/issues?line=${encodeURIComponent(l.key)}" target="_blank" rel="noopener">SCO's record</a>${actedTxt(l)} <button class="undo" type="button" data-undo="${l.key}">Undo</button></div>`;
  const openRow = `<div class="row"><label class="sr" for="n-${l.key}">Note for SCO</label><input class="note" id="n-${l.key}" maxlength="200" placeholder="Note for SCO (optional)" value="${esc(drafts.get(l.key)?.note || "")}"><button class="btn" data-done="${l.key}"${busyA(l) ? ` disabled title="Waiting for SCO's issue analysis to list the options"` : ""}>Done</button><button class="btn ghost" data-qr="${l.key}">QR</button><a class="rec" href="${API}/issues?line=${encodeURIComponent(l.key)}" target="_blank" rel="noopener">${nIss === 1 ? "SCO Issue" : nIss + " SCO Issues"}</a></div>`;
  const op = openRows.has(l.key);
  return `<li class="${l.kind}${l.done ? " done" : ""}${accepted(l) ? " risk" : ""}${op ? " open" : ""}" data-k="${l.key}"><span class="no">${l.n}</span>
    <div class="top" data-tog="${l.key}" role="button" tabindex="0" aria-expanded="${op}"><div class="hd"><span class="kind">${KIND[l.kind]}${l.kind === "supplier" && (l.facts?.shortParts || []).length ? ` <span class="flag" title="Ranked first: this call fixes a part the DC is short of">\u00b7 short part, so first</span>` : ""}</span><span class="money" title="${esc(STAKE[l.kind])}">${esc(l.atStakeText)}</span></div>
    <div class="t">${esc(l.title)}</div></div><div class="body">${l.do ? `<div class="do">${esc(l.do)}</div><details class="why"><summary>Why, and the numbers</summary><div class="d">${esc(l.detail)}</div></details>` : `<div class="d">${esc(l.detail)}</div>`}${l.done ? "" : optsHTML(l, l.key) + openRow}</div>${l.done ? doneRow : ""}</li>`;
}
function renderLines() {
  const keep = l => filter === "all" || (filter === "done" ? l.done : filter === "monday" ? l.when === "monday" : l.kind === filter);
  const sec = (when, title, sub) => {
    const ls = lines.filter(l => l.when === when && keep(l)); if (!ls.length) return "";
    let html = "", seen = {};
    for (const l of ls) {
      seen[l.kind] = (seen[l.kind] || 0) + 1;
      const tail = filter === "all" && !expanded.has(l.kind) && seen[l.kind] > SHOW;
      if (!tail) { html += lineHTML(l); continue; }
      if (seen[l.kind] === SHOW + 1) {
        const hid = ls.filter(x => x.kind === l.kind).slice(SHOW), rest = hid.length, nums = hid.map(x => x.n), lo = Math.min(...nums), hi = Math.max(...nums);
        const word = {order: "part", supplier: "supplier", store: "store", late: "line", lot: "item to pull", truck: "truck", damp: "spell"}[l.kind];
        html += `<li class="tail"><button class="more" data-more="${l.kind}">Show ${lo === hi ? "line " + lo : `lines ${lo}\u2013${hi}`} (${rest} more ${rest === 1 ? word : word.replace(/^(\w+)/, "$1s")})</button></li>`;
      }
    }
    return `<h3 class="sec">${title}<span>${sub}</span></h3><ol class="lines">${html}</ol>`;
  };
  const html = sec("today", "Today, Friday 11 Dec", "calls and floor work before the weekend") + sec("monday", "Monday 14 Dec", "damp air and the trucks it meets");
  $("#lines").innerHTML = html || `<p class="empty">Nothing here.</p>`;
  headline();
  renderMoment();
  watchAnalysing();
}
// a line someone else reopened is analysed again by SCO: read the list every 5 s until its options are back (at most 2 min)
const busyA = l => !!(l.analysis && !l.done && ((l.analysis.status !== "workflow" && ANALYSING.concat(["new", "queued", "pending", ""]).includes(String(l.analysis.status || "").toLowerCase())) || (l.kind === "order" && l.facts?.sam && l.facts.sam.status !== "Complete")));
const ANALYSING = ["completed", "created", "in progress", "running custom bp", "awaiting sam run", "running sam"];
let analysingTimer = 0, analysingTries = 0;
function watchAnalysing() {
  if (!live || !lines.some(l => !l.done && l.analysis && ANALYSING.includes(l.analysis.status))) { analysingTries = 0; return; }
  if (analysingTimer || analysingTries >= 24) return;
  analysingTimer = setTimeout(async () => { analysingTimer = 0; analysingTries++; try { await loadLive(); } catch {} }, 5000);
}

// after a Done or an Undo, IRIS BI rebuilds the cube behind the KPI tile in the background: read the tiles until it is done
async function settleTiles() {
  for (let i = 0; i < 12; i++) {
    await new Promise(r => setTimeout(r, 1500));
    try { const d = await get(API + "/dashboard", 20000); if (!d.building) { render(d); return; } } catch {}
  }
}
// an option that changes stock (order from the backup, pull the lots) is carried out by SCO's issue workflow a few seconds
// after the Done: read the list again until the line shows the purchase order or the holds
// (only the list: the KPI tiles can be slow while the cubes rebuild after a Done)
async function settleActed(key, oname) {
  if (!/^(Order |Pull|Ship the in-date)/.test(oname || "")) return;
  for (let i = 0; i < 45; i++) {
    await new Promise(r => setTimeout(r, i < 20 ? 1500 : 3000));
    try { const l = await get(API + "/lines", 20000); lines = applyUndone(l.lines); renderLines(); renderMoment(); } catch {}
    const x = lines.find(y => y.key === key); if (x && x.done && (x.acted || []).length && (x.kind !== "order" || x.facts?.ordered)) return;
  }
}

async function doUndo(key, b) {
  if (!live) return toast("The server is still waking up.");
  b.disabled = true; b.textContent = "Undoing\u2026";
  try {
    const r = await fetch(`${API}/lines/${encodeURIComponent(key)}/undo`, {method: "POST"});
    const j = await r.json(); if (!r.ok || j.error) throw new Error(j.message || j.error || r.status);
    undone.set(key, Date.now()); drafts.delete(key); drafts.delete("m-" + key); lines = applyUndone(lines); renderLines();
    toast(j.message); await loadLive();
    if (r.status === 202 && j.pending) await settleLine(key, false);
    settleTiles();
  } catch (err) { b.disabled = false; b.textContent = "Undo"; toast("Couldn't undo it: " + err.message + ". Try again."); loadLive().catch(() => {}); }
}
const pending = new Map();
// after a 202 from Done or Undo: read the list until the line reads done (or open again), at most two minutes
async function settleLine(key, done) {
  for (let i = 0; i < 40; i++) {
    await new Promise(r => setTimeout(r, 3000));
    try { await loadLive(); } catch {}
    const l = lines.find(x => x.key === key);
    if (l && !!l.done === done) return true;
  }
  return false;
}
const picked = new Map();    // key -> {option, oname}: what this page sent with Done   // key -> {option name, note, t0}: Done sent, SCO still working
async function doDone(key, note, option, b) {
  const oname = ((lines.find(x => x.key === key)?.analysis?.options || []).find(x => x.n === (option || "A")) || {}).name || "";
  b.disabled = true; b.textContent = live ? "Closing\u2026" : "Waiting for IRIS\u2026";
  pending.set(key, {oname, option, note, t0: Date.now()}); picked.set(key, {option: option || "A", oname}); renderMoment();
  try {
    await waitLive();
    b.textContent = "Closing\u2026";
    const r = await fetch(`${API}/lines/${encodeURIComponent(key)}/done`, {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify({by: "web", note, option, who: $("#who").value.trim()})});
    const j = await r.json(); if (!r.ok || j.error) throw new Error(j.message || j.error || r.status);
    drafts.delete(key);
    // 202: SCO's workflow is still closing it on a busy demo machine: the steps stay "on the way" until the line reads done
    if (r.status === 202 && j.pending) { toast(j.message); await settleLine(key, true); pending.delete(key); renderMoment(); settleTiles(); settleActed(key, oname); return; }
    toast(j.already ? j.message : `Closed ${pl(j.closed, "SCO Issue")}: ${[j.note, note].filter(Boolean).map(s => s.replace(/\.$/, "")).join(". ")}.${j.workflow ? ` SCO's issue workflow records option ${j.option.n}.` : ""}`);
    await loadLive().catch(() => {});
    pending.delete(key); renderMoment();
    settleTiles();
    settleActed(key, oname);
  } catch (err) { pending.delete(key); renderMoment(); b.disabled = false; b.textContent = "Done"; toast("Couldn't close it: " + err.message + ". Try again."); }
}

// ---- the moment: line 1, big, with SCO's options; after Done it lists what SCO did, as SCO records it
let heroKey = null;
const shownSteps = new Map();   // key -> receipt steps already drawn (only new ones animate in)
const heroTrace = new Map();   // key -> Visual Trace link of the line's issue analysis
function heroLine() {
  const x = heroKey && lines.find(l => l.key === heroKey); if (x) return x;
  const order = l => (l.analysis?.options || []).some(o => /^Order from/.test(o.name));
  // the first supplier line whose options include an order to the backup, done or not: a judge who finds it done sees what SCO did, and Undo
  const by = lines.slice().sort((x, y) => x.n - y.n);
  const l = by.find(l => l.kind === "order") || by.find(l => l.kind === "supplier" && order(l)) || by.find(l => l.kind === "supplier") || by[0];
  if (l && live) heroKey = l.key;
  return l;
}
async function traceFor(key) {
  if (heroTrace.has(key)) return; heroTrace.set(key, null);
  try { const j = await get(`${API}/issues?line=${encodeURIComponent(key)}`, 15000); const t = (j.issues || []).map(i => i.analysis?.visualTrace).find(Boolean); heroTrace.set(key, t || null); if (t) renderMoment(); } catch { heroTrace.delete(key); }
}
// a purchase order's lines, by item (an order in weekly deliveries has one line per week)
function poWhat(x) { const m = new Map(); (x.lines || []).forEach(y => m.set(y.name, (m.get(y.name) || 0) + y.qty)); return [...m].map(([n, q]) => `${fmtN(q)} ${n}`).join(" and "); }
// a part the plan runs short of: the arithmetic, and the plan day by day (red: baskets not built), before and after the floor's order
// the order's odds: option A's order (or the one placed, when it is that order) replayed with the supplier's own past delays
function oddsLine(f, after, po) {
  if (f.pOk == null || (po && !after)) return "";   // an order placed whose replay is not in yet: no odds for another order
  const q = after ? (po.lines || []).reduce((a, x) => a + (x.qty || 0), 0) : f.qty;
  if (after && q !== f.qty) return "";
  return `<p class="pnote podds">${after ? "This order" : `Option A's order (${fmtN(f.qty)})`}, replayed ${f.runs} times with ${esc(f.supplierName)}'s own past delivery delays: nothing short of ${esc(f.name)} in <b>${Math.round(100 * f.pOk)}%</b> of runs${f.expShortWithOrder ? `, ${fmtN(f.expShortWithOrder)} short on average` : ""}.</p>`;
}
function planCard(l) {
  const f = l.facts || {}, s = f.series || {}, po = (l.acted || []).find(x => x.kind === "po");
  // "after" only once the replay counts the floor's order (FloorLoop.cover runs a few seconds after the Done)
  const after = !!po && Array.isArray(s.lostAfter) && (f.ordered || 0) > 0, lost = (after ? s.lostAfter : s.lost) || [];
  if (!lost.length) return "";
  const W = 560, H = 86, L = 2, R = 2, T = 8, B = 20, n = lost.length, bw = (W - L - R) / n, max = Math.max(1, ...(s.lost || []));
  const d0 = Date.parse(s.from + "T12:00:00Z"), day = i => new Date(d0 + i * 864e5);
  const bars = lost.map((v, i) => v > 0 ? `<rect x="${(L + i * bw + 0.5).toFixed(1)}" y="${(T + (H - T - B) * (1 - v / max)).toFixed(1)}" width="${Math.max(1, bw - 1).toFixed(1)}" height="${((H - T - B) * v / max).toFixed(1)}" class="lost"/>` : `<rect x="${(L + i * bw + 0.5).toFixed(1)}" y="${H - B - 3}" width="${Math.max(1, bw - 1).toFixed(1)}" height="3" class="ok"/>`).join("");
  const ticks = [0, ...lost.map((_, i) => i).filter(i => day(i).getUTCDate() === 1 || (day(i).getUTCDay() === 1 && i % 14 === 12))].filter((v, i, a) => a.indexOf(v) === i);
  const stopI = Math.round((Date.parse(f.stop + "T12:00:00Z") - d0) / 864e5);
  const dm = d => d.toLocaleDateString("en-GB", {day: "numeric", month: "short", timeZone: "UTC"});
  const xmas = Math.round((Date.parse("2026-12-25T12:00:00Z") - d0) / 864e5);
  const lab = [0, xmas, ...ticks.slice(1)].filter((v, i, a) => v >= 0 && v < n && a.indexOf(v) === i && (v === 0 || Math.abs(v - stopI) > 4 || after)).map(i => `<text x="${L + i * bw}" y="${H - 5}" class="ax">${esc(dm(day(i)))}</text>`).join("");
  const stopM = !after && stopI >= 0 && stopI < n ? `<line x1="${L + stopI * bw}" x2="${L + stopI * bw}" y1="${T - 6}" y2="${H - B}" class="stopm"/><text x="${L + stopI * bw - 4}" y="${H - 5}" class="ax stopl" text-anchor="end">stops ${esc(dm(day(stopI)))}</text>` : "";
  const lostN = after && f.lostAfter != null ? f.lostAfter : lost.reduce((a, b) => a + b, 0);
  const sum = [["need until 31 Jan", f.need], ["can ship now", f.usable], ["on trucks", f.trucks], ["on open orders", f.onPO]];
  return `<div class="plan${after ? " after" : ""}${after && !lost.some(v => v > 0) ? " full" : ""}">
    <div class="psum">${sum.map(([k, v]) => `<span><b>${fmtN(v || 0)}</b>${esc(k)}</span>`).join("")}<span class="pshort"><b>${fmtN(after ? lostN : (f.lost || 0))}</b>short</span></div>
    <p class="pnote">${after ? (lostN > 0 ? `With ${esc(po.number)} in SCO, ${esc(f.name || "this part")} is still ${fmtN(lostN)} short from ${esc(fmtD(day(lost.findIndex(v => v > 0)).toISOString()))}: order the rest before then.` : `With ${esc(po.number)} in SCO, nothing waits for ${esc(f.name || "this part")} to 31 Jan if the deliveries land on the dates asked.`) : `${fmtN(f.onHand || 0)} on the shelf, but ${fmtN(f.expired || 0)} expired and ${fmtN(f.inWindow || 0)} expire inside the 21-day window. Red: baskets the plan can't build, day by day.`}</p>
    <svg viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(f.name)}: units short per day, ${after ? "after the order: none" : "from " + fmtD(f.stop)}">${bars}${stopM}${lab}</svg>
    ${oddsLine(f, after, po)}</div>`;
}
function renderMoment() {
  const el = $("#moment"), l = heroLine(); if (!el || !l) return;
  const a = l.analysis || {}, opts = (a.status === "workflow" && a.options || []).filter(x => x.feasible), id = "m-" + l.key;
  const lead = s => String(s || "").split(/(?<=\.)\s/)[0];
  const first = lead(l.detail);
  const open = lines.filter(x => !x.done).length;
  const ld = $("#lede"); if (ld && !ld.dataset.n) { ld.dataset.n = 1; } if (ld) ld.innerHTML = ld.innerHTML.replace(/Line \d+:$/, `Line ${l.n}:`);
  const head = `<div class="mk"><span>Line ${l.n} of ${lines.length}</span><span>${KIND[l.kind]}</span><span class="mm">${esc(l.atStakeText)} at stake</span></div>
    <h2 class="mt">${esc(l.title)}</h2>${l.kind === "order" ? planCard(l) : `<p class="ms">${esc(first)}</p>`}`;
  const p = pending.get(l.key);
  if (!l.done && !p) {
    const sel = drafts.get(id)?.option || (opts.find(x => x.recommended) || opts[0] || {}).n;
    const sam = l.kind === "order" && l.facts?.sam && l.facts.sam.status === "Complete" ? l.facts.sam : null;
    const tiles = opts.length >= 2 ? `<div class="mol">${sam ? `${opts.length} options, each tried by SCO's <a href="${API}/scenario/${encodeURIComponent(sam.run)}" target="_blank" rel="noopener">scenario analysis</a> on its own copy of SCO's data` : `SCO's issue analysis gives ${opts.length} options`}</div><div class="mopts" role="radiogroup" aria-label="Options from SCO's issue analysis">${opts.map(x => `<label class="mo"><input type="radio" name="${id}" value="${esc(x.n)}"${x.n === sel ? " checked" : ""}><span class="mn">${esc(x.n)}</span><b>${esc(x.name)}</b>${x.recommended ? '<em>recommended</em>' : ""}<span class="mdat">${esc(lead(x.data))}</span></label>`).join("")}</div>`
      : `<div class="mol">${busyA(l) ? (l.kind === "order" && l.analysis?.status === "workflow" ? "SCO's scenario analysis is trying the options again on a fresh copy of SCO's data\u2026" : "SCO's issue analysis is working out the options\u2026") : ""}</div>`;
    const on = (opts.find(x => x.n === sel) || {}).name;
    el.innerHTML = head + tiles + `<div class="mrow"><label class="sr" for="mn-${l.key}">Note for SCO</label><input class="note" id="mn-${l.key}" maxlength="200" placeholder="Note for SCO (optional)" value="${esc(drafts.get(id)?.note || "")}"><button class="btn mdone" data-mdone="${l.key}"${busyA(l) ? " disabled" : ""}><span>Done${on ? ":" : ""}</span>${on ? `<span class="mon">${esc(on)}</span>` : ""}</button></div>
      <p class="mf">Done sends your pick to SCO's issue workflow${opts.some(x => /^Order /.test(x.name)) ? `; ${esc(opts.filter(x => /^Order /.test(x.name)).map(x => x.n).join(" and "))} also raise${opts.filter(x => /^Order /.test(x.name)).length === 1 ? "s" : ""} a purchase order in SCO` : ""}. ${pl(open - 1, "more line")} below.</p>`;
    return;
  }
  // done, or Done sent and SCO still working
  const sco = l.sco || {}, acts = l.acted || [], po = acts.filter(x => x.kind === "po"), hold = acts.filter(x => x.kind === "hold");
  const chosen = (/^([A-Z])\b/.exec(String(a.chosen || "")) || [])[1] || picked.get(l.key)?.option || (/option ([A-Z])\b/.exec(sco.note || "") || [])[1] || "";
  const oname = p ? p.oname : ((a.options || []).find(x => x.n === chosen)?.name || picked.get(l.key)?.oname || "");
  const stock = /^(Order |Pull|Ship the in-date)/.test(oname);
  const D = "/api/SC/scdata/v1";
  const doneBy = (/: ([^)]+)\)$/.exec(sco.user || "") || [])[1];
  const seen = shownSteps.get(l.key) || new Set(); let si = 0;
  const step = (ok, html) => { const id = (ok ? "ok" : "wait") + (si++); const fresh = !seen.has(id); seen.add(id); return `<li class="${ok ? "ok" : "wait"}${fresh ? " fresh" : ""}"><i aria-hidden="true"></i><span>${html}</span></li>`; };
  shownSteps.set(l.key, seen);
  const steps = [
    step(!p, p ? `Sending ${oname ? `<b>${esc(oname)}</b>` : "your pick"} to SCO's issue workflow\u2026` : `SCO's issue workflow took ${chosen ? `option <b>${esc(chosen)}</b>` : "the pick"}${oname ? `: ${esc(oname.replace(/\.$/, ""))}` : ""}${accepted(l) ? " (risk accepted: nothing fixed)" : ""}.`),
    p ? "" : step(true, `SCO closed ${sco.total === 1 ? "the Issue" : `all ${sco.total} Issues`}${sco.note ? ` with the note \u201c${esc(sco.note)}\u201d` : ""}${doneBy ? ` (by ${esc(doneBy)}, ${esc(doneWhen(l.doneAt))})` : l.doneAt ? ` (${esc(doneWhen(l.doneAt))})` : ""}. <a href="${API}/issues?line=${encodeURIComponent(l.key)}" target="_blank" rel="noopener">SC_Data.Issue</a>`),
    ...po.map(x => step(true, `Purchase order <a href="${D}/purchaseorders/${encodeURIComponent(x.po)}" target="_blank" rel="noopener">${esc(x.number)}</a> is in <b>SC_Data.PurchaseOrder</b>: ${esc(poWhat(x))} from ${esc(x.supplier)}, ${usd(x.value)}, ${x.lines.length > 1 && x.lines.every(y => y.due) ? `${x.lines.length} weekly deliveries from ${esc(x.dueText)}` : `due ${esc(x.dueText)}`} (SCO's data API asks you to sign in: judge / floorloop).`)),
    ...hold.map(h => step(true, `${pl((h.lots || []).length, "lot")} on <b>Hold</b> in SCO's inventory (SC_Data.ProductInventory).`)),
    stock && !acts.length ? step(false, /^Order/.test(oname) ? "SCO's workflow is raising the purchase order\u2026" : "SCO's workflow is putting the lots on hold\u2026") : "",
    !p && heroTrace.get(l.key) ? step(true, `SCO's <a href="${heroTrace.get(l.key)}" target="_blank" rel="noopener">Visual Trace</a> shows the issue workflow's messages (sign in as judge / floorloop).`) : "",
  ].join("");
  if (!p) traceFor(l.key);
  el.innerHTML = head + `<ol class="receipt" aria-label="What SCO did">${steps}</ol>` + (p ? "" : `<div class="mrow end"><a class="btn ghost" href="#list-h">Next: ${pl(open, "line")} left</a><button class="btn ghost" data-mundo="${l.key}">${picked.has(l.key) ? "Undo" : "Undo, to try it yourself"}</button></div>`);
}
$("#moment").addEventListener("click", async e => {
  const b = e.target.closest("button"); if (!b) return;
  if (b.dataset.mundo) return doUndo(b.dataset.mundo, b);
  if (b.dataset.mdone) { const k = b.dataset.mdone; await doDone(k, $("#moment input.note")?.value || "", pickedOpt($("#moment")), b); }
});
$("#moment").addEventListener("change", e => { const l = heroLine(); if (!l) return; const id = "m-" + l.key, d = drafts.get(id) || {}; if (e.target.matches(".mopts input")) { d.option = e.target.value; drafts.set(id, d); renderMoment(); } });
$("#moment").addEventListener("input", e => { const l = heroLine(); if (!l || !e.target.matches("input.note")) return; const id = "m-" + l.key, d = drafts.get(id) || {}; d.note = e.target.value; drafts.set(id, d); });

$("#lines").addEventListener("click", async e => {
  const b = e.target.closest("button"); if (!b) return;
  if (b.dataset.more) { expanded.add(b.dataset.more); renderLines(); return; }
  if (b.dataset.qr) {
    const li = b.closest("li"), l = lines.find(x => x.key === b.dataset.qr), q = li.querySelector(".qr");
    if (q) { q.remove(); b.textContent = "QR"; return; }
    li.insertAdjacentHTML("beforeend", `<div class="qr"><img alt="QR code for line ${l.n}" src="${API}/qr?d=${encodeURIComponent(new URL(l.url, location.href).href)}"><span>Scan with a phone camera to open line ${l.n} and mark it done there.</span></div>`);
    b.textContent = "Hide QR"; return;
  }
  if (b.dataset.undo) { await doUndo(b.dataset.undo, b); return; }
  if (b.dataset.done) { const li = b.closest("li"); await doDone(b.dataset.done, li.querySelector("input.note")?.value || "", pickedOpt(li), b); }
});
$("#lines").addEventListener("click", e => {
  const t = e.target.closest("[data-tog]"); if (!t || e.target.closest("a, input, label")) return;
  const k = t.dataset.tog; if (openRows.has(k)) openRows.delete(k); else openRows.add(k); renderLines();
});
$("#lines").addEventListener("keydown", e => { const t = e.target.closest("[data-tog]"); if (t && (e.key === "Enter" || e.key === " ")) { e.preventDefault(); t.click(); } });
// keep what was typed or picked on a line, so a filter switch or a list refresh doesn't throw it away
const keepDraft = e => { const li = e.target.closest("li[data-k]"); if (!li || !e.target.matches("input.note, .opts input")) return; const k = li.dataset.k, d = drafts.get(k) || {}; if (e.target.matches("input.note")) d.note = e.target.value; else d.option = e.target.value; drafts.set(k, d); };
$("#lines").addEventListener("input", keepDraft); $("#lines").addEventListener("change", keepDraft);
// a printed dashboard runs every widget first: say so while the new tab loads
document.addEventListener("click", e => { const a = e.target.closest('a[href*="dashboard.pdf"], a[href*="report.pdf"]'); if (a) toast("Running every widget of the IRIS BI dashboard for the print: the PDF opens in a new tab in about 10 seconds."); });
document.querySelectorAll(".tabs button").forEach(b => b.addEventListener("click", () => {
  filter = b.dataset.f; document.querySelectorAll(".tabs button").forEach(x => x.setAttribute("aria-pressed", x === b)); renderLines();
}));

// ---- humidity chart: one axis (% RH), two lines named at their ends, the 85% rule, the damp spell shaded
function chart(w) {
  const el = $("#wx"); if (!w || !w.hours || !w.hours.length) { el.innerHTML = '<p class="note">No weather stored yet.</p>'; return; }
  const W = 400, H = 210, L = 30, R = 84, T = 14, B = 26, h = w.hours;
  const t0 = Date.parse(h[0].t.replace(" ", "T") + ":00Z"), t1 = Date.parse(h[h.length - 1].t.replace(" ", "T") + ":00Z");
  const x = t => L + (W - L - R) * (Date.parse(t.replace(" ", "T").slice(0, 16) + ":00Z") - t0) / (t1 - t0), y = v => T + (H - T - B) * (1 - v / 100);
  const path = k => h.map((p, i) => (i ? "L" : "M") + x(p.t).toFixed(1) + "," + y(p[k]).toFixed(1)).join("");
  const sp = w.spell && w.spell.damp ? w.spell : null;
  const days = h.filter(p => p.t.endsWith("00:00"));
  const last = h[h.length - 1];
  let ya = y(last.rh), yb = y(last.indoorRH); if (Math.abs(ya - yb) < 14) { if (ya < yb) yb = ya + 14; else ya = yb + 14; }
  const mon = h.find(p => p.t.startsWith(sp ? String(sp.spellFrom).slice(0, 10) : "x") && p.t.endsWith("09:00"));
  el.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Relative humidity at the Harrisburg DC, hourly, ${esc(fmtT(h[0].t))} to ${esc(fmtT(last.t))}">
    ${sp ? `<rect x="${x(String(sp.spellFrom))}" y="${T}" width="${Math.max(2, x(String(sp.spellTo)) - x(String(sp.spellFrom)))}" height="${H - T - B}" class="band"/><text x="${(x(String(sp.spellFrom)) + x(String(sp.spellTo))) / 2}" y="${T - 4}" class="bl" text-anchor="middle">damp spell</text>` : ""}
    ${[0, 50].map(v => `<line x1="${L}" x2="${W - R}" y1="${y(v)}" y2="${y(v)}" class="grid"/><text x="${L - 6}" y="${y(v) + 4}" class="ax" text-anchor="end">${v}%</text>`).join("")}
    <line x1="${L}" x2="${W - R}" y1="${y(w.rhHigh)}" y2="${y(w.rhHigh)}" class="rule"/><text x="${L - 6}" y="${y(w.rhHigh) + 4}" class="ax" text-anchor="end">${w.rhHigh}%</text>
    ${days.map(p => `<line x1="${x(p.t)}" x2="${x(p.t)}" y1="${H - B}" y2="${H - B + 4}" class="grid"/><text x="${x(p.t) + 3}" y="${H - 8}" class="ax">${esc(fmtD(p.t).replace(/ Dec$/, ""))}</text>`).join("")}
    ${mon ? `<line x1="${x(mon.t)}" x2="${x(mon.t)}" y1="${T}" y2="${H - B}" class="mark"/>` : ""}
    <path d="${path("rh")}" class="out"/><path d="${path("indoorRH")}" class="in"/>
    <text x="${W - R + 5}" y="${ya + 4}" class="lab">outdoors</text><text x="${W - R + 5}" y="${yb + 4}" class="lab">indoors, ${w.indoorC}\u00b0C</text>
    <line class="xh" x1="0" x2="0" y1="${T}" y2="${H - B}" style="display:none"/><rect class="hit" x="${L}" y="${T}" width="${W - L - R}" height="${H - T - B}"/>
  </svg><div class="tip" hidden></div>
  <div class="legend2"><span><i class="out"></i>outdoors</span><span><i class="in"></i>the same air indoors at ${w.indoorC}\u00b0C</span><span><i class="rl"></i>${w.rhHigh}% RH rule</span>${mon ? '<span><i class="mk"></i>Monday 09:00 trucks</span>' : ""}</div>
  <details><summary>As a table</summary><table><thead><tr><th>Hour</th><th>Outdoor RH</th><th>Dew point</th><th>Indoor RH</th></tr></thead><tbody>${h.filter((p, i) => i % 6 === 0).map(p => `<tr><td>${esc(fmtT(p.t))}</td><td>${p.rh}%</td><td>${p.dewC}\u00b0C</td><td>${p.indoorRH}%</td></tr>`).join("")}</tbody></table></details>`;
  $("#wx-sub").textContent = (sp ? `Damp from ${fmtT(sp.spellFrom)} to ${fmtT(sp.spellTo)}: ${sp.hours} h at ${w.rhHigh}% RH or more, dew point up to ${sp.maxDewC}\u00b0C, so the air is still ${sp.indoorRH}% RH indoors. ` : "No damp spell ahead. ")
    + `Source: ${w.source && w.source.startsWith("bundled") ? "Open-Meteo hourly data bundled with Floor Loop (" + w.source.replace(/^bundled snapshot \(|\)$/g, "").replace("T", " ").replace("Z", " UTC") + "), so every install sees the same Monday; the Weather Feed's Live setting fetches it fresh every hour" : "Open-Meteo, fetched by the Weather Feed in SCO's production"}.`;
  const svg = el.querySelector("svg"), tip = el.querySelector(".tip"), xh = el.querySelector(".xh");
  const move = ev => {
    const r = svg.getBoundingClientRect(), px = (ev.clientX - r.left) * W / r.width;
    const p = h.reduce((a, b) => Math.abs(x(b.t) - px) < Math.abs(x(a.t) - px) ? b : a);
    xh.setAttribute("x1", x(p.t)); xh.setAttribute("x2", x(p.t)); xh.style.display = "";
    tip.hidden = false; tip.innerHTML = `<b>${esc(fmtT(p.t))}</b><br>Outdoors ${p.rh}% RH, ${p.tempC}\u00b0C, dew point ${p.dewC}\u00b0C<br>Indoors at ${w.indoorC}\u00b0C: ${p.indoorRH}% RH`;
    tip.style.left = Math.min(r.width - 190, Math.max(0, (ev.clientX - r.left) - 95)) + "px";
  };
  svg.addEventListener("pointermove", move); svg.addEventListener("pointerleave", () => { tip.hidden = true; xh.style.display = "none"; });
}

// ---- lot check. Snapshot mode only (server asleep): the live server reads the same forms, and more, in floorloop/resolve.py.
function cleanLot(s) {
  s = s.trim(); const m = s.match(/\/10\/([^/?#\s]+)/) || s.match(/\(10\)\s*([^\s()]+)/); if (m) s = m[1];
  return s.toLowerCase().replace(/^(lot|batch)\s*(no\.?|number|#)?\s*[:#.\-]?\s*/, "").replace(/^[#:]+/, "").replace(/[\s\-_.]/g, "").slice(0, 8);
}
async function fetchJ(url) {
  const c = new AbortController(), t = setTimeout(() => c.abort(), 8000);
  try { const r = await fetch(url, {signal: c.signal, cache: "no-store"}); if (r.status >= 500) throw new Error(r.status); return await r.json(); }
  finally { clearTimeout(t); }
}
let lotSeq = 0;
async function checkLot(raw) {
  // only the newest check may write the verdict: an older answer that arrives late is dropped
  const my = ++lotSeq;
  raw = raw.trim(); const v = $("#verdict");
  if (!raw) { v.className = "verdict on no"; v.innerHTML = "<p>Type the lot code: the 8 characters after LOT on the label, e.g. 1c9129bd. Or an item, e.g. candy canes.</p>"; return; }
  v.className = "verdict on"; v.innerHTML = '<div class="skel">Checking\u2026</div>';
  let j;
  try {
    if (live) j = await fetchJ(`${API}/lot?soft=1&code=${encodeURIComponent(raw)}`);
    else { const c = cleanLot(raw); j = snap.lots[c] || {found: false, message: `No lot ${c} in the 09:00 snapshot. Check the 8 characters after LOT on the label.`}; }
  } catch { if (my === lotSeq) { v.className = "verdict on no"; v.innerHTML = "<p>The server didn't answer. Try again in a few seconds.</p>"; } return; }
  if (my !== lotSeq) return;
  if (!j.found && j.isItem && live) {
    try {
      const f = await fetchJ(`${API}/fefo/${encodeURIComponent(raw)}`);
      if (my !== lotSeq) return;
      if (f.lot) {
        v.className = "verdict on yes";
        v.innerHTML = `<div class="big">Ship lot ${esc(f.lot.lot)}</div><p><b>${esc(f.itemName || f.readAs || raw)}</b>: the lot that expires next and can still ship. Expires ${esc(fmtD(f.lot.expires))}, ${fmtN(f.lot.quantity)} units.${f.lot.note ? ` <i>${esc(f.lot.note)}</i>` : ""}</p>${(f.skipped || []).length ? `<p>Skip ${f.skipped.length === 1 ? "lot" : "lots"} ${esc(f.skipped.slice(0, 6).map(s => s.lot || s).join(", "))}${f.skipped.length > 6 ? ` and ${f.skipped.length - 6} more` : ""}: expired or under ${f.windowDays} days of shelf life.</p>` : ""}${(f.then || []).length ? `<p>Then ${esc(f.then.slice(0, 3).map(t => `lot ${t.lot} (${fmtN(t.quantity)})`).join(", "))}${f.then.length > 3 ? ` and ${f.then.length - 3} more` : ""}.</p>` : ""}${f.shortage ? `<p class="warn"><b>Not enough: the lots that can ship hold ${fmtN(f.shortage.stock)} units and store orders need ${fmtN(f.shortage.need)} by ${esc(f.shortage.by)}.${f.shortage.supplier ? ` The other ${fmtN(f.shortage.need - f.shortage.stock)} wait on ${esc(f.shortage.supplier)}'s late truck: see the line to call them.` : ""}</b></p>` : ""}`;
        return;
      }
      if (f.message) { v.className = "verdict on no"; v.innerHTML = `<div class="big">Nothing can ship</div><p>${esc(f.message)}</p>`; return; }
    } catch {}
  }
  if (!j.found) {
    const dym = (j.didYouMean || []).filter(x => typeof x === "string");
    v.className = "verdict on no";
    v.innerHTML = `<div class="big">${dym.length && !/^[0-9a-f]{4,8}$/i.test(dym[0]) ? "Which item?" : "Not found"}</div><p>${esc(j.message || `No lot ${raw} in stock at this site.`)}</p>${dym.length ? `<div class="chips">${dym.map(c => `<button type="button" data-c="${esc(c)}">${esc(c)}</button>`).join("")}</div>` : ""}`;
    return;
  }
  const ship = j.verdict === "SHIP", check = j.verdict === "CHECK";
  const how = j.how === "prefix" ? `<p class="warn"><b>Matched by its first characters: check that the label says LOT ${esc(j.lot)} before you act on this.</b></p>`
            : j.readAs && j.readAs !== j.lot ? `<p>Read \u201c${esc(raw.slice(0, 60))}\u201d as lot ${esc(j.lot)}.</p>` : "";
  v.className = "verdict on " + (ship ? "yes" : "no");
  v.innerHTML = `<div class="big">${ship ? "Ship it" : check ? "Check the carton" : "Don't ship"}</div>${how}
    ${j.warning ? `<p class="warn"><b>${esc(j.warning)}</b></p>` : ""}${j.held ? `<p><b>On hold in SCO's inventory:</b> the floor pulled it with Done on its line.</p>` : ""}
    <p><b>${esc(j.itemName)}</b>, lot ${esc(j.lot)}: expires ${esc(fmtD(j.expires))}, ${j.daysLeft <= 0 ? "already expired" : pl(j.daysLeft, "day") + " left"}.</p>
    ${check ? `<p>${j.datesOk ? `By its dates lot <b>${esc(j.lot)}</b> could ship. Hold the carton until the label and the lot match.` : `Hold the carton until the label and the lot match.${j.takeInstead ? ` For ${esc(j.itemName)}, take lot <b>${esc(j.takeInstead.lot)}</b> instead.` : ""}`}</p>` : ship ? (j.isFefoPick ? "<p>This is the oldest lot that can still ship.</p>" : `<p>Fine to ship, but lot <b>${esc(j.fefoLot?.lot)}</b> expires sooner and should go first.</p>`)
           : (j.takeInstead ? `<p>Take lot <b>${esc(j.takeInstead.lot)}</b> instead (expires ${esc(fmtD(j.takeInstead.expires))}, ${fmtN(j.takeInstead.quantity)} units).${j.takeInstead.note ? ` <i>${esc(j.takeInstead.note)}</i>` : ""}</p>` : "<p>No lot of this item can ship.</p>")}`;
}
$("#verdict").addEventListener("click", e => { const c = e.target.dataset?.c; if (c) { $("#lot").value = c; checkLot(c); } });
$("#lotform").addEventListener("submit", e => { e.preventDefault(); checkLot($("#lot").value); });
$("#chips").innerHTML = ["6af9dd79", "1c9129bd", "candy canes"].map(c => `<button type="button" data-c="${c}">${c}</button>`).join("");
$("#chips").addEventListener("click", e => { const c = e.target.dataset.c; if (c) { $("#lot").value = c; checkLot(c); } });

$("#reset").addEventListener("click", async () => {
  if (!live) return toast("The server is still waking up.");
  if (!confirm("Reopen every line? Everything marked done goes back on the list and SCO raises its Issues again.")) return;
  $("#reset").disabled = true;
  try { const r = await fetch(API + "/reset", {method: "POST"}); if (!r.ok) throw new Error(r.status); const j = await r.json().catch(() => ({})); toast(j.message || "Every line reopens."); for (let i = 0; i < 12; i++) { await new Promise(ok => setTimeout(ok, 8000)); await loadLive().catch(() => {}); } }
  catch { toast("That didn't work. Try again."); } finally { $("#reset").disabled = false; }
});


function edgeTrucks(trucks) {
  if (!trucks || !trucks.length) return;
  const hold = trucks.filter(t => t.v === "HOLD"), alarm = trucks.filter(t => t.v !== "HOLD" && +t.rh), rest = trucks.length - hold.length - alarm.length;
  const rhAll = trucks.filter(t => +t.rh).length, missed = hold.filter(t => !+t.rh).length;
  const m = hold.map(t => +t.m), c1 = x => Number(x).toFixed(1);
  const city = o => String(o || "").split(",")[0];
  const tip = t => `Truck ${String(t.s).slice(0, 4).toUpperCase()} from ${city(t.o)}: cartons ${c1(t.c)} \u00b0C, dock dew point ${c1(t.dew)} \u00b0C${t.v === "HOLD" ? `, keep wrapped ${t.w} h` : +t.rh ? ", humidity alarm, stays dry" : ""}`;
  const cell = (t, k) => `<i class="tk ${k}" title="${esc(tip(t))}"></i>`;
  const ws = hold.map(t => +t.w).filter(Boolean), wr = ws.length ? (Math.min(...ws) === Math.max(...ws) ? `${ws[0]} h` : `${Math.min(...ws)}\u2013${Math.max(...ws)} h`) : "";
  $("#edge-trucks").innerHTML = `<h3>Monday: keep <b>${hold.length}</b> trucks wrapped${wr ? ` ${wr}` : ""} after they arrive</h3>
    <p class="lead">A heat model over each route's hourly weather puts these cartons below the dock air's dew point when they are opened. A humidity &gt; 80% alarm flags ${rhAll} trucks: ${hold.length - missed === hold.length ? "these " + hold.length : (hold.length - missed) + " of these"} plus ${alarm.length} that stay dry. A model, not checked against real wet cartons.</p>
    <div class="tgrid" role="img" aria-label="${trucks.length} trucks: ${hold.length} will sweat, ${alarm.length} more set off the humidity alarm but stay dry, ${rest} neither">${hold.map(t => cell(t, "h")).join("")}${alarm.map(t => cell(t, "a")).join("")}${trucks.filter(t => t.v !== "HOLD" && !+t.rh).map(t => cell(t, "o")).join("")}</div>
    <ul class="leg"><li><i class="tk h"></i><b>${hold.length}</b><span>will sweat when opened: Floor Loop raises an SCO Issue for each</span></li>
    <li><i class="tk a"></i><b>${alarm.length}</b><span>more set off the humidity alarm but stay dry</span></li>
    <li><i class="tk"></i><b>${rest}</b><span>neither${missed ? ` (${missed} of the ${hold.length} would sweat without any alarm)` : ""}</span></li></ul>`;
}
function edgeCalls(n) {
  const p = n.promise, row = (lab, v, ci, us) => `<span class="lab">${lab}</span><span class="bar${us ? " us" : ""}" title="${v}% (95% interval ${ci[0]}\u2013${ci[1]}%)"><i style="width:${v}%"></i><s style="left:${ci[0]}%;width:${ci[1] - ci[0]}%"></s></span><span class="val">${v}%</span>`;
  $("#edge-calls").innerHTML = `<h3>Store calls: ranks the risk <b>better than days left alone</b> (AUC ${p.with.auc} against ${p.without.auc})</h3>
    <p class="lead">Each method picks the ${p.callShare}% of open orders it would call the store about. How many of them really missed their date? On that list the two are within noise; across all orders, Floor Loop ranks the risk better.</p>
    <div class="hb">${row("Floor Loop call list", p.with.hit, p.with.ci, true)}${row("Days left alone", p.without.hit, p.without.ci, false)}${row("Odds alone", p.oddsAlone.hit, p.oddsAlone.ci, false)}</div>
    <p class="note">Backtest on ${fmtN(p.cases)} open orders from the contest data, replayed at 27 Nov, 1 Dec and 4 Dec with only what was known then; ${p.missedShare}% of them missed. The call list takes the fewest days left to the committed date, leaves out orders Floor Loop's odds (simulated from past slips and transit times in SCO) call safe, and lets the odds break ties. Whiskers: 95% intervals.</p>`;
}

async function proof() {
  try {
    const n = await get("numbers.json", 3000), p = n.promise, s = n.sweat;
    edgeCalls(n);
    $("#proof").innerHTML = `<table><thead><tr><th>Store calls: the ${p.callShare}% of orders each method would call about</th><th style="text-align:right">really missed</th></tr></thead><tbody>
      <tr class="us"><td>Floor Loop: fewest days left, orders its odds call safe (90%+) left out, ties by the odds</td><td class="n">${p.with.hit}%</td></tr>
      <tr><td>Fewest days left to the committed date</td><td class="n">${p.without.hit}%</td></tr>
      <tr><td>Lowest odds alone (simulated from past slips and transit times in SCO)</td><td class="n">${p.oddsAlone.hit}%</td></tr>
      <tr><td>Already overdue</td><td class="n">${p.overdue.hit}%</td></tr></tbody></table>
      <p class="note">Backtest on ${p.cases.toLocaleString("en-US")} order snapshots from the contest data (as of 27 Nov, 1 Dec and 4 Dec), ${p.missedShare}% of which missed. 95% intervals: ours ${p.with.ci[0]}\u2013${p.with.ci[1]}%, days left ${p.without.ci[0]}\u2013${p.without.ci[1]}%; AUC ${p.with.auc} vs ${p.without.auc}. Trucks: ${s.hold} of ${s.inTransit} in transit get a wrap warning from the dew-point check, where a humidity > 80% rule flags ${s.rhRule}: the same ${s.hold} plus ${s.rhRule - s.hold} whose cartons stay dry.</p>`;
  } catch { $("#proof").innerHTML = '<p class="note">Backtest numbers are in the README.</p>'; }
}

// back from the phone page or a print (the browser's back-forward cache): read the list again, it may have changed
addEventListener("pageshow", e => { if (e.persisted && live) loadLive().catch(() => {}); });
async function loadLive() {
  const [d, l, w, st] = await Promise.all([get(API + "/dashboard", 20000), get(API + "/lines", 20000), get(API + "/weather").catch(() => null), get(API + "/stats").catch(() => null)]);
  lines = applyUndone(l.lines); reopenMin = l.reopenMinutes || 0; live = true; renderLines(); render(d); if (w) chart(w); if (st) edgeTrucks(st.trucks);
  $("#reopen").textContent = reopenMin ? `On this public demo a line marked done reopens by itself after ${reopenMin} minutes.` : "";
  setStatus("live", "Live from IRIS: SCO KPIs and Issues as of now");
}
async function boot() {
  proof();
  const first = loadLive().then(() => true, () => false);
  get("snapshot.json", 4000).then(s => {
    if (live) return;
    snap = s; lines = snap.lines; renderLines(); render(snap.dashboard); chart(snap.weather); edgeTrucks(snap.trucks);
    // say "snapshot" only when the live answer is really late (a sleeping demo server), not on every load
    setTimeout(() => { if (!live) setStatus("wait", "Showing the 09:00 snapshot until the IRIS server answers (the demo server sleeps when idle; waking takes up to a minute)\u2026"); }, 4000);
  }).catch(() => { if (!live) setStatus("wait", "Waking up the IRIS server\u2026"); });
  if (await first) return;
  for (let i = 0; i < 30 && !live; i++) { await new Promise(r => setTimeout(r, 3000)); try { await loadLive(); toast("IRIS is up: the list now comes straight from SCO."); } catch {} }
  if (!live) setStatus("", "The IRIS server didn't come up. Reload the page to try again.");
}
boot();
// the name typed once on this device goes with every Done into SCO's resolutionUser
{ const w = $("#who"); try { w.value = localStorage.getItem("fl-who") || ""; } catch {} w.addEventListener("change", () => { try { localStorage.setItem("fl-who", w.value.trim()); } catch {} }); }
