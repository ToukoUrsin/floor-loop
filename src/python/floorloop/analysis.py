"""SCO issue analysis for one Floor Loop Issue, for the business process FloorLoop.Interop.LineAnalysis.

SCO's Run Issue Analysis job starts that process for every Floor Loop Issue (its processName). The process asks this
module what to write on the Issue's analysis: root cause, impact, recommendation and the action scenarios (options A, B
and for suppliers C) the floor picks from. Everything comes from the Issue's line on Sam's list, so the page, the phone and SCO agree.
Option A is always what the line says to do, and it is the recommended one. A cost is only given where the data has it
(the money at stake if nobody acts); an option whose cost the data doesn't have says so instead of guessing."""
import json, iris

TODAY = {"today": 3, "monday": 2}   # urgency on SCO's scale: today's calls before Monday's dock work


def _cut(s, n):
    s = " ".join((s or "").split())
    if len(s) <= n:
        return s
    cut = s[:n - 1]
    i = cut.rfind(". ")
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
    if k == "supplier":
        backup, parts = f.get("backup") or "", f.get("shortParts") or []
        out = [_opt("A", "Call for a firm date", do, 1, 0, None, "%s late; a phone call costs nothing." % _plural(f.get("lateTrucks"), "truck"))]
        if parts and backup:
            out.append(_opt("B", "Order from %s" % backup, "Ask %s for the part%s the DC is short of now, instead of waiting for the late truck."
                            % (backup, "s" if len(parts) > 1 else ""), 0, None, None,
                            "The most reliable backup not running late itself (every supplier in CrunchCo's data ships every part). Its price is not in CrunchCo's data, so this option has no cost here."))
        out.append(_opt("BC"[len(out) - 1], "Wait for the late trucks", "Do nothing until the trucks arrive.", 0, round(stake, 2), None,
                        "%s of store orders wait on these trucks." % st))
        return out
    if k == "store":
        return [_opt("A", "Offer a new date or a split", do, 1, 0, None, "One call per store."),
                _opt("B", "Say nothing", "Let the orders arrive late without telling the store.", 0, round(stake, 2), None,
                     "%s of orders will likely miss the date." % st)]
    if k == "late":
        return [_opt("A", "Pick from stock, confirm the rest", do, 1, 0, None, "Stock on hand covers %s now." % _plural(f.get("fromStock"), "order")),
                _opt("B", "Wait for new stock", "Ship the late orders when new stock arrives, in due-date order as usual.", 0, round(stake, 2), None,
                     "%s of store orders are past their date." % st)]
    if k == "lot":
        return [_opt("A", "Pull the lots, ship %s instead" % f.get("shipFrom") if f.get("shipFrom") else "Pull the short-dated lots", do, 1, 0, None,
                     "Stores need 21 days of shelf life on arrival."),
                _opt("B", "Ship them anyway", "Leave the lots on the pick face.", 0, round(stake, 2), None,
                     "Stores can refuse cases with under 21 days left: %s of stock." % st)]
    if k == "damp":
        return [_opt("A", "Keep the dock doors shut", do, 1, 0, None, "%s at 85%% RH or more." % _plural(f.get("hours"), "hour")),
                _opt("B", "Work the dock as usual", "Open doors and stage stock by them as on a dry day.", 0, round(stake, 2), None,
                     "%s of inbound stock arrives in the damp spell." % st)]
    if k == "truck":
        h = f.get("wrapHours")
        return [_opt("A", "Keep it wrapped %s" % _plural(h, "hour") if h else "Keep it wrapped", do, 1, 0, h,
                     "Margin to the dew point: %.1f\u00b0C." % float(f.get("margin") or 0)),
                _opt("B", "Unwrap at once", "Take the wrap off on arrival as usual.", 0, round(stake, 2), 0,
                     "Water forms on cold cartons: %s of stock on this truck." % st)]
    return [_opt("A", "Do what the line says", do, 1, 0)]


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
    return json.dumps({"line": l["key"], "title": l["title"], "urgency": TODAY.get(l.get("when"), 2),
                       "rootCauseAnalysis": _cut(l.get("detail"), 512), "impactAnalysis": _cut(impact, 512),
                       "recommendation": _cut("A: " + (l.get("do") or l["title"]), 128),
                       "supportingData": _cut(json.dumps({"line": l["key"], "atStake": l.get("atStake"), "facts": l.get("facts")}), 512),
                       "options": _options(l)})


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
