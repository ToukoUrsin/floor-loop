"""Sam's list: one line per thing a person must do, built from the SCO Issues that the Floor Loop Business KPIs raised.
Today (Friday 11 Dec, the data's as-of day): suppliers to call, stores to call, lots to pull. Monday 14 Dec: the damp
spell and the inbound trucks that will sweat. A line stays on the list after it is done, with SCO's own record of the
closed Issue (time, who, resolution note), so the numbers never shift under the reader."""
import collections, datetime as dt, iris, time
from . import act, config, db, gs1, money

KPI_SUPPLIER = "FloorLoopSuppliersToCall"; KPI_DAMP = "FloorLoopDampAir"
KPI_TRUCK = "FloorLoopTrucksToHold"; KPI_LOT = "FloorLoopLotsToPull"; KPI_PROMISE = "FloorLoopPromisesAtRisk"
KPI_LATE = "FloorLoopLateToShip"; KPI_ORDER = "FloorLoopPartsToOrder"
KPIS = (KPI_ORDER, KPI_SUPPLIER, KPI_PROMISE, KPI_LATE, KPI_LOT, KPI_DAMP, KPI_TRUCK)
# an Issue still to do: open, or analysed by SCO and waiting in SCO's Workflow for the floor to pick an option
OPEN = ("open", "workflow")
PROCESS = "FloorLoop Line Analysis"

def _day(ts):
    d = dt.datetime.strptime(str(ts)[:16], "%Y-%m-%d %H:%M")
    return d.strftime("%a %d %b %H:%M").replace(" 0", " ")

def _date(ts):
    d = dt.datetime.strptime(str(ts)[:10], "%Y-%m-%d")
    return d.strftime("%a %d %b").replace(" 0", " ")

def _n(k, word, plural=None):
    return "%s %s" % ("{:,}".format(k), word if k == 1 else (plural or word + "s"))

def issues():
    """The Floor Loop Issues in SCO that are open, or that the floor closed from Floor Loop."""
    rows = db.q("SELECT ID, uid, triggerObjectId, impactedObjectId, status, closeTime, lastUpdatedTime, resolutionNote, resolutionUser, recordCreatedTime FROM SC_Data.Issue "
                "WHERE triggerObjectId IN (" + ",".join("?" * len(KPIS)) + ") AND (status IN ('open', 'workflow') OR resolutionNote %STARTSWITH 'Floor Loop')", *KPIS)
    by = collections.defaultdict(list)
    for r in rows:
        by[r["triggerObjectId"]].append(r)
    return by

def open_issues():
    return {k: [i for i in v if i["status"] in OPEN] for k, v in issues().items()}

def asof():
    return dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d")

def _completing(i):
    """A Done the floor just tapped on an Issue waiting in SCO's Workflow: SCO's issue workflow takes the option in a background
    job and closes the Issue a few seconds later (longer on a busy demo machine). Until then the line reads done with the
    floor's note, instead of flipping back to open."""
    if i["status"] != "workflow":
        return False
    g = iris.gref("^FloorLoop")
    t = g.get(["completing", i["uid"], "t"])
    if t is None or t == "" or time.time() - float(t) > 180:
        return False
    i["status"] = "closing"
    i["resolutionNote"] = g.get(["completing", i["uid"], "note"]) or i.get("resolutionNote")
    i["resolutionUser"] = g.get(["completing", i["uid"], "user"]) or i.get("resolutionUser")
    i["closeTime"] = g.get(["completing", i["uid"], "at"]) or dt.datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")
    return True

def _line(key, kind, when, title, detail, stake, iss, objects, facts=None, do=""):
    # some names in the contest data carry HTML entities ("Gift Basket &amp; Wrap Set"): the list holds them as plain text
    import html as _html
    title, detail, do = _html.unescape(title or ""), _html.unescape(detail or ""), _html.unescape(do or "")
    closed = [i for i in iss if i["status"] not in OPEN or _completing(i)]
    done = bool(iss) and len(closed) == len(iss)
    for i in closed:   # SCO 1.7.3's closeIssueWithComment leaves closeTime empty; lastUpdatedTime is when it closed
        i["closeTime"] = i["closeTime"] or i.get("lastUpdatedTime")
    last = max(closed, key=lambda i: str(i["closeTime"] or "")) if closed else None
    return {"key": key, "kind": kind, "when": when, "title": title, "do": do, "detail": detail, "atStake": round(stake or 0, 2),
            "atStakeText": money.usd(stake), "facts": facts or {}, "issues": [i["uid"] for i in iss], "objects": objects,
            "done": done, "doneAt": str(last["closeTime"]) if done and last else None,
            # closed on an option that fixes nothing: decided, but the money stays at stake
            "accepted": bool(done and last and "accepted the risk" in (last["resolutionNote"] or "")),
            "sco": {"note": last["resolutionNote"], "user": last["resolutionUser"], "closed": str(last["closeTime"]),
                    "open": len(iss) - len(closed), "total": len(iss)} if last else {"open": len(iss), "total": len(iss)},
            # an order or a hold the pick made in SCO's data (purchase order, inventory status)
            "acted": act.acted([i["uid"] for i in closed]) if closed else [],
            "analysis": analysis(iss)}

def analysis(iss):
    """SCO's latest issue analysis of the line (run on its first open Issue): its options, and the one the floor picked."""
    ids = [i["ID"] for i in iss or [] if i.get("ID")]
    if not ids:
        return None
    r = db.q("SELECT TOP 1 ID, status, workflowId, actionTaken, runSequence, issueId FROM SC_Core_Data_Internal.IssueAnalysis "
             "WHERE issueId IN (" + ",".join("?" * len(ids)) + ") AND processName = ? ORDER BY ID DESC", *ids, PROCESS)
    if not r:
        return None
    stuck = False
    if r[0]["status"] == "created" and any(i.get("status") in OPEN for i in iss):
        # SCO's queue normally starts a created analysis within a minute; one that sits longer (it raced an Undo) is run again
        made = db.one("SELECT recordCreatedTime FROM SC_Core_Data_Internal.IssueAnalysis WHERE ID = ?", r[0]["ID"])
        try:
            stuck = bool(made) and (dt.datetime.utcnow() - dt.datetime.strptime(str(made)[:19].replace("T", " "), "%Y-%m-%d %H:%M:%S")).total_seconds() > 90
        except Exception:
            stuck = False
    if stuck:
        db.run("UPDATE SC_Core_Data_Internal.IssueAnalysis SET status = 'failed', statusMessage = ? WHERE ID = ? AND status = 'created'",
               "Floor Loop: SCO's queue did not start this run within 90 s; it is run again", r[0]["ID"])
    if (r[0]["status"] == "failed" or stuck) and any(i.get("status") in OPEN for i in iss):
        # SCO's analysis can fail when it races an Undo on a slow server: run it again (at most once a minute), and the
        # page says it is working them out until the new run's options are in
        iris.cls("FloorLoop.REST").HealAnalysis()
        return {"id": r[0]["ID"], "run": r[0]["runSequence"], "status": "created", "process": PROCESS, "workflowTask": None,
                "chosen": None, "options": []}
    a = iris.cls("SC.Core.Data.Internal.IssueAnalysis")._OpenId(r[0]["ID"])
    if a is None:
        return None
    opts = []
    try:
        sc = a.scenarios
        count = sc.Count() if sc is not None else 0
    except AttributeError:
        count = 0
    for k in range(1, count + 1):
        s = sc.GetAt(k)
        if s is None:   # SCO rewrote the analysis while this read it: the next read has the whole run
            continue
        opts.append({"n": s.optionNumber, "name": s.optionName, "description": s.description, "recommended": bool(s.recommended),
                     "cost": None if s.costImpact in ("", None) else float(s.costImpact),
                     "hours": None if s.timeImpact in ("", None) else float(s.timeImpact), "feasible": bool(s.feasibility),
                     "data": s.supportingData or ""})
    return {"id": r[0]["ID"], "run": r[0]["runSequence"], "status": r[0]["status"], "process": PROCESS, "workflowTask": r[0]["workflowId"],
            "chosen": r[0]["actionTaken"] or None, "options": opts}

def build(host=""):
    by = issues()
    today = asof()
    lines = []
    # 0. parts the plan runs short of: order before the last day an order can land (today)
    import json as _json
    replay = None
    po = {r["part"]: r for r in db.q("SELECT part, name, stopDate, orderBy, lands, lost, qty, cost, basketValue, supplierName, title, detail, facts, series FROM FloorLoop_Data.PartOrder")}
    for i in sorted(by[KPI_ORDER], key=lambda i: str((po.get(i["impactedObjectId"]) or {}).get("stopDate") or "9")):
        o = po.get(i["impactedObjectId"])
        if not o: continue
        f = _json.loads(o["facts"] or "{}")
        f["series"] = _json.loads(o["series"] or "{}")
        try:
            from . import sam
            f["sam"] = sam.summary(o["part"])
        except Exception:
            f["sam"] = None
        l = _line("B-" + o["part"], "order", "today", o["title"], o["detail"], o["basketValue"], [i], [o["part"]], f,
                  "Order %s %s from %s now, in weekly deliveries; the first is due %s." % ("{:,}".format(int(o["qty"])), o["name"], o["supplierName"],
                                                                                             _date((f.get("deliveries") or [[o["lands"]]])[0][0])))
        if any(a.get("kind") == "po" for a in l["acted"]) or f.get("ordered"):
            # the floor's order is in SCO, or was until an Undo: replay the plan now (once per list), so the line never
            # shows a stored replay from before the order or from before the Undo
            from . import cover
            if replay is None:
                replay = {x["part"]: x for x in cover.assess(mc=False)}
            fresh = replay.get(o["part"])
            if fresh:
                f["ordered"], f["lostAfter"] = fresh["ordered"], fresh["lostAfter"]
                f["series"] = fresh["series"]
        lines.append(l)
    # 1. suppliers to call (today)
    names = {r["uid"]: r["name"] for r in db.q("SELECT uid, name FROM SC_Data.Product")}
    sc = {r["supplierId"]: r for r in db.q("SELECT supplierId, supplierName, lateTrucks, atStake, title, detail, shortParts, backupName FROM FloorLoop_Data.SupplierCall")}
    rank = lambda i: (-(1 if ((sc.get(i["impactedObjectId"]) or {}).get("shortParts") or "").strip(",") else 0), -float((sc.get(i["impactedObjectId"]) or {}).get("atStake") or 0))
    for i in sorted(by[KPI_SUPPLIER], key=rank):
        s = sc.get(i["impactedObjectId"])
        if not s: continue
        lines.append(_line("C-" + s["supplierId"], "supplier", "today", s["title"].split(":")[0] + ": " + _n(s["lateTrucks"], "truck") + " late",
                           s["detail"], s["atStake"], [i], [s["supplierId"]],
                           {"lateTrucks": s["lateTrucks"], "shortParts": [p for p in (s["shortParts"] or "").split(",") if p], "backup": s["backupName"]},
                           _supplier_do(s, names)))
    # 2. stores to call (today)
    pr = {r["salesOrder"]: r for r in db.q("SELECT p.salesOrder, p.customerId, p.customerName, p.committed, p.odds, p.driver, o.orderValue FROM FloorLoop_Data.Promise p JOIN SC_Data.SalesOrder o ON o.uid = p.salesOrder")}
    cust = collections.defaultdict(list)
    for i in by[KPI_PROMISE]:
        p = pr.get(i["impactedObjectId"])
        if p: cust[p["customerId"]].append((p, i))
    for cid, items in sorted(cust.items(), key=lambda kv: -sum(float(p["orderValue"] or 0) for p, _ in kv[1])):
        items.sort(key=lambda x: (str(x[0]["committed"]), float(x[0]["odds"])))
        name = items[0][0]["customerName"]; n = len(items)
        lines.append(_line("S-" + cid, "store", "today", "Call %s: %s may miss the date" % (name, _n(n, "order")),
                           _store_detail(items), sum(float(p["orderValue"] or 0) for p, _ in items), [i for _, i in items],
                           [p["salesOrder"] for p, _ in items], {"orders": n, "minOdds": min(float(p["odds"]) for p, _ in items)},
                           "Offer a new date or a split delivery: %s." % _odds_phrase([float(p["odds"]) for p, _ in items])))
    # 2b. store orders already past their date: ship what stock covers, confirm the deliveries SCO never saw arrive (today)
    for r in db.q("SELECT site, orders, fromStock, waiting, onRoad, confirm, atStake, title, doLine, detail FROM FloorLoop_Data.LateShip"):
        iss = [i for i in by[KPI_LATE] if i["impactedObjectId"] == r["site"]]
        if not iss or not r["title"]: continue
        lines.append(_line("O-" + r["site"], "late", "today", r["title"], r["detail"], r["atStake"], iss, [r["site"]],
                           {"orders": r["orders"], "fromStock": r["fromStock"], "waiting": r["waiting"], "onRoad": r["onRoad"], "confirm": r["confirm"]}, r["doLine"]))
    # 3. lots to pull (today), grouped by item
    lots = {r["uid"]: r for r in db.q("SELECT uid, productId, lotNumber, expirationDate, quantity FROM SC_Data.ProductInventory")}
    prod = collections.defaultdict(list)
    for i in by[KPI_LOT]:
        l = lots.get(i["impactedObjectId"])
        if l: prod[l["productId"]].append((l, i))
    for pid, items in sorted(prod.items(), key=lambda kv: -sum(money.value(l["productId"], l["quantity"]) for l, _ in kv[1])):
        items.sort(key=lambda x: str(x[0]["expirationDate"]))
        nxt = fefo(pid)
        units = sum(float(l["quantity"] or 0) for l, _ in items)
        bad = ", ".join("%s (%s)" % (l["lotNumber"], _exp(l["expirationDate"], today)) for l, _ in items)
        ship = ("Ship from lot %s instead (expires %s)." % (nxt["lotNumber"], _date(nxt["expirationDate"]))) if nxt else "No lot of this item can ship: reorder."
        lines.append(_line("P-" + pid, "lot", "today", "%s: pull %s (%s units)" % (names.get(pid, pid), _n(len(items), "lot"), "{:,}".format(int(units))),
                           "Stores need 21 days of shelf life, so these must not ship: %s. %s" % (bad, ship),
                           sum(money.value(pid, l["quantity"]) for l, _ in items), [i for _, i in items], [l["uid"] for l, _ in items],
                           {"lots": len(items), "units": units, "shipFrom": nxt["lotNumber"] if nxt else None,
                            "expired": sum(1 for l, _ in items if _exp(l["expirationDate"], today) == "expired")},
                           ("Take %s off the pick face; ship lot %s instead." % ("it" if len(items) == 1 else "them", nxt["lotNumber"])) if nxt else "Take them off the pick face; no lot of this item can ship, so reorder."))
    # 4. the damp spell (Monday)
    dp = {r["site"]: r for r in db.q("SELECT site, title, detail, atStake, hours, maxRH, maxDewC, indoorRH, spellFrom FROM FloorLoop_Data.Damp")}
    for i in by[KPI_DAMP]:
        d = dp.get(i["impactedObjectId"])
        if not d or not d["title"]: continue
        lines.append(_line("D-" + d["site"], "damp", "monday", d["title"], d["detail"], d["atStake"], [i], [d["site"]],
                           {"hours": d["hours"], "maxRH": d["maxRH"], "maxDew": d["maxDewC"], "indoorRH": d["indoorRH"], "from": str(d["spellFrom"])},
                           "Keep dock doors shut between trucks and stage nothing sweet by the doors."))
    # 5. trucks that will sweat (Monday)
    tr = {r["shipment"]: r for r in db.q("SELECT shipment, supplierName, origin, shipped, eta, cargoC, dockDewC, dockRH, margin, wrapHours, verdict FROM FloorLoop_Data.Truck")}
    cargo = collections.defaultdict(list)
    for r in db.q("SELECT l.supplyShipmentId, l.productId, l.quantityShipped FROM SC_Data.SupplyShipmentLine l JOIN FloorLoop_Data.Truck t ON t.shipment = l.supplyShipmentId"):
        cargo[r["supplyShipmentId"]].append((r["productId"], float(r["quantityShipped"] or 0)))
    for i in sorted(by[KPI_TRUCK], key=lambda r: -sum(money.value(p, q) for p, q in cargo[r["impactedObjectId"]])):
        t = tr.get(i["impactedObjectId"])
        if not t: continue
        city = (t["origin"] or "").split(",")[0]
        c = cargo[t["shipment"]]
        what = ", ".join("%s %s" % ("{:,}".format(int(q)), names.get(p, p)) for p, q in sorted(c, key=lambda x: -x[1]))
        wh = int(t["wrapHours"] or 1)
        lines.append(_line("T-" + t["shipment"][:8], "truck", "monday", "Truck %s from %s: keep it wrapped %s" % (t["shipment"][:4].upper(), city, _n(wh, "hour")),
                           "%s, due %s with %s. %s Cartons about %.1f°C, dock dew point %.1f°C: water will form on them (%.1f°C margin). Leave the stretch wrap on for %s indoors: by then the cartons are 1°C above the dew point and stay dry when unwrapped." %
                           (t["supplierName"], _day(t["eta"]), what or "its load", _road(t), t["cargoC"], t["dockDewC"], t["margin"], _n(wh, "hour")),
                           sum(money.value(p, q) for p, q in c), [i], [t["shipment"]],
                           {"margin": t["margin"], "rh": t["dockRH"], "eta": str(t["eta"]), "shipment": t["shipment"], "wrapHours": wh},
                           "Leave the wrap on %s after unloading: cartons %.1f°C, dock dew point %.1f°C." % (_n(wh, "hour"), t["cargoC"], t["dockDewC"])))
    for n, l in enumerate(lines, 1):
        l["n"] = n
        l["url"] = "%s/floorloop/m.html#l=%s" % (host, l["key"])
    return lines

def _road(t):
    """How long SCO's shipment record has the load on the road: a short route can still be days in cold air."""
    try:
        h = (dt.datetime.strptime(str(t["eta"])[:16], "%Y-%m-%d %H:%M") - dt.datetime.strptime(str(t["shipped"])[:16], "%Y-%m-%d %H:%M")).total_seconds() / 3600
    except Exception:
        return ""
    span = _n(int(round(h / 24)), "day") if h >= 48 else _n(int(round(h)), "hour")
    return "SCO's record has it on the road %s (shipped %s), in winter air the whole way." % (span, _day(t["shipped"])) if h >= 1 else ""

def _odds_phrase(odds):
    lo, hi = round(100 * min(odds)), round(100 * max(odds))
    if len(odds) == 1:
        return "%d%% chance it arrives on time" % lo
    return "each has at most a %d%% chance of arriving on time" % hi

def _supplier_do(s, names):
    short = [p for p in (s["shortParts"] or "").split(",") if p]
    if short:
        return "Get a firm date: the DC is short of %s for store orders. Backup: %s." % (" and ".join(names.get(p, p) for p in short), (s["backupName"] or "none").rstrip("."))
    return "Get firm dates for %s." % _n(s["lateTrucks"], "late truck")

def _driver(s):
    """'X not shipped yet (committed ship 12-11)' -> 'X has not shipped (was due to ship 11 Dec)'; 'on a truck since 12-09' -> '... since 9 Dec'"""
    import re
    def md(m):
        d = dt.date(2026, int(m.group(1)), int(m.group(2))); return d.strftime("%a %d %b").replace(" 0", " ")
    def ns(m):
        d = dt.date(2026, int(m.group(1)), int(m.group(2)))
        return ("has not shipped (it was due to ship %s)" if d < config.AS_OF.date() else "has not shipped yet (due to ship %s)") % md(m)
    s = re.sub(r"not shipped yet \(committed ship (\d\d)-(\d\d)\)", ns, s or "")
    return re.sub(r"since (\d\d)-(\d\d)", lambda m: "since " + md(m), s)

def _store_detail(items):
    p = items[0][0]
    s = "Order %s, due %s: %s. %d%% chance it arrives on time." % (p["salesOrder"][:4].upper(), _date(p["committed"]), _driver(p["driver"]), round(100 * float(p["odds"])))
    rest = [q for q, _ in items[1:]]
    if rest:
        lo, hi = round(100 * min(float(q["odds"]) for q in rest)), round(100 * max(float(q["odds"]) for q in rest))
        s += " Also %s: %s." % (_n(len(rest), "order"), ", ".join("%s due %s" % (q["salesOrder"][:4].upper(), _date(q["committed"])) for q in rest))
        s += " Chance on time %s." % (("%d%%" % lo) if lo == hi else ("%d–%d%%" % (lo, hi)))
    return s + " Offer a new date or a split delivery."

def _exp(e, today):
    d = (dt.datetime.strptime(str(e)[:10], "%Y-%m-%d") - today).days
    return "expired" if d <= 0 else "%s left" % _n(d, "day")

def fefo(product, site=config.WAREHOUSE):
    """Task 2 lives in ObjectScript (FloorLoop.FEFO.Next); the list uses the very same answer."""
    import json
    n = json.loads(iris.cls("FloorLoop.FEFO").Next(product, site)._ToJSON())
    l = n.get("lot")
    return {"lotNumber": l["lot"], "expirationDate": l["expires"], "uid": l["uid"]} if l else None
