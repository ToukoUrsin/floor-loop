"""Weather feed: hourly temperature, humidity and dew point for the Harrisburg DC and for points along each
supplier's route, from Open-Meteo (no key). If the network is down, the bundled snapshot in data/weather is used,
so the app never depends on a live call. Stored in FloorLoop_Data.WeatherHour."""
import json, os, urllib.request, datetime as dt, iris
from . import config, db

HOURLY = "temperature_2m,relative_humidity_2m,dew_point_2m"
START = dt.date(2026, 11, 10)
END = dt.date(2026, 12, 24)

def points():
    loc = {r["uid"]: (float(r["latitude"]), float(r["longitude"])) for r in
           db.q("SELECT uid, latitude, longitude FROM SC_Data.Location WHERE latitude IS NOT NULL")}
    w = loc[config.WAREHOUSE]
    pts = [("WARE", w[0], w[1])]
    for s in db.q("SELECT uid, primaryLocationId FROM SC_Data.Supplier ORDER BY uid"):
        la, lo = loc[s["primaryLocationId"]]
        pts.append((s["uid"], la, lo))
        for f in (0.25, 0.5, 0.75):
            pts.append(("%s@%s" % (s["uid"], f), la + (w[0] - la) * f, lo + (w[1] - lo) * f))
    return pts

def _url(pts, start, end):
    lat = ",".join("%.4f" % p[1] for p in pts); lon = ",".join("%.4f" % p[2] for p in pts)
    return ("https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&start_date=%s&end_date=%s"
            "&hourly=%s&timezone=America%%2FNew_York" % (lat, lon, start, end, HOURLY))

def fetch_live(pts=None, start=START, end=None):
    """Open-Meteo forecast API with start/end dates: observations-based analysis for past hours, forecast ahead."""
    pts = pts or points()
    end = end or min(END, dt.date.today() + dt.timedelta(days=15))
    req = urllib.request.Request(_url(pts, start, end), headers={"User-Agent": "floor-loop/1.0"})
    data = json.loads(urllib.request.urlopen(req, timeout=45).read().decode())
    if isinstance(data, dict):
        data = [data]
    return pts, data, "open-meteo"

def bundled():
    p = os.path.join(config.DATA_DIR, "weather", "route-hourly.json")
    j = json.load(open(p))
    return [tuple(x) for x in j["points"]], j["series"], "bundled snapshot (" + j.get("fetched", "?") + ")"

def store(pts, data, source):
    n = 0
    for p, d in zip(pts, data):
        h = d["hourly"]
        db.run("DELETE FROM FloorLoop_Data.WeatherHour WHERE point = ?", p[0])
        for t, a, b, c in zip(h["time"], h["temperature_2m"], h["relative_humidity_2m"], h["dew_point_2m"]):
            if a is None or c is None:
                continue
            db.run("INSERT INTO FloorLoop_Data.WeatherHour (point, ts, tempC, rh, dewC, source) VALUES (?,?,?,?,?,?)",
                   p[0], t.replace("T", " ") + ":00", a, b, c, source)
            n += 1
    return n

def refresh(allow_live=True):
    """Returns a dict the business service puts in its message: source, points, hours stored."""
    err = None
    if allow_live:
        try:
            pts, data, src = fetch_live()
            n = store(pts, data, src)
            return {"source": src, "points": len(pts), "hours": n, "error": None}
        except Exception as e:
            err = str(e)[:200]
    pts, data, src = bundled()
    n = store(pts, data, src)
    return {"source": src, "points": len(pts), "hours": n, "error": err}

def series(point):
    """{datetime: (tempC, rh, dewC)} for one point."""
    out = {}
    for r in iris.sql.exec("SELECT ts, tempC, rh, dewC FROM FloorLoop_Data.WeatherHour WHERE point = ? ORDER BY ts", point):
        out[dt.datetime.strptime(str(r[0])[:16], "%Y-%m-%d %H:%M")] = (r[1], r[2], r[3])
    return out
