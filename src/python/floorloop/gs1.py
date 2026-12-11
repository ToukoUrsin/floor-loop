"""GS1 Digital Link for lot labels: https://<host>/01/<GTIN-14>/10/<lot>.
The dataset has no GTINs, so each item gets one under GS1's demo prefix 952 (reserved for examples)."""
from . import config, db

def check_digit(d13):
    s = sum(int(c) * (3 if i % 2 == 0 else 1) for i, c in enumerate(reversed(d13)))
    return str((10 - s % 10) % 10)

def gtins():
    """Stable item -> GTIN-14 map: items sorted by uid, numbered from 1."""
    ids = [r["uid"] for r in db.q("SELECT uid FROM SC_Data.Product ORDER BY uid")]
    out = {}
    for i, uid in enumerate(ids, 1):
        d13 = "0" + config.GS1_PREFIX + "%05d" % i
        out[uid] = d13 + check_digit(d13)
    return out

def item_for(gtin):
    gtin = str(gtin or "").strip()
    if not gtin.isdigit() or len(gtin) > 14:
        return None
    gtin = gtin.zfill(14)
    for k, v in gtins().items():
        if v == gtin: return k
    return None

def link(host, product, lot):
    return "%s/01/%s/10/%s" % (host.rstrip("/"), gtins()[product], lot)
