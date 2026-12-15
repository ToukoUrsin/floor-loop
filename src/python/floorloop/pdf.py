"""The floor sheet (the open lines, a QR per line) and lot labels, made inside IRIS (fpdf2 + segno, pure Python).
The header tiles are SCO Business KPI values computed from IRIS BI cubes; the body is the list the KPIs raised."""
import io, json, os, hashlib, tempfile, datetime as dt, iris


def _out(name, host=""):
    # one file per kind and host (the QR codes carry the host), kept next to the app when it can be
    d = "/home/irisowner/floorloop/cache"
    if not os.access(d, os.W_OK):
        d = tempfile.gettempdir()
    tag = hashlib.sha1(host.encode()).hexdigest()[:8] if host else ""
    return os.path.join(d, "floorloop-%s%s.pdf" % (name, "-" + tag if tag else ""))
import segno
from fpdf import FPDF
from . import config, db, lines as L, gs1

INK = (17, 17, 17); MUTED = (110, 110, 110); RULE = (225, 225, 225)
KIND = {"supplier": "CALL SUPPLIER", "store": "CALL STORE", "late": "LATE ORDERS", "lot": "PULL LOTS", "damp": "DAMP AIR", "truck": "TRUCK"}
WHEN = {"today": "Today", "monday": "Monday 14 Dec"}

def _qr_png(data):
    b = io.BytesIO(); segno.make(data, error="m").save(b, kind="png", scale=6, border=1, dark="#111"); b.seek(0); return b

def _kpi(name, expand=""):
    v = iris.cls("FloorLoop.REST").KpiValue(name, expand)
    try:
        vals = json.loads(v._ToJSON()).get("values") or []
    except Exception:
        return ""
    if not vals: return ""
    if expand:   # percentage KPI expanded by a dimension: pool the raw and base values
        raw = sum((x.get("details") or {}).get("rawValue", 0) for x in vals); base = sum((x.get("details") or {}).get("baseValue", 0) for x in vals)
        return "%d%%" % round(100 * raw / base) if base else ""
    return str(vals[0].get("value", ""))

def _txt(s):
    s = (s or "").replace("\u2019", "'").replace("\u2013", "-").replace("\u2014", "-").replace("\u201c", '"').replace("\u201d", '"').replace("\u2026", "...")
    return s.encode("latin-1", "replace").decode("latin-1")

def _ranges(ns):
    """[1, 2, 3, 6, 9, 10] -> '1-3, 6, 9-10'"""
    out, ns = [], sorted(ns)
    for n in ns:
        if out and n == out[-1][1] + 1: out[-1][1] = n
        else: out.append([n, n])
    return ", ".join(str(a) if a == b else "%d-%d" % (a, b) for a, b in out)

def sheet(host):
    every = L.build(host)
    ls = [l for l in every if not l.get("done")]
    gone = [l["n"] for l in every if l.get("done")]
    asof = L.asof()
    pdf = FPDF(format="A4", unit="mm"); pdf.set_auto_page_break(True, 8); pdf.add_page(); pdf.set_margins(14, 12, 14)
    pdf.set_font("Helvetica", "B", 18); pdf.set_text_color(*INK)
    pdf.cell(0, 9, "Floor sheet  -  %s" % asof.strftime("%A %d %B %Y"), new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "", 9); pdf.set_text_color(*MUTED)
    pdf.cell(0, 5, "CrunchCo Harrisburg DC, open lines on %s. Scan a line with any phone camera when it is done; its SCO Issue closes." % asof.strftime("%d %b %Y"), new_x="LMARGIN", new_y="NEXT")
    if gone:
        pdf.cell(0, 5, _txt("Line numbers match the screen. Already done, so not printed: %s %s." % ("line" if len(gone) == 1 else "lines", _ranges(gone))), new_x="LMARGIN", new_y="NEXT")
    # KPI tiles from SCO Business KPIs
    tiles = [("Suppliers to call", _kpi("FloorLoopSuppliersToCall")), ("Store orders at risk", _kpi("FloorLoopPromisesAtRisk")),
             ("Lots that must not ship", _kpi("FloorLoopLotsToPull")), ("Damp spells ahead", _kpi("FloorLoopDampAir")),
             ("Trucks to keep wrapped", _kpi("FloorLoopTrucksToHold"))]
    y = pdf.get_y() + 3; x = 14; w = (210 - 28 - 4 * 3) / 5
    one = {"Suppliers to call": "Supplier to call", "Store orders at risk": "Store order at risk", "Lots that must not ship": "Lot that must not ship",
           "Damp spells ahead": "Damp spell ahead", "Trucks to keep wrapped": "Truck to keep wrapped"}
    # a KPI read while its cube rebuilds after a Done can come back empty: count it from the list itself then
    fallback = {"Suppliers to call": sum(1 for l in every if l["kind"] == "supplier" and not l.get("done")),
                "Store orders at risk": sum(int((l.get("facts") or {}).get("orders") or 0) for l in every if l["kind"] == "store" and not l.get("done")),
                "Lots that must not ship": sum(int((l.get("facts") or {}).get("lots") or 0) for l in every if l["kind"] == "lot" and not l.get("done")),
                "Damp spells ahead": sum(1 for l in every if l["kind"] == "damp" and not l.get("done")),
                "Trucks to keep wrapped": sum(1 for l in every if l["kind"] == "truck" and not l.get("done"))}
    tiles = [(label, val if str(val) not in ("", "None") else fallback.get(label, "")) for label, val in tiles]
    for label, val in tiles:
        if str(val) == "1": label = one.get(label, label)
        pdf.set_draw_color(*RULE); pdf.rect(x, y, w, 16)
        pdf.set_xy(x + 3, y + 2); pdf.set_font("Helvetica", "B", 14); pdf.set_text_color(*INK); pdf.cell(w - 6, 7, str(val if val != "" else "-"))
        pdf.set_xy(x + 3, y + 9); pdf.set_font("Helvetica", "", 7.5); pdf.set_text_color(*MUTED); pdf.cell(w - 6, 5, label)
        x += w + 3
    pdf.set_y(y + 21)
    when = None
    for l in ls:
        if l.get("when") != when:
            when = l.get("when")
            if pdf.get_y() > 250: pdf.add_page()
            pdf.set_font("Helvetica", "B", 12); pdf.set_text_color(*INK); pdf.cell(0, 8, WHEN.get(when, when or ""), new_x="LMARGIN", new_y="NEXT")
        top = pdf.get_y()
        # the whole line on one page: measure its text first (a line split across pages left page 2 with a stray tail)
        d = _txt(l["detail"]); d = d if len(d) <= 360 else d[:d.rfind(" ", 0, 350)] + " ... (the rest on the phone page)"
        def _n(text, size, style, lh):
            pdf.set_font("Helvetica", style, size)
            return lh * len(pdf.multi_cell(150, lh, text, dry_run=True, output="LINES"))
        need = 4 + _n(_txt(l["title"]), 10.5, "B", 5) + (_n(_txt(l["do"]), 9, "", 4.3) if l.get("do") else 0) + _n(d, 7.5, "", 3.5) + 3
        if top + max(need, 20) > 285: pdf.add_page(); top = pdf.get_y()
        pdf.image(_qr_png(l["url"]), x=14, y=top, w=17, h=17)
        pdf.set_xy(34, top); pdf.set_font("Helvetica", "B", 7); pdf.set_text_color(*MUTED)
        pdf.cell(120, 4, "%d  %s" % (l["n"], KIND.get(l["kind"], l["kind"].upper())))
        pdf.set_text_color(*INK); pdf.cell(35, 4, _txt(l.get("atStakeText") or ""), align="R", new_x="LMARGIN", new_y="NEXT")
        pdf.set_x(34); pdf.set_font("Helvetica", "B", 10.5); pdf.set_text_color(*INK)
        pdf.multi_cell(150, 5, _txt(l["title"]), new_x="LMARGIN", new_y="NEXT")
        if l.get("do"):
            pdf.set_x(34); pdf.set_font("Helvetica", "", 9); pdf.set_text_color(*INK)
            pdf.multi_cell(150, 4.3, _txt(l["do"]), align="L", new_x="LMARGIN", new_y="NEXT")
        pdf.set_x(34); pdf.set_font("Helvetica", "", 7.5); pdf.set_text_color(*MUTED)
        pdf.multi_cell(150, 3.5, d, align="L", new_x="LMARGIN", new_y="NEXT")
        pdf.rect(196 - 5, top + 1, 5, 5)   # tick box for people without a phone
        pdf.set_y(max(pdf.get_y(), top + 18) + 2); pdf.set_draw_color(*RULE); pdf.line(14, pdf.get_y() - 1, 196, pdf.get_y() - 1)
    out = _out("sheet", host); pdf.output(out); return out

def labels(host):
    """One label per lot in stock: GS1 Digital Link QR (GTIN + lot), item, lot and expiry. 3 x 8 per A4 page."""
    lots = db.q("SELECT uid, productId, lotNumber, expirationDate, quantity FROM SC_Data.ProductInventory WHERE quantity > 0 ORDER BY productId, expirationDate")
    names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    g = gs1.gtins()
    pdf = FPDF(format="A4", unit="mm"); pdf.set_auto_page_break(False); w, h = 70, 37.1
    for i, l in enumerate(lots):
        if i % 24 == 0: pdf.add_page()
        c, r = i % 3, (i % 24) // 3; x, y = c * w, r * h
        url = gs1.link(host, l["productId"], l["lotNumber"])
        pdf.image(_qr_png(url), x=x + 3, y=y + 3, w=26, h=26)
        pdf.set_xy(x + 31, y + 4); pdf.set_font("Helvetica", "B", 9); pdf.set_text_color(*INK); pdf.multi_cell(37, 4.2, _txt(names.get(l["productId"], l["productId"]))[:44])
        pdf.set_xy(x + 31, y + 15); pdf.set_font("Helvetica", "", 8); pdf.set_text_color(*MUTED)
        pdf.cell(37, 4, "LOT %s" % l["lotNumber"], new_x="LEFT", new_y="NEXT")
        pdf.cell(37, 4, "EXP %s" % str(l["expirationDate"])[:10], new_x="LEFT", new_y="NEXT")
        pdf.set_font("Helvetica", "", 6); pdf.cell(37, 4, "(01)%s(10)%s" % (g[l["productId"]], l["lotNumber"]))
        if i % 24 == 0:
            pdf.set_xy(3, 0.4); pdf.set_font("Helvetica", "", 5); pdf.set_text_color(*MUTED)
            pdf.cell(0, 2.2, "Demo labels: the GTINs are illustrative (GS1's demo prefix 952), made up for the contest data's items.")
    out = _out("labels", host); pdf.output(out); return out


# ---- DPI-I-282: an IRIS BI dashboard printed to PDF. FloorLoop.BI.Print.Data() runs each pivot widget's MDX and hands
# over plain rows and columns; this lays them out: chart widgets as horizontal bars (stacked per column) plus the numbers.
SERIES = [(47, 107, 216), (140, 109, 31), (180, 35, 24), (29, 107, 69), (110, 110, 110)]

def _num(v):
    if v == "" or v is None: return ""
    try: f = float(v)
    except Exception: return _txt(str(v))
    return "{:,}".format(int(f)) if abs(f - round(f)) < 1e-9 else "{:,.2f}".format(f)

def dashboard(d, key=""):
    pdf = FPDF(format="A4", unit="mm"); pdf.set_auto_page_break(True, 14); pdf.add_page(); pdf.set_margins(14, 12, 14)
    pdf.set_font("Helvetica", "B", 16); pdf.set_text_color(*INK)
    pdf.multi_cell(0, 7.5, _txt(d.get("title") or d["name"]), new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "", 8.5); pdf.set_text_color(*MUTED)
    now = dt.datetime.utcnow().strftime("%d %b %Y %H:%M UTC")
    if d.get("report"):
        n = sum(1 for w in d.get("widgets", []) if not w.get("pagebreak"))
        head = "%d widget%s from IRIS BI dashboard%s %s, in the order chosen, printed %s. Each widget's pivot or KPI ran at that time." % (n, "" if n == 1 else "s", "" if len(d.get("from", [])) == 1 else "s", ", ".join(d.get("from", [])), now)
    else:
        head = "IRIS BI dashboard %s, printed %s. Each widget's pivot or KPI ran at that time. %s" % (d["name"], now, d.get("description") or "")
    pdf.multi_cell(0, 4.2, align="L", text=_txt(head), new_x="LMARGIN", new_y="NEXT")
    pdf.ln(3)
    ws = list(d.get("widgets", []))
    while ws and ws[-1].get("pagebreak"): ws.pop()
    for w in ws:
        if w.get("pagebreak"):
            pdf.add_page(); continue
        rows, cols = w.get("rows") or [], w.get("columns") or []
        need = 12 + 5 * len(rows) * (2 if "chart" in (w.get("subtype") or "").lower() else 1)
        if pdf.get_y() + min(need, 80) > 280: pdf.add_page()
        pdf.set_font("Helvetica", "B", 11); pdf.set_text_color(*INK)
        pdf.multi_cell(0, 5.5, _txt(w.get("title") or w.get("dataSource")), new_x="LMARGIN", new_y="NEXT")
        if w.get("skipped") or w.get("error"):
            pdf.set_font("Helvetica", "I", 8.5); pdf.set_text_color(*MUTED)
            pdf.multi_cell(0, 4.5, _txt(w.get("skipped") or w.get("error")), new_x="LMARGIN", new_y="NEXT"); pdf.ln(3); continue
        if w.get("note"):
            pdf.set_font("Helvetica", "I", 8.5); pdf.set_text_color(*MUTED)
            pdf.multi_cell(0, 4.5, _txt(w["note"]), new_x="LMARGIN", new_y="NEXT")
        if "chart" in (w.get("subtype") or "").lower() and rows and cols:
            _bars(pdf, rows, cols, _colors(w.get("colors")))
        _table(pdf, rows, cols)
        pdf.set_font("Helvetica", "", 6.5); pdf.set_text_color(*MUTED)
        pdf.multi_cell(0, 3.2, _txt("%s  |  %s" % (w.get("dataSource"), w.get("mdx", "") if str(w.get("mdx", "")).startswith("KPI ") else "MDX: " + w.get("mdx", ""))), align="L", new_x="LMARGIN", new_y="NEXT")
        pdf.ln(4)
    # one file per print (dashboard, or report spec): a cached print is never overwritten by another one
    out = os.path.join(tempfile.gettempdir(), "floorloop-dashboard-%s.pdf" % hashlib.sha1(key.encode()).hexdigest()[:12]); pdf.output(out); return out

def _colors(s):
    """'#c8322a,#c9c4b6' (the chart's seriesColorsOverride) -> [(200, 50, 42), ...]; falls back to the print palette."""
    out = []
    for h in (s or "").split(","):
        h = h.strip().lstrip("#")
        if len(h) == 6:
            try: out.append(tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)))
            except ValueError: pass
    return out or SERIES

def _bars(pdf, rows, cols, series=SERIES):
    lw, x0, width, h = 58, 14 + 58, 210 - 28 - 58 - 22, 4.2
    tot = [sum(float(c or 0) for c in r["cells"]) for r in rows]; mx = max(tot + [1e-9])
    pdf.set_font("Helvetica", "", 7.5)
    for r, t in zip(rows, tot):
        if pdf.get_y() > 275: pdf.add_page()
        y = pdf.get_y(); pdf.set_text_color(*INK); pdf.set_xy(14, y); pdf.cell(lw - 2, h, _txt(r["label"])[:40], align="R")
        x = x0
        for i, c in enumerate(r["cells"]):
            wv = width * float(c or 0) / mx
            if wv > 0:
                pdf.set_fill_color(*series[i % len(series)]); pdf.rect(x, y + 0.5, max(wv - 0.4, 0.2), h - 1, style="F"); x += wv
        pdf.set_text_color(*MUTED); pdf.set_xy(x + 1.5, y); pdf.cell(20, h, _num(t))
        pdf.set_y(y + h + 0.6)
    if len(cols) > 1:
        x = x0; y = pdf.get_y() + 0.5
        for i, c in enumerate(cols):
            pdf.set_fill_color(*series[i % len(series)]); pdf.rect(x, y + 1, 3, 3, style="F")
            pdf.set_xy(x + 4, y); pdf.set_text_color(*INK); pdf.cell(pdf.get_string_width(_txt(c)) + 2, 5, _txt(c)); x = pdf.get_x() + 4
        pdf.set_y(y + 6)
    pdf.ln(1)

def _table(pdf, rows, cols):
    lw = 58; cw = min(32, (210 - 28 - lw) / max(1, len(cols)))
    pdf.set_font("Helvetica", "B", 7.5); pdf.set_text_color(*MUTED); pdf.set_draw_color(*RULE)
    pdf.cell(lw, 5, ""); [pdf.cell(cw, 5, _txt(c)[:22], align="R") for c in cols]; pdf.ln(5)
    pdf.set_font("Helvetica", "", 8); pdf.set_text_color(*INK)
    for r in rows:
        if pdf.get_y() > 280: pdf.add_page()
        y = pdf.get_y(); pdf.line(14, y, 14 + lw + cw * len(cols), y)
        pdf.cell(lw, 4.6, _txt(r["label"])[:44]); [pdf.cell(cw, 4.6, _num(c), align="R") for c in r["cells"]]; pdf.ln(4.6)
    pdf.ln(1)
