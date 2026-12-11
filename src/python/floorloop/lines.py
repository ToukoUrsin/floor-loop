"""Sam's Monday list: one line per thing a person on the floor must do, built from the open SCO Issues that the
Floor Loop Business KPIs raised. Trucks first (time critical), then lots to pull (floor work), then store calls."""
import collections, datetime as dt, iris
from . import config, db, gs1

KPI_TRUCK = "FloorLoopTrucksToHold"; KPI_LOT = "FloorLoopLotsToPull"; KPI_PROMISE = "FloorLoopPromisesAtRisk"

def _day(ts):
    d = dt.datetime.strptime(str(ts)[:16], "%Y-%m-%d %H:%M")
    return d.strftime("%a %d %b %H:%M").replace(" 0", " ")

def _date(ts):
    d = dt.datetime.strptime(str(ts)[:10], "%Y-%m-%d")
    return d.strftime("%a %d %b").replace(" 0", " ")

def open_issues():
    rows = db.q("SELECT uid, triggerObjectId, impactedObjectId, recordCreatedTime FROM SC_Data.Issue WHERE status = 'open' AND triggerObjectId IN (?,?,?)",
                KPI_TRUCK, KPI_LOT, KPI_PROMISE)
    by = collections.defaultdict(list)
    for r in rows:
        by[r["triggerObjectId"]].append(r)
    return by

def asof():
    return dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d")

def build(host=""):
    by = open_issues()
    today = asof()
    lines = []
    # trucks
    tr = {r["shipment"]: r for r in db.q("SELECT shipment, supplierName, origin, eta, cargoC, dockDewC, dockRH, margin, wrapHours, verdict FROM FloorLoop_Data.Truck")}
    for i in sorted(by[KPI_TRUCK], key=lambda r: str(tr.get(r["impactedObjectId"], {}).get("eta"))):
        t = tr.get(i["impactedObjectId"])
        if not t: continue
        city = (t["origin"] or "").split(",")[0]
        lines.append({"key": "T-" + t["shipment"][:8], "kind": "truck",
            "title": "Truck %s from %s: keep it wrapped %d h" % (t["shipment"][:4].upper(), city, t["wrapHours"] or 1),
            "detail": "%s from %s, due %s. Cartons about %.1f°C, dock dew point %.1f°C: water will form on them (+%.1f°C)." %
                      (t["supplierName"], t["origin"], _day(t["eta"]), t["cargoC"], t["dockDewC"], t["margin"]),
            "facts": {"margin": t["margin"], "rh": t["dockRH"], "eta": str(t["eta"]), "shipment": t["shipment"]},
            "issues": [i["uid"]], "objects": [t["shipment"]]})
    # lots, grouped by item
    lots = {r["uid"]: r for r in db.q("SELECT uid, productId, lotNumber, expirationDate, quantity FROM SC_Data.ProductInventory")}
    names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    prod = collections.defaultdict(list)
    for i in by[KPI_LOT]:
        l = lots.get(i["impactedObjectId"])
        if l: prod[l["productId"]].append((l, i))
    for pid, items in sorted(prod.items(), key=lambda kv: -sum(float(l["quantity"] or 0) for l, _ in kv[1])):
        items.sort(key=lambda x: str(x[0]["expirationDate"]))
        nxt = fefo(pid)
        units = sum(float(l["quantity"] or 0) for l, _ in items)
        bad = ", ".join("%s (%s)" % (l["lotNumber"], _exp(l["expirationDate"], today)) for l, _ in items[:4]) + (" and %d more" % (len(items) - 4) if len(items) > 4 else "")
        ship = ("Ship from lot %s (expires %s)." % (nxt["lotNumber"], _date(nxt["expirationDate"]))) if nxt else "No lot of this item can ship."
        lines.append({"key": "P-" + pid, "kind": "lot",
            "title": "%s: pull %d lot%s (%s units)" % (names.get(pid, pid), len(items), "" if len(items) == 1 else "s", "{:,}".format(int(units))),
            "detail": "%s Do not ship: %s." % (ship, bad),
            "facts": {"lots": len(items), "units": units, "shipFrom": nxt["lotNumber"] if nxt else None},
            "issues": [i["uid"] for _, i in items], "objects": [l["uid"] for l, _ in items]})
    # stores
    pr = {r["salesOrder"]: r for r in db.q("SELECT salesOrder, customerId, customerName, committed, odds, driver FROM FloorLoop_Data.Promise")}
    cust = collections.defaultdict(list)
    for i in by[KPI_PROMISE]:
        p = pr.get(i["impactedObjectId"])
        if p: cust[p["customerId"]].append((p, i))
    for cid, items in sorted(cust.items(), key=lambda kv: (-len(kv[1]), min(float(p["odds"]) for p, _ in kv[1]))):
        items.sort(key=lambda x: (str(x[0]["committed"]), float(x[0]["odds"])))
        name = items[0][0]["customerName"]
        n = len(items)
        first = items[0][0]
        lines.append({"key": "S-" + cid, "kind": "store",
            "title": "Call %s: %d order%s will likely miss the date" % (name, n, "" if n == 1 else "s"),
            "detail": _store_detail(items),
            "facts": {"orders": n, "minOdds": min(float(p["odds"]) for p, _ in items)},
            "issues": [i["uid"] for _, i in items], "objects": [p["salesOrder"] for p, _ in items]})
    for n, l in enumerate(lines, 1):
        l["n"] = n
        l["url"] = "%s/floorloop/m.html#l=%s" % (host, l["key"])
    return lines

def _driver(s):
    """'X not shipped yet (committed ship 12-11)' -> 'X not shipped yet (was due to ship 11 Dec)'; 'on a truck since 12-09' -> '... since 9 Dec'"""
    import re
    def md(m):
        d = dt.date(2026, int(m.group(1)), int(m.group(2))); return "%d %s" % (d.day, d.strftime("%b"))
    s = re.sub(r"\(committed ship (\d\d)-(\d\d)\)", lambda m: "(was due to ship %s)" % md(m), s or "")
    return re.sub(r"since (\d\d)-(\d\d)", lambda m: "since " + md(m), s)

def _store_detail(items):
    p = items[0][0]
    s = "Order %s, due %s: %s. %d%% chance it arrives on time." % (p["salesOrder"][:4].upper(), _date(p["committed"]), _driver(p["driver"]), round(100 * float(p["odds"])))
    rest = [float(q["odds"]) for q, _ in items[1:]]
    if rest:
        lo, hi = round(100 * min(rest)), round(100 * max(rest))
        s += " %d more order%s at %s." % (len(rest), "" if len(rest) == 1 else "s", ("%d%%" % lo) if lo == hi else ("%d–%d%%" % (lo, hi)))
    return s

def _exp(e, today):
    d = (dt.datetime.strptime(str(e)[:10], "%Y-%m-%d") - today).days
    return "expired" if d <= 0 else "%d d left" % d

def fefo(product, site=config.WAREHOUSE):
    """Task 2 lives in ObjectScript (FloorLoop.FEFO.Next); the list uses the very same answer."""
    import json
    n = json.loads(iris.cls("FloorLoop.FEFO").Next(product, site)._ToJSON())
    l = n.get("lot")
    return {"lotNumber": l["lot"], "expirationDate": l["expires"], "uid": l["uid"]} if l else None
