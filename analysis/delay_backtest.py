# Does each supplier's past delay predict its next deliveries? The check behind the odds on a part order (FloorLoop.cover.odds
# replays an order with delays drawn from the supplier's own past deliveries).
# usage: python3 analysis/delay_backtest.py analysis/dataset analysis/delay_backtest.json
# At each as-of date (27 Nov, 1 Dec, 4 Dec, as in the store-call backtest) only the deliveries that had arrived by then are
# known. For each supply shipment due in the 7 days after that date, the model gives the chance it lands within k days of
# the requested date (k = 0, 3, 7): the share of that supplier's known deliveries that did. We compare with what happened
# (a shipment not arrived by the end of the data counts as late) and with two simpler models: "every delivery lands on the
# date asked" (what a plan that ignores delays assumes) and all suppliers pooled.
import csv, collections, json, sys
from datetime import datetime as dt, timedelta as td
D, OUT = sys.argv[1], sys.argv[2]
P = lambda s: dt.strptime(s[:10], "%Y-%m-%d") if s else None
rows = list(csv.DictReader(open(D + "/supplyShipments.csv")))
sup = {r["ID"]: r.get("Name") or r["ID"] for r in csv.DictReader(open(D + "/suppliers.csv"))}
ships = [(r["SupplierId"], P(r["RequestedDeliveryDate"]), P(r["DeliveryDate"])) for r in rows if r["RequestedDeliveryDate"]]
LAST = max(a for _, _, a in ships if a)
KS = (0, 3, 7)
out = {"asOf": [], "k": KS, "last": str(LAST.date())}
agg = {m: {k: [0.0, 0, 0.0] for k in KS} for m in ("own", "pooled", "onTime")}   # [sum Brier, n, sum predicted]
obs = {k: [0, 0] for k in KS}
by_sup = collections.defaultdict(lambda: {k: [0.0, 0, 0] for k in KS})          # predicted sum, n, happened
for T in (dt(2026, 11, 27), dt(2026, 12, 1), dt(2026, 12, 4)):
    known = collections.defaultdict(list)
    for s, q, a in ships:
        if a and a <= T:
            known[s].append((a - q).days)
    pooled = [x for v in known.values() for x in v]
    n_t = 0
    for s, q, a in ships:
        if not (T < q <= T + td(days=7)):
            continue
        for k in KS:
            if LAST < q + td(days=k):
                continue          # not knowable by the end of the data
            hit = 1 if (a and (a - q).days <= k) else 0
            own = known.get(s) or pooled
            p = {"own": sum(1 for x in own if x <= k) / len(own), "pooled": sum(1 for x in pooled if x <= k) / len(pooled), "onTime": 1.0}
            for m, v in p.items():
                agg[m][k][0] += (v - hit) ** 2; agg[m][k][1] += 1; agg[m][k][2] += v
            obs[k][0] += hit; obs[k][1] += 1
            b = by_sup[sup.get(s, s)][k]; b[0] += p["own"]; b[1] += 1; b[2] += hit
        n_t += 1
    out["asOf"].append({"date": str(T.date()), "shipments": n_t})
out["observed"] = {k: round(obs[k][0] / obs[k][1], 3) for k in KS if obs[k][1]}
out["n"] = {k: obs[k][1] for k in KS}
out["predicted"] = {m: {k: round(agg[m][k][2] / agg[m][k][1], 3) for k in KS if agg[m][k][1]} for m in agg}
out["brier"] = {m: {k: round(agg[m][k][0] / agg[m][k][1], 4) for k in KS if agg[m][k][1]} for m in agg}
out["bySupplier"] = {s: {k: {"predicted": round(v[k][0] / v[k][1], 3), "observed": round(v[k][2] / v[k][1], 3), "n": v[k][1]} for k in KS if v[k][1]} for s, v in sorted(by_sup.items())}
json.dump(out, open(OUT, "w"), indent=1)
print(json.dumps(out, indent=1))
