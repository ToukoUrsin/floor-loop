"""Problem 1, late suppliers: which supplier to call today, about which truck, and what is at stake.
A truck is late when it is still on the road and the supplier's own ETA is after the delivery date it committed to.
Call a supplier when one of its late trucks carries a part the DC is short of (shippable stock below what store
orders need in the next 7 days), or when two or more of its trucks are late. Trucks whose ETA passed with no arrival
in SCO are counted apart: check receiving before blaming the supplier. Backup: the supplier with the lowest late share since 20 Nov that is not on today's call list itself (every supplier
ships every part in CrunchCo's data). Stored in FloorLoop_Data.SupplierCall; the KPI FloorLoopSuppliersToCall
raises one SCO Issue per supplier to call."""
import collections, datetime as dt, statistics, iris
from . import config, db, money

def _ts(v):
    return dt.datetime.strptime(str(v)[:16], "%Y-%m-%d %H:%M") if v else None

def _day(d):
    return d.strftime("%a %d %b").replace(" 0", " ")

def asof():
    return dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d").replace(hour=9)

def shortages(today=None, horizon=7):
    """{part: {"stock": shippable units, "need": units store orders need by today+horizon, "orders": [...], "value": USD}}
    for every part whose shippable stock is below that need. Shippable = expires more than the ship window after today."""
    today = today or asof()
    win = int(iris.cls("FloorLoop.Util").ShipWindow())
    stock = collections.Counter()
    for r in db.q("SELECT productId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE siteLocationId = ?", config.WAREHOUSE):
        e = _ts(r["expirationDate"])
        if e and (e.date() - today.date()).days > win:
            stock[r["productId"]] += float(r["quantity"] or 0)
    bom = collections.defaultdict(list)
    for r in db.q("SELECT productId, itemId, quantity FROM SC_Data.BOM"):
        bom[r["productId"]].append((r["itemId"], float(r["quantity"] or 0)))
    shipped = {r["o"] for r in db.q("SELECT DISTINCT salesOrderId AS o FROM SC_Data.SalesShipmentLine")}
    end = (today + dt.timedelta(days=horizon)).strftime("%Y-%m-%d 23:59:59")
    need = collections.Counter(); orders = collections.defaultdict(dict)
    for r in db.q("SELECT l.salesOrderId, l.productId, l.quantity, l.value, o.committedShipDate FROM SC_Data.SalesOrderLine l JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId "
                  "WHERE o.orderStatus = 'Open' AND o.committedShipDate <= ?", end):
        if r["salesOrderId"] in shipped:
            continue
        for part, q in bom[r["productId"]]:
            need[part] += q * float(r["quantity"] or 0)
            orders[part][r["salesOrderId"]] = orders[part].get(r["salesOrderId"], 0) + float(r["value"] or 0)
    out = {}
    for p, n in need.items():
        if stock[p] < n:
            out[p] = {"stock": int(stock[p]), "need": int(n), "orders": len(orders[p]), "value": round(sum(orders[p].values()), 2),
                      "by": _day(today + dt.timedelta(days=horizon))}
    return out

def reliability(today=None):
    """{supplier: (late share of deliveries since the data starts, deliveries, median door-to-door days)}"""
    rows = db.q("SELECT supplierId, actualShipDate, actualTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL")
    by = collections.defaultdict(list)
    for r in rows:
        a, c, s = _ts(r["actualTimeOfArrival"]), _ts(r["committedTimeOfArrival"]), _ts(r["actualShipDate"])
        if a and c:
            by[r["supplierId"]].append((a.date() > c.date(), (a - s).days if s else None))
    return {k: (sum(x for x, _ in v) / len(v), len(v), statistics.median([d for _, d in v if d is not None] or [0])) for k, v in by.items()}

_LT = {}
def _lead():
    if "v" not in _LT:
        from . import cover
        _LT["v"] = cover.lead_times()
    return _LT["v"]

def assess():
    today = asof()
    names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Supplier")}
    pnames = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    short = shortages(today)
    rel = reliability(today)
    lines = collections.defaultdict(list)
    for r in db.q("SELECT l.supplyShipmentId, l.productId, l.quantityShipped FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId WHERE s.actualTimeOfArrival IS NULL"):
        lines[r["supplyShipmentId"]].append((r["productId"], int(float(r["quantityShipped"] or 0))))
    late = collections.defaultdict(list); overdue = collections.Counter()
    for s in db.q("SELECT uid, supplierId, actualShipDate, estimatedTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NULL"):
        eta, com = _ts(s["estimatedTimeOfArrival"]), _ts(s["committedTimeOfArrival"])
        if not eta or not com:
            continue
        days = (eta.date() - com.date()).days
        if eta.date() < today.date():
            overdue[s["supplierId"]] += 1
            continue
        if days <= 0:
            continue
        cargo = lines[s["uid"]]
        late[s["supplierId"]].append({"shipment": s["uid"], "eta": eta, "committed": com, "daysLate": days, "overdue": False,
            "cargo": cargo, "value": sum(money.value(p, q) for p, q in cargo), "short": [p for p, _ in cargo if p in short]})
    best = sorted(rel.items(), key=lambda kv: kv[1][0])
    oncall = lambda k: len(late.get(k, [])) >= 2 or any(t["short"] for t in late.get(k, []))
    out = []
    for sup, trucks in late.items():
        trucks.sort(key=lambda t: (-len(t["short"]), -t["daysLate"], -t["value"]))
        shortParts = sorted({p for t in trucks for p in t["short"]})
        atStake = sum(t["value"] for t in trucks) + sum(short[p]["value"] for p in shortParts)
        # the backup is the least-late supplier that is not itself on today's call list (late with a short part, or 2+ late trucks)
        backup = next((k for k, _ in best if k != sup and not oncall(k)), None) or next((k for k, _ in best if k != sup), None)
        share, n, med = rel.get(sup, (0, 0, 0))
        out.append({"supplierId": sup, "supplierName": names.get(sup, sup), "trucks": trucks, "lateTrucks": len(trucks),
                    "lateUnits": sum(q for t in trucks for _, q in t["cargo"]), "lateValue": round(sum(t["value"] for t in trucks), 2),
                    "atStake": round(atStake, 2), "shortParts": shortParts, "lateShare": round(share, 3), "deliveries": n,
                    "backupId": backup, "backupName": names.get(backup, backup), "backupShare": round(rel[backup][0], 3) if backup else None,
                    # the same order-to-dock time (90th percentile) the parts-to-order lines use
                    "backupDays": (_lead().get(backup) or (rel[backup][2],))[0] if backup else None,
                    "overdue": overdue[sup], "call": bool(shortParts) or len(trucks) >= 2})
    out.sort(key=lambda o: (-len(o["shortParts"]), -o["atStake"]))
    return out, short, pnames

def _cargo(c, pnames, limit=2):
    parts = ["%s %s" % ("{:,}".format(q), pnames.get(p, p)) for p, q in sorted(c, key=lambda x: -x[1])]
    return ", ".join(parts[:limit]) + (" and %d more" % (len(parts) - limit) if len(parts) > limit else "")

def detail(o, short, pnames):
    """The sentence Sam reads before dialling."""
    t = o["trucks"]
    bits = []
    for p in o["shortParts"]:
        s = short[p]
        carriers = [x for x in t if p in x["short"]]
        q = sum(qq for x in carriers for pp, qq in x["cargo"] if pp == p)
        bits.append("%s: the DC has %s that can ship and store orders need %s by %s (%d order%s, %s); %s %s on %s." % (
            pnames.get(p, p), "{:,}".format(s["stock"]), "{:,}".format(s["need"]), s["by"], s["orders"], "" if s["orders"] == 1 else "s",
            money.usd(s["value"]), "{:,}".format(q), "are" if q != 1 else "is", "their late truck" if len(carriers) == 1 else "their late trucks"))
    first = t[0]
    when = "agreed for %s, now due %s" % (_day(first["committed"]), _day(first["eta"]))
    bits.append("Truck %s (%s): %s." % (first["shipment"][:4].upper(), _cargo(first["cargo"], pnames), when))
    if len(t) > 1:
        bits.append("%d more late truck%s: %s." % (len(t) - 1, "" if len(t) == 2 else "s", ", ".join(
            "%s (%s, due %s)" % (x["shipment"][:4].upper(), _cargo(x["cargo"], pnames, 1), _day(x["eta"])) for x in t[1:])))
    if o["overdue"]:
        bits.append("%d more of their trucks passed their ETA with no arrival in SCO: check receiving first." % o["overdue"])
    worse = (o["backupShare"] or 0) > o["lateShare"]
    bits.append("Ask for firm dates. %d%% of their %d deliveries since 20 Nov came after the agreed date; if they can't confirm, the backup is %s, the least-late supplier not on today's call list (%d%% late, its orders at the dock within %d days of the order 9 times in 10; every supplier in CrunchCo's data ships every part)%s." % (
        round(100 * o["lateShare"]), o["deliveries"], o["backupName"], round(100 * (o["backupShare"] or 0)), round(o["backupDays"] or 0),
        ". It is late more often than they are, so a firm date from them is the better outcome" if worse else ""))
    return " ".join(bits)

def refresh():
    """Recompute FloorLoop_Data.SupplierCall; keeps what the floor already did."""
    out, short, pnames = assess()
    keep = {r["supplierId"]: r for r in db.q("SELECT supplierId, action, actionAt, actionBy FROM FloorLoop_Data.SupplierCall")}
    db.run("DELETE FROM FloorLoop_Data.SupplierCall")
    for o in out:
        k = keep.get(o["supplierId"]) or {}
        title = "Call %s: %d truck%s late, %s at stake" % (o["supplierName"], o["lateTrucks"], "" if o["lateTrucks"] == 1 else "s", money.usd(o["atStake"]))
        db.run("INSERT INTO FloorLoop_Data.SupplierCall (supplierId, supplierName, callNow, lateTrucks, lateUnits, lateValue, atStake, shortParts, lateShare, backupId, backupName, title, detail, trucks, action, actionAt, actionBy, computedAt) "
               "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,CURRENT_TIMESTAMP)",
               o["supplierId"], o["supplierName"], 1 if o["call"] else 0, o["lateTrucks"], o["lateUnits"], o["lateValue"], o["atStake"],
               ",".join(o["shortParts"]), o["lateShare"], o["backupId"], o["backupName"], title[:250], detail(o, short, pnames)[:2000],
               ",".join(t["shipment"] for t in o["trucks"])[:4000], k.get("action"), k.get("actionAt"), k.get("actionBy"))
    return {"suppliers": len(out), "toCall": sum(1 for o in out if o["call"]), "shortParts": sorted(short)}
