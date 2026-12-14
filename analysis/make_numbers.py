"""Write numbers.json (every number the README, the app and the film quote) and web/snapshot.json (what the app shows
while a stopped server wakes up), from a running Floor Loop and analysis/promise_backtest.json.
usage: python3 analysis/make_numbers.py http://localhost:52773"""
import json, os, sys, time, urllib.request

BASE = sys.argv[1].rstrip("/") if len(sys.argv) > 1 else "http://localhost:52773"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
get = lambda p: json.load(urllib.request.urlopen(BASE + "/api/floorloop" + p, timeout=60))
pct = lambda x: round(100 * x, 1)

st = get("/stats")
dash = get("/dashboard")
for _ in range(60):  # the tiles while the cube rebuilds are the last ones: wait for the fresh values
    if not dash.get("building"):
        break
    time.sleep(2); dash = get("/dashboard")
dash.pop("building", None)
lines = get("/lines")["lines"]
bt = json.load(open(os.path.join(ROOT, "analysis", "promise_backtest.json")))
pt, ci = bt["point"], bt["ci95"]
dbt = json.load(open(os.path.join(ROOT, "analysis", "delay_backtest.json")))

def k1(name):
    return dash[name]["values"][0]["value"]

numbers = {
    "asOf": st["asOf"] + " 09:00",
    "sweat": {"inTransit": st["trucksInTransit"], "hold": st["trucksHold"], "watch": st["trucksWatch"], "rhRule": st["trucksRH80"],
              "marginMin": round(st["holdMarginMin"], 1), "marginMax": round(st["holdMarginMax"], 1),
              "weatherHours": st["weatherHours"], "weatherPoints": st["weatherPoints"],
              "holdWithAlarm": len([t for t in st["trucks"] if t["v"] == "HOLD" and t["rh"]]),
              "alarmOnly": len([t for t in st["trucks"] if t["v"] != "HOLD" and t["rh"]])},
    "lots": {"inStock": st["lotsInStock"], "dontShip": k1("FloorLoopLotsToPull"),
             "items": len([l for l in lines if l["kind"] == "lot"])},
    "promise": {"due7d": st["ordersDue7d"], "atRisk": st["ordersAtRisk"], "stores": len([l for l in lines if l["kind"] == "store"]),
                "cases": bt["n"], "missedShare": pct(bt["base_miss_rate"]), "callShare": 20,
                "with": {"hit": pct(pt["floorloop"]["miss_prec_top20pct"]), "ci": [pct(x) for x in ci["floorloop|miss_prec_top20pct"]],
                         "auc": round(pt["floorloop"]["auc"], 3), "aucCi": [round(x, 3) for x in ci["floorloop|auc"]],
                         "rule": "fewest days left to the committed delivery date, orders with simulated odds of 90% or more left out, ties by the odds"},
                "without": {"hit": pct(pt["days_left"]["miss_prec_top20pct"]), "ci": [pct(x) for x in ci["days_left|miss_prec_top20pct"]],
                            "auc": round(pt["days_left"]["auc"], 3), "aucCi": [round(x, 3) for x in ci["days_left|auc"]],
                            "rule": "fewest days left to the committed delivery date (ties in random order)"},
                "oddsAlone": {"hit": pct(pt["odds"]["miss_prec_top20pct"]), "ci": [pct(x) for x in ci["odds|miss_prec_top20pct"]],
                              "auc": round(pt["odds"]["auc"], 3)},
                "overdue": {"hit": pct(pt["rule_overdue"]["miss_prec_top20pct"])},
                "unshipped": {"hit": pct(pt["rule_unshipped"]["miss_prec_top20pct"])},
                "gain": {"points": round(pct(pt["floorloop"]["miss_prec_top20pct"]) - pct(pt["days_left"]["miss_prec_top20pct"]), 1),
                         "ci": [pct(x) for x in ci["diff_floorloop_minus_days_left|miss_prec_top20pct"]],
                         "auc": round(pt["floorloop"]["auc"] - pt["days_left"]["auc"], 3),
                         "aucCi": [round(x, 3) for x in ci["diff_floorloop_minus_days_left|auc"]]},
                "perAsOf": {a: {"floorloop": pct(v["floorloop"]["miss_prec_top20pct"]), "daysLeft": pct(v["days_left"]["miss_prec_top20pct"]),
                                "aucFloorloop": round(v["floorloop"]["auc"], 3), "aucDaysLeft": round(v["days_left"]["auc"], 3)}
                            for a, v in bt.get("per_asof_point", {}).items()}},
    "suppliers": {"withLateDeliveries": st["suppliersLate"], "toCall": st["suppliersToCall"], "lateTrucksAhead": st["lateTrucks"],
                  "lateShare": {x["label"]: x["value"] for x in dash["FloorLoopSupplierLate"]["values"]},
                  "pooledLate": round(100 * sum(x["details"]["rawValue"] for x in dash["FloorLoopSupplierLate"]["values"]) /
                                      sum(x["details"]["baseValue"] for x in dash["FloorLoopSupplierLate"]["values"])),
                  "lines": [{"title": l["title"], "atStake": l["atStake"]} for l in lines if l["kind"] == "supplier"]},
    "damp": dict(st["dampSpell"] or {}, weatherSource=st["weatherSource"],
                 lines=[{"title": l["title"], "atStake": l["atStake"]} for l in lines if l["kind"] == "damp"]),
    "atStake": {k: round(sum(l["atStake"] or 0 for l in lines if l["kind"] == k)) for k in ("order", "supplier", "store", "lot", "damp", "truck")},
    "kpis": {k: v["values"] for k, v in dash.items() if isinstance(v, dict) and "values" in v},
    "issuesOpen": st["openIssues"],
    "delayBacktest": {"shipments": dbt["n"]["0"], "predictedOnTime": pct(dbt["predicted"]["own"]["0"]), "observedOnTime": pct(dbt["observed"]["0"]),
                      "brierOwn": dbt["brier"]["own"]["0"], "brierPooled": dbt["brier"]["pooled"]["0"], "brierOnTime": dbt["brier"]["onTime"]["0"],
                      "within3Predicted": pct(dbt["predicted"]["own"]["3"]), "within3Observed": pct(dbt["observed"]["3"]),
                      "harvestHollow": dbt["bySupplier"].get("Harvest Hollow Nut Co.", {}).get("0")},
    "listLines": len(lines),
}
# the first screen's line: the first part the plan runs short of (FloorLoop.cover), with the numbers the film says
ol = [l for l in lines if l["kind"] == "order"]
keep = ("name", "stop", "orderBy", "lands", "need", "onHand", "usable", "expired", "inWindow", "trucks", "onPO", "naiveShort", "lost", "qty", "cost",
        "basketValue", "baskets", "supplierName", "lead", "leadN", "xmasQty", "life", "runs", "pOk", "expShortWithOrder")
numbers["parts"] = [dict({k: l["facts"].get(k) for k in keep}, key=l["key"], title=l["title"],
                         deliveries=l["facts"].get("deliveries"), lostAfterOrder=l["facts"].get("lostAfter")) for l in ol]
if ol:
    f0 = ol[0]["facts"]
    numbers["flagship"] = {"key": ol[0]["key"], "n": ol[0]["n"], "title": ol[0]["title"], "part": f0.get("name"),
                           "need": f0["need"], "onHand": f0["onHand"], "canShip": f0["usable"], "expired": f0["expired"], "inWindow": f0["inWindow"],
                           "onTrucks": f0["trucks"], "onOrder": f0["onPO"], "short": f0["lost"], "stop": f0["stop"], "orderBy": f0["orderBy"],
                           "orderQty": f0["qty"], "orderUSD": round(f0["cost"]), "weeklyDeliveries": len(f0.get("deliveries") or []),
                           "firstDelivery": (f0.get("deliveries") or [[None]])[0][0], "supplier": f0["supplierName"], "leadDaysP90": f0["lead"],
                           "leadDeliveries": f0["leadN"], "delayRuns": f0.get("runs"), "pNothingShortWithDelays": f0.get("pOk"),
                           "avgShortWithDelays": f0.get("expShortWithOrder"), "basketsNotBuilt": sum((f0.get("baskets") or {}).values()), "baskets": f0.get("baskets"),
                           "basketsUSD": round(f0["basketValue"]), "christmasOnlyQty": f0.get("xmasQty"),
                           "options": [{"n": o["n"], "name": o["name"], "cost": round(o["cost"], 2), "usd": round(o["cost"])}
                                       for o in ((ol[0].get("analysis") or {}).get("options") or [])]}
# SCO's scenario analysis of each part to order: one run per part, one snapshot per option (facts.sam on the order lines)
numbers["scenario"] = {}
for l in lines:
    s = (l.get("facts") or {}).get("sam") if l["kind"] == "order" else None
    if s and s.get("options"):
        numbers["scenario"][l["facts"]["name"]] = {
            "key": l["key"], "recommended": s.get("recommended"), "status": s.get("status"),
            "options": {k: {"shortUnits": int(v["ShortUnits"]), "basketsLostUSD": round(v["BasketsLostUSD"]), "orderUSD": round(v["OrderUSD"]),
                            "nothingShortPct": round(v["NothingShortPct"])} for k, v in s["options"].items()}}
# the supplier line with an order to the backup (the first screen before 13 Dec)
import re
fl = next((l for l in lines if l["kind"] == "supplier" and any(o["name"].startswith("Order from") for o in ((l.get("analysis") or {}).get("options") or []))), None)
if fl:
    m = re.search(r"has (\d+) that can ship and store orders need (\d+) by ([^(]+?) \((\d+) orders, USD ([\d,]+)\); (\d+) are on", fl["detail"])
    opts = fl["analysis"]["options"]
    ob = next(o for o in opts if o["name"].startswith("Order from"))
    q = re.search(r"for the (\d+) ", ob["description"])
    numbers["supplierLine"] = {"key": fl["key"], "n": fl["n"], "title": fl["title"], "atStake": round(fl["atStake"], 2),
                           "canShip": int(m.group(1)) if m else None, "need": int(m.group(2)) if m else None, "by": m.group(3) if m else None,
                           "orders": int(m.group(4)) if m else None, "ordersUSD": int(m.group(5).replace(",", "")) if m else None,
                           "onTruck": int(m.group(6)) if m else None, "backupQty": int(q.group(1)) if q else None,
                           "options": [{"n": o["n"], "name": o["name"], "cost": round(o["cost"], 2), "usd": round(o["cost"])} for o in opts]}
late = next((l for l in lines if l["kind"] == "late"), None)
if late:
    f = late["facts"]
    numbers["lateOrders"] = {"pastDate": f["orders"], "shipFromStockToday": f["fromStock"], "confirmDelivery": f["confirm"],
                             "onTheRoad": f["onRoad"], "atStakeUSD": round(late["atStake"], 2)}
# the lot the film and the README check: a Peppermint Bark lot inside the 21-day window, and the lot to ship instead
lx = get("/lot/b271d9a8")
numbers["lotExample"] = {"lot": lx.get("lot"), "item": lx.get("itemName"), "expires": lx.get("expires"), "daysLeft": lx.get("daysLeft"),
                         "verdict": lx.get("verdict"), "takeInstead": (lx.get("takeInstead") or {}).get("lot"),
                         "takeInsteadExpires": (lx.get("takeInstead") or {}).get("expires")}
for p in (os.path.join(ROOT, "numbers.json"), os.path.join(ROOT, "web", "numbers.json")):
    json.dump(numbers, open(p, "w"), indent=2)

# the phone links in the snapshot point at whichever server shows it, not at the one it was made from
for l in lines:
    if l.get("url"): l["url"] = l["url"].split("/floorloop/", 1)[-1]
snap = {"at": numbers["asOf"], "dashboard": dash, "lines": lines, "weather": get("/weather"), "trucks": st["trucks"], "lots": {}}
for code in st["lotCodes"]:
    snap["lots"][code] = get("/lot/" + code)
json.dump(snap, open(os.path.join(ROOT, "web", "snapshot.json"), "w"), separators=(",", ":"))
print(json.dumps({k: numbers[k] for k in ("sweat", "lots", "listLines", "suppliers", "damp", "atStake")}))
if any(l.get("done") for l in lines): print("WARNING: some lines are done; POST /reset first so the snapshot shows the full list")
print("promise", numbers["promise"]["with"], numbers["promise"]["without"], numbers["promise"]["gain"])
