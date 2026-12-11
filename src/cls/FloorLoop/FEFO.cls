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
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, lotNumber, expirationDate, quantity FROM SC_Data.ProductInventory WHERE productId = ? AND siteLocationId = ? AND quantity > 0 ORDER BY expirationDate, uid", item, site)
	while rs.%Next() {
		set exp = $piece(rs.expirationDate, " "), d = $zdateh(exp, 3)
		set lot = {"uid":(rs.uid), "lot":(rs.lotNumber), "expires":(exp), "quantity":(+rs.quantity), "daysLeft":(d - today)}
		if d <= today {
			set lot.reason = "expired"  do out.skipped.%Push(lot)
		} elseif d <= (today + days) {
			set lot.reason = "expires within "_days_" days"  do out.skipped.%Push(lot)
		} elseif out.lot = "" {
			set out.lot = lot
		}
	}
	quit out
}

/// Verdict for one physical lot (what a scanned label answers): SHIP if it is the lot FEFO picks or ships later,
/// DON'T SHIP if expired or inside the window; always names the lot to take instead.
ClassMethod Verdict(lotCode As %String) As %DynamicObject
{
	&sql(SELECT uid, productId, siteLocationId, lotNumber, expirationDate, quantity INTO :uid, :item, :site, :lotno, :exp, :qty
	     FROM SC_Data.ProductInventory WHERE lotNumber = :lotCode OR uid = :lotCode)
	if SQLCODE quit {"found":false, "code":(lotCode)}
	set n = ..Next(item, site)
	set today = ##class(FloorLoop.Util).AsOfH(), d = $zdateh($piece(exp," "),3)
	set band = ##class(FloorLoop.Util).LotBand(exp, qty)
	set v = {"found":true, "lot":(lotno), "uid":(uid), "item":(item), "itemName":(n.itemName), "expires":($piece(exp," ")), "daysLeft":(d - today), "quantity":(+qty), "band":(band), "windowDays":(n.windowDays)}
	set v.ship = $select(band="Shippable":1, 1:0)
	set v.verdict = $select(v.ship:"SHIP", 1:"DON'T SHIP")
	set v.takeInstead = $select(v.ship:"", $isobject(n.lot):n.lot, 1:"")
	set v.fefoLot = n.lot
	set v.isFefoPick = $select($isobject(n.lot):(n.lot.uid=uid), 1:0)
	quit v
}

}
