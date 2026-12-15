"use strict";
const API = "/api/floorloop", main = document.getElementById("main");
const esc = s => String(s ?? "").replace(/[&<>"]/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}[c]));
const fmtD = s => { const d = new Date(String(s).slice(0, 10) + "T12:00:00Z"); return isNaN(d) ? String(s ?? "") : d.toLocaleDateString("en-GB", {weekday: "short", day: "numeric", month: "short", year: d.getUTCFullYear() !== 2026 ? "numeric" : undefined, timeZone: "UTC"}); };
const fmtN = n => Number(n).toLocaleString("en-US");
const KIND = {order: "Order a part", supplier: "Call supplier", store: "Call store", late: "Late orders", lot: "Pull lots", damp: "Damp air", truck: "Truck"};
async function get(p) { const c = new AbortController(), t = setTimeout(() => c.abort(), 5000); try { const r = await fetch(p, {signal: c.signal, cache: "no-store"}); if (r.status === 502 || r.status === 503 || r.status === 504) throw new Error(r.status); if (r.status >= 500) { let j = {}; try { j = await r.json(); } catch {} return {error: "server", message: "The server hit an error (" + (j.message || j.error || "HTTP " + r.status) + "). Reload to try again; if it keeps happening, use the list on the main page."}; } return await r.json(); } finally { clearTimeout(t); } }
const savedWho = () => { try { return localStorage.getItem("fl-who") || ""; } catch { return ""; } };
let gen = 0;   // each route gets a number; a slow answer for an older route never paints over a newer one
async function retry(fn, g) {
  for (let i = 0; i < 20 && g === gen; i++) {
    try { return await fn(); } catch { if (g !== gen) return; main.innerHTML = '<h1>Waiting for the server\u2026</h1><p class="d">It sleeps after a quiet spell and takes up to a minute to wake, or it is busy with other visitors. The page carries on by itself.</p>'; await new Promise(r => setTimeout(r, 3000)); }
  }
  if (g === gen) main.innerHTML = "<h1>The server didn't answer</h1><p class='d'>Reload the page to try again.</p>";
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
  return `<div class="opts" role="radiogroup" aria-label="Options from SCO's issue analysis for this line"><span class="ol">Options from SCO's issue analysis</span>${o.map(x => `<label class="opt" title="${esc([x.description, x.data].filter(Boolean).join(" "))}"><input type="radio" name="o-${id}" value="${esc(x.n)}"${x.recommended ? " checked" : ""}><b>${esc(x.n)}</b> <span class="on">${esc(x.name)}</span>${x.recommended ? ' <span class="c">recommended</span>' : ""}${lead(x.data) ? ` <span class="od">${esc(lead(x.data))}</span>` : !x.recommended && x.cost ? ` <span class="c">${usd(x.cost)} at stake</span>` : ""}</label>`).join("")}</div>`;
}
function pickedOpt(root) { const r = root.querySelector('.opts input:checked'); return r ? r.value : ""; }
async function line(key, g) {
  const l = await get(API + "/lines/" + encodeURIComponent(key));
  if (g !== gen) return;
  if (l.error) { main.innerHTML = `<h1>${l.error === "server" ? "Server error" : "No such line"}</h1><p class="d">${esc(l.message)}</p>`; return; }
  const risk = l.done && (l.accepted || /accepted the risk/.test(l.sco?.note || ""));
  if (l.done) { main.innerHTML = `<div class="kind">${risk ? "Risk accepted, nothing fixed" : "Done"} \u00b7 line ${l.n || ""}</div><h1>${esc(l.title || "This one is already done")}</h1><p class="d">${esc(l.message || "")}${l.sco && l.sco.note ? ` SCO's note: \u201c${esc(l.sco.note)}\u201d.` : ""}${(l.acted || []).map(a => " " + esc(a.message || "")).join("")}</p><button class="btn ghost" id="undo">Undo: put it back on the list</button><div class="after" id="after"></div>`; undoBtn(key, g); return; }
  // SCO's issue analysis is still listing the options (just raised, or put back by Undo): read the line again shortly
  const busy = !!(l.analysis && ["completed", "created", "in progress", "running custom bp", "awaiting sam run", "running sam"].includes(l.analysis.status));
  if (busy) setTimeout(() => { if (g === gen) line(key, g); }, 5000);
  if (l.error) { main.innerHTML = `<h1>No such line</h1><p class="d">${esc(l.message)}</p>`; return; }
  main.innerHTML = `<div class="kind ${l.kind}">${KIND[l.kind]} \u00b7 line ${l.n}</div><h1>${esc(l.title)}</h1>${l.atStakeText ? `<p class="money">${esc(l.atStakeText)} at stake</p>` : ""}${l.do ? `<p class="do">${esc(l.do)}</p><details class="why"><summary>Why, and the numbers</summary><p class="d">${esc(l.detail)}</p></details>` : `<p class="d">${esc(l.detail)}</p>`}${optsHTML(l, "m")}
    <label class="sr" for="who">Your name for SCO's record</label><input id="who" class="note" maxlength="30" autocomplete="name" placeholder="Your name (optional)" value="${esc(savedWho())}">
    <label class="sr" for="note">Note for SCO</label><input id="note" class="note" maxlength="200" placeholder="Note for SCO (optional)">
    <button class="btn big" id="done"${busy ? ` disabled title="Waiting for SCO's issue analysis to list the options"` : ""}>Mark done</button><div class="after" id="after"></div>`;
  document.getElementById("done").onclick = async e => {
    const b = e.currentTarget; b.disabled = true; b.textContent = "Closing\u2026"; const typed = document.getElementById("note").value.trim(), who = document.getElementById("who").value.trim(); try { localStorage.setItem("fl-who", who); } catch {}
    try {
      const r = await fetch(`${API}/lines/${encodeURIComponent(key)}/done`, {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify({by: "phone", note: typed, who, option: pickedOpt(main)})});
      const j = await r.json(); if (r.status === 409) { b.disabled = false; b.textContent = "Mark done"; document.getElementById("after").textContent = j.message; return; }
      if (!r.ok || j.error) throw new Error(j.message || j.error || r.status);
      if (j.already) { b.textContent = "Already done"; document.getElementById("after").textContent = j.message; return; }
      // 202: SCO's workflow is still closing it on a busy demo machine: wait for the line to read done
      if (r.status === 202 && j.pending) {
        b.textContent = "Sent …"; document.getElementById("after").textContent = j.message;
        for (let i = 0; i < 40; i++) { await new Promise(r => setTimeout(r, 3000)); try { const back = await (await fetch(`${API}/lines/${encodeURIComponent(key)}`, {cache: "no-store"})).json(); if (back && back.done) { b.textContent = "Done \u2713"; document.getElementById("after").innerHTML = `${esc("Closed in SCO" + (back.sco && back.sco.note ? " with the note: " + back.sco.note : "") + ".")} <button class="btn ghost" id="undo">Undo</button>`; document.getElementById("note").disabled = true; undoBtn(key, g); return; } } catch {} }
        b.disabled = false; b.textContent = "Mark done"; document.getElementById("after").textContent = "SCO has not closed it yet. Look again in a minute."; return;
      }
      b.textContent = "Done \u2713"; document.getElementById("after").innerHTML = `${esc(`Closed ${j.closed} SCO ${j.closed === 1 ? "Issue" : "Issues"} with the note: ${[j.note, typed].filter(Boolean).map(s => s.replace(/\.$/, "")).join(". ")}.${j.workflow ? ` SCO's issue workflow records option ${j.option.n}.` : ""}`)} <button class="btn ghost" id="undo">Undo</button>`; document.getElementById("note").disabled = true; main.querySelectorAll(".opts input").forEach(i => { i.disabled = true; }); undoBtn(key, g);
    } catch (err) {
      // a busy demo server can time out at the proxy after it closed the line: look before asking for another tap
      try { const back = await (await fetch(`${API}/lines/${encodeURIComponent(key)}`, {cache: "no-store"})).json(); if (back && back.done) { b.textContent = "Done \u2713"; document.getElementById("after").textContent = "Closed: SCO has the line done (the first answer timed out)."; return; } } catch {}
      b.disabled = false; b.textContent = "Mark done"; const a = document.getElementById("after"); a.classList.add("err");
      a.textContent = /JSON|Failed to fetch|NetworkError|50\d/.test(String(err.message)) ? "The server is busy and didn't answer. Tap again: a second tap never closes the line twice." : "Couldn't close it: " + err.message + ". Tap again.";
    }
  };
}
// a Done tapped by mistake: the line goes back on the list and SCO raises its Issue again
function undoBtn(key, g) {
  const u = document.getElementById("undo"); if (!u) return;
  u.onclick = async () => {
    u.disabled = true; u.textContent = "Undoing\u2026";
    try {
      const r = await fetch(`${API}/lines/${encodeURIComponent(key)}/undo`, {method: "POST"});
      const j = await r.json(); if (!r.ok || j.error) throw new Error(j.message || j.error || r.status);
      if (r.status === 202 && j.pending) { for (let i = 0; i < 40; i++) { await new Promise(r => setTimeout(r, 3000)); try { const back = await (await fetch(`${API}/lines/${encodeURIComponent(key)}`, {cache: "no-store"})).json(); if (back && !back.done) break; } catch {} } }
      if (g === gen) { await line(key, g); const a = document.getElementById("after"); if (a) a.textContent = j.message || "Back on the list: SCO reopened its Issue."; }
    } catch (err) { u.disabled = false; u.textContent = "Undo"; document.getElementById("after").textContent = "Couldn't undo it (" + err.message + "). Try again."; }
  };
}
async function lot(code, gtin, g) {
  const j = await get(API + "/lot?code=" + encodeURIComponent(code) + (gtin ? "&gtin=" + encodeURIComponent(gtin) : ""));
  if (g !== gen) return;
  if (!j.found) { main.innerHTML = `<div class="verdict no"><div class="big">Not found</div><p>${esc(j.message || `No lot ${code} in stock here.`)}</p></div>`; return; }
  const ship = j.verdict === "SHIP", check = j.verdict === "CHECK";
  main.innerHTML = `<div class="verdict ${ship ? "yes" : "no"}"><div class="big">${ship ? "Ship it" : check ? "Check the carton" : "Don't ship"}</div>
    ${j.how === "prefix" ? `<p><b>Matched by its first characters: check that the label says LOT ${esc(j.lot)}.</b></p>` : ""}${j.warning ? `<p><b>${esc(j.warning)}</b></p>` : ""}${j.held ? "<p><b>On hold in SCO's inventory:</b> the floor pulled it with Done on its line.</p>" : ""}<p><b>${esc(j.itemName)}</b><br>Lot ${esc(j.lot)}, expires ${esc(fmtD(j.expires))} (${j.daysLeft <= 0 ? "expired" : j.daysLeft + " days left"}).</p></div>
    ${check ? `<p class="d">${j.datesOk ? `By its dates lot <b>${esc(j.lot)}</b> could ship. Hold the carton until the label and the lot match.` : `Hold the carton until the label and the lot match.${j.takeInstead ? ` For ${esc(j.itemName)}, take lot <b>${esc(j.takeInstead.lot)}</b>.` : ""}`}</p>` : ship ? (j.isFefoPick ? '<p class="d">Oldest lot that can still ship: take this one.</p>' : `<p class="d">It can ship, but lot <b>${esc(j.fefoLot?.lot)}</b> expires sooner: take that first.</p>`)
           : (j.takeInstead ? `<p class="d">Stores need 21 days of shelf life. Take lot <b>${esc(j.takeInstead.lot)}</b> instead: expires ${esc(fmtD(j.takeInstead.expires))}, ${fmtN(j.takeInstead.quantity)} units.</p>` : '<p class="d">No lot of this item can ship.</p>')}`;
}
// no line in the link: the list itself, one tap per line (the full page with tiles and charts is the desktop view)
async function list(g) {
  const j = await get(API + "/lines");
  if (g !== gen) return;
  if (j.error) { main.innerHTML = `<h1>Server error</h1><p class="d">${esc(j.message)}</p>`; return; }
  const ls = j.lines || [], open = ls.filter(l => !l.done).length;
  const row = l => `<li${l.done ? ' class="done"' : ""}><a href="#l=${encodeURIComponent(l.key)}"><span class="n">${l.n}</span><span class="tt"><span class="kind ${l.kind}">${KIND[l.kind]}${l.done ? " \u00b7 closed" : ""}</span>${esc(l.title)}</span><span class="amt">${esc(l.atStakeText || "")}</span></a></li>`;
  const sec = (w, h) => { const s = ls.filter(l => l.when === w); return s.length ? `<h2>${h}</h2><ol class="mlist">${s.map(row).join("")}</ol>` : ""; };
  main.innerHTML = `<div class="kind">Floor Loop \u00b7 CrunchCo DC</div><h1>${open} lines open</h1><p class="d">Tap a line to see what to do and mark it done. <a href="./">Full page</a></p>${sec("today", "Today, Fri 11 Dec")}${sec("monday", "Monday 14 Dec")}`;
}
function route() {
  const h = new URLSearchParams(location.hash.slice(1));
  const g = ++gen; window.scrollTo(0, 0);
  if (h.get("l")) retry(() => line(h.get("l"), g), g);
  else if (h.get("lot")) retry(() => lot(h.get("lot"), h.get("gtin"), g), g);
  else retry(() => list(g), g);
}
addEventListener("hashchange", route); route();
