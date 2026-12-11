"""Prices from CrunchCo's own orders: what a part costs (purchase order lines) and what a basket sells for (store order lines).
Every line on the list carries the money at stake, computed with these."""
from . import db

_cache = {}

def unit_cost():
    """USD per unit of each part: sum of purchase order line values / sum of quantities."""
    if "cost" not in _cache:
        _cache["cost"] = {r["p"]: float(r["v"]) / float(r["q"]) for r in
                          db.q("SELECT productId AS p, SUM(value) AS v, SUM(quantity) AS q FROM SC_Data.PurchaseOrderLine GROUP BY productId") if r["q"]}
    return _cache["cost"]

def unit_price():
    """USD per unit of each basket: sum of store order line values / sum of quantities."""
    if "price" not in _cache:
        _cache["price"] = {r["p"]: float(r["v"]) / float(r["q"]) for r in
                           db.q("SELECT productId AS p, SUM(value) AS v, SUM(quantity) AS q FROM SC_Data.SalesOrderLine GROUP BY productId") if r["q"]}
    return _cache["price"]

def value(product, qty):
    c = unit_cost().get(product) or unit_price().get(product) or 0.0
    return c * float(qty or 0)

def usd(v):
    return "USD {:,}".format(int(float(v or 0) + 0.5))   # half up, like IRIS ROUND() in the BI pivots
