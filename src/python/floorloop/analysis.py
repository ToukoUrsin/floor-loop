"""SCO issue analysis for one Floor Loop Issue, for the business process FloorLoop.Interop.LineAnalysis.

SCO's Run Issue Analysis job starts that process for every Floor Loop Issue (its processName). The process asks this
module what to write on the Issue's analysis: root cause, impact, recommendation and the action scenarios (options A, B
and for suppliers C) the floor picks from. Everything comes from the Issue's line on Sam's list, so the page, the phone and SCO agree.
Option A is always what the line says to do, and it is the recommended one. A supplier line's options each carry a cost and
a time computed from CrunchCo's data (see _supplier); other lines give the money at stake if nobody acts."""
import json, iris

TODAY = {"today": 3, "monday": 2}   # urgency on SCO's scale: today's calls before Monday's dock work


def _cut(s, n):
    s = " ".join((s or "").split())
    if len(s) <= n:
        return s
    cut = s[:n - 1]
    # the last full sentence that fits (not the full stop of "Co.", "Inc.", "No."): SCO keeps at most n characters
    i = cut.rfind(". ")
    while i > n // 2 and cut[:i].rsplit(" ", 1)[-1] in ("Co", "Inc", "Ltd", "No", "St", "Mr", "Ms", "vs"):
        i = cut.rfind(". ", 0, i)
    return cut[:i + 1] if i > n // 2 else cut.rstrip(" ,;:") + "\u2026"


def _line(uid):
    """The line this Issue sits behind. The cached list is enough even when stale: which Issues sit behind which line
    and what the line says only change with the hourly run, which rebuilds it."""
    rest, host = iris.cls("FloorLoop.REST"), iris.cls("FloorLoop.Interop.Tasks").Host()
    for fresh in (False, True):
        raw = rest.LinesCached(host) if fresh else rest.CachedLines(host)
        if not raw:
            continue
        for l in json.loads(raw)["lines"]:
            if uid in l["issues"]:
                return l
    return None


def _opt(n, name, description, recommended=0, cost=None, hours=None, data="", feasible=1):
    return {"optionNumber": n, "optionName": _cut(name, 64), "description": _cut(description, 512), "recommended": recommended,
            "costImpact": cost, "timeImpact": hours, "supportingData": _cut(data, 512), "feasibility": feasible}


def _options(l):
    k, f, stake, st = l["kind"], l.get("facts") or {}, float(l.get("atStake") or 0), l.get("atStakeText") or ""
    do = l.get("do") or ""
    if k == "order":
        return _order(l, do)
    if k == "supplier":
        out = _supplier(l, do)
        if out:
            return out
        backup, parts = f.get("backup") or "", f.get("shortParts") or []
        out = [_opt("A", "Call for a firm date", do, 1, 0, None, "%s late; a phone call costs nothing." % _plural(f.get("lateTrucks"), "truck"))]
        if parts and backup:
            out.append(_opt("B", "Order from %s" % backup, "Ask %s for the part%s the DC is short of now, instead of waiting for the late truck."
                            % (backup, "s" if len(parts) > 1 else ""), 0, None, None,
                            "The least-late supplier not on today's call list (every supplier in CrunchCo's data ships every part). Its price is not in CrunchCo's data, so this option has no cost here."))
        out.append(_opt("BC"[len(out) - 1], "Wait for the late trucks", "Do nothing until the trucks arrive.", 0, round(stake, 2), None,
                        "%s of store orders wait on these trucks." % st))
        return out
    if k == "store":
        return [_opt("A", "Offer a new date or a split", do, 1, 0, None, "One call per store."),
                _opt("B", "Say nothing", "Let the orders arrive late without telling the store.", 0, round(stake, 2), None,
                     "%s of orders may miss the date." % st)]
    if k == "late":
        return [_opt("A", "Pick from stock, confirm the rest", do, 1, 0, None, "Stock on hand covers %s now." % _plural(f.get("fromStock"), "order")),
                _opt("B", "Wait for new stock", "Ship the late orders when new stock arrives, in due-date order as usual.", 0, round(stake, 2), None,
                     "%s of store orders are past their date." % st)]
    if k == "lot":
        return [_opt("A", "Pull the lots, ship %s instead" % f.get("shipFrom") if f.get("shipFrom") else "Pull the short-dated lots", do, 1, 0, None,
                     "Stores need 21 days of shelf life on arrival."),
                _lot_b(f, stake, st)]
    if k == "damp":
        return [_opt("A", "Keep the dock doors shut", do, 1, 0, None, "%s at 85%% RH or more." % _plural(f.get("hours"), "hour")),
                _opt("B", "Work the dock as usual", "Open doors and stage stock by them as on a dry day.", 0, round(stake, 2), None,
                     "%s of inbound stock arrives in the damp spell." % st)]
    if k == "truck":
        h = f.get("wrapHours")
        return [_opt("A", "Keep it wrapped %s" % _plural(h, "hour") if h else "Keep it wrapped", do, 1, 0, h,
                     "Margin to the dew point: %.1f\u00b0C." % float(f.get("margin") or 0)),
                _opt("B", "Unwrap at once", "Take the wrap off on arrival as usual.", 0, None, 0,
                     "Water may form on the cold outer cartons: %s of stock on this truck is exposed, not all of it lost." % st)]
    return [_opt("A", "Do what the line says", do, 1, 0)]


def _lot_b(f, stake, st):
    """Shipping an expired lot is never an option: all expired, B is not feasible (SCO keeps it, the page hides it);
    some expired, B ships only the in-date ones."""
    n, ex = int(f.get("lots") or 0), int(f.get("expired") or 0)
    if n and ex >= n:
        return _opt("B", "Ship them anyway", "Leave the lots on the pick face.", 0, round(stake, 2), None,
                    "Not possible: %s past %s date." % ("the lot is" if n == 1 else "every one of these lots is", "its" if n == 1 else "its"), 0)
    if ex:
        return _opt("B", "Ship the in-date ones anyway", "Pull only the %s past %s date; leave the rest on the pick face." % (_plural(ex, "lot"), "its" if ex == 1 else "their"),
                    0, None, None, "Stores can refuse cases with under 21 days left; expired lots never ship.")
    return _opt("B", "Ship them anyway", "Leave the lots on the pick face.", 0, round(stake, 2), None,
                "Stores can refuse cases with under 21 days left: %s of stock." % st)


def _supplier(l, do):
    """A supplier line's options, each with what it costs and when the parts would be here, from CrunchCo's data in SCO:
    A call is free and keeps the late truck's ETA; B buys the shortfall from the backup (CrunchCo's own purchase price, as the
    backup's price is not in the data) and takes the backup's median door-to-door time; C waits, and its cost is the expected
    loss: the supplier's late share times the store orders waiting on the part."""
    from . import suppliers, money
    sid = (l.get("objects") or [None])[0]
    found, short, pnames = suppliers.assess()
    o = next((x for x in found if x["supplierId"] == sid), None)
    if not o or not o["trucks"]:
        return None
    today, day = suppliers.asof(), suppliers._day
    hrs = lambda d: max(0.0, round((d - today).total_seconds() / 3600, 1))
    parts = [p for p in o["shortParts"] if p in short]
    carriers = [t for t in o["trucks"] if t["short"]] or o["trucks"]
    first, last = min(carriers, key=lambda t: t["eta"]), max(carriers, key=lambda t: t["eta"])
    due = today + __import__("datetime").timedelta(days=7)
    name = lambda p: pnames.get(p, p)
    if parts:
        orders = sum(short[p]["value"] for p in parts)
        A = _opt("A", "Call for a firm date", do, 1, 0, hrs(first["eta"]),
                 "Free, one phone call. If they keep the ETA, truck %s is here %s; store orders need %s by %s." % (
                     first["shipment"][:4].upper(), day(first["eta"]), " and ".join(name(p) for p in parts), day(due)))
        out = [A]
        if o["backupId"]:
            gap = {p: max(0, short[p]["need"] - short[p]["stock"]) for p in parts}
            buy = sum(money.value(p, q) for p, q in gap.items())
            days = int(round(o["backupDays"] or 0))
            here = today + __import__("datetime").timedelta(days=days)
            ok = here.date() <= due.date()
            out.append(_opt("B", "Order from %s" % o["backupName"], "Ask %s for the %s the DC is short of now, instead of waiting for the late truck." % (
                o["backupName"], " and ".join("%s %s" % ("{:,}".format(q), name(p)) for p, q in gap.items())), 0, round(buy, 2), days * 24,
                "%s to buy at CrunchCo's own purchase price (the backup's price is not in the data). Ordered today, here about %s, %s the store orders' date: %s's orders reached the dock within %d days 9 times in 10 (%d%% came after the date it had committed to)." % (
                    money.usd(buy), day(here), "before" if ok else "after", o["backupName"], days, round(100 * (o["backupShare"] or 0))), 1 if ok else 0))
        risk = (o["lateShare"] or 0) * orders
        out.append(_opt("BC"[len(out) - 1], "Wait for the late trucks", "Do nothing until the trucks arrive (the last one with the part is due %s)." % day(last["eta"]),
                        0, round(risk, 2), hrs(last["eta"]),
                        "%s expected loss. %s: %d%% of its %d deliveries came late, and %s of store orders wait on the part." % (
                            money.usd(risk), o["supplierName"], round(100 * (o["lateShare"] or 0)), o["deliveries"], money.usd(orders))))
        return out
    risk = (o["lateShare"] or 0) * o["lateValue"]
    return [_opt("A", "Call for firm dates", do, 1, 0, hrs(first["eta"]), "Free, one phone call. %s late; the first is due %s." % (_plural(len(o["trucks"]), "truck"), day(first["eta"]))),
            _opt("B", "Wait for the late trucks", "Do nothing until the trucks arrive (the last is due %s)." % day(last["eta"]), 0, round(risk, 2), hrs(last["eta"]),
                 "%s expected loss. %s: %d%% of its %d deliveries came late; %s of cargo is on these trucks." % (
                     money.usd(risk), o["supplierName"], round(100 * (o["lateShare"] or 0)), o["deliveries"], money.usd(o["lateValue"])))]


def _order(l, do):
    """A part the plan runs short of: A orders the whole gap to 31 Jan in weekly deliveries, B only what Christmas
    needs (deliveries up to 27 Dec), C waits. Costs at CrunchCo's own purchase price; C's cost is the baskets not built.
    When SCO's scenario analysis has tried the options (floorloop/sam.py), each option carries SCO's numbers and SCO's
    recommendation; until then, Floor Loop's own replay of the same plan."""
    out = _order_own(l, do)
    try:
        from . import sam
        part = (l.get("objects") or [None])[0]
        if part:
            sam.ensure(part)     # a run resolved by a Done that was undone since gets a fresh one (new snapshots to pick from)
        p = sam.result(part, wait=40) if part else None
    except Exception:
        p = None
    if not p or not p.get("options"):
        return out
    f = l.get("facts") or {}
    name, sup = f.get("name", "the part"), f.get("supplierName", "the supplier")
    n = lambda x: "{:,}".format(int(round(x or 0)))
    rec = p.get("recommended")
    for o in out:
        rule = sam.rule_for(o["optionName"])
        v = p["options"].get(rule)
        if not v:
            continue
        if rule == sam.NONE:
            o["costImpact"] = round(v.get("BasketsLostUSD") or 0, 2)
            o["supportingData"] = _cut("No order: %s %s short to 31 Jan, %s of baskets not built." % (
                n(v.get("ShortUnits")), name, money_usd(v.get("BasketsLostUSD"))), 512)
        else:
            o["costImpact"] = round(v.get("OrderUSD") or 0, 2)
            short = v.get("ShortUnits") or 0
            odds = (" (and in %d%% of 200 replays with %s's past delays)" % (round(v.get("NothingShortPct") or 0), sup)) if short < 1 else ""
            o["supportingData"] = _cut("%s%s. %s at CrunchCo's purchase price." % (
                "None short to 31 Jan" if short < 1 else "%s still short to 31 Jan" % n(short), odds, money_usd(v.get("OrderUSD"))), 512)
        if rec:
            o["recommended"] = 1 if rule == rec else 0
    return out


def money_usd(v):
    from . import money
    return money.usd(v)


def _order_own(l, do):
    from . import money
    f = l.get("facts") or {}
    name, sup, lands = f.get("name", "the part"), f.get("supplierName", "the fastest supplier"), f.get("lands")
    dl = f.get("deliveries") or []
    n = lambda x: "{:,}".format(int(x))
    unit = (float(f.get("cost") or 0) / float(f.get("qty") or 1)) if f.get("qty") else 0
    out = [_opt("A", "Order %s from %s" % (n(f.get("qty", 0)), sup.split(" ")[0] + (" " + sup.split(" ")[1] if len(sup.split(" ")) > 1 else "")),
                "%s %s from %s in %d weekly deliveries, the first due %s: the plan then has the %s it needs to 31 Jan, if they land on the dates asked." % (
                    n(f.get("qty", 0)), name, sup, len(dl), _d(dl[0][0] if dl else lands), name), 1, round(float(f.get("cost") or 0), 2),
                _hours(dl[0][0] if dl else lands), "%s at CrunchCo's own purchase price. %s" % (money.usd(f.get("cost")),
                    ("Replayed %d times with %s's own past delays: nothing short in %d%% of runs." % (f.get("runs"), sup, round(100 * f["pOk"]))) if f.get("pOk") is not None
                    else "%s's orders reached the dock within %s days 9 times in 10 (%s deliveries)." % (sup, f.get("lead"), n(f.get("leadN", 0)))))]
    xq = sum(q for d, q in dl if d <= "2026-12-27")
    if xq and xq < int(f.get("qty") or 0):
        nxt = next((d for d, q in dl if d > "2026-12-27"), None)
        out.append(_opt("B", "Order Christmas only (%s)" % n(xq), "%s %s for the deliveries up to 27 Dec; decide on January later." % (n(xq), name),
                        0, round(unit * xq, 2), _hours(lands), "Covers the December deliveries; the plan is short again from %s until another order." % _d(nxt) if nxt else "Covers the December deliveries."))
    out.append(_opt("C", "Wait", "Order nothing now.", 0, round(float(f.get("basketValue") or 0), 2), None,
                    "%s not built (%s at store prices): %s." % (n(sum((f.get("baskets") or {}).values())) + " baskets", money.usd(f.get("basketValue")),
                                                               "; ".join("%s %s" % (n(q), k) for k, q in (f.get("baskets") or {}).items()))))
    return out


def _d(s):
    import datetime as dt
    try:
        return dt.datetime.strptime(str(s)[:10], "%Y-%m-%d").strftime("%a %d %b").replace(" 0", " ")
    except Exception:
        return str(s or "")


def _hours(s):
    import datetime as dt
    try:
        from . import suppliers
        return max(0.0, round((dt.datetime.strptime(str(s)[:10], "%Y-%m-%d") - suppliers.asof()).total_seconds() / 3600, 1))
    except Exception:
        return None


def _plural(n, w):
    try:
        n = int(n)
    except (TypeError, ValueError):
        return w + "s"
    return "%s %s" % ("{:,}".format(n), w if n == 1 else w + "s")


def analyse(uid):
    """JSON for the business process: the analysis fields and the options, or {"none": reason} for an Issue no line has."""
    l = _line(uid)
    if not l:
        return json.dumps({"none": "No line on Floor Loop's list has this Issue (it may be closed already)."})
    n = len(l["issues"])
    impact = "%s at stake on this line%s." % (l.get("atStakeText") or "USD 0", "" if n == 1 else " (%d SCO Issues, one per %s)" % (n, {"store": "order", "lot": "lot"}.get(l["kind"], "object")))
    options = _options(l)       # first: an order line's options wait for SCO's scenario analysis run
    run = ""
    if l["kind"] == "order":
        try:
            from . import sam
            p = sam.result((l.get("objects") or [None])[0])
            run = (p or {}).get("run") or ""
        except Exception:
            run = ""
    return json.dumps({"line": l["key"], "title": l["title"], "urgency": TODAY.get(l.get("when"), 2), "samRun": run,
                       "rootCauseAnalysis": _cut(l.get("detail"), 512), "impactAnalysis": _cut(impact, 512),
                       "recommendation": _cut("A: " + (l.get("do") or l["title"]), 128),
                       "supportingData": _cut(json.dumps(dict({"line": l["key"], "atStake": l.get("atStake")}, **({"scenarioRun": run} if run else {"facts": l.get("facts")}))), 512),
                       "options": options})


def record(issue_id):
    """SCO's latest Floor Loop issue analysis of one Issue, as stored in SCO (SC_Core_Data_Internal.IssueAnalysis and its
    action scenarios), for the Issue record page. None if SCO never analysed it (the line's other Issues share its lead's)."""
    import floorloop.db as db
    r = db.q("SELECT TOP 1 ID, runSequence, processName, status, statusMessage, urgency, severity, rootCauseAnalysis, impactAnalysis, "
             "recommendation, actionTaken, resolution, workflowId, tSessionId FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = ? AND processName = ? "
             "ORDER BY ID DESC", issue_id, "FloorLoop Line Analysis")
    if not r:
        return None
    a = dict(r[0])
    o = iris.cls("SC.Core.Data.Internal.IssueAnalysis")._OpenId(a["ID"])
    a["scenarios"] = []
    if o is not None:
        for k in range(1, o.scenarios.Count() + 1):
            s = o.scenarios.GetAt(k)
            a["scenarios"].append({"optionNumber": s.optionNumber, "optionName": s.optionName, "description": s.description,
                                   "recommended": bool(s.recommended), "costImpact": s.costImpact if s.costImpact not in ("", None) else None,
                                   "timeImpact": s.timeImpact if s.timeImpact not in ("", None) else None, "feasibility": s.feasibility})
    sid = a.pop("tSessionId", None)
    if sid:
        a["session"] = sid
        a["visualTrace"] = "/csp/sc/EnsPortal.VisualTrace.zen?$NAMESPACE=SC&SESSIONID=%s" % sid
    a["source"] = "SC_Core_Data_Internal.IssueAnalysis (SCO issue analysis, business process FloorLoop.Interop.LineAnalysis)"
    a.pop("ID", None)
    return a
