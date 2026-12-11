import iris

def _names(sql):
    s = sql.strip(); up = s.upper()
    i = up.index("SELECT") + 6; depth = 0; start = i; parts = []
    while i < len(s):
        ch = s[i]
        if ch == '(': depth += 1
        elif ch == ')': depth -= 1
        elif depth == 0 and up.startswith(" FROM ", i):
            parts.append(s[start:i]); break
        elif depth == 0 and ch == ',':
            parts.append(s[start:i]); start = i + 1
        i += 1
    out = []
    for p in parts:
        tok = p.strip().split()
        if tok and tok[0].upper() == "TOP": tok = tok[2:]
        if tok and tok[0].upper() == "DISTINCT": tok = tok[1:]
        out.append(tok[-1].split(".")[-1].strip('"'))
    return out

def _a(args):
    # Python None would arrive as an object reference; ObjectScript "" is SQL NULL
    return ["" if a is None else a for a in args]

def q(sql, *args):
    """SELECT rows as dicts keyed by each column's alias (or column name)."""
    args = _a(args)
    names = _names(sql)
    return [dict(zip(names, r)) for r in iris.sql.exec(sql, *args)]

def one(sql, *args):
    for r in iris.sql.exec(sql, *args):
        return r[0]
    return None

def run(sql, *args):
    """Executes a statement; "no rows affected" (SQLCODE 100) is not an error."""
    try:
        iris.sql.exec(sql, *_a(args))
    except Exception as e:
        if getattr(e, "sqlcode", None) != 100:
            raise
