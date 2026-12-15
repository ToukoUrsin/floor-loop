"""SCO's scenario analysis (scsam) for each part the plan runs short of.

Floor Loop registers one scenario template in SCO, FloorLoopPartOrder. For a part on the list, SCO's scenario analysis
makes its own copy of SCO's data (a snapshot) per option and lets the option's transformation change that copy only:
  - FLOrderToJan31: a purchase order to the line's supplier with one line per weekly delivery, to 31 Jan;
  - FLOrderChristmasOnly: the same order cut to the deliveries up to 27 Dec;
  - FLOrderNothing: no order.
The validation drops an option that cannot be ordered (no deliveries, supplier not active). The impact rules read the
order back from the snapshot (SCO's copy, through snapshot.Query) and replay the plan with it, the way cover.py does for
the list: units still short to 31 Jan, baskets not built at store prices, the order's cost at CrunchCo's own purchase
price, and the share of 200 replays with the supplier's own past delivery delays where nothing is short. SCO's
recommendation rule (FloorLoop.SAM.Rule) picks the option with fewer units short, then the cheaper one.

The line's issue analysis reads SCO's result into its options (A, B, C) and links the run on the analysis record
(scenarioAnalysisId). Done resolves the run with the snapshot of the option picked (SCO's resolvescenarioanalysis; SCO
deletes the other snapshots); SCO then calls the template's call action, FloorLoop.SAM.Applied, which reports what the
floor's Done wrote into SC_Data (the purchase order). Nothing here writes to SC_Data: only snapshots change."""
import hashlib, json, time, datetime as dt, iris
from . import config, cover, db, money

TEMPLATE = "FloorLoopPartOrder"
VERSION = "3"
ALL, XMAS, NONE = "FLOrderToJan31", "FLOrderChristmasOnly", "FLOrderNothing"
SOURCE = "Floor Loop scenario"     # dataSource of the purchase order a transformation puts in a snapshot
XMAS_LAST = "2026-12-27"
P = ["mode", "orderUid", "lineKey", "productId", "supplierId", "warehouseId", "deliveriesAll", "deliveriesXmas"]


def _g():
    return iris.gref("^FloorLoop")


def _api(what, a="", b=""):
    r = json.loads(iris.cls("FloorLoop.SAM.Order").Api(what, a, b) or "{}")
    return r.get("code"), r.get("body"), r.get("error")


def template():
    c = lambda m: "##class(FloorLoop.SAM.Order).%s()" % m
    act = "FloorLoop.SAM.Applied"
    rule = lambda name, desc, m, params: {"description": desc, "name": name, "type": "ObjectScript", "expression": c(m), "parameters": params, "callAction": act}
    imp = lambda name, desc, m: {"description": desc, "name": name, "type": "ObjectScript", "expression": c(m), "parameters": P}
    return {"name": TEMPLATE,
            "transformation": {"name": "FloorLoopOrderOptions", "rules": [
                rule(ALL, "Order the whole gap to 31 Jan from the line's supplier, one purchase order line per weekly delivery", "OrderAll",
                     ["productId", "supplierId", "warehouseId", "deliveriesAll"]),
                rule(XMAS, "Order only the weekly deliveries up to 27 Dec", "OrderXmas", ["productId", "supplierId", "warehouseId", "deliveriesXmas"]),
                rule(NONE, "Order nothing now", "OrderNothing", ["productId"])]},
            "validation": {"name": "FloorLoopOrderChecks", "rules": [
                {"description": "An order needs deliveries and an active supplier; ordering nothing is always possible", "name": "FLOrderPossible",
                 "type": "ObjectScript", "expression": c("Possible"), "parameters": P}]},
            "impact": {"name": "FloorLoopOrderImpacts", "rules": [
                imp("ShortUnits", "Units of the part still short to 31 Jan: the plan replayed day by day, first expiry first, 21-day rule", "Short"),
                imp("BasketsLostUSD", "Baskets the plan cannot build to 31 Jan, at store prices (USD)", "BasketsLost"),
                imp("OrderUSD", "The order at CrunchCo's own purchase price (USD)", "OrderCost"),
                imp("NothingShortPct", "Share of 200 replays, each delivery moved by one of the supplier's own past delays, with nothing short (%)", "Odds")]},
            "recommendation": "FloorLoop.SAM.Rule",
            "transformationValidationRulesMapping": [{"transformationRuleName": n, "validationRuleNames": ["FLOrderPossible"]} for n in (ALL, XMAS, NONE)]}


def install():
    """Registers the template in SCO (again when VERSION changed). Returns what it did."""
    code, body, err = _api("template", TEMPLATE)
    if code == 200 and _g().get(["sam", "version"]) == VERSION:
        return "template %s present" % TEMPLATE
    if code == 200:
        iris.cls("FloorLoop.SAM.Order").Remove(TEMPLATE)
    code, body, err = _api("create", json.dumps(template()))
    if code not in (200, 201):
        return "template %s NOT created: %s %s" % (TEMPLATE, code, (err or json.dumps(body))[:300])
    _g().set(["sam", "version"], VERSION)
    return "template %s created" % TEMPLATE


# ---- the snapshot side: SCO calls these for each option (the ObjectScript entry points are in FloorLoop.SAM.Order)

def _rows(snapshot, sql, params, n):
    a = iris.cls("%DynamicArray")._New()
    for p in params:
        a._Push(p)
    rs = snapshot.Query(sql, a)
    out = []
    while rs._Next():
        out.append(tuple(rs._GetData(i + 1) for i in range(n)))
    return out


def _deliveries(s):
    out = []
    for x in (s or "").split(";"):
        if ":" in x:
            d, q = x.split(":", 1)
            try:
                if int(float(q)) > 0:
                    out.append((d.strip(), int(float(q))))
            except ValueError:
                pass
    return out


def order(productId, supplierId, warehouseId, deliveries, mode, snapshot, ctx=None):
    """A transformation: one purchase order with a line per delivery, in the snapshot only."""
    dl = _deliveries(deliveries)
    snapshot.AddContext("", "", "mode", mode if dl else "empty")
    if not dl:
        snapshot.AddContext("", "", "orderUid", "-")
        return 1
    uid = iris.cls("%SYSTEM.Util").CreateGUID()
    total = sum(q for _, q in dl)
    placed = config.AS_OF.strftime("%Y-%m-%d %H:%M:%S")
    _rows(snapshot, "INSERT INTO SC_Data.PurchaseOrder (uid, supplierId, orderStatus, orderPlacedDate, shipToLocationId, orderValue, orderCurrency, "
          "requestedDeliveryDate, dataSource) VALUES (?, ?, 'Open', ?, ?, ?, 'USD', ?, ?)",
          [uid, supplierId, placed, warehouseId, round(money.value(productId, total), 2), dl[0][0] + " 00:00:00", SOURCE], 0)
    for k, (d, q) in enumerate(dl):
        _rows(snapshot, "INSERT INTO SC_Data.PurchaseOrderLine (uid, purchaseOrderId, lineNumber, productId, quantity, unitOfMeasure, status, value, valueCurrency, "
              "requestedDeliveryDate, shipToLocationId) VALUES (?, ?, ?, ?, ?, 'Each', 'Active', ?, 'USD', ?, ?)",
              ["%s-%d" % (uid, 10 * (k + 1)), uid, str(10 * (k + 1)), productId, q, round(money.value(productId, q), 2), d + " 00:00:00", warehouseId], 0)
    snapshot.AddContext("", "", "orderUid", uid)
    if ctx is not None:
        iris.cls("SC.Core.Analytics.SAM.Util.SAMLogger").LogInfo(ctx, snapshot.uid, "Floor Loop: order %s %s from %s in %d deliveries" % (total, productId, supplierId, len(dl)))
    return 1


def nothing(snapshot):
    snapshot.AddContext("", "", "mode", "none")
    snapshot.AddContext("", "", "orderUid", "-")
    return 1


def possible(mode, orderUid, supplierId, snapshot):
    if mode == "none":
        return 1
    if mode == "empty" or not orderUid or orderUid == "-":
        return 0
    st = _rows(snapshot, "SELECT status FROM SC_Data.Supplier WHERE uid = ?", [supplierId], 1)
    if st and str(st[0][0] or "").lower() not in ("", "active"):
        return 0
    # the order is really in the snapshot (two plain queries: SCO's snapshot SQL is safest without joins)
    return 1 if _rows(snapshot, "SELECT uid FROM SC_Data.PurchaseOrder WHERE uid = ? AND dataSource = ?", [orderUid, SOURCE], 1) else 0


_model = {"t": 0, "key": None, "M": None}
_memo = {}


def _M():
    """cover.py's model of the plan (stock, trucks, open orders, demand), built once per data change and kept for a few
    minutes: one run asks for it 12 times. The floor's own orders are left out, as in the line's numbers."""
    key = (_g().get(["actedN"]), _g().get(["cover", "at"]))
    if _model["M"] is None or _model["key"] != key or time.time() - _model["t"] > 300:
        c0, t0 = time.process_time(), time.time()
        _model.update(M=cover._load(cover.asof()), key=key, t=time.time())
        _prof("sam.loadModel", c0, t0)
    return _model["M"]


def _prof(step, c0, t0):
    try:
        iris.cls("FloorLoop.Util").ProfAdd(step, int((time.process_time() - c0) * 1000), time.time() - t0)
    except Exception:
        pass


def measure(mode, orderUid, productId, supplierId, snapshot):
    """The impacts of one option: the plan replayed with the order as it stands in the snapshot."""
    k = (snapshot.uid, orderUid)
    if k in _memo:
        return _memo[k]
    c0, t0 = time.process_time(), time.time()
    M, today = _M(), cover.asof()
    extra, dl = [], []
    if orderUid and orderUid != "-":
        life = M["life"].get(productId, 45)
        for q, d in _rows(snapshot, "SELECT quantity, requestedDeliveryDate FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ? AND productId = ?",
                          [orderUid, productId], 2):
            arr = max(dt.datetime.strptime(str(d)[:10], "%Y-%m-%d").date(), today + dt.timedelta(days=1))
            extra.append({"src": "new", "q": float(q or 0), "arr": arr, "exp": arr + dt.timedelta(days=life)})
            dl.append((dt.datetime.strptime(str(d)[:10], "%Y-%m-%d").date(), float(q or 0)))
    lost, _, _ = cover.simulate(M, productId, with_ours=False, extra=extra)
    short = sum(lost)
    _, value = cover.baskets_of(M, productId, lost)
    qty = sum(q for _, q in dl)
    if dl and short < 1:
        p_ok, _ = cover.odds(M, productId, supplierId, dl, today)   # the odds only matter for an order that covers the plan
    else:
        p_ok = 1.0 if short < 1 else 0.0
    r = {"ShortUnits": int(round(short)), "BasketsLostUSD": round(value, 2), "OrderUSD": round(money.value(productId, qty), 2), "NothingShortPct": round(100 * p_ok, 1)}
    if len(_memo) > 200:
        _memo.clear()
    _memo[k] = r
    _prof("sam.measure", c0, t0)
    return r


# ---- runs: one per part on the list, started when the list is computed, read by the line's issue analysis

def _key(o):
    return hashlib.sha1(json.dumps([o["part"], o["supplierId"], o["deliveries"]]).encode()).hexdigest()[:12]


def _ser(dl):
    return ";".join("%s:%d" % (d, int(q)) for d, q in dl)


def _parts():
    out = []
    for r in db.q("SELECT part, supplierId, facts FROM FloorLoop_Data.PartOrder"):
        f = json.loads(r["facts"] or "{}")
        out.append({"part": r["part"], "supplierId": r["supplierId"], "deliveries": f.get("deliveries") or []})
    return out


def start(o):
    dl = [(d, int(q)) for d, q in o["deliveries"] if int(q) > 0]
    xmas = [(d, q) for d, q in dl if d <= XMAS_LAST]
    # SCO refuses an empty context value: "-" stands for none (the transformations set mode and orderUid per snapshot)
    ctx = {"lineKey": "B-" + o["part"], "productId": o["part"], "supplierId": o["supplierId"] or "-",
           "warehouseId": config.WAREHOUSE, "deliveriesAll": _ser(dl) or "-", "deliveriesXmas": (_ser(xmas) if len(xmas) < len(dl) else "") or "-"}
    code, body, err = _api("run", json.dumps({"templateName": TEMPLATE, "contexts": [{"parameterName": k, "value": v} for k, v in ctx.items()]}))
    uid = body.get("uid") if isinstance(body, dict) else None
    if not uid:
        _g().set(["sam", "err", o["part"]], "%s %s" % (code, (err or json.dumps(body))[:300]))
        return None
    _g().set(["sam", "run", o["part"]], json.dumps({"run": uid, "key": _key(o), "at": time.time()}))
    _g().kill(["sam", "r", o["part"]])
    return uid


def _run(part):
    s = _g().get(["sam", "run", part])
    return json.loads(s) if s else None


def ensure(part=None, force=False):
    """Starts a run for each part on the list that has none for its current order (or whose run ended in error or was
    resolved by a Done that was undone since). Returns the runs started."""
    n = 0
    for o in _parts():
        if part and o["part"] != part:
            continue
        r = _run(o["part"])
        st = _status(r["run"]) if r else None
        if force or not r or r.get("key") != _key(o) or st in ("Error", "Failed", None) or (st == "Resolved" and not _done(o["part"])):
            n += 1 if start(o) else 0
    # a run SCO ended in Error (it can race the setup's first cube builds) has been replaced by a fresh one: SCO's API has no
    # delete, so its record goes from SCO's scenario table, and SCO's run list holds only runs that tried the options
    try:
        if n:
            db.run("DELETE FROM SC_Core_Analytics_SAM_Data.ScenarioAnalysis WHERE templateName = ? AND status = 'Error'", TEMPLATE)
    except Exception:
        pass
    return n


def _done(part):
    return bool(db.one("SELECT COUNT(*) FROM SC_Data.Issue WHERE triggerObjectId = 'FloorLoopPartsToOrder' AND impactedObjectId = ? AND status NOT IN ('open','workflow')", part))


def _status(uid):
    code, body, err = _api("get", uid)
    return body.get("status") if isinstance(body, dict) else None


def parse(body):
    """SCO's run as {status, run, recommended (rule), options: {rule: impacts + snapshot}}."""
    out = {"status": body.get("status"), "run": body.get("uid"), "options": {}, "recommended": None, "message": body.get("message") or ""}
    rec = str(body.get("recommendation") or "")
    for it in body.get("report") or []:
        name = it.get("transformationRuleName") or ""
        v = {}
        for i in it.get("impactResultItems") or []:
            try:
                v[i["impactName"]] = float(i["impactResult"])
            except (TypeError, ValueError, KeyError):
                pass
        v["snapshot"] = it.get("snapshotId")
        v["option"] = it.get("optionNumber")
        out["options"][name] = v
        if rec and rec in (str(it.get("snapshotId")), str(it.get("optionNumber")), name):
            out["recommended"] = name
    return out


def result(part, wait=0):
    """SCO's finished run for the part (parsed), waiting up to wait seconds; None when there is none yet."""
    end = time.time() + wait
    while True:
        cached = _g().get(["sam", "r", part])
        r = _run(part)
        if cached:
            p = json.loads(cached)
            # a cached result of an earlier run (a slow Done resolving it after an Undo started a fresh one) is not this run's
            if not r or p.get("run") == r.get("run"):
                return p
            _g().kill(["sam", "r", part])
        if not r:
            return None      # no run for this part (SCO refused it, or the list has no such part): nothing to wait for
        if r:
            code, body, err = _api("get", r["run"])
            if isinstance(body, dict) and body.get("status") in ("Error", "Failed"):
                return None
            if isinstance(body, dict) and body.get("status") in ("Complete", "Resolved"):
                p = parse(body)
                p["at"] = body.get("endTime")
                _g().set(["sam", "r", part], json.dumps(p))
                return p
        if time.time() >= end:
            return None
        time.sleep(2)


def choose(part, rule, note=""):
    """Done picked the option of this rule: resolve SCO's run with its snapshot (SCO deletes the others and calls
    FloorLoop.SAM.Applied). Never raises; returns what happened."""
    try:
        p = result(part)
        if not p or p.get("status") != "Complete":
            return "no open run"
        o = (p.get("options") or {}).get(rule)
        if not o or not o.get("snapshot"):
            return "no snapshot for %s" % rule
        _g().set(["sam", "applied", p["run"]], note or rule)
        code, body, err = _api("resolve", p["run"], o["snapshot"])
        if code not in (200, 201, 202):
            return "resolve: %s %s" % (code, (err or json.dumps(body))[:200])
        p["status"], p["chosen"] = "Resolved", rule
        cur = _run(part)
        if not cur or cur.get("run") == p["run"]:
            _g().set(["sam", "r", part], json.dumps(p))
        return "resolved"
    except Exception as e:
        return "not resolved: %s" % repr(e)[:200]


def rule_for(action_taken):
    """The template rule of an option as the issue analysis named it ("A: Order 10,680 from ...", "B: Order Christmas only ...", "C: Wait")."""
    name = (action_taken or "").split(":", 1)[-1].strip()
    if name.startswith("Order Christmas only"):
        return XMAS
    if name.startswith("Order "):
        return ALL
    return NONE


def applied_note(run):
    return (_g().get(["sam", "applied", run]) or "Picked on Floor Loop")[:250]


def summary(part):
    """For the page and the API: the run, its state and each option's numbers as SCO stored them."""
    r = _run(part)
    if not r:
        return None
    p = result(part)
    if not p:
        return {"run": r["run"], "status": "running"}
    return {"run": p["run"], "status": p.get("status"), "recommended": p.get("recommended"), "chosen": p.get("chosen"),
            "options": {k: {x: v.get(x) for x in ("ShortUnits", "BasketsLostUSD", "OrderUSD", "NothingShortPct", "snapshot")} for k, v in (p.get("options") or {}).items()}}
