"""Parts to order: the 21-day rule applied to the plan, not only to today's pick.

SCO knows what CrunchCo holds, what is on the road and on order, and what stores and the demand plan need until
31 Jan. This module plays those days forward, one part at a time, the way the floor packs: the lot that expires first
goes first, and a lot can go into a basket only while it still has more than the ship window (21 days) of shelf life
(task 2's rule). New stock (trucks, open purchase orders) gets the longest shelf life any lot of that part has today.
Store orders that cannot be filled wait for the next stock; demand-plan baskets that cannot be built that day are lost.

A part goes on the list when the plan runs short of it: the first day it stops a basket, what is missing until
31 Jan, the last day an order can still land in time (the fastest supplier's 90th-percentile order-to-door time,
from CrunchCo's own past deliveries), and the order that closes the gap, in weekly deliveries so every case still has
21 days of life when it ships. Stored in FloorLoop_Data.PartOrder; the KPI FloorLoopPartsToOrder raises one SCO Issue
per part to order. Purchase orders Floor Loop itself raised (dataSource 'Floor Loop') are left out of the line's
numbers and counted in 'after', so the page can show the gap before and after the floor's order."""
import collections, datetime as dt, json, math, random, iris
from . import config, db, money

END = dt.date(2027, 1, 31)
GRACE = 3          # days a planned basket can wait for its parts before it counts as not built
DATA_SOURCE = "Floor Loop"


def _ts(v):
    s = str(v or "")
    if not s:
        return None
    return dt.datetime.strptime(s[:16], "%Y-%m-%d %H:%M") if len(s) > 10 else dt.datetime.strptime(s[:10], "%Y-%m-%d")


def _day(d):
    return d.strftime("%a %d %b").replace(" 0", " ")


def asof():
    return dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d").date()


def _quantile(xs, q):
    xs = sorted(xs)
    if not xs:
        return None
    k = (len(xs) - 1) * q
    lo, hi = math.floor(k), math.ceil(k)
    return xs[lo] + (xs[hi] - xs[lo]) * (k - lo)


def lead_times():
    """{supplier: (90th-percentile days from order placed to delivered, deliveries, late share vs committed date)}"""
    po = {r["uid"]: _ts(r["orderPlacedDate"]) for r in db.q("SELECT uid, orderPlacedDate FROM SC_Data.PurchaseOrder WHERE dataSource IS NULL OR dataSource <> ?", DATA_SOURCE)}
    ship = {}
    for r in db.q("SELECT s.uid, s.supplierId, s.actualTimeOfArrival, s.committedTimeOfArrival, l.purchaseOrderId FROM SC_Data.SupplyShipment s "
                  "JOIN SC_Data.SupplyShipmentLine l ON l.supplyShipmentId = s.uid WHERE s.actualTimeOfArrival IS NOT NULL"):
        if r["uid"] in ship or not po.get(r["purchaseOrderId"]):
            continue
        a, c = _ts(r["actualTimeOfArrival"]), _ts(r["committedTimeOfArrival"])
        ship[r["uid"]] = (r["supplierId"], (a.date() - po[r["purchaseOrderId"]].date()).days, bool(c and a.date() > c.date()))
    by = collections.defaultdict(list)
    for sup, d, late in ship.values():
        by[sup].append((d, late))
    return {k: (int(math.ceil(_quantile([d for d, _ in v], 0.9))), len(v), sum(1 for _, l in v if l) / len(v)) for k, v in by.items() if len(v) >= 10}


def _load(today):
    win = int(iris.cls("FloorLoop.Util").ShipWindow())
    names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    bom = collections.defaultdict(dict)
    for r in db.q("SELECT productId, itemId, quantity FROM SC_Data.BOM"):
        bom[r["productId"]][r["itemId"]] = float(r["quantity"] or 0)
    parts = sorted({p for b in bom.values() for p in b})
    days = [today + dt.timedelta(days=i) for i in range((END - today).days + 1)]
    idx = lambda d: max(0, (d - today).days)
    n = len(days)
    # demand: open store-order remainders on their committed ship day (they wait if short), demand plan spread over its days (lost if short)
    order_need = {p: [0.0] * n for p in parts}
    plan_need = {p: [0.0] * n for p in parts}
    plan_by_basket = {p: collections.defaultdict(lambda: [0.0] * n) for p in parts}
    sent = collections.Counter()
    for r in db.q("SELECT salesOrderLineId, quantityShipped FROM SC_Data.SalesShipmentLine"):
        sent[r["salesOrderLineId"]] += float(r["quantityShipped"] or 0)
    booked = collections.Counter()      # (basket, committed ship day) -> baskets still to ship on booked store orders
    for r in db.q("SELECT l.uid, l.productId, l.quantity, o.committedShipDate, o.orderStatus FROM SC_Data.SalesOrderLine l JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId"):
        if str(r["orderStatus"] or "") not in ("Open", "PartialShip"):
            continue
        rem = float(r["quantity"] or 0) - sent[r["uid"]]
        d = _ts(r["committedShipDate"])
        if rem <= 0 or not d or d.date() > END:
            continue
        booked[(r["productId"], d.date())] += rem
        for part, q in bom[r["productId"]].items():
            order_need[part][idx(d.date())] += q * rem
    # the demand plan counts baskets the stores will order; the ones already booked in a plan period are in it, so a
    # period's plan is netted of its booked orders (the larger of the two counts, never both)
    for r in db.q("SELECT productId, startDate, timeFrameDays, quantity FROM SC_Data.DemandPlan"):
        s, k = _ts(r["startDate"]), int(r["timeFrameDays"] or 1)
        if not s:
            continue
        b = sum(booked[(r["productId"], s.date() + dt.timedelta(days=j))] for j in range(k))
        qty = max(0.0, float(r["quantity"] or 0) - b)
        for j in range(k):
            d = s.date() + dt.timedelta(days=j)
            if today <= d <= END:
                for part, q in bom[r["productId"]].items():
                    plan_need[part][idx(d)] += q * qty / k
                    plan_by_basket[part][r["productId"]][idx(d)] += qty / k
    # supply
    life = {}
    lots = collections.defaultdict(list)
    for r in db.q("SELECT productId, quantity, expirationDate, status FROM SC_Data.ProductInventory WHERE siteLocationId = ?", config.WAREHOUSE):
        e = _ts(r["expirationDate"])
        if not e or str(r["status"] or "") == "Hold":
            continue
        lots[r["productId"]].append({"src": "lot", "q": float(r["quantity"] or 0), "exp": e.date(), "arr": today})
        life[r["productId"]] = max(life.get(r["productId"], 0), (e.date() - today).days)
    trucks = collections.defaultdict(float)
    for r in db.q("SELECT l.productId, l.quantityShipped, s.estimatedTimeOfArrival FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId "
                  "WHERE s.actualTimeOfArrival IS NULL AND s.estimatedTimeOfArrival IS NOT NULL"):
        arr = max(_ts(r["estimatedTimeOfArrival"]).date(), today + dt.timedelta(days=1))
        lots[r["productId"]].append({"src": "truck", "q": float(r["quantityShipped"] or 0), "exp": arr + dt.timedelta(days=life.get(r["productId"], 45)), "arr": arr})
        trucks[r["productId"]] += float(r["quantityShipped"] or 0)
    got = collections.Counter()
    for r in db.q("SELECT purchaseOrderLineId, quantityShipped FROM SC_Data.SupplyShipmentLine"):
        got[r["purchaseOrderLineId"]] += float(r["quantityShipped"] or 0)
    onpo, ours = collections.defaultdict(float), collections.defaultdict(float)
    for r in db.q("SELECT l.uid, l.productId, l.quantity, l.requestedDeliveryDate AS lreq, o.requestedDeliveryDate AS oreq, o.orderStatus, o.dataSource FROM SC_Data.PurchaseOrderLine l "
                  "JOIN SC_Data.PurchaseOrder o ON o.uid = l.purchaseOrderId"):
        if str(r["orderStatus"] or "") not in ("Open", "PartialShip"):
            continue
        rem = float(r["quantity"] or 0) - got[r["uid"]]
        d = _ts(r["lreq"]) or _ts(r["oreq"])
        if rem <= 0 or not d:
            continue
        arr = max(d.date(), today + dt.timedelta(days=1))
        mine = (r["dataSource"] or "") == DATA_SOURCE
        lots[r["productId"]].append({"src": "ours" if mine else "po", "q": rem, "exp": arr + dt.timedelta(days=life.get(r["productId"], 45)), "arr": arr})
        (ours if mine else onpo)[r["productId"]] += rem
    # each supplier's past delivery delays: days from the requested to the actual arrival (negative = early)
    slips = collections.defaultdict(list)
    for r in db.q("SELECT supplierId, actualTimeOfArrival, requestedTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL AND requestedTimeOfArrival IS NOT NULL"):
        a, q = _ts(r["actualTimeOfArrival"]), _ts(r["requestedTimeOfArrival"])
        if a and q:
            slips[r["supplierId"]].append((a.date() - q.date()).days)
    return {"win": win, "names": names, "bom": bom, "parts": parts, "days": days, "order": order_need, "plan": plan_need, "slips": slips,
            "byBasket": plan_by_basket, "lots": lots, "life": life, "trucks": trucks, "onpo": onpo, "ours": ours}


def simulate(M, part, with_ours=True, extra=()):
    """Day by day for one part: returns (lost plan units per day, order units still waiting per day, usable stock per day)."""
    days, win = M["days"], M["win"]
    L = [dict(l, left=l["q"]) for l in M["lots"][part] if with_ours or l["src"] != "ours"] + [dict(e, left=e["q"]) for e in extra]
    n = len(days)
    lost, wait_s, usable = [0.0] * n, [], []
    waiting = 0.0
    plan = collections.deque()      # [due day index, units]: a planned basket can still be packed up to GRACE days late
    for i, d in enumerate(days):
        cut = d + dt.timedelta(days=win)
        av = sorted([l for l in L if l["arr"] <= d and l["left"] > 1e-9 and l["exp"] > cut], key=lambda l: (l["exp"], l["arr"]))
        usable.append(sum(l["left"] for l in av))
        if M["plan"][part][i] > 0:
            plan.append([i, M["plan"][part][i]])

        def take(need):
            for l in av:
                if need <= 1e-9:
                    break
                t = min(need, l["left"]); l["left"] -= t; need -= t
            return need
        waiting = take(waiting + M["order"][part][i])
        for item in plan:
            item[1] = take(item[1])
        while plan and (plan[0][1] <= 1e-9 or i - plan[0][0] >= GRACE):
            k, q = plan.popleft()
            lost[k] += q if q > 1e-9 else 0.0
        wait_s.append(waiting)
    for k, q in plan:
        lost[k] += q
    return lost, wait_s, usable


def _weeks(days, lost, start):
    """Weekly amounts (Mon-Sun) from the week of start on: [(monday, units)]."""
    w = collections.OrderedDict()
    for d, x in zip(days, lost):
        if d < start or x <= 0:
            continue
        m = d - dt.timedelta(days=d.weekday())
        w[m] = w.get(m, 0.0) + x
    return [(m, int(math.ceil(q / 10.0)) * 10) for m, q in w.items() if q >= 1]


def baskets_of(M, p, lost, price=None):
    """Which baskets the lost units of part p are, at the plan's own mix that day, and their value at store prices."""
    price = price if price is not None else money.unit_price()
    baskets = collections.Counter()
    for i, x in enumerate(lost):
        if x <= 0:
            continue
        tot = sum(M["byBasket"][p][b][i] * M["bom"][b][p] for b in M["byBasket"][p])
        for b in M["byBasket"][p]:
            share = M["byBasket"][p][b][i] * M["bom"][b][p] / tot if tot else 0
            baskets[b] += x * share / M["bom"][b][p]
    return baskets, sum(price.get(b, 0) * q for b, q in baskets.items())


RUNS = 200


def odds(M, part, sid, deliveries, today, runs=RUNS):
    """The order replayed RUNS times, each delivery late (or early) by a delay drawn from the supplier's own past deliveries:
    the share of runs with nothing short to 31 Jan, and the average units short."""
    slips = M["slips"].get(sid) or [0]
    life = M["life"].get(part, 45)
    rnd = random.Random(7)
    ok, short = 0, 0.0
    for _ in range(runs):
        extra = []
        for d, q in deliveries:
            arr = max(today + dt.timedelta(days=1), d + dt.timedelta(days=rnd.choice(slips)))
            extra.append({"src": "new", "q": q, "arr": arr, "exp": arr + dt.timedelta(days=life)})
        lost, _, _ = simulate(M, part, with_ours=False, extra=extra)
        s = sum(lost)
        ok += s < 1
        short += s
    return round(ok / runs, 3), round(short / runs)


def assess(M=None, mc=True):
    today = asof()
    M = M or _load(today)
    lt = lead_times()
    # a supplier on today's call list (late trucks the floor is chasing) is not where new orders go
    chasing = {r["supplierId"] for r in db.q("SELECT supplierId FROM FloorLoop_Data.SupplierCall WHERE callNow = 1")}
    pool = {k: v for k, v in lt.items() if k not in chasing} or lt
    sup_names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Supplier")}
    price = money.unit_price()
    out = []
    for p in M["parts"]:
        lost, waiting, usable = simulate(M, p, with_ours=False)
        total_lost = sum(lost)
        if total_lost < 1:
            continue
        days = M["days"]
        if total_lost < 100:      # a few cases short for a day or two: the next truck covers it, nothing to order
            continue
        stop_i = next(i for i, x in enumerate(lost) if x > 0)
        stop = days[stop_i]
        early = 0
        # fastest supplier by 90th-percentile order-to-door days; ties to the less often late
        best = sorted(pool.items(), key=lambda kv: (kv[1][0], kv[1][2]))[0]
        sid, (lead, n, late) = best
        order_by = stop - dt.timedelta(days=lead)
        # ordered today, 9 orders in 10 reach the dock by today + lead; the first delivery is asked for then (never later
        # than the stop day), the rest weekly
        lands = min(today + dt.timedelta(days=lead), stop) if order_by >= today else today + dt.timedelta(days=lead)
        # weekly deliveries from the stop week; the first one lands when an order placed now can
        wk = _weeks(days, lost, days[0])
        deliveries = [(max(m, lands), q) for m, q in wk]
        qty = sum(q for _, q in deliveries)
        xmas = [(d, q) for d, q in deliveries if d <= dt.date(2026, 12, 27)]
        # which baskets the lost units are, at the plan's own mix, and their store price
        baskets, value = baskets_of(M, p, lost, price)
        lots = M["lots"][p]
        on_hand = sum(l["q"] for l in lots if l["src"] == "lot")
        cut = today + dt.timedelta(days=M["win"])
        expired = sum(l["q"] for l in lots if l["src"] == "lot" and l["exp"] <= today)
        inwin = sum(l["q"] for l in lots if l["src"] == "lot" and today < l["exp"] <= cut)
        need = sum(M["order"][p]) + sum(M["plan"][p])
        # the order replayed with the supplier's own past delays (how sure "nothing short" is)
        mcr = odds(M, p, sid, deliveries, today) if mc else (None, None)
        # after the floor's order (purchase orders Floor Loop raised count)
        lost_after, _, usable_after = simulate(M, p, with_ours=True)
        out.append({"part": p, "name": M["names"].get(p, p), "stop": stop, "lost": round(total_lost), "early": early, "need": round(need),
                    "onHand": round(on_hand), "usable": round(on_hand - expired - inwin), "expired": round(expired), "inWindow": round(inwin),
                    "trucks": round(M["trucks"][p]), "onPO": round(M["onpo"][p]),
                    # the simple check: everything on hand, on trucks and on order against the need, shelf life ignored
                    "naiveShort": round(max(0.0, need - on_hand - M["trucks"][p] - M["onpo"][p])), "ordered": round(M["ours"][p]), "lostAfter": round(sum(lost_after)),
                    "supplierId": sid, "supplierName": sup_names.get(sid, sid), "lead": lead, "leadN": n, "leadLate": round(late, 3),
                    "orderBy": order_by, "lands": lands, "late": order_by < today, "deliveries": deliveries, "qty": qty,
                    "xmasQty": sum(q for _, q in xmas), "xmasTo": xmas[-1][0] + dt.timedelta(days=6) if xmas else None,
                    "baskets": {M["names"].get(b, b): round(q) for b, q in baskets.most_common()}, "basketValue": round(value, 2),
                    "cost": round(money.value(p, qty), 2), "life": M["life"].get(p),
                    "runs": RUNS if mc else None, "pOk": mcr[0], "expShortWithOrder": mcr[1],
                    "series": {"from": str(today), "usable": [round(x) for x in usable], "lost": [round(x) for x in lost],
                               "usableAfter": [round(x) for x in usable_after], "lostAfter": [round(x) for x in lost_after]}})
    out.sort(key=lambda o: (o["stop"], -o["basketValue"]))
    return out


def naive_vs_replay():
    """Per part: short by the simple count (on hand + trucks + open orders vs need, shelf life ignored) and by the replay."""
    today = asof()
    M = _load(today)
    out = []
    for p in M["parts"]:
        lost, _, _ = simulate(M, p, with_ours=False)
        on_hand = sum(l["q"] for l in M["lots"][p] if l["src"] == "lot")
        need = sum(M["order"][p]) + sum(M["plan"][p])
        out.append({"part": p, "name": M["names"].get(p, p), "need": round(need), "naiveShort": round(max(0.0, need - on_hand - M["trucks"][p] - M["onpo"][p])),
                    "replayShort": round(sum(lost))})
    return out


def _n(k):
    return "{:,}".format(int(k))


def title(o):
    first = next(iter(o["baskets"]), "baskets")
    return "Order %s by %s: %s stop %s" % (o["name"], "today" if o["late"] else _day(o["orderBy"]), first + ("s" if not first.endswith("s") else ""), _day(o["stop"]))


def detail(o):
    b = "; ".join("%s %s" % (_n(q), k) for k, q in o["baskets"].items())
    return ("Stores and the plan need %s %s until 31 Jan. The DC holds %s, but only %s can ship: %s expired, %s expire inside the 21-day window. "
            "%s are on trucks and %s on open orders. Packed first-expiry-first, the plan runs out on %s and is %s short by 31 Jan: %s not built (USD %s at store prices). "
            "%s, the fastest supplier not on today's call list, delivered within %d days of the order 9 times in 10 (%d deliveries; every supplier in CrunchCo's data ships every part; %d%% arrived after the date it had committed to, which is what the supplier KPI counts), so an order must go in by %s to land %s; ordered today, the first delivery is asked for %s.") % (
        _n(o["need"]), o["name"], _n(o["onHand"]), _n(o["usable"]), _n(o["expired"]), _n(o["inWindow"]), _n(o["trucks"]), _n(o["onPO"]),
        _day(o["stop"]), _n(o["lost"]), b, _n(o["basketValue"]), o["supplierName"], o["lead"], o["leadN"], round(100 * (o.get("leadLate") or 0)), _day(o["orderBy"]), _day(o["stop"]),
        _day(o["deliveries"][0][0] if o.get("deliveries") else o["lands"]))


def refresh(mc=True):
    """Recompute FloorLoop_Data.PartOrder; keeps what the floor already did. mc=False (after a Done) keeps the last delay replay's odds."""
    out = assess(mc=mc)
    keep = {r["part"]: r for r in db.q("SELECT part, action, actionAt, actionBy, facts FROM FloorLoop_Data.PartOrder")}
    if not mc:
        for o in out:
            try:
                old = json.loads((keep.get(o["part"]) or {}).get("facts") or "{}")
            except Exception:
                old = {}
            if old.get("qty") == o["qty"] and old.get("supplierId") == o["supplierId"]:
                o.update({k2: old.get(k2) for k2 in ("runs", "pOk", "expShortWithOrder")})
    db.run("DELETE FROM FloorLoop_Data.PartOrder")
    for o in out:
        k = keep.get(o["part"]) or {}
        facts = {k2: (str(v) if isinstance(v, dt.date) else v) for k2, v in o.items() if k2 not in ("series", "deliveries")}
        facts["deliveries"] = [[str(d), q] for d, q in o["deliveries"]]
        db.run("INSERT INTO FloorLoop_Data.PartOrder (part, name, orderNow, stopDate, orderBy, lands, lost, qty, cost, basketValue, supplierId, supplierName, "
               "title, detail, facts, series, action, actionAt, actionBy, computedAt) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,CURRENT_TIMESTAMP)",
               o["part"], o["name"], 1, str(o["stop"]), str(o["orderBy"]), str(o["lands"]), o["lost"], o["qty"], o["cost"], o["basketValue"],
               o["supplierId"], o["supplierName"], title(o)[:250], detail(o)[:2000], json.dumps(facts)[:8000], json.dumps(o["series"])[:16000],
               k.get("action"), k.get("actionAt"), k.get("actionBy"))
    # new rows (new IDs): the PartOrder cube must be built again before SCO's next KPI rerun reads it
    iris.gref("^FloorLoop").set(["cubeDirty", "FloorLoopPartOrder"], 1)
    if mc:
        import time
        iris.gref("^FloorLoop").set(["cover", "at"], time.time())
    return {"parts": len(out), "first": out[0]["name"] if out else None, "stop": str(out[0]["stop"]) if out else None}
