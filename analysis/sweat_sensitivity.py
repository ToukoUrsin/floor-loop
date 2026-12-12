"""How much the truck call depends on the model's assumptions: re-runs the carton model on the same in-transit trucks
with other time constants and other starting temperatures, and counts how many of the 7 trucks still sweat and how many of
the trucks the humidity alarm flags would turn wet.  Run inside the IRIS container (embedded Python, namespace SC):
    docker compose exec iris bash -c 'IRISNAMESPACE=SC /usr/irissys/bin/irispython /home/irisowner/floorloop/analysis/sweat_sensitivity.py'
"""
import json, sys, datetime as dt
sys.path.insert(0, "/usr/irissys/mgr/python")
from floorloop import config, db, weather, sweat

def run():
    S = {p[0]: weather.series(p[0]) for p in weather.points()}
    W = S["WARE"]
    ships = db.q("SELECT uid, supplierId, actualShipDate, estimatedTimeOfArrival, actualTimeOfArrival FROM SC_Data.SupplyShipment WHERE status <> 'Delivered'")
    rows = []
    for s in ships:
        ship = sweat._ts(s["actualShipDate"]); arr = sweat._ts(s["actualTimeOfArrival"]) or sweat._ts(s["estimatedTimeOfArrival"])
        if ship and arr and arr in W and arr >= config.AS_OF:   # on the road: the same trucks the app checks
            rows.append((s["uid"], s["supplierId"], ship, arr) + tuple(W[arr]))
    def holds(tau, start, margin=config.HOLD_MARGIN_C):
        old = config.CARGO_START_C; config.CARGO_START_C = start
        try:
            return {u for (u, sup, ship, arr, Ta, RH, Td) in rows if Td - sweat.carton_temp(S, sup, ship, arr, tau=tau) >= margin}
        finally:
            config.CARGO_START_C = old
    base = holds(config.TAU_H, config.CARGO_START_C)
    alarm = {u for (u, sup, ship, arr, Ta, RH, Td) in rows if RH > config.RH_ALARM}
    out = {"trucks": len(rows), "base": {"tau_h": config.TAU_H, "start_c": config.CARGO_START_C, "hold": len(base)},
           "rhAlarm": len(alarm), "alarmDryBase": len(alarm - base), "runs": []}
    for tau in (3.5, 5, 7, 10, 14, 24):
        for start in (12.0, 15.0, 18.0, 21.0):
            h = holds(tau, start)
            out["runs"].append({"tau_h": tau, "start_c": start, "hold": len(h), "ofTheSeven": len(h & base),
                                "newOnes": len(h - base), "alarmDryNowWet": len((alarm - base) & h)})
    # the dock's air: dew point 1 C lower or higher than outdoors (doors, people, a heater)
    for dd in (-1.0, 1.0):
        h = {u for (u, sup, ship, arr, Ta, RH, Td) in rows if Td + dd - sweat.carton_temp(S, sup, ship, arr) >= config.HOLD_MARGIN_C}
        out["runs"].append({"dockDewShift_c": dd, "hold": len(h), "ofTheSeven": len(h & base), "newOnes": len(h - base), "alarmDryNowWet": len((alarm - base) & h)})
    # the arrival hour: every ETA in the data is 09:00, so move it 3 h either way and 6 h later
    for sh in (-3, 3, 6):
        h = set()
        for (u, sup, ship, arr, Ta, RH, Td) in rows:
            a2 = arr + dt.timedelta(hours=sh)
            if a2 not in W: continue
            if W[a2][2] - sweat.carton_temp(S, sup, ship, a2) >= config.HOLD_MARGIN_C: h.add(u)
        out["runs"].append({"arrivalShift_h": sh, "hold": len(h), "ofTheSeven": len(h & base), "newOnes": len(h - base), "alarmDryNowWet": len((alarm - base) & h)})
    for m in (0.0, 0.5, 1.5):
        h = holds(config.TAU_H, config.CARGO_START_C, m)
        out["runs"].append({"tau_h": config.TAU_H, "start_c": config.CARGO_START_C, "margin_c": m, "hold": len(h),
                            "ofTheSeven": len(h & base), "newOnes": len(h - base), "alarmDryNowWet": len((alarm - base) & h)})
    return out

if __name__ == "__main__":
    print(json.dumps(run()))
