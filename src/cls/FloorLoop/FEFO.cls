/// Task 2, Next-Expiring Lot: for an item, the in-stock lot that expires next, skipping expired lots and lots that
/// expire too soon to ship (within the next 3 weeks by default). Pure IRIS SQL over SCO's SC_Data.ProductInventory.
Class FloorLoop.FEFO
{

/// Returns {item, site, asOf, windowDays, shipAfter, lot:{...}|null, skipped:[{lot, expires, quantity, reason}]}
ClassMethod Next(item As %String, site As %String = "LOC-WARE-001", days As %Integer = "") As %DynamicObject
{
	set:days="" days = ##class(FloorLoop.Util).ShipWindow()
	set today = ##class(FloorLoop.Util).AsOfH()
	set limit = $zdate(today + days, 3)
	set out = {"item":(item), "itemName":(##class(FloorLoop.Util).ProductName(item)), "site":(site), "asOf":($zdate(today,3)), "windowDays":(+days), "shipAfter":(limit), "lot":null, "skipped":[]}
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, lotNumber, expirationDate, quantity, status FROM SC_Data.ProductInventory WHERE productId = ? AND siteLocationId = ? AND quantity > 0 ORDER BY expirationDate, uid", item, site)
	while rs.%Next() {
		set exp = $piece(rs.expirationDate, " "), d = $zdateh(exp, 3)
		set lot = {"uid":(rs.uid), "lot":(rs.lotNumber), "expires":(exp), "quantity":(+rs.quantity), "daysLeft":(d - today)}
		// a lot the floor put on Hold in SCO (Pull the lots) is never picked, whatever its date
		if rs.status = "Hold" {
			do lot.%Set("held", 1, "boolean")  set lot.reason = "on Hold in SCO"_$select(d<=today:" (expired)", d<=(today+days):" (inside the window)", 1:"")  do out.skipped.%Push(lot)
		} elseif d <= today {
			set lot.reason = "expired"  do out.skipped.%Push(lot)
		} elseif d <= (today + days) {
			set lot.reason = "expires in "_(d - today)_$select(d-today=1:" day", 1:" days")_": inside the "_days_"-day window (day "_days_" counts as inside)"  do out.skipped.%Push(lot)
		} elseif out.lot = "" {
			set out.lot = lot
			// a date over a year out is what SCO holds; say so rather than ship on a typo
			set:(d - today)>365 lot.note = "That date is over a year out. It is what SCO holds; check it on the carton."
		} else {
			do:'$isobject(out.%Get("then")) out.%Set("then", [])
			do out.then.%Push(lot)
		}
	}
	// when store orders this week need more than the shippable lots hold, say so and name the supplier line that covers it
	set s = ..Shortage(item)
	set:s'="" out.shortage = {}.%FromJSON(s)
	if out.lot = "" set out.message = $select(out.skipped.%Size():"No lot of "_out.itemName_" can ship: every lot in stock is expired, expires within "_days_" days or is on Hold.", 1:"No stock of "_out.itemName_" at "_site_".")
	quit out
}

/// Verdict for one physical lot (what a scanned label answers): SHIP if it is the lot FEFO picks or ships later,
/// DON'T SHIP if expired or inside the window; always names the lot to take instead.
ClassMethod Verdict(lotCode As %String, gtin As %String = "") As %DynamicObject
{
	// what the person typed or scanned (spaces, "LOT ", "#", a pasted GS1 link, a (01)..(10).. string) -> one lot code
	set r = {}.%FromJSON(..ResolveLot(lotCode))
	if r.lot = "" quit {"found":false, "code":(lotCode), "read":(r.read), "message":(r.message), "didYouMean":(r.didYouMean), "isItem":(r.%Get("isItem"))}
	set input = lotCode, lotCode = r.lot
	set:gtin="" gtin = r.gtin
	&sql(SELECT uid, productId, siteLocationId, lotNumber, expirationDate, quantity, status INTO :uid, :item, :site, :lotno, :exp, :qty, :invst
	     FROM SC_Data.ProductInventory WHERE lotNumber = :lotCode OR uid = :lotCode)
	if SQLCODE quit {"found":false, "code":(lotCode)}
	set n = ..Next(item, site)
	set today = ##class(FloorLoop.Util).AsOfH(), d = $zdateh($piece(exp," "),3)
	set band = ##class(FloorLoop.Util).LotBand(exp, qty)
	set v = {"found":true, "lot":(lotno), "uid":(uid), "item":(item), "itemName":(n.itemName), "expires":($piece(exp," ")), "daysLeft":(d - today), "quantity":(+qty), "band":(band), "windowDays":(n.windowDays)}
	set v.ship = $select(band="Shippable":1, 1:0)
	// the floor pulled it with Done on its line: SCO's inventory has it on hold
	if invst = "Hold" { do v.%Set("held", 1, "boolean")  set v.ship = 0, v.heldNote = "On Hold in SCO: the floor pulled this lot." }
	set v.verdict = $select(v.ship:"SHIP", 1:"DON'T SHIP")
	set v.takeInstead = $select(v.ship:"", $isobject(n.lot):n.lot, 1:"")
	set v.fefoLot = n.lot
	set v.isFefoPick = $select($isobject(n.lot):(n.lot.uid=uid), 1:0)
	set:r.how'="exact" v.readAs = r.read, v.how = r.how
	if gtin '= "" {
		set gi = ##class(FloorLoop.GS1).ItemFor(gtin)
		if gi = "" {
			set v.warning = ##class(FloorLoop.GS1).Why(gtin)
		} elseif gi '= item {
			set v.warning = "The label's GTIN is for "_##class(FloorLoop.Util).ProductName(gi)_", but lot "_lotno_" is "_n.itemName_". Check the carton before it ships."
		}
		// a label that doesn't match the lot (or a GTIN we can't read) is never a green light
		// (a lot its dates already stop stays DON'T SHIP: the label adds a warning, not a softer verdict)
		if (v.%Get("warning") '= "") && v.ship { set v.datesOk = 1, v.ship = 0, v.verdict = "CHECK" }
		elseif v.%Get("warning") '= "" { set v.datesOk = 0 }
	}
	quit v
}


ClassMethod Shortage(item As %String) As %String [ Language = python ]
{
import json, iris, floorloop.suppliers as S
s = S.shortages().get(item)
if not s:
    return ""
s["supplierLine"], s["supplier"] = "", ""
rs = iris.sql.exec("SELECT supplierId, supplierName, shortParts FROM FloorLoop_Data.SupplierCall WHERE callNow = 1")
for r in rs:
    if item in str(r[2] or "").split(","):
        s["supplierLine"], s["supplier"] = "C-" + r[0], r[1]
        break
return json.dumps(s)
}

ClassMethod ResolveLot(raw As %String) As %String [ Language = python ]
{
import json, floorloop.resolve as R
return json.dumps(R.lot(raw))
}

}
