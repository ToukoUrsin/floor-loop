"use strict";
// Report builder (Ideas Portal DPI-I-282): widgets from any saved IRIS BI dashboard, in your order, split into pages, printed as one PDF.
// The report lives in the page address (#w=...&title=...): Folder/Name.dashboard:N per widget (N = its place in reading order), "|" = new page.
const API = "/api/floorloop", $ = s => document.querySelector(s);
const esc = s => String(s ?? "").replace(/[&<>"]/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"}[c]));
let dash = [], items = [];
const EXAMPLE = {title: "Friday calls", w: ["FloorLoop/Sam.dashboard:1", "FloorLoop/Sam.dashboard:3", "|", "FloorLoop/Sam.dashboard:5"]};
const find = id => { const [n, i] = [id.slice(0, id.lastIndexOf(":")), +id.slice(id.lastIndexOf(":") + 1)]; const d = dash.find(x => x.name === n); return d && d.widgets.find(w => w.i === i) && {d, w: d.widgets.find(w => w.i === i)}; };
function readHash() {
  const h = new URLSearchParams(location.hash.slice(1));
  if (!h.has("w")) return EXAMPLE;
  return {title: h.get("title") || "", w: h.get("w").split(",").filter(Boolean)};
}
function save() {
  const h = new URLSearchParams(); h.set("w", items.join(",")); if ($("#rtitle").value.trim()) h.set("title", $("#rtitle").value.trim());
  history.replaceState(null, "", "#" + h.toString().replace(/%2F/g, "/").replace(/%3A/g, ":").replace(/%2C/g, ",").replace(/%7C/g, "|"));
  const q = new URLSearchParams({w: items.join(",")}); if ($("#rtitle").value.trim()) q.set("title", $("#rtitle").value.trim());
  const ok = items.some(x => x !== "|");
  $("#rpdf").href = ok ? API + "/report.pdf?" + q.toString() : "#"; $("#rpdf").setAttribute("aria-disabled", ok ? "false" : "true"); $("#rpdf").style.opacity = ok ? "" : ".4";
}
function renderList() {
  $("#rlist").innerHTML = items.length ? items.map((id, k) => {
    const ctl = `<button class="s" type="button" data-up="${k}" aria-label="Move up" ${k ? "" : "disabled"}>\u2191</button><button class="s" type="button" data-dn="${k}" aria-label="Move down" ${k < items.length - 1 ? "" : "disabled"}>\u2193</button><button class="s" type="button" data-rm="${k}" aria-label="Remove">\u2715</button>`;
    if (id === "|") return `<li class="brk"><span class="t">New page</span>${ctl}</li>`;
    const f = find(id);
    return `<li><span class="t">${esc(f ? f.w.title || f.w.dataSource : id)}<small>${esc(f ? f.d.name.replace(/\.dashboard$/, "") + (f.w.prints ? "" : " \u00b7 listed, not drawn") : "not found")}</small></span>${ctl}</li>`;
  }).join("") : '<li class="empty">Nothing yet: add widgets from the left.</li>';
  save();
}
function renderSrc() {
  $("#src").classList.remove("empty");
  $("#src").innerHTML = dash.map(d => `<details ${d.name.startsWith("FloorLoop/") ? "open" : ""}><summary>${esc(d.title)} <small>(${esc(d.name)})</small></summary><ul>${d.widgets.map(w => `<li><span class="t">${esc(w.title || w.dataSource)}<small>${esc(w.dataSource)}${w.prints ? "" : " \u00b7 listed, not drawn"}</small></span><button class="s" type="button" data-add="${esc(d.name + ":" + w.i)}">Add</button></li>`).join("")}</ul></details>`).join("");
}
document.addEventListener("click", e => {
  const b = e.target.closest("button"); if (!b) return;
  if (b.dataset.add) { items.push(b.dataset.add); renderList(); }
  else if (b.dataset.up) { const k = +b.dataset.up; [items[k - 1], items[k]] = [items[k], items[k - 1]]; renderList(); }
  else if (b.dataset.dn) { const k = +b.dataset.dn; [items[k + 1], items[k]] = [items[k], items[k + 1]]; renderList(); }
  else if (b.dataset.rm) { items.splice(+b.dataset.rm, 1); renderList(); }
});
$("#rbrk").addEventListener("click", () => { if (items.length && items[items.length - 1] !== "|") { items.push("|"); renderList(); } });
$("#rclear").addEventListener("click", () => { items = []; $("#rtitle").value = ""; renderList(); });
$("#rtitle").addEventListener("input", save);
$("#rpdf").addEventListener("click", e => { if (!items.some(x => x !== "|")) e.preventDefault(); });
(async () => {
  const r = readHash(); items = r.w; $("#rtitle").value = r.title; renderList();
  for (let i = 0; i < 20; i++) {
    try { const res = await fetch(API + "/dashboards.json", {cache: "no-store"}); if (!res.ok) throw new Error(res.status); dash = (await res.json()).dashboards; renderSrc(); renderList(); return; }
    catch { $("#src").textContent = "Waiting for the IRIS server to wake up\u2026"; await new Promise(r => setTimeout(r, 3000)); }
  }
  $("#src").textContent = "The server didn't answer. Reload to try again.";
})();

// right after a Done, IRIS BI rebuilds the cubes behind the dashboard for a few seconds: a widget then says so; load the dashboard again until it is back
(() => {
  const fr = document.querySelector("#frame iframe"), box = $("#frame"), wait = box && box.querySelector(".wait"); if (!fr) return;
  let tries = 0, timer = 0;
  const check = () => {
    let txt = ""; try { txt = fr.contentDocument && fr.contentDocument.body ? fr.contentDocument.body.innerText : ""; } catch { return; }
    if (/currently being rebuilt/i.test(txt) && tries < 8) {
      tries++; clearInterval(timer);
      if (wait) wait.textContent = "IRIS BI is rebuilding a cube after the last Done (a few seconds); loading the dashboard again\u2026";
      box.classList.remove("ready"); setTimeout(() => { fr.src = fr.src; }, 5000);
    }
  };
  fr.addEventListener("load", () => { clearInterval(timer); let n = 0; timer = setInterval(() => { check(); if (++n > 20) clearInterval(timer); }, 1500); });
})();

// a printed dashboard runs every widget first: say so on the button while the new tab loads
document.addEventListener("click", e => { const a = e.target.closest('a[href*="dashboard.pdf"], a[href*="report.pdf"]'); if (!a || a.getAttribute("aria-disabled") === "true") return; const t = a.textContent; a.textContent = "Running every widget\u2026 (about 10 s)"; setTimeout(() => { a.textContent = t; }, 12000); });
