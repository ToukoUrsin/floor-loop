"""Task 3, humidity alerts for the warehouse location: the Weather Feed stores the hourly forecast for the Harrisburg DC
(FloorLoop_Data.WeatherHour, point WARE). A damp spell is 3 or more hours in a row at 85% relative humidity or more in the
next 4 days. The plain rule fires on cold mornings too, so each spell also says what the same air does indoors: warmed
to the DC's 15 C, air with a dew point of 0 C is a dry 36% RH, air with a dew point of 12 C is 82%.
One row per site in FloorLoop_Data.Damp; the KPI FloorLoopDampAir raises one SCO Issue for the site while a spell
that stays damp indoors (65% RH or more at 15 C) is ahead."""
import math, datetime as dt, iris
from . import config, db, money, weather

RH_HIGH = 85.0
MIN_HOURS = 3
HORIZON_H = 96
INDOOR_DAMP = 65.0

def rh_at(temp_c, dew_c):
    """Relative humidity of air with dew point dew_c once it is at temp_c (Magnus formula)."""
    a, b = 17.62, 243.12
    return 100.0 * math.exp(a * dew_c / (b + dew_c) - a * temp_c / (b + temp_c))

def _day(d):
    return d.strftime("%a %d %b %H:%M").replace(" 0", " ")

def spells(start=None):
    start = start or dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d").replace(hour=9)
    end = start + dt.timedelta(hours=HORIZON_H)
    S = weather.series("WARE")
    run = []; out = []
    for h in sorted(t for t in S if start <= t <= end):
        T, RH, Td = S[h]
        if RH is not None and RH >= RH_HIGH:
            run.append((h, T, RH, Td))
            continue
        if len(run) >= MIN_HOURS: out.append(run)
        run = []
    if len(run) >= MIN_HOURS: out.append(run)
    res = []
    for r in out:
        dew = max(x[3] for x in r)
        res.append({"from": r[0][0], "to": r[-1][0], "hours": len(r), "maxRH": max(x[2] for x in r), "maxDew": dew,
                    "indoorRH": round(rh_at(config.INDOOR_C, dew)), "damp": rh_at(config.INDOOR_C, dew) >= INDOOR_DAMP})
    return res

def assess():
    sp = spells()
    bad = [s for s in sp if s["damp"]]
    harmless = [s for s in sp if not s["damp"]]
    site = config.WAREHOUSE
    if not bad:
        return {"site": site, "damp": False, "spells": len(sp)}
    w = max(bad, key=lambda s: s["maxDew"])
    # what arrives during the spell, and how much of it the dew-point check flags
    tr = db.q("SELECT shipment, verdict, eta FROM FloorLoop_Data.Truck WHERE eta >= ? AND eta <= ?", str(w["from"]), str(w["to"]))
    hold = [t for t in tr if t["verdict"] == "HOLD"]
    cargo = 0.0
    for t in tr:
        for r in db.q("SELECT productId, quantityShipped FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ?", t["shipment"]):
            cargo += money.value(r["productId"], r["quantityShipped"])
    title = "Damp air at the dock %s to %s: keep doors shut" % (_day(w["from"]), _day(w["to"]))
    det = ("%d hours at %d%% RH or more (up to %d%%), dew point up to %.1f°C. Warmed to the DC's %d°C that air is still %d%% RH, so it wets cold cartons and soft-packed cookies. "
           "Keep dock doors shut between trucks, don't stage cookies, candy or chocolate by the doors, and keep inbound loads wrapped: %d truck%s arrive%s in this spell (%s of stock), %d of them cold enough to sweat (the truck lines)." % (
           w["hours"], RH_HIGH, round(w["maxRH"]), w["maxDew"], config.INDOOR_C, w["indoorRH"], len(tr), "" if len(tr) == 1 else "s",
           "s" if len(tr) == 1 else "", money.usd(cargo), len(hold)))
    if harmless:
        det += " The plain 85%% rule also fires %s, but that air is cold and dry indoors (%s at %d°C): nothing to do." % (
            " and ".join("%s (%d h)" % (_day(h["from"]), h["hours"]) for h in harmless),
            " and ".join("%d%%" % h["indoorRH"] for h in harmless), config.INDOOR_C)
    return {"site": site, "damp": True, "from": str(w["from"]), "to": str(w["to"]), "hours": w["hours"], "maxRH": w["maxRH"],
            "maxDew": w["maxDew"], "indoorRH": w["indoorRH"], "trucks": len(tr), "hold": len(hold), "atStake": round(cargo, 2),
            "title": title, "detail": det, "spells": len(sp), "harmless": len(harmless)}

def refresh():
    a = assess()
    keep = {r["site"]: r for r in db.q("SELECT site, action, actionAt, actionBy, spellFrom FROM FloorLoop_Data.Damp")}
    db.run("DELETE FROM FloorLoop_Data.Damp")
    k = keep.get(a["site"]) or {}
    if k and str(k.get("spellFrom") or "")[:16] != str(a.get("from") or "")[:16]:
        k = {}   # a new spell: the old "done" does not cover it
    db.run("INSERT INTO FloorLoop_Data.Damp (site, damp, spellFrom, spellTo, hours, maxRH, maxDewC, indoorRH, trucks, holdTrucks, atStake, title, detail, action, actionAt, actionBy, computedAt) "
           "VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,CURRENT_TIMESTAMP)",
           a["site"], 1 if a["damp"] else 0, a.get("from"), a.get("to"), a.get("hours"), a.get("maxRH"), a.get("maxDew"), a.get("indoorRH"),
           a.get("trucks"), a.get("hold"), a.get("atStake"), (a.get("title") or "")[:250], (a.get("detail") or "")[:2000],
           k.get("action"), k.get("actionAt"), k.get("actionBy"))
    return {k: v for k, v in a.items() if k not in ("title", "detail")}
