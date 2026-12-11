import os, datetime as dt

# The organiser's reference "today" for the CrunchCo snapshot (rules thread): Friday 11 December 2026.
AS_OF = dt.datetime(2026, 12, 11, 9, 0)
SHIP_WINDOW_DAYS = 21          # a lot must expire more than 21 days after AS_OF to be shippable
WAREHOUSE = "LOC-WARE-001"

# Organiser dataset, pinned to a commit so every install loads the same rows.
DATASET_COMMIT = "90f15b90705043aab2cd79092db925acc3604a62"
DATASET_URL = "https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/%s/dataset/" % DATASET_COMMIT
DATASET_FILES = ["locations", "suppliers", "customers", "carriers", "products", "BOM", "inventoryThresholds",
                 "productInventory", "purchaseOrders", "purchaseOrderLines", "supplyShipments", "supplyShipmentLines",
                 "salesOrders", "salesOrderLines", "salesShipments", "salesShipmentLines", "demandPlan"]

def _app_dir():
    """Docker install: /home/irisowner/floorloop. IPM install: the folder FloorLoop.Setup.Install() stored in ^FloorLoop("dir")."""
    if os.environ.get("FLOORLOOP_DIR"):
        return os.environ["FLOORLOOP_DIR"]
    try:
        import iris
        d = iris.gref("^FloorLoop").get(["dir"])
        if d:
            return d
    except Exception:
        pass
    return "/home/irisowner/floorloop"

APP_DIR = _app_dir()
DATA_DIR = os.path.join(APP_DIR, "data")
CACHE_DIR = os.path.join(APP_DIR, "cache")

# GS1 Digital Link: CrunchCo items carry no GTINs in the dataset, so labels use GS1's demo company prefix 952
# (reserved for demonstrations, never a real product). GTIN-14 = indicator 0 + 952 + 0000 + 5-digit item no + check digit.
GS1_PREFIX = "9520000"

# Condensation model (cargo sweat). Sources in README: Britannia P&I cargo ventilation guide, TIS-GDV,
# UPM pallet thermal study (time constants 0.3-3 days), ASHRAE cold-weather acclimation.
CARGO_START_C = 18.0     # load leaves a heated supplier DC
TAU_H = 7.0              # outer-carton thermal time constant (0.3 d, low end of measured pallets)
INDOOR_C = 15.0          # Harrisburg DC, heated, not humidified
HOLD_MARGIN_C = 1.0      # say "hold" only when dew point beats carton temperature by 1 C or more
RH_ALARM = 80.0          # the usual "humidity is high" rule the contest describes
