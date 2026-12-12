"""Which inbound trucks will sweat at the dock.
Rule (marine cargo-care guides): cargo sweats when its surface is colder than the dew point of the air around it.
Model: the load leaves a heated supplier DC at 18 C and follows the outside air along the route with a first-order
lag (tau 7 h, outer cartons). At the Harrisburg dock the air carries the outdoor dew point (heated, unhumidified DC).
margin = dock dew point - carton temperature.  >= 1 C: HOLD (keep wrapped), 0..1 C: WATCH, < 0: OK.
This is physics with stated assumptions, not a measured wet-carton record; every line shows its margin."""
import math, datetime as dt, iris
from . import config, db, weather

def _route_point(sup, f):
    if f >= 0.875: return "WARE"
    if f < 0.125: return sup
    return "%s@%s" % (sup, min((0.25, 0.5, 0.75), key=lambda x: abs(x - f)))

def carton_temp(S, sup, ship, arr, tau=config.TAU_H):
    T = config.CARGO_START_C; k = 1 - math.exp(-1 / tau)
    n = int((arr - ship).total_seconds() // 3600); t = ship
    for i in range(n):
        p = _route_point(sup, i / max(n, 1))
        a = S[p].get(t)
        if a is not None:
            T += (a[0] - T) * k
        t += dt.timedelta(hours=1)
    return T

def wrap_hours(Tc, dew):
    """Hours indoors (15 C, tau 7 h) until the carton is 1 C above the dew point: keep it wrapped that long."""
    target = dew + 1.0
    if Tc >= target: return 0
    if config.INDOOR_C <= target: return 48
    return min(48, math.ceil(-config.TAU_H * math.log((config.INDOOR_C - target) / (config.INDOOR_C - Tc))))

def _ts(v):
    return dt.datetime.strptime(str(v)[:16], "%Y-%m-%d %H:%M") if v else None

def assess(all_shipments=False):
    """Recompute FloorLoop_Data.Truck: trucks still on the road (shipped, ETA at or after the data's "now", Fri 11 Dec 09:00).
    A Shipped truck whose ETA has passed is not on the road: the supplier line says "check receiving" for it.
    all_shipments: every shipment, for the history numbers."""
    sups = {r["uid"]: r for r in db.q("SELECT s.uid, s.name, l.city, l.stateProvince FROM SC_Data.Supplier s JOIN SC_Data.Location l ON l.uid = s.primaryLocationId")}
    S = {p[0]: weather.series(p[0]) for p in weather.points()}
    W = S["WARE"]
    where = "" if all_shipments else "WHERE status <> 'Delivered'"
    ships = db.q("SELECT uid, supplierId, status, actualShipDate, estimatedTimeOfArrival, actualTimeOfArrival FROM SC_Data.SupplyShipment " + where)
    keep = {r["shipment"]: r for r in db.q("SELECT shipment, action, actionAt, actionBy FROM FloorLoop_Data.Truck")}
    out = []
    for s in ships:
        ship = _ts(s["actualShipDate"]); arr = _ts(s["actualTimeOfArrival"]) or _ts(s["estimatedTimeOfArrival"])
        if not ship or not arr or arr not in W:
            continue
        if not all_shipments and arr < config.AS_OF:
            continue
        Ta, RH, Td = W[arr]
        Tc = carton_temp(S, s["supplierId"], ship, arr)
        m = Td - Tc
        verdict = "HOLD" if m >= config.HOLD_MARGIN_C else ("WATCH" if m >= 0 else "OK")
        sp = sups.get(s["supplierId"], {})
        out.append(dict(shipment=s["uid"], supplierId=s["supplierId"], supplierName=sp.get("name"),
                        origin="%s, %s" % (sp.get("city"), sp.get("stateProvince")), status=s["status"],
                        shipped=str(ship), eta=str(arr), cargoC=round(Tc, 2), dockC=Ta, dockDewC=Td, dockRH=RH,
                        margin=round(m, 2), verdict=verdict, rhAlarm=1 if RH > config.RH_ALARM else 0,
                        wrapHours=wrap_hours(Tc, Td) if m >= 0 else 0))
    if not all_shipments:
        db.run("DELETE FROM FloorLoop_Data.Truck")
        for o in out:
            k = keep.get(o["shipment"]) or {}
            db.run("INSERT INTO FloorLoop_Data.Truck (shipment, supplierId, supplierName, origin, status, shipped, eta, cargoC, dockC, dockDewC, dockRH, margin, verdict, rhAlarm, wrapHours, action, actionAt, actionBy, computedAt) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,CURRENT_TIMESTAMP)",
                   o["shipment"], o["supplierId"], o["supplierName"], o["origin"], o["status"], o["shipped"], o["eta"], o["cargoC"], o["dockC"], o["dockDewC"], o["dockRH"], o["margin"], o["verdict"], o["rhAlarm"], o["wrapHours"], k.get("action"), k.get("actionAt"), k.get("actionBy"))
    return out

def hours(start, end, point="WARE", tau=config.TAU_H):
    """Hour-level comparison at the dock: RH>80% alarm hours vs hours when a load that soaked in local air would sweat."""
    d = weather.series(point); T = None; prev = None
    n = rh = sw = both = sw1 = 0
    for h in sorted(d):
        Ta, RH, Td = d[h]
        if T is None: T = Ta
        else: T += (Ta - T) * (1 - math.exp(-((h - prev).total_seconds() / 3600) / tau))
        prev = h
        if not (start <= h <= end): continue
        n += 1; a = RH > config.RH_ALARM; s = Td > T
        rh += a; sw += s; both += a and s; sw1 += Td > T + 1
    return {"hours": n, "rhAlarmHours": rh, "condensationHours": sw, "rhAlarmsThatAreCondensation": both,
            "condensationHoursMargin1C": sw1, "from": str(start), "to": str(end)}
