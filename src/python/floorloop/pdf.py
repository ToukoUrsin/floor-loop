"""The Monday list as one A4 page, and lot labels, made inside IRIS (fpdf2 + segno, pure Python).
This is Floor Loop's take on Ideas Portal DPI-I-282 "PDF reports for IRIS BI": the header tiles are SCO Business KPI
values computed from IRIS BI cubes, the body is the list the KPIs raised."""
import io, json, os, tempfile, datetime as dt, iris
import segno
from fpdf import FPDF
from . import config, db, lines as L, gs1

INK = (17, 17, 17); MUTED = (110, 110, 110); RULE = (225, 225, 225)
KIND = {"truck": "TRUCK", "store": "STORE", "lot": "LOTS"}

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
    return (s or "").replace("’", "'").replace("–", "-").replace("—", "-")

def sheet(host):
    ls = L.build(host)
    asof = L.asof()
    pdf = FPDF(format="A4", unit="mm"); pdf.set_auto_page_break(True, 12); pdf.add_page(); pdf.set_margins(14, 12, 14)
    pdf.set_font("Helvetica", "B", 18); pdf.set_text_color(*INK)
    pdf.cell(0, 9, "Floor sheet  -  %s" % asof.strftime("%A %d %B %Y"), new_x="LMARGIN", new_y="NEXT")
    pdf.set_font("Helvetica", "", 9); pdf.set_text_color(*MUTED)
    pdf.cell(0, 5, "CrunchCo Harrisburg DC. Scan a line with any phone camera when it is done; the issue closes in SCO.", new_x="LMARGIN", new_y="NEXT")
    # KPI tiles from SCO Business KPIs
    tiles = [("Trucks to keep wrapped", _kpi("FloorLoopTrucksToHold")), ("Store orders at risk", _kpi("FloorLoopPromisesAtRisk")),
             ("Lots that must not ship", _kpi("FloorLoopLotsToPull")), ("Stock that cannot ship", _kpi("FloorLoopExpiringPct", "product"))]
    y = pdf.get_y() + 3; x = 14; w = (210 - 28 - 9) / 4
    for label, val in tiles:
        pdf.set_draw_color(*RULE); pdf.rect(x, y, w, 16)
        pdf.set_xy(x + 3, y + 2); pdf.set_font("Helvetica", "B", 14); pdf.set_text_color(*INK); pdf.cell(w - 6, 7, str(val if val != "" else "-"))
        pdf.set_xy(x + 3, y + 9); pdf.set_font("Helvetica", "", 7.5); pdf.set_text_color(*MUTED); pdf.cell(w - 6, 5, label)
        x += w + 3
    pdf.set_y(y + 21)
    for l in ls:
        top = pdf.get_y()
        if top > 262: pdf.add_page(); top = pdf.get_y()
        pdf.image(_qr_png(l["url"]), x=14, y=top, w=17, h=17)
        pdf.set_xy(34, top); pdf.set_font("Helvetica", "B", 7); pdf.set_text_color(*MUTED)
        pdf.cell(0, 4, "%d  %s" % (l["n"], KIND[l["kind"]]), new_x="LMARGIN", new_y="NEXT")
        pdf.set_x(34); pdf.set_font("Helvetica", "B", 10.5); pdf.set_text_color(*INK)
        pdf.multi_cell(150, 5, _txt(l["title"]), new_x="LMARGIN", new_y="NEXT")
        pdf.set_x(34); pdf.set_font("Helvetica", "", 8); pdf.set_text_color(*MUTED)
        pdf.multi_cell(150, 3.8, _txt(l["detail"])[:560], new_x="LMARGIN", new_y="NEXT")
        pdf.rect(196 - 5, top + 1, 5, 5)   # tick box for people without a phone
        pdf.set_y(max(pdf.get_y(), top + 18) + 2); pdf.set_draw_color(*RULE); pdf.line(14, pdf.get_y() - 1, 196, pdf.get_y() - 1)
    out = os.path.join(tempfile.gettempdir(), "floorloop-sheet.pdf"); pdf.output(out); return out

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
    out = os.path.join(tempfile.gettempdir(), "floorloop-labels.pdf"); pdf.output(out); return out
