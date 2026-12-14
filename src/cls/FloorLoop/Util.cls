/// Small helpers used by the Floor Loop cubes (sourceExpression) and the REST API.
Class FloorLoop.Util
{

/// The organiser's "today" for the CrunchCo snapshot: 11 Dec 2026 (override with ^FloorLoop("asof")="YYYY-MM-DD").
ClassMethod AsOf() As %String
{
	quit $get(^FloorLoop("asof"), "2026-12-11")
}

ClassMethod AsOfH() As %Integer
{
	quit $zdateh(..AsOf(), 3)
}

/// Lots must expire more than this many days after today to ship (organiser: "within the next 3 weeks" is too soon).
ClassMethod ShipWindow() As %Integer
{
	quit $get(^FloorLoop("shipWindowDays"), 21)
}

ClassMethod Delivered(actual As %String) As %String
{
	quit $select(actual="":"No", 1:"Yes")
}

/// Arrived on or before the committed date (same calendar day counts as on time).
ClassMethod OnTime(committed As %String, actual As %String) As %String
{
	if actual="" quit "In transit"
	if committed="" quit "No commitment"
	quit $select($piece(actual," ")]$piece(committed," "):"Late", 1:"On time")
}

ClassMethod DaysLate(committed As %String, actual As %String) As %Double
{
	if (actual="")||(committed="") quit ""
	quit $zdateh($piece(actual," "),3) - $zdateh($piece(committed," "),3)
}

ClassMethod SupplierName(id As %String) As %String
{
	&sql(SELECT name INTO :n FROM SC_Data.Supplier WHERE uid = :id)
	quit $select(SQLCODE=0:n, 1:id)
}

ClassMethod CustomerName(id As %String) As %String
{
	&sql(SELECT name INTO :n FROM SC_Data.Customer WHERE uid = :id)
	quit $select(SQLCODE=0:n, 1:id)
}

ClassMethod ProductName(id As %String) As %String
{
	&sql(SELECT name INTO :n FROM SC_Data.Product WHERE uid = :id)
	quit $select(SQLCODE=0:n, 1:id)
}

/// Condensation verdict of an inbound truck: HOLD / WATCH / OK, "Done" once the floor confirmed it, "None" if not inbound.
ClassMethod TruckVerdict(uid As %String) As %String
{
	&sql(SELECT verdict, action INTO :v, :a FROM FloorLoop_Data.Truck WHERE shipment = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if SQLCODE quit "None"
	if a'="" quit "Done"
	quit v
}

/// The dew-point check's own answer for a truck (HOLD or OK), whether or not the floor has acted on it: the evidence the BI pivot compares.
ClassMethod TruckCheck(uid As %String) As %String
{
	&sql(SELECT verdict INTO :v FROM FloorLoop_Data.Truck WHERE shipment = :uid)
	if SQLCODE quit "None"
	quit v
}

/// What the plain "RH above 80%" rule says for the same truck at its dock hour.
ClassMethod TruckRH(uid As %String) As %String
{
	&sql(SELECT rhAlarm INTO :r FROM FloorLoop_Data.Truck WHERE shipment = :uid)
	if SQLCODE quit "None"
	quit $select(r:"Yes", 1:"No")
}

/// Expiry band of a lot against today and the 3-week ship window.
ClassMethod LotBand(expiry As %String, qty As %Double) As %String
{
	if +qty<=0 quit "Empty"
	if expiry="" quit "No expiry"
	set d = $zdateh($piece(expiry," "),3), t = ..AsOfH()
	if d<=t quit "Expired"
	if d<=(t+..ShipWindow()) quit "Within 3 weeks"
	quit "Shippable"
}

ClassMethod LotShippable(expiry As %String, qty As %Double) As %String
{
	set b = ..LotBand(expiry, qty)
	quit $select(b="Shippable":"Yes", b="Empty":"Empty", 1:"No")
}

/// Pull = stock that must not leave the building and has not been pulled yet.
ClassMethod LotPull(uid As %String, expiry As %String, qty As %Double) As %String
{
	set b = ..LotBand(expiry, qty)
	if (b'="Expired")&&(b'="Within 3 weeks") quit "No"
	&sql(SELECT action INTO :a FROM FloorLoop_Data.LotAction WHERE lot = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if (SQLCODE=0)&&(a'="") quit "Pulled"
	quit "Pull"
}

/// Promise state of a store order: At risk (on the call list: fewest days left, ties by lowest odds), Likely, Called (floor confirmed), Not due (outside the next 7 days).
ClassMethod PromiseState(uid As %String) As %String
{
	&sql(SELECT callNow, action INTO :c, :a FROM FloorLoop_Data.Promise WHERE salesOrder = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if SQLCODE quit "Not due"
	if a'="" quit "Called"
	quit $select(c:"At risk", 1:"Likely")
}

/// Supplier call state: Call (late trucks worth a call), Called (floor confirmed), Watch (late trucks, not urgent), No.
ClassMethod SupplierCall(uid As %String) As %String
{
	&sql(SELECT callNow, action INTO :c, :a FROM FloorLoop_Data.SupplierCall WHERE supplierId = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if SQLCODE quit "No"
	if a'="" quit "Called"
	quit $select(c:"Call", 1:"Watch")
}

/// Part order state: Order (the plan runs short of it), Ordered (the floor picked an option), No.
ClassMethod PartOrder(uid As %String) As %String
{
	&sql(SELECT orderNow, action INTO :c, :a FROM FloorLoop_Data.PartOrder WHERE part = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if SQLCODE quit "No"
	if a'="" quit "Ordered"
	quit $select(c:"Order", 1:"No")
}

ClassMethod PartOrderValue(uid As %String, field As %String) As %Double
{
	&sql(SELECT lost, basketValue INTO :n, :v FROM FloorLoop_Data.PartOrder WHERE part = :uid)
	if SQLCODE quit 0
	quit $select(field="lost":+n, 1:+v)
}

ClassMethod SupplierCallValue(uid As %String, field As %String) As %Double
{
	&sql(SELECT lateTrucks, atStake INTO :n, :v FROM FloorLoop_Data.SupplierCall WHERE supplierId = :uid)
	if SQLCODE quit 0
	quit $select(field="lateTrucks":+n, 1:+v)
}

/// Damp state of a site: Damp (a spell that stays damp indoors is ahead), Handled (floor confirmed), Dry, None (not a warehouse we watch).
ClassMethod SiteDamp(uid As %String) As %String
{
	&sql(SELECT damp, action INTO :d, :a FROM FloorLoop_Data.Damp WHERE site = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if SQLCODE quit "None"
	if 'd quit "Dry"
	quit $select(a'="":"Handled", 1:"Damp")
}

ClassMethod SiteLate(uid As %String) As %String
{
	&sql(SELECT ship, action INTO :s, :a FROM FloorLoop_Data.LateShip WHERE site = :uid)
	if SQLCODE=0 { set:($get(a)'="")&&..Pending(uid) a = "" }
	if SQLCODE quit "None"
	if 's quit "Nothing to ship"
	quit $select(a'="":"Handled", 1:"Ship")
}

ClassMethod SiteDampHours(uid As %String) As %Integer
{
	&sql(SELECT hours INTO :h FROM FloorLoop_Data.Damp WHERE site = :uid)
	quit $select(SQLCODE:0, 1:+h)
}

/// Late = committed delivery date already passed today and the order is not closed (CLOSED = delivered).
ClassMethod LateOrder(committedDelivery As %String, status As %String) As %String
{
	if committedDelivery="" quit "No commitment"
	if $zconvert(status,"U")="CLOSED" quit "Delivered"
	quit $select($zdateh($piece(committedDelivery," "),3)<..AsOfH():"Late", 1:"On track")
}


/// A Floor Loop Issue on this object is still open or waits in SCO's issue workflow (the floor's pick is on its way
/// through completeissueworkflow, or an Undo just reopened it): the cubes keep the object listed until SCO has closed the
/// Issue, so a KPI rerun meanwhile never closes it as "no longer valid".
ClassMethod Pending(obj As %String) As %Boolean
{
	set n = 0
	&sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE impactedObjectId = :obj AND triggerObjectId %STARTSWITH 'FloorLoop' AND status IN ('workflow', 'open'))
	quit (SQLCODE = 0) && (n > 0)
}

/// CPU milliseconds this process has used (user + system); 0 where the platform does not say.
ClassMethod CPU() As %Integer
{
	set r = 0
	try { set c = $system.Process.GetCPUTime(), r = $piece(c, ",", 1) + $piece(c, ",", 2) } catch { }
	quit r
}

/// Adds one timed step to ^FloorLoop("prof", step) = $lb(count, CPU ms, wall s): where the demo machine's CPU goes.
ClassMethod Prof(step As %String, c0 As %Integer, t0 As %Numeric)
{
	try {
		set p = $get(^FloorLoop("prof", step))
		set ^FloorLoop("prof", step) = $listbuild($listget(p, 1) + 1, $listget(p, 2) + (..CPU() - c0), $listget(p, 3) + ($zhorolog - t0))
	} catch { }
}

/// One timed step from Python: CPU and wall milliseconds measured there.
ClassMethod ProfAdd(step As %String, cpu As %Integer, wall As %Numeric)
{
	try {
		set p = $get(^FloorLoop("prof", step))
		set ^FloorLoop("prof", step) = $listbuild($listget(p, 1) + 1, $listget(p, 2) + cpu, $listget(p, 3) + wall)
	} catch { }
}

}
