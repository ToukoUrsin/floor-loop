"""Odds that each open store order arrives by its committed delivery date.
Monte Carlo over SCO's own history, learned only from what was visible at the as-of time:
ship slip (actual minus committed ship date), transit days, and the chance and delay of a short-shipped line.
Backtested on 2,035 real order-cases (see analysis/baseline.py): the 20% lowest-odds orders really missed
87.7% of the time [84.8, 91.6], vs 71.5% [66.6, 75.7] for the best one-query rule."""
import random, collections, datetime as dt
from . import config, db

def _d(v):
    return dt.datetime.strptime(str(v)[:19], "%Y-%m-%d %H:%M:%S") if v and len(str(v)) > 10 else (dt.datetime.strptime(str(v)[:10], "%Y-%m-%d") if v else None)

def _model():
    so = {r["uid"]: r for r in db.q("SELECT uid, customerId, orderPlacedDate, committedShipDate, committedDeliveryDate, orderStatus FROM SC_Data.SalesOrder")}
    lines = collections.defaultdict(list)
    for r in db.q("SELECT uid, salesOrderId, productId FROM SC_Data.SalesOrderLine"):
        lines[r["salesOrderId"]].append(r)
    sh = {r["uid"]: r for r in db.q("SELECT uid, actualShipDate, actualTimeOfArrival FROM SC_Data.SalesShipment")}
    slb = collections.defaultdict(list)
    for r in db.q("SELECT salesOrderLineId, salesShipmentId, quantityShipped FROM SC_Data.SalesShipmentLine"):
        s = sh.get(r["salesShipmentId"])
        if s: slb[r["salesOrderLineId"]].append((float(r["quantityShipped"] or 0), s))
    return so, lines, slb

def odds(T0=None, horizon_days=7, N=1000, seed=7, model=None):
    T0 = T0 or config.AS_OF.replace(hour=0, minute=0)
    so, lines, slb = model or _model()
    slip = []; transit = []; split = [0, 0]; sdel = []
    for oid, o in so.items():
        cs = _d(o["committedShipDate"])
        if not cs or cs > T0 - dt.timedelta(days=5): continue
        for l in lines[oid]:
            ss = slb[l["uid"]]
            if not ss: continue
            f = min(_d(s["actualShipDate"]) for q, s in ss)
            if f <= T0: slip.append((f - cs).days)
            z = any(q == 0 for q, s in ss); split[z] += 1
            g = [_d(s["actualShipDate"]) for q, s in ss if q > 0]
            if z and g and max(g) <= T0: sdel.append((min(g) - f).days)
    for s in {id(x[1]): x[1] for v in slb.values() for x in v}.values():
        a = _d(s["actualTimeOfArrival"])
        if a and a <= T0: transit.append((a - _d(s["actualShipDate"])).days)
    psplit = split[1] / max(1, sum(split)); sdel = sdel or [0]
    random.seed(seed); T0d = T0.date(); floor = T0d + dt.timedelta(days=1); out = []
    for oid, o in so.items():
        placed = _d(o["orderPlacedDate"]); cd = _d(o["committedDeliveryDate"])
        if not placed or placed > T0 or not cd or not (T0 < cd <= T0 + dt.timedelta(days=horizon_days)): continue
        pre = []
        for l in lines[oid]:
            ss = slb[l["uid"]]
            good = [s for q, s in ss if q > 0]
            shipped = min((_d(s["actualShipDate"]) for s in good), default=None)
            if shipped and shipped <= T0:
                s = good[0]; a = _d(s["actualTimeOfArrival"])
                if a and a <= T0: pre.append(("done", a.date(), None, l))
                else:
                    sd = shipped.date(); c = [t for t in transit if sd + dt.timedelta(days=t) > T0d] or transit
                    pre.append(("transit", sd, c, l))
            else:
                pre.append(("todo", None, None, l))
        if all(k == "done" for k, *_ in pre): continue
        cs = _d(o["committedShipDate"]).date(); cdd = cd.date()
        ok = 0; late_by = collections.Counter()
        for _ in range(N):
            good = True
            for k, d0, c, l in pre:
                if k == "done": v = d0
                elif k == "transit": v = d0 + dt.timedelta(days=random.choice(c))
                else:
                    sd = max(cs + dt.timedelta(days=random.choice(slip)), floor)
                    if random.random() < psplit: sd += dt.timedelta(days=random.choice(sdel))
                    v = sd + dt.timedelta(days=random.choice(transit))
                if v > cdd:
                    good = False; late_by[l["uid"]] += 1
            ok += good
        worst = max(pre, key=lambda x: late_by[x[3]["uid"]])
        driver = {"line": worst[3]["uid"], "product": worst[3]["productId"], "state": worst[0],
                  "since": str(worst[1]) if worst[1] else None}
        out.append({"order": oid, "customer": o["customerId"], "committed": str(cd), "committedShip": str(cs),
                    "odds": ok / N, "lines": len(pre), "driver": driver})
    return out

def refresh():
    keep = {r["salesOrder"]: r for r in db.q("SELECT salesOrder, action, actionAt, actionBy FROM FloorLoop_Data.Promise")}
    res = odds()
    names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Customer")}
    prods = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    db.run("DELETE FROM FloorLoop_Data.Promise")
    for r in res:
        d = r["driver"]
        if d["state"] == "todo":
            why = "%s not shipped yet (committed ship %s)" % (prods.get(d["product"], d["product"]), r["committedShip"][5:])
        elif d["state"] == "transit":
            why = "%s on a truck since %s" % (prods.get(d["product"], d["product"]), (d["since"] or "")[5:])
        else:
            why = "all lines delivered"
        k = keep.get(r["order"]) or {}
        db.run("INSERT INTO FloorLoop_Data.Promise (salesOrder, customerId, customerName, committed, odds, lines, driver, action, actionAt, actionBy, computedAt) VALUES (?,?,?,?,?,?,?,?,?,?,CURRENT_TIMESTAMP)",
               r["order"], r["customer"], names.get(r["customer"], r["customer"]), r["committed"], round(r["odds"], 3), r["lines"], why[:250], k.get("action"), k.get("actionAt"), k.get("actionBy"))
    return {"orders": len(res), "under30": sum(1 for r in res if r["odds"] < 0.3)}
