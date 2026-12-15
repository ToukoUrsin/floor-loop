"""Reads what a person types or scans (a lot code, an item, a KPI name, a day count) the way the floor writes it.
Every function returns what it understood, or a specific reason it could not, never a silent miss."""
import re
from urllib.parse import unquote
from . import db, gs1

HEX8 = re.compile(r"^[0-9a-f]{8}$")
WORDNUM = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
           "a": 1, "an": 1}


def _gs1_parts(s):
    """(gtin, lot) from a pasted Digital Link URL, a printed element string (01)...(10)..., or a raw scanner string."""
    m = re.search(r"/01/(\d{8,14})(?:/[0-9a-z]+/[^/]+)*?/10/([^/?#\s]+)", s, re.I)
    if m:
        return m.group(1), unquote(m.group(2))
    m = re.search(r"/01/(\d{8,14})\b", s)
    if m:
        return m.group(1), ""
    m = re.search(r"\(\s*01\s*\)\s*(\d{14}).*?\(\s*10\s*\)\s*([^\s()]+)", s)
    if m:
        return m.group(1), m.group(2)
    raw = re.sub(r"^\][A-Za-z]\d", "", s.strip()).replace(" ", "")
    m = re.fullmatch(r"\x1d?01(\d{14})(?:17\d{6})?10([^\x1d]+)(?:\x1d.*)?", raw)
    if m:
        return m.group(1), m.group(2)
    return None, None


def clean_lot(raw):
    s = (raw or "").strip()
    for _ in range(2):   # a pasted link can arrive percent-encoded, even twice
        if "%" in s:
            s = unquote(s)
    gtin, lot = _gs1_parts(s)
    if lot is not None and gtin:
        s = lot
    s = s.strip().strip("\"'").lower()
    s = re.sub(r"^(lot|batch)\s*(no\.?|number|nr\.?|#)?\s*[:#.\-]?\s*", "", s)
    s = s.lstrip("#:").strip()
    if not re.fullmatch(r"[0-9a-f]{8}-[0-9a-f-]+", s):
        s = re.sub(r"[\s\-_.]", "", s)
    return s, gtin


def _lots():
    return db.q("SELECT uid, lotNumber AS lot FROM SC_Data.ProductInventory WHERE quantity > 0")


def lot(raw):
    """{"lot": lotNumber|None, "read": cleaned code, "how": exact|typo|prefix, "gtin": .., "didYouMean": [..], "message": ..}"""
    code, gtin = clean_lot(raw)
    out = {"input": raw, "read": code, "gtin": gtin, "lot": None, "how": "", "didYouMean": [], "message": ""}
    if not code:
        out["message"] = "Type the lot code: the 8 characters after LOT on the label, e.g. 1c9129bd."
        return out
    rows = _lots()
    by_lot = {r["lot"].lower(): r["lot"] for r in rows}
    by_uid = {r["uid"].lower(): r["lot"] for r in rows}
    if code in by_lot or code in by_uid:
        out["lot"], out["how"] = by_lot.get(code) or by_uid[code], "exact"
        return out
    if len(code) > 8:
        chunks = {code[i:i + 8] for i in range(0, len(code), 8)}
        if len(code) % 8 == 0 and len(chunks) == 1 and code[:8] in by_lot:   # the same code pasted several times
            out["lot"], out["how"], out["read"] = by_lot[code[:8]], "repeat", code[:8]
            return out
        if len(code) <= 36 and code[:8] in by_lot and re.fullmatch(r"[0-9a-f]{8}[\-0-9a-f]*", code):   # start of a lot's uid
            out["lot"], out["how"] = by_lot[code[:8]], "prefix"
            return out
        if len(code) > 36:
            out["read"] = code[:40]
            out["message"] = "That is %d characters; a lot code is 8 (0-9, a-f), printed after LOT on the label, e.g. 1c9129bd." % len((raw or "").strip())
            return out
    typo = code.translate(str.maketrans({"o": "0", "i": "1", "l": "1", "s": "5", "g": "9", "z": "2"}))
    if typo != code and typo in by_lot:
        out["lot"], out["how"] = by_lot[typo], "typo"
        return out
    if 4 <= len(code) < 8:
        hits = sorted(l for k, l in by_lot.items() if k.startswith(code) or k.startswith(typo))
        if len(hits) == 1:
            out["lot"], out["how"] = hits[0], "prefix"
            return out
        if hits:
            out["didYouMean"] = hits[:6]
            out["message"] = "%d lots start with %s. Type all 8 characters." % (len(hits), code)
            return out
    if len(code) == 8:
        near = sorted(l for k, l in by_lot.items() if sum(a != b for a, b in zip(k, code)) == 1
                      or any(k == code[:i] + code[i + 1] + code[i] + code[i + 2:] for i in range(7)))
        out["didYouMean"] = near[:6]
    it = item(raw) if not HEX8.match(code) and len(code) > 2 else None
    if it and it.get("item"):
        out["isItem"] = it["item"]
        out["message"] = "%s is an item, not a lot. Lot codes are the 8 characters after LOT on the label." % it["name"]
        return out
    if it and it.get("didYouMean"):
        names = [d["name"] if isinstance(d, dict) else str(d) for d in it["didYouMean"]][:6]
        out["didYouMean"] = names
        out["message"] = "%s matches %s items: %s. Tap one to get the lot to ship next." % ((raw or "").strip()[:40], len(names), ", ".join(names))
        return out
    if it and (it.get("message") or "").startswith("No item"):
        out["message"] = it["message"]
        return out
    who = party(raw)
    if who:
        out.update(who)
        return out
    if re.search(r"[g-z]", code) and not re.search(r"\d", code):
        out["message"] = ("No item or lot called %s at the Harrisburg DC. Type the lot code (the 8 characters after LOT on the label) "
                          "or an item name, e.g. candy canes." % (raw or "").strip()[:40])
        return out
    if not re.fullmatch(r"[0-9a-f]{8}", code):
        out["message"] = "%s is not a lot code. CrunchCo lot codes are 8 characters, 0-9 and a-f, printed after LOT on the label." % code[:40]
    else:
        out["message"] = "No lot %s in stock at the Harrisburg DC." % code + (" Did you mean %s?" % " or ".join(out["didYouMean"]) if out["didYouMean"] else " Check the label, or the lot may already be used up.")
    return out


def _norm(s):
    return re.sub(r"[^a-z0-9]", "", (s or "").lower().replace("&", "and"))


def party(raw):
    """A supplier or store name typed into the lot box: say what it is and which line on the list is about it."""
    q = _norm(raw)
    if len(q) < 4:
        return None
    rows = [("supplier", r["uid"], r["name"]) for r in db.q("SELECT uid, name FROM SC_Data.Supplier")]
    rows += [("store", r["uid"], r["name"]) for r in db.q("SELECT uid, name FROM SC_Data.Customer")]
    hit = next((r for r in rows if _norm(r[2]) == q), None) or next((r for r in rows if q in _norm(r[2]) and len(q) >= 6), None)
    if not hit:
        return None
    kind, uid, name = hit
    out = {"party": kind, "partyId": uid, "partyName": name}
    try:
        from . import lines as L
        key = ("C-" if kind == "supplier" else "S-") + uid
        ln = next((l for l in L.build("") if l["key"] == key), None)
    except Exception:
        ln = None
    if ln:
        out["line"] = ln["key"]
        out["message"] = "%s is a %s, not a lot. Line %s on today's list is about them: %s." % (name, kind, ln["n"], ln["title"])
    else:
        out["message"] = "%s is a %s, not a lot. Nothing on today's list is about them." % (name, kind)
    return out


STOP = {"oz", "ct", "pk", "pack", "count", "the", "of", "and", "box", "tin", "set", "kit"}
KEEP_SHORT = {"tin", "kit", "set", "box"}


def _tok(s):
    s = re.sub(r"\(.*?\)", " ", s.lower()).replace("&", " ")
    out = []
    for t in re.findall(r"[a-z]+", s):
        if len(t) > 3 and t.endswith("s") and not t.endswith("ss"):
            t = t[:-1]
        out.append(t)
    return out


def _products():
    return db.q("SELECT uid, name FROM SC_Data.Product ORDER BY uid")


def item(raw):
    """{"item": uid|None, "name": .., "how": .., "didYouMean": [{uid,name}], "message": ..}"""
    s = (raw or "").strip()
    out = {"input": raw, "item": None, "name": "", "how": "", "didYouMean": [], "message": ""}
    if not s:
        out["message"] = "Type an item: its name (e.g. candy canes) or its id (e.g. PART001)."
        return out
    prods = _products()
    byuid = {p["uid"].upper(): p for p in prods}
    digits = re.sub(r"[\s\-]", "", s)
    if re.fullmatch(r"\d{8,14}", digits):
        uid = gs1.item_for(digits.zfill(14))
        if uid:
            out.update(item=uid, name=byuid[uid]["name"], how="gtin")
        else:
            out["message"] = "No CrunchCo item has GTIN %s." % digits
        return out
    m = re.fullmatch(r"(part|prod|pt|p)\s*[#\-_]?\s*0*(\d{1,3})", s.lower())
    if m:
        uid = ("PROD" if m.group(1) == "prod" else "PART") + "%03d" % int(m.group(2))
        if uid in byuid:
            out.update(item=uid, name=byuid[uid]["name"], how="id")
        else:
            out["message"] = "No item %s. Items run PART001-PART016 and PROD001-PROD008." % uid
        return out
    if s.upper() in byuid:
        out.update(item=s.upper(), name=byuid[s.upper()]["name"], how="id")
        return out
    q = [t for t in _tok(s) if t not in STOP or t in KEEP_SHORT]
    q = [t for t in q if t not in STOP] or q
    if not q:
        out["message"] = "Type an item name, e.g. candy canes, or its id, e.g. PART001."
        return out
    scored = []
    for p in prods:
        nt = _tok(p["name"])
        hit = sum(1 for t in q if any(n.startswith(t) or (len(n) > 4 and t.startswith(n)) for n in nt))
        ini = "".join(n[0] for n in nt if n not in STOP)
        if hit == len(q):
            scored.append((len(nt) - hit, p))
        elif len(q) == 1 and 2 <= len(q[0]) <= 4 and q[0] == ini:
            scored.append((5, p))
    scored.sort(key=lambda x: (x[0], x[1]["uid"]))
    if scored:
        # one stock item (PART) matching wins over the gift baskets (PROD) built from it; two stock items is a question
        parts = [p for sc, p in scored if p["uid"].startswith("PART")]
        best = parts if parts else [p for sc, p in scored if sc == scored[0][0]]
        if len(best) == 1:
            p = best[0]
            out.update(item=p["uid"], name=p["name"], how="name")
            if len(scored) > 1:
                out["alsoMatched"] = [{"uid": x["uid"], "name": x["name"]} for sc, x in scored if x["uid"] != p["uid"]][:5]
            return out
        out["didYouMean"] = [{"uid": p["uid"], "name": p["name"]} for p in best][:6]
        out["message"] = "%s matches %d items: %s." % (s, len(out["didYouMean"]), "; ".join(d["name"] for d in out["didYouMean"]))
        return out
    # a typo ("truffels", "candy cains"): every typed word close to a word of one name
    import difflib
    near = []
    for p in prods:
        nt = [n for n in _tok(p["name"]) if n not in STOP]
        r = [max((difflib.SequenceMatcher(None, t, n).ratio() for n in nt), default=0) for t in q]
        if r and min(r) >= 0.75:
            near.append((-sum(r), not p["uid"].startswith("PART"), p))
    near.sort(key=lambda x: (x[0], x[1], x[2]["uid"]))
    if near:
        out["didYouMean"] = [{"uid": p["uid"], "name": p["name"]} for _, _, p in near][:3]
        out["message"] = "No item called %s. Did you mean %s?" % (s[:40], " or ".join(d["name"] for d in out["didYouMean"]))
        return out
    stock = [p for p in prods if p["uid"].startswith("PART")]
    out["message"] = "CrunchCo's Harrisburg DC doesn't stock anything called %s. It stocks %d items, e.g. %s." % (
        s[:40], len(stock), ", ".join(p["name"] for p in stock[:3]))
    return out


def days(raw):
    """Whole days from '21', '21d', '3 weeks', 'three weeks'. (value, None) or (None, message)."""
    s = (raw or "").strip().lower()
    if s == "":
        return None, None
    m = re.fullmatch(r"(\d{1,3}|%s)\s*(d|day|days|w|wk|wks|week|weeks)?" % "|".join(WORDNUM), s)
    if not m and re.fullmatch(r"\d+\s*(d|days?)?", s):
        return None, "days is too large: at most 999 days (got %s)" % s[:30]
    if not m:
        return None, "days must be a number of days, e.g. 21 or 3 weeks; got %s" % s[:30]
    n = int(m.group(1)) if m.group(1).isdigit() else WORDNUM[m.group(1)]
    if m.group(2) and m.group(2).startswith("w"):
        n *= 7
    if n > 365:
        return None, "days must be 365 or fewer; got %d" % n
    return n, None


KPIS = {
    "FloorLoopPartsToOrder": ("Parts the plan runs short of (order before the last day an order can land)", "parts part order orders short shortage shortfall reorder buy plan"),
    "FloorLoopSuppliersToCall": ("Suppliers to call (a late truck with a part the DC is short of, or two or more late trucks)", "suppliers supplier call calls vendor vendors chase"),
    "FloorLoopDampAir": ("Damp air ahead at the DC (hours of outdoor RH 85% or more)", "damp air humidity humid weather fog dock doors spell"),
    "FloorLoopTrucksToHold": ("Trucks to keep wrapped (water will form on the cartons)", "trucks hold wrap wrapped keep condensation sweat sweating water"),
    "FloorLoopLotsToPull": ("Lots to pull (expired or expiring within 21 days)", "lots lot pull pulled expiring expired"),
    "FloorLoopPromisesAtRisk": ("Store orders likely late (stores to call)", "promises promise risk stores store call calls orders at"),
    "FloorLoopSupplierOnTime": ("Share of deliveries on time, by supplier (task 1: on-time delivery KPI)", "supplier suppliers on time ontime otd punctual punctuality performance vendor vendors delivery deliveries"),
    "FloorLoopSupplierLate": ("Share of deliveries late, by supplier", "supplier suppliers late lateness delay delayed vendor vendors"),
    "FloorLoopRHAlarmTrucks": ("Trucks a plain RH above 80% rule would flag", "rh humidity alarm alarms 80 relative trucks"),
    "FloorLoopExpiringPct": ("Share of stock expiring within 21 days, by item", "expiring percent pct share stock"),
    "FloorLoopLateOrders": ("Store orders already late", "late orders overdue"),
    "FloorLoopLateToShip": ("Late store orders to ship now, or deliveries to confirm with the carrier", "late ship first confirm delivery deliveries carrier arrival"),
    "FloorLoopRevenue": ("Value of store orders, by basket", "revenue sales value orders basket"),
}


def kpi(raw):
    s = (raw or "").strip()
    known = [{"name": k, "means": v[0]} for k, v in KPIS.items()]
    low = {k.lower(): k for k in KPIS}
    flat = re.sub(r"[^a-z0-9]", "", s.lower())
    for cand in (flat, "floorloop" + flat):
        if cand in low:
            return {"name": low[cand], "how": "exact", "known": known}
    q = [t for t in _tok(s) + re.findall(r"\d+", s) if t not in ("floor", "loop", "kpi", "the", "to", "of", "number", "count", "many", "how")]
    best, bestsc = None, 0
    for k, (_, words) in KPIS.items():
        camel = [t.lower() for t in re.findall(r"[A-Z][a-z]*|\d+", k)[2:]]
        vocab = set(_tok(" ".join(camel) + " " + words)) | set(re.findall(r"\d+", words))
        sc = sum(1 for t in q if t in vocab) / max(1, len(q)) + 0.01 * sum(1 for t in q if t in camel)
        if sc > bestsc:
            best, bestsc = k, sc
    if best and bestsc >= 0.6:
        return {"name": best, "how": "words", "known": known}
    return {"name": None, "known": known,
            "message": "No KPI called %s. Floor Loop's KPIs: %s." % (s[:40] or "(empty)", ", ".join(KPIS))}
