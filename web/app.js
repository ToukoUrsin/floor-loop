"use strict";
const API = "/api/floorloop";
const $ = (s, el = document) => el.querySelector(s);
const esc = s => String(s ?? "").replace(/[&<>"]/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}[c]));
const fmtD = s => { const d = new Date(String(s).slice(0, 10) + "T12:00:00Z"); return isNaN(d) ? String(s ?? "") : d.toLocaleDateString("en-GB", {weekday: "short", day: "numeric", month: "short", year: d.getUTCFullYear() !== 2026 ? "numeric" : undefined, timeZone: "UTC"}); };
const fmtN = n => Number(n).toLocaleString("en-US");
const KIND = {truck: "Truck", lot: "Lots", store: "Call"};
let live = false, snap = null, lines = [], filter = "all", showAll = false, done = new Set();

async function get(path, ms = 4000) {
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms);
  try { const r = await fetch(path, {signal: c.signal, cache: "no-store"}); if (!r.ok) throw new Error(r.status); return await r.json(); }
  finally { clearTimeout(t); }
}
function toast(msg) { const t = $("#toast"); t.textContent = msg; t.classList.add("on"); clearTimeout(toast.h); toast.h = setTimeout(() => t.classList.remove("on"), 2600); }
function setStatus(kind, text) { const s = $("#status"); s.className = "status " + kind; s.querySelector("span").textContent = text; }

function kv(d, name) { const k = d[name]; return k && k.values && k.values.length ? k.values : []; }
function one(d, name) { const v = kv(d, name); return v.length ? v[0].value : null; }
function pooled(d, name) { const v = kv(d, name); let r = 0, b = 0; v.forEach(x => { r += x.details?.rawValue || 0; b += x.details?.baseValue || 0; }); return b ? Math.round(100 * r / b) : null; }

function render(d) {
  const trucks = one(d, "FloorLoopTrucksToHold"), lots = one(d, "FloorLoopLotsToPull"), risk = one(d, "FloorLoopPromisesAtRisk");
  const stores = lines.filter(l => l.kind === "store" && !done.has(l.key)).length;
  const p = (n, a, b) => n === 1 ? a : b;
  $("#headline").innerHTML = `Monday: <span class="n">${trucks}</span> ${p(trucks, "truck", "trucks")} will sweat, ${lots} ${p(lots, "lot", "lots")} must not ship, ${stores} ${p(stores, "store needs", "stores need")} a call.`;
  const tiles = [
    ["FloorLoopTrucksToHold", trucks, "trucks to keep wrapped on arrival", true],
    ["FloorLoopLotsToPull", lots, "lots that must not ship", true],
    ["FloorLoopPromisesAtRisk", risk, "store orders likely to miss the date", true],
    ["FloorLoopLateOrders", one(d, "FloorLoopLateOrders"), "orders already past the date", false],
    ["FloorLoopExpiringPct", pooled(d, "FloorLoopExpiringPct") + "%", "of stock can't ship (under 21 days)", false],
    ["FloorLoopRHAlarmTrucks", one(d, "FloorLoopRHAlarmTrucks"), "trucks a humidity > 80% rule would flag", false],
  ];
  $("#kpis").innerHTML = tiles.map(([k, v, l, hot]) => `<div class="kpi${hot ? " hot" : ""}"><div class="v">${esc(v)}</div><div class="l">${esc(l)}</div><div class="k">${k.replace("FloorLoop", "FloorLoop<wbr>")}</div></div>`).join("");
  bars("#suppliers", kv(d, "FloorLoopSupplierLate").map(x => [x.label, x.value, `${x.details.rawValue} of ${x.details.baseValue}`]), 60, [35, 40], 40);
  bars("#expiring", kv(d, "FloorLoopExpiringPct").filter(x => x.details.baseValue > 0).sort((a, b) => b.value - a.value).map(x => [x.label, x.value, `${x.details.rawValue.toLocaleString("en-US")} units`]), 100, [], 75);
  const rev = kv(d, "FloorLoopRevenue").slice().sort((a, b) => b.value - a.value);
  bars("#revenue", rev.map(x => [x.label, x.value, ""]), Math.max(1, ...rev.map(x => x.value)), [], Infinity, v => "$" + Math.round(v).toLocaleString("en-US"));
}
function bars(sel, rows, max, ticks, warn, fmt = v => v + "%") {
  $(sel).innerHTML = rows.map(([lab, v, title]) => `<div class="bar${v >= warn ? " warn" : ""}" title="${esc(title)}"><span class="lab">${esc(lab)}</span><span class="val">${fmt(v)}</span><span class="track"><span class="fill" style="width:${Math.min(100, 100 * v / max)}%"></span>${ticks.map(t => `<span class="tick" style="left:${100 * t / max}%"></span>`).join("")}</span></div>`).join("")
    + (ticks.length ? `<div class="legend"><i></i> thresholds set on the SCO KPI</div>` : "");
}

function renderLines() {
  const shown = lines.filter(l => filter === "all" || l.kind === filter);
  const list = showAll || filter !== "all" ? shown : shown.slice(0, 9);
  $("#lines").innerHTML = list.map(l => `<li class="${l.kind}${done.has(l.key) ? " done" : ""}" data-k="${l.key}">
    <span class="no">${l.n}</span><div class="kind">${KIND[l.kind]}</div><div class="t">${esc(l.title)}</div><div class="d">${esc(l.detail)}</div>
    <div class="row">${done.has(l.key) ? `<span class="okmark">\u2713 Done. SCO Issue closed</span>` : `<button class="btn" data-done="${l.key}"${live ? "" : " disabled"}>Done</button><button class="btn ghost" data-qr="${l.key}"${live ? "" : " disabled"}>Show QR</button>`}</div></li>`).join("")
    + (list.length < shown.length ? `<li style="padding:0"><button class="more" id="more">Show all ${shown.length} lines</button></li>` : "");
}

$("#lines").addEventListener("click", async e => {
  const b = e.target.closest("button"); if (!b) return;
  if (b.id === "more") { showAll = true; renderLines(); return; }
  if (b.dataset.qr) {
    const li = b.closest("li"), l = lines.find(x => x.key === b.dataset.qr), q = li.querySelector(".qr");
    if (q) { q.remove(); b.textContent = "Show QR"; return; }
    li.insertAdjacentHTML("beforeend", `<div class="qr"><img alt="QR code for this line" src="${API}/qr?d=${encodeURIComponent(l.url)}"><span>Scan with a phone camera to open this line and mark it done there.</span></div>`);
    b.textContent = "Hide QR"; return;
  }
  if (b.dataset.done) {
    const key = b.dataset.done; b.disabled = true; b.textContent = "Closing\u2026";
    try {
      const r = await fetch(`${API}/lines/${encodeURIComponent(key)}/done`, {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify({by: "web"})});
      const j = await r.json(); if (!r.ok || j.error) throw new Error(j.message || j.error || r.status);
      if (j.already) { done.add(key); renderLines(); toast(j.message); render(await get(API + "/dashboard")); return; }
      done.add(key); renderLines(); toast(`Closed ${j.closed} SCO ${j.closed === 1 ? "Issue" : "Issues"}: ${j.note}`);
      render(await get(API + "/dashboard"));
    } catch (err) { b.disabled = false; b.textContent = "Done"; toast("Couldn't close it: " + err.message + ". Try again."); }
  }
});
document.querySelectorAll(".tabs button").forEach(b => b.addEventListener("click", () => {
  filter = b.dataset.f; document.querySelectorAll(".tabs button").forEach(x => x.setAttribute("aria-pressed", x === b)); renderLines();
}));

// Snapshot mode only (server asleep): the live server reads the same forms, and more, in floorloop/resolve.py.
function cleanLot(s) {
  s = s.trim(); const m = s.match(/\/10\/([^/?#\s]+)/) || s.match(/\(10\)\s*([^\s()]+)/); if (m) s = m[1];
  return s.toLowerCase().replace(/^(lot|batch)\s*(no\.?|number|#)?\s*[:#.\-]?\s*/, "").replace(/^[#:]+/, "").replace(/[\s\-_.]/g, "").slice(0, 8);
}
async function checkLot(raw) {
  raw = raw.trim(); const v = $("#verdict");
  if (!raw) { v.className = "verdict on no"; v.innerHTML = "<p>Type the lot code: the 8 characters after LOT on the label, e.g. 1c9129bd.</p>"; return; }
  v.className = "verdict on"; v.innerHTML = '<div class="skel">Checking\u2026</div>';
  let j;
  try {
    if (live) {
      const c = new AbortController(), t = setTimeout(() => c.abort(), 8000);
      try { const r = await fetch(`${API}/lot?code=${encodeURIComponent(raw)}`, {signal: c.signal, cache: "no-store"}); if (r.status >= 500) throw new Error(r.status); j = await r.json(); }
      finally { clearTimeout(t); }
    } else {
      const c = cleanLot(raw);
      j = snap.lots[c] || {found: false, message: `No lot ${c} in the 09:00 snapshot. Check the 8 characters after LOT on the label.`};
    }
  } catch { v.className = "verdict on no"; v.innerHTML = "<p>The server didn't answer. Try again in a few seconds.</p>"; return; }
  if (!j.found) {
    const dym = (j.didYouMean || []).filter(x => typeof x === "string");
    v.className = "verdict on no";
    v.innerHTML = `<div class="big">Not found</div><p>${esc(j.message || `No lot ${raw} in stock at this site.`)}</p>${dym.length ? `<div class="chips">${dym.map(c => `<button type="button" data-c="${esc(c)}">${esc(c)}</button>`).join("")}</div>` : ""}`;
    return;
  }
  const ship = j.verdict === "SHIP";
  v.className = "verdict on " + (ship ? "yes" : "no");
  v.innerHTML = `<div class="big">${ship ? "Ship it" : "Don't ship"}</div>
    ${j.warning ? `<p class="warn"><b>${esc(j.warning)}</b></p>` : ""}
    <p><b>${esc(j.itemName)}</b>, lot ${esc(j.lot)}${j.readAs && j.readAs !== j.lot ? ` (read from \u201c${esc(raw.slice(0, 60))}\u201d)` : ""}: expires ${esc(fmtD(j.expires))}, ${j.daysLeft <= 0 ? "already expired" : j.daysLeft + " days left"}.</p>
    ${ship ? (j.isFefoPick ? "<p>This is the oldest lot that can still ship.</p>" : `<p>Fine to ship, but lot <b>${esc(j.fefoLot?.lot)}</b> expires sooner and should go first.</p>`)
           : (j.takeInstead ? `<p>Take lot <b>${esc(j.takeInstead.lot)}</b> instead (expires ${esc(fmtD(j.takeInstead.expires))}, ${fmtN(j.takeInstead.quantity)} units).</p>` : "<p>No lot of this item can ship.</p>")}`;
}
$("#verdict").addEventListener("click", e => { const c = e.target.dataset?.c; if (c) { $("#lot").value = c; checkLot(c); } });
$("#lotform").addEventListener("submit", e => { e.preventDefault(); checkLot($("#lot").value); });
$("#chips").innerHTML = ["6af9dd79", "1c9129bd", "b271d9a8"].map(c => `<button type="button" data-c="${c}">${c}</button>`).join("");
$("#chips").addEventListener("click", e => { const c = e.target.dataset.c; if (c) { $("#lot").value = c; checkLot(c); } });

$("#reset").addEventListener("click", async () => {
  if (!live) return toast("The server is still waking up.");
  $("#reset").disabled = true;
  try { await fetch(API + "/reset", {method: "POST"}); done.clear(); await loadLive(); toast("Demo reset: every line is open again."); }
  catch { toast("Reset failed. Try again."); } finally { $("#reset").disabled = false; }
});

async function proof() {
  try {
    const n = await get("numbers.json", 3000), p = n.promise, s = n.sweat;
    $("#proof").innerHTML = `<table><thead><tr><th>Call list: the ${p.callShare}% of orders with the lowest odds</th><th style="text-align:right">really missed</th></tr></thead><tbody>
      <tr class="us"><td>Floor Loop odds (simulated from past slips and transit times in SCO)</td><td class="n">${p.with.hit}%</td></tr>
      <tr><td>Best date-only rule (days of slack)</td><td class="n">${p.without.hit}%</td></tr>
      <tr><td>Already overdue</td><td class="n">${p.overdue.hit}%</td></tr></tbody></table>
      <p class="note">Backtest on ${p.cases.toLocaleString("en-US")} order snapshots from the contest data (as of 27 Nov, 1 Dec and 4 Dec), ${p.missedShare}% of which missed. 95% intervals: ours ${p.with.ci[0]}\u2013${p.with.ci[1]}%, rule ${p.without.ci[0]}\u2013${p.without.ci[1]}%. Trucks: ${s.hold} of ${s.inTransit} in transit get a wrap warning from the dew-point check, where a humidity > 80% rule flags ${s.rhRule}.</p>`;
  } catch { $("#proof").innerHTML = '<p class="note">Backtest numbers are in the README.</p>'; }
}

async function loadLive() {
  const [d, l] = await Promise.all([get(API + "/dashboard", 5000), get(API + "/lines", 5000)]);
  lines = l.lines; live = true; render(d); renderLines();
  setStatus("live", "Live from IRIS: SCO KPIs and Issues as of now");
}
async function boot() {
  proof();
  try { await loadLive(); return; } catch {}
  try {
    snap = await get("snapshot.json", 3000); lines = snap.lines; render(snap.dashboard); renderLines();
    setStatus("wait", "Showing the 09:00 snapshot while the IRIS server wakes up (up to a minute)\u2026");
  } catch { setStatus("wait", "Waking up the IRIS server\u2026"); }
  for (let i = 0; i < 30 && !live; i++) { await new Promise(r => setTimeout(r, 3000)); try { await loadLive(); toast("IRIS is up: everything is live now."); } catch {} }
  if (!live) setStatus("", "The IRIS server didn't come up. Reload the page to try again.");
}
boot();
