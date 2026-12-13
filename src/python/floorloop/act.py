"""What a picked option changes in SCO's own data, beyond closing the Issue.

The floor's pick reaches FloorLoop Line Analysis (the BPL that waits in SCO's Workflow) from the page, the phone or the
inbox. When the pick is an action Floor Loop can carry out in the data, the process does it there:
- a supplier line's "Order from <backup>": a purchase order in SC_Data.PurchaseOrder (and its lines) to the backup
  supplier for the shortfall, at CrunchCo's own purchase price, due when the backup's median door-to-door time says;
- a lot line's "Pull the lots" (or, for an expired lot, "Ship the in-date ones anyway"): the lot goes on hold in
  SC_Data.ProductInventory (status "Hold").
Calls, wraps and store calls are things people do, so those picks only close the Issue. What was done is kept in
^FloorLoop("acted", issue uid), so Undo, the public demo's reopen and a reset take it back out of SCO's data."""
import json, uuid, datetime as dt, iris
from . import config, db, money, suppliers

DATA_SOURCE = "Floor Loop"


def _g():
    return iris.gref("^FloorLoop")


def _now():
    return dt.datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")


def _issue(uid):
    r = db.q("SELECT triggerObjectId, impactedObjectId FROM SC_Data.Issue WHERE uid = ?", uid)
    return r[0] if r else None


def apply(uid, pick):
    """Carries out the floor's pick in SCO's data; returns a JSON summary ("" when the pick changes no data)."""
    try:
        if _g().get(["acted", uid]):
            return _g().get(["acted", uid])
        i = _issue(uid)
        if not i:
            return ""
        pick = pick or ""
        out = None
        if i["triggerObjectId"] == "FloorLoopPartsToOrder" and pick[:2] in ("A:", "B:"):
            out = _po_part(i["impactedObjectId"], christmas_only=pick.startswith("B:"))
        elif i["triggerObjectId"] == "FloorLoopSuppliersToCall" and ": Order from " in pick:
            out = _po(i["impactedObjectId"])
        elif i["triggerObjectId"] == "FloorLoopLotsToPull" and pick[:2] in ("A:", "B:"):
            # SCO analyses a line on its first Issue: the pick holds every lot of the line (its item), or with B only the expired ones
            out = _hold(_line_lots(i["impactedObjectId"]), expired_only=pick.startswith("B:"))
        if not out:
            return ""
        s = json.dumps(out)
        _g().set(["acted", uid], s)
        if i["triggerObjectId"] == "FloorLoopPartsToOrder":
            _recover()
        _bump()
        return s
    except Exception as e:
        _g().set(["actErr", uid], repr(e)[:500])
        return ""


def _line_lots(inv):
    """The inventory records of the lot line this lot is on: the item's lots that have a Floor Loop lot Issue."""
    return [r["u"] for r in db.q("SELECT DISTINCT %EXACT(p.uid) AS u FROM SC_Data.ProductInventory p JOIN SC_Data.Issue i ON i.impactedObjectId = p.uid "
                                 "WHERE i.triggerObjectId = 'FloorLoopLotsToPull' AND p.productId = (SELECT productId FROM SC_Data.ProductInventory WHERE uid = ?)", inv)]


def _po(sid):
    found, short, pnames = suppliers.assess()
    o = next((x for x in found if x["supplierId"] == sid), None)
    if not o or not o.get("backupId"):
        return None
    gap = {p: max(0, short[p]["need"] - short[p]["stock"]) for p in o["shortParts"] if p in short}
    gap = {p: q for p, q in gap.items() if q > 0}
    if not gap:
        return None
    today = suppliers.asof()
    here = today + dt.timedelta(days=int(round(o["backupDays"] or 0)))
    po, now = str(uuid.uuid4()), _now()
    value = round(sum(money.value(p, q) for p, q in gap.items()), 2)
    db.run("INSERT INTO SC_Data.PurchaseOrder (uid, supplierId, orderStatus, orderPlacedDate, shipToLocationId, orderValue, orderCurrency, "
           "requestedDeliveryDate, sourceOrderId, dataSource) VALUES (?, ?, 'Open', ?, ?, ?, 'USD', ?, ?, ?)",
           po, o["backupId"], config.AS_OF.strftime("%Y-%m-%d %H:%M:%S"), config.WAREHOUSE, value, here.strftime("%Y-%m-%d 00:00:00"), "FL-" + po[:8].upper(), DATA_SOURCE)
    lines = []
    for k, (p, q) in enumerate(sorted(gap.items())):
        v = round(money.value(p, q), 2)
        db.run("INSERT INTO SC_Data.PurchaseOrderLine (uid, purchaseOrderId, lineNumber, productId, quantity, unitOfMeasure, status, value, valueCurrency, "
               "requestedDeliveryDate, shipToLocationId) VALUES (?, ?, ?, ?, ?, 'Each', 'Active', ?, 'USD', ?, ?)",
               "%s-%d" % (po, 10 * (k + 1)), po, str(10 * (k + 1)), p, q, v, here.strftime("%Y-%m-%d 00:00:00"), config.WAREHOUSE)
        lines.append({"product": p, "name": pnames.get(p, p), "qty": q, "value": v})
    what = " and ".join("%s %s" % ("{:,}".format(x["qty"]), x["name"]) for x in lines)
    return {"kind": "po", "message": "Purchase order FL-%s raised in SCO to %s: %s, %s, due %s." % (po[:8].upper(), o["backupName"], what, money.usd(value), suppliers._day(here)),
            "po": po, "number": "FL-" + po[:8].upper(), "supplierId": o["backupId"], "supplier": o["backupName"],
            "lines": lines, "value": value, "due": here.strftime("%Y-%m-%d"), "dueText": suppliers._day(here), "at": now}


def _po_part(part, christmas_only=False):
    """The order for a part the plan runs short of: one purchase order to the fastest supplier, one line per weekly
    delivery (each line's requested delivery date is its week), at CrunchCo's own purchase price. Dated on the data's
    'today' (Fri 11 Dec), like everything else Floor Loop computes."""
    r = db.q("SELECT name, supplierId, supplierName, facts FROM FloorLoop_Data.PartOrder WHERE part = ?", part)
    if not r:
        return None
    f = json.loads(r[0]["facts"] or "{}")
    dl = [(d, int(q)) for d, q in f.get("deliveries") or [] if q > 0 and (not christmas_only or d <= "2026-12-27")]
    if not dl:
        return None
    po = str(uuid.uuid4())
    placed = config.AS_OF.strftime("%Y-%m-%d %H:%M:%S")
    total = sum(q for _, q in dl)
    value = round(money.value(part, total), 2)
    db.run("INSERT INTO SC_Data.PurchaseOrder (uid, supplierId, orderStatus, orderPlacedDate, shipToLocationId, orderValue, orderCurrency, "
           "requestedDeliveryDate, sourceOrderId, dataSource) VALUES (?, ?, 'Open', ?, ?, ?, 'USD', ?, ?, ?)",
           po, r[0]["supplierId"], placed, config.WAREHOUSE, value, dl[0][0] + " 00:00:00", "FL-" + po[:8].upper(), DATA_SOURCE)
    lines = []
    for k, (d, q) in enumerate(dl):
        v = round(money.value(part, q), 2)
        db.run("INSERT INTO SC_Data.PurchaseOrderLine (uid, purchaseOrderId, lineNumber, productId, quantity, unitOfMeasure, status, value, valueCurrency, "
               "requestedDeliveryDate, shipToLocationId) VALUES (?, ?, ?, ?, ?, 'Each', 'Active', ?, 'USD', ?, ?)",
               "%s-%d" % (po, 10 * (k + 1)), po, str(10 * (k + 1)), part, q, v, d + " 00:00:00", config.WAREHOUSE)
        lines.append({"product": part, "name": r[0]["name"], "qty": q, "value": v, "due": d})
    day = lambda s: suppliers._day(dt.datetime.strptime(s, "%Y-%m-%d"))
    when = ("in %d weekly deliveries (%s to %s)" % (len(dl), day(dl[0][0]), day(dl[-1][0]))) if len(dl) > 1 else "due %s" % day(dl[0][0])
    return {"kind": "po", "message": "Purchase order FL-%s raised in SCO to %s: %s %s %s, %s." % (
                po[:8].upper(), r[0]["supplierName"], "{:,}".format(total), r[0]["name"], when, money.usd(value)),
            "po": po, "number": "FL-" + po[:8].upper(), "supplierId": r[0]["supplierId"], "supplier": r[0]["supplierName"],
            "lines": lines, "value": value, "due": dl[0][0], "dueText": day(dl[0][0]), "at": _now()}


def _hold(invs, expired_only=False):
    today = suppliers.asof().strftime("%Y-%m-%d")
    lots = []
    for inv in invs:
        r = db.q("SELECT status, lotNumber, productId, expirationDate FROM SC_Data.ProductInventory WHERE uid = ?", inv)
        if not r or (expired_only and not (r[0]["expirationDate"] and str(r[0]["expirationDate"])[:10] < today)):
            continue
        db.run("UPDATE SC_Data.ProductInventory SET status = 'Hold' WHERE uid = ?", inv)
        lots.append({"inventory": inv, "lot": r[0]["lotNumber"], "product": r[0]["productId"], "was": r[0]["status"] or ""})
    if not lots:
        return None
    return {"kind": "hold", "message": "%s %s put on hold in SCO's inventory." % ("Lot" if len(lots) == 1 else "%d lots:" % len(lots), ", ".join(x["lot"] for x in lots)),
            "lots": lots, "at": _now()}


def undo(uids):
    """Takes what the picks on these Issues did back out of SCO's data. Returns how many were undone."""
    n = 0
    for uid in uids or []:
        s = _g().get(["acted", uid])
        if not s:
            continue
        try:
            a = json.loads(s)
            if a.get("kind") == "po":
                db.run("DELETE FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", a["po"])
                db.run("DELETE FROM SC_Data.PurchaseOrder WHERE uid = ?", a["po"])
            elif a.get("kind") == "hold":
                for x in a.get("lots") or []:
                    db.run("UPDATE SC_Data.ProductInventory SET status = ? WHERE uid = ?", x.get("was") or None, x["inventory"])
            n += 1
        except Exception as e:
            _g().set(["actErr", uid], "undo: " + repr(e)[:480])
        _g().kill(["acted", uid])
    if n:
        _bump()     # REST.AfterUndo replays the plan in its own process (FloorLoop.cover), so Undo answers at once
    return n


def _bump():
    """The cached list is keyed on REST.Fingerprint, which reads this counter: a new order or hold shows at once."""
    _g().set(["actedN"], int(_g().get(["actedN"]) or 0) + 1)


def _recover():
    """The part-order lines show the plan before and after the floor's order: replay it now that SCO's data changed."""
    try:
        # through Setup.Cover: the rewrite of FloorLoop_Data.PartOrder happens inside the cube/KPI lock
        iris.cls("FloorLoop.Setup").Cover(0)
    except Exception as e:
        _g().set(["actErr", "cover"], repr(e)[:500])


def undo_all():
    uids, k = [], ""
    while True:
        k = _g().order(["acted", k])
        if k is None or k == "":
            break
        uids.append(k)
    return undo(uids)


def acted(uids):
    """What the picks on these Issues did in SCO's data, for the page."""
    out = []
    for uid in uids or []:
        s = _g().get(["acted", uid])
        if s:
            try:
                out.append(json.loads(s))
            except Exception:
                pass
    return out
