"""The store orders already past their delivery date: which ones the DC can ship today from stock, which wait for a part
(and on which inbound truck it comes), and which are already on the road. Late orders get the stock first, oldest due
date first, from the lots that can ship (more than the ship window of shelf life left). Stored in FloorLoop_Data.LateShip,
one row for the warehouse; the KPI FloorLoopLateToShip raises one SCO Issue for it while there is a late order to ship."""
import collections, datetime as dt, iris
from . import config, db, money

def _ts(v):
    s = str(v or "")
    if not s:
        return None
    return dt.datetime.strptime(s[:16], "%Y-%m-%d %H:%M") if len(s) > 10 else dt.datetime.strptime(s[:10], "%Y-%m-%d")

def _day(d):
    return d.strftime("%a %d %b").replace(" 0", " ")

def asof():
    return dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d").replace(hour=9)

def assess(today=None):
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
    stores = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Customer")}
    pnames = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    ships = collections.defaultdict(list); sent = collections.Counter()
    for r in db.q("SELECT l.salesOrderId, l.salesOrderLineId, l.quantityShipped, s.actualShipDate, s.actualTimeOfArrival, s.estimatedTimeOfArrival FROM SC_Data.SalesShipmentLine l JOIN SC_Data.SalesShipment s ON s.uid = l.salesShipmentId"):
        if float(r["quantityShipped"] or 0) > 0:
            ships[r["salesOrderId"]].append(r)
            sent[r["salesOrderLineId"]] += float(r["quantityShipped"] or 0)
    olines = collections.defaultdict(list)
    for r in db.q("SELECT uid, salesOrderId, productId, quantity, value FROM SC_Data.SalesOrderLine"):
        olines[r["salesOrderId"]].append(r)
    # inbound trucks still on the road, per part: the first one to arrive
    inbound = {}
    for r in db.q("SELECT s.uid, s.estimatedTimeOfArrival, l.productId, l.quantityShipped FROM SC_Data.SupplyShipment s JOIN SC_Data.SupplyShipmentLine l ON l.supplyShipmentId = s.uid "
                  "WHERE s.actualTimeOfArrival IS NULL AND s.estimatedTimeOfArrival IS NOT NULL"):
        eta = _ts(r["estimatedTimeOfArrival"])
        if eta and eta.date() >= today.date() and (r["productId"] not in inbound or eta < inbound[r["productId"]][1]):
            inbound[r["productId"]] = (r["uid"], eta)
    late = [o for o in db.q("SELECT uid, customerId, committedDeliveryDate, orderStatus, orderValue FROM SC_Data.SalesOrder WHERE committedDeliveryDate IS NOT NULL")
            if str(o["orderStatus"] or "").upper() != "CLOSED" and _ts(o["committedDeliveryDate"]).date() < today.date()]
    late.sort(key=lambda o: (str(o["committedDeliveryDate"]), o["uid"]))
    ship, wait, road, lost = [], [], [], []
    for o in late:
        # what already left the DC: on the road (ETA ahead) or past its ETA with no arrival in SCO (confirm delivery)
        s = [x for x in ships.get(o["uid"], []) if not x["actualTimeOfArrival"]]
        if s:
            eta = max((_ts(x["estimatedTimeOfArrival"]) for x in s if x["estimatedTimeOfArrival"]), default=None)
            (road if eta and eta.date() >= today.date() else lost).append(dict(o, eta=eta))
        # what never left: the rest of each line
        need = collections.Counter()
        for l in olines[o["uid"]]:
            left = float(l["quantity"] or 0) - sent[l["uid"]]
            if left <= 0:
                continue
            for part, q in bom[l["productId"]] or [(l["productId"], 1.0)]:
                need[part] += q * left
        if not need:
            continue
        short = [p for p, q in need.items() if stock[p] < q]
        if short:
            p = min(short, key=lambda p: inbound.get(p, ("", dt.datetime.max))[1])
            wait.append(dict(o, part=p, truck=inbound.get(p)))
        else:
            for p, q in need.items():
                stock[p] -= q
            ship.append(o)
    v = lambda os: round(sum(float(o["orderValue"] or 0) for o in os), 2)
    per = collections.Counter(stores.get(o["customerId"], o["customerId"]) for o in ship)
    return {"late": late, "ship": ship, "wait": wait, "road": road, "lost": lost, "shipValue": v(ship), "waitValue": v(wait), "roadValue": v(road), "lostValue": v(lost),
            "stores": per, "names": pnames, "storeNames": stores, "today": today}

def _n(k, word, plural=None):
    return "%s %s" % ("{:,}".format(k), word if k == 1 else (plural or word + "s"))

def _ids(os, k=6):
    ids = [o["uid"][:4].upper() for o in os]
    return ", ".join(ids[:k]) + (" and %d more" % (len(ids) - k) if len(ids) > k else "")

def text(a):
    ship, wait, road, lost = a["ship"], a["wait"], a["road"], a["lost"]
    n = len(a["late"])
    bits = []
    if ship: bits.append("ship %d today" % len(ship))
    if lost: bits.append("confirm %d deliveries" % len(lost))
    if road and not bits: bits.append("tell %s" % _n(len({o["customerId"] for o in road}), "store"))
    title = "Late orders: " + (", ".join(bits) if bits else "nothing to do")
    do = []
    if ship:
        do.append("Pick the %s stock covers before anything else (%s)." % (_n(len(ship), "late order"), money.usd(a["shipValue"])))
    if lost:
        oldest = min(o["eta"] for o in lost if o["eta"])
        do.append("Ask the carriers about %s whose truck was due as long ago as %s; SCO has no arrival for them." % (_n(len(lost), "order"), _day(oldest)))
    if not do:
        do.append("Tell the stores the new day; nothing to pick.")
    d = "%s past their delivery date and still open in SCO. " % _n(n, "store order")
    both = len({o["uid"] for o in ship + wait} & {o["uid"] for o in road + lost})
    if both:
        d += "%s left the DC in part, so %s counted in both groups below. " % (_n(both, "order"), "it is" if both == 1 else "they are")
    if ship:
        top = ", ".join("%s %d" % (s, k) for s, k in a["stores"].most_common(3))
        d += "%s still have lines that never left the DC, and stock that can ship covers them now (oldest due date first, ahead of newer orders): %s; most for %s. " % (_n(len(ship), "order"), _ids(ship), top)
    if wait:
        parts = collections.Counter(o["part"] for o in wait)
        trucks = {o["part"]: o["truck"] for o in wait if o["truck"]}
        d += "%s wait for a part: %s. " % (_n(len(wait), "order"), "; ".join("%d for %s%s" % (k, a["names"].get(p, p), (" (truck %s due %s)" % (trucks[p][0][:4].upper(), _day(trucks[p][1]))) if p in trucks else " (none on the road)") for p, k in parts.most_common(3)))
    if lost:
        d += "%s left the DC and their truck's ETA has passed, but SCO has no arrival (%s): confirm delivery with the carrier, or resend. " % (_n(len(lost), "order"), money.usd(a["lostValue"]))
    if road:
        last = max(o["eta"] for o in road if o["eta"])
        d += "%s are on the road, due by %s: tell those stores the day." % (_n(len(road), "order"), _day(last))
    return title, " ".join(do), d.strip()

def refresh():
    a = assess()
    title, do, detail = text(a)
    now = dt.datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")
    old = db.q("SELECT action, actionAt, actionBy FROM FloorLoop_Data.LateShip WHERE site = ?", config.WAREHOUSE)
    db.run("DELETE FROM FloorLoop_Data.LateShip")
    keep = old[0] if old else {"action": None, "actionAt": None, "actionBy": None}
    db.run("INSERT INTO FloorLoop_Data.LateShip (site, ship, orders, fromStock, waiting, onRoad, confirm, atStake, title, doLine, detail, action, actionAt, actionBy, computedAt) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
           config.WAREHOUSE, 1 if (a["ship"] or a["lost"]) else 0, len(a["late"]), len(a["ship"]), len(a["wait"]), len(a["road"]), len(a["lost"]), round(a["shipValue"] + a["lostValue"], 2), title, do, detail[:2000],
           keep["action"], keep["actionAt"], keep["actionBy"], now)
    return {"late": len(a["late"]), "ship": len(a["ship"]), "wait": len(a["wait"]), "road": len(a["road"]), "confirm": len(a["lost"]), "shipValue": a["shipValue"]}
