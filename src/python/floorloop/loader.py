"""Loads the organiser's CrunchCo CSVs into SCO's own data model (SC_Data.*).
The CSVs are fetched at install from the organiser's repository (pinned commit), never committed here."""
import csv, os, tempfile, time, urllib.request, iris
from . import config

M = {
 "locations": ("Location", {"ID":"uid","Name":"name","Type":"type","Status":"status","Street":"street","City":"city","State":"stateProvince","Country":"country","Zip":"postalCode","Coordinates":"coordinates"}),
 "suppliers": ("Supplier", {"ID":"uid","Name":"name","Type":"type","Status":"status","PrimaryLocation":"primaryLocationId"}),
 "customers": ("Customer", {"ID":"uid","Name":"name","Type":"type","Status":"status","PrimaryLocation":"primaryLocationId"}),
 "carriers": ("Carrier", {"ID":"uid","Name":"name","Type":"type","Status":"status"}),
 "products": ("Product", {"ID":"uid","Name":"name","Type":"type","Brand":"productBrand","Category":"productCategory","Family":"productFamily"}),
 "BOM": ("BOM", {"bomid":"uid","ProductId":"productId","ItemId":"itemId","Parent Item Id":"parentItemId","Quantity":"quantity","Unit of Measure":"unitOfMeasure","Is Alternate":"isAlternate","SubstituteFor":"substituteFor"}),
 "inventoryThresholds": ("InventoryThreshold", {"id":"uid","LocationId":"siteLocationId","ProductId":"productId","UpperThreshold":"quantityUpperThreshold","LowerThreshold":"quantityLowerThreshold"}),
 "productInventory": ("ProductInventory", {"id":"uid","LocationId":"siteLocationId","ProductId":"productId","Quantity":"quantity","UoM":"quantityUom","ExpirationDate":"expirationDate"}),
 "purchaseOrders": ("PurchaseOrder", {"ID":"uid","SupplierId":"supplierId","Status":"orderStatus","PlacedDate":"orderPlacedDate","ShipTo":"shipToLocationId","OrderValue":"orderValue","ValueCurrency":"orderCurrency","RequestShipDate":"requestedShipDate","RequestedDeliveryDate":"requestedDeliveryDate","CommittedShipDate":"committedShipDate","CommittedDeliveryDate":"committedDeliveryDate"}),
 "purchaseOrderLines": ("PurchaseOrderLine", {"ID":"uid","OrderId":"purchaseOrderId","lineNumber":"lineNumber","ProductId":"productId","Quantity":"quantity","UoM":"unitOfMeasure","Status":"status","Value":"value","Currency":"valueCurrency"}),
 "supplyShipments": ("SupplyShipment", {"ID":"uid","SupplierId":"supplierId","Status":"status","CarrierID":"carrierId","OriginId":"originLocationId","DestinationId":"destinationLocationId","ShipDate":"actualShipDate","ETA":"estimatedTimeOfArrival","DeliveryDate":"actualTimeOfArrival","RequestedDeliveryDate":"requestedTimeOfArrival","CommittedDeliveryDate":"committedTimeOfArrival","TransportMode":"transportMode","LatestCoordinate":"latestCoordinate"}),
 "supplyShipmentLines": ("SupplyShipmentLine", {"ID":"uid","ShipmentId":"supplyShipmentId","lineNumber":"lineNumber","OrderLineId":"purchaseOrderLineId","OrderId":"purchaseOrderId","OrderLineNumber":"purchaseOrderLineNumber","ProductId":"productId","Quantity":"quantityShipped","UoM":"unitOfMeasure"}),
 "salesOrders": ("SalesOrder", {"ID":"uid","CustomerId":"customerId","Status":"orderStatus","PlacedDate":"orderPlacedDate","ShipTo":"shipToLocationId","OrderValue":"orderValue","ValueCurrency":"orderCurrency","RequestShipDate":"requestedShipDate","RequestedDeliveryDate":"requestedDeliveryDate","CommittedShipDate":"committedShipDate","CommittedDeliveryDate":"committedDeliveryDate"}),
 "salesOrderLines": ("SalesOrderLine", {"ID":"uid","OrderId":"salesOrderId","lineNumber":"lineNumber","ProductId":"productId","Quantity":"quantity","UoM":"unitOfMeasure","Status":"status","Value":"value","Currency":"valueCurrency"}),
 "salesShipments": ("SalesShipment", {"ID":"uid","CustomerId":"customerId","Status":"status","CarrierID":"carrierId","OriginId":"originLocationId","DestinationId":"destinationLocationId","ShipDate":"actualShipDate","ETA":"estimatedTimeOfArrival","DeliveryDate":"actualTimeOfArrival","RequestedDeliveryDate":"requestedTimeOfArrival","CommittedDeliveryDate":"committedTimeOfArrival","TransportMode":"transportMode","LatestCoordinate":"latestCoordinate"}),
 "salesShipmentLines": ("SalesShipmentLine", {"ID":"uid","ShipmentId":"salesShipmentId","lineNumber":"lineNumber","OrderLineId":"salesOrderLineId","OrderId":"salesOrderId","OrderLineNumber":"salesOrderLineNumber","ProductId":"productId","Quantity":"quantityShipped","UoM":"unitOfMeasure"}),
 "demandPlan": ("DemandPlan", {"ID":"uid","Product":"productId","Location":"locationId","StartDate":"startDate","PeriodLength":"timeFrameDays","Quantity":"quantity","QuantityUOM":"quantityUom"}),
}

def fetch(dest=None):
    if not dest:
        dest = os.path.join(config.CACHE_DIR, "dataset")
        try:
            os.makedirs(dest, exist_ok=True)
        except OSError:   # app dir not writable (e.g. an IPM install): use the temp dir
            dest = os.path.join(tempfile.gettempdir(), "floorloop-dataset")
    os.makedirs(dest, exist_ok=True)
    for f in config.DATASET_FILES:
        p = os.path.join(dest, f + ".csv")
        if os.path.exists(p) and os.path.getsize(p) > 0:
            continue
        for attempt in range(4):
            try:
                data = urllib.request.urlopen(config.DATASET_URL + f + ".csv", timeout=60).read()
                open(p, "wb").write(data)
                break
            except Exception as e:
                if attempt == 3:
                    raise RuntimeError("could not fetch %s: %s" % (f, e))
                time.sleep(3 * (attempt + 1))
    return dest

def load(src=None):
    src = src or fetch()
    for f in reversed(config.DATASET_FILES):
        try:
            iris.sql.exec('DELETE FROM SC_Data."%s"' % M[f][0])
        except Exception:
            pass   # empty table
    report = {}
    for f in config.DATASET_FILES:
        t, mp = M[f]
        rows = list(csv.reader(open(os.path.join(src, f + ".csv"), newline="", encoding="utf-8-sig")))
        hdr = rows[0]
        m = [(i, mp[h]) for i, h in enumerate(hdr) if h in mp]
        extra = ["latitude", "longitude"] if t == "Location" else (["lotNumber"] if t == "ProductInventory" else [])
        cols = [c for _, c in m] + extra
        ok = err = 0; first = None
        for r in rows[1:]:
            vals = []
            for i, c in m:
                v = r[i] if r[i] != "" else None
                if c == "isAlternate" and v is not None:
                    v = 1 if v.upper() in ("YES", "Y", "TRUE", "1") else 0
                vals.append(v)
            if t == "Location":
                try:
                    la, lo = [x.strip() for x in r[hdr.index("Coordinates")].split(",")]
                    vals += [la, lo]
                except Exception:
                    vals += [None, None]
            if t == "ProductInventory":
                vals.append(r[0][:8])     # short lot number printed on labels: first 8 chars of the lot uid
            cc = [c for c, v in zip(cols, vals) if v is not None]
            vv = [v for v in vals if v is not None]
            sql = 'INSERT INTO SC_Data."%s" (%s) VALUES (%s)' % (t, ",".join('"%s"' % c for c in cc), ",".join("?" * len(cc)))
            try:
                iris.sql.exec(sql, *vv); ok += 1
            except Exception as e:
                err += 1
                first = first or str(e)[:200]
        report[f] = {"table": t, "rows": ok, "errors": err, "firstError": first}
    return report
