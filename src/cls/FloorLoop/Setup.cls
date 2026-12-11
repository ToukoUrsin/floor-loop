/// Installs and refreshes Floor Loop inside SCO's SC namespace. Idempotent: run it again any time.
/// do ##class(FloorLoop.Setup).Run()       full install (dataset, weather, models, cubes, KPIs, issues, web apps, production)
/// do ##class(FloorLoop.Setup).Refresh()   what the hourly production run does
/// do ##class(FloorLoop.Setup).Reset()     demo reset: forget floor actions and re-raise the issues
Class FloorLoop.Setup
{

Parameter KPIS = "FloorLoopSupplierLate,FloorLoopSuppliersToCall,FloorLoopDampAir,FloorLoopTrucksToHold,FloorLoopRHAlarmTrucks,FloorLoopLotsToPull,FloorLoopExpiringPct,FloorLoopPromisesAtRisk,FloorLoopLateOrders,FloorLoopLateToShip,FloorLoopRevenue";

Parameter ISSUEKPIS = "FloorLoopSuppliersToCall,FloorLoopDampAir,FloorLoopTrucksToHold,FloorLoopLotsToPull,FloorLoopPromisesAtRisk,FloorLoopLateToShip";

Parameter CUBES = "FloorLoopSupplier,FloorLoopSupplierCall,FloorLoopSite,FloorLoopTruck,FloorLoopLot,FloorLoopPromise,FloorLoopRevenue";

ClassMethod Dir() As %String
{
	quit $get(^FloorLoop("dir"), "/home/irisowner/floorloop")
}

ClassMethod Log(msg As %String)
{
	set ^FloorLoop("log", $increment(^FloorLoop("log"))) = $zdatetime($horolog,3)_" "_msg
	write msg, !
}

ClassMethod Run(force As %Boolean = 0, live As %Boolean = 1) As %Status
{
	set sc = $$$OK
	try {
		do ..Log("Floor Loop install: start")
		&sql(SELECT COUNT(*) INTO :n FROM SC_Data.Location)
		if force || (n=0) {
			set rep = ..LoadDataset()
			do ..Log("dataset: "_rep)
		}
		do ..Log("weather: "_..Weather(live))
		do ..Log("trucks: "_..AssessTrucks())
		do ..Log("damp: "_..Damp())
		do ..Log("suppliers: "_..Suppliers())
		do ..Log("promises: "_..Promises())
		do ..Log("late orders: "_..Late())
		do ..BuildCubes()
		do ..Log("kpis: "_..CreateKPIs())
		do ..Log("issues: "_..RaiseIssues())
		do ..WebApps()
		do ..Production()
		do ..Log("Floor Loop install: done")
	} catch ex {
		set sc = ex.AsStatus()
		do ..Log("install error: "_$system.Status.GetErrorText(sc))
	}
	quit sc
}

/// IPM entry point (module.xml): dir is where IPM copied data/ and web/.
ClassMethod Install(dir As %String) As %Status
{
	set:$extract(dir,*)="/" dir = $extract(dir,1,*-1)
	set ^FloorLoop("dir") = dir
	set tl = $tlevel
	set sc = ..Run(0, 0)
	// starting SCO's production commits the open transaction; give IPM back the level it expects
	while $tlevel < tl { tstart }
	quit sc
}

/// What the hourly production run does after new weather has arrived.
ClassMethod Refresh(live As %Boolean = 1) As %DynamicObject
{
	set out = {}
	set out.weather = {}.%FromJSON(..Weather(live))
	set out.trucks = ..AssessTrucks()
	set out.damp = {}.%FromJSON(..Damp())
	set out.suppliers = {}.%FromJSON(..Suppliers())
	set out.promises = {}.%FromJSON(..Promises())
	do ..BuildCubes()
	set out.issues = {}.%FromJSON(..RaiseIssues())
	quit out
}

ClassMethod Reset() As %String
{
	&sql(UPDATE FloorLoop_Data.Truck SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.Promise SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.SupplierCall SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.Damp SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.LateShip SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(DELETE FROM FloorLoop_Data.LotAction)
	&sql(DELETE FROM FloorLoop_Data.Scan)
	set list = $listfromstring(..#ISSUEKPIS)
	for i=1:1:$listlength(list) {
		set k = $list(list, i)
		&sql(DELETE FROM SC_Data.Issue WHERE triggerObjectId = :k)
	}
	do ..BuildCubes()
	quit ..RaiseIssues()
}

/// Reopens the lines the floor marked done more than m minutes ago (public demo): clears the action, deletes the closed
/// Issues and lets SCO raise them again.
ClassMethod Reopen(m As %Integer = 10) As %String
{
	set res = {}.%FromJSON(..ReopenPy(m))
	quit:'res.n "{}"
	set it = res.cubes.%GetIterator()
	while it.%GetNext(.k, .cube) { do ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0) }
	set res.issues = {}.%FromJSON(..RaiseIssues())
	quit res.%ToJSON()
}

ClassMethod ReopenPy(m As %Integer) As %String [ Language = python ]
{
import json, datetime as dt, floorloop.db as db
cut = (dt.datetime.utcnow() - dt.timedelta(minutes=int(m))).strftime("%Y-%m-%d %H:%M:%S")
T = [("FloorLoop_Data.Truck", "shipment", "FloorLoopTrucksToHold", "FloorLoopTruck"),
     ("FloorLoop_Data.Promise", "salesOrder", "FloorLoopPromisesAtRisk", "FloorLoopPromise"),
     ("FloorLoop_Data.SupplierCall", "supplierId", "FloorLoopSuppliersToCall", "FloorLoopSupplierCall"),
     ("FloorLoop_Data.Damp", "site", "FloorLoopDampAir", "FloorLoopSite"),
     ("FloorLoop_Data.LateShip", "site", "FloorLoopLateToShip", "FloorLoopSite"),
     ("FloorLoop_Data.LotAction", "lot", "FloorLoopLotsToPull", "FloorLoopLot")]
n = 0; cubes = []
for t, k, kpi, cube in T:
    keys = [r["k"] for r in db.q("SELECT %s AS k FROM %s WHERE action IS NOT NULL AND actionAt < ?" % (k, t), cut)]
    for key in keys:
        if t.endswith("LotAction"):
            db.run("DELETE FROM FloorLoop_Data.LotAction WHERE lot = ?", key)
        else:
            db.run("UPDATE %s SET action = NULL, actionAt = NULL, actionBy = NULL WHERE %s = ?" % (t, k), key)
        db.run("DELETE FROM SC_Data.Issue WHERE triggerObjectId = ? AND impactedObjectId = ? AND status <> 'open'", kpi, key)
    if keys:
        n += len(keys); cubes.append(cube)
return json.dumps({"n": n, "cubes": cubes})
}

ClassMethod LoadDataset() As %String [ Language = python ]
{
import json, floorloop.loader as L
return json.dumps(L.load())
}

ClassMethod Weather(live As %Boolean = 1) As %String [ Language = python ]
{
import json, floorloop.weather as W
return json.dumps(W.refresh(bool(live)))
}

ClassMethod AssessTrucks() As %String [ Language = python ]
{
import json, collections, floorloop.sweat as S
out = S.assess()
return json.dumps(dict(collections.Counter(o["verdict"] for o in out)))
}

ClassMethod Damp() As %String [ Language = python ]
{
import json, floorloop.damp as D
return json.dumps(D.refresh(), default=str)
}

ClassMethod Suppliers() As %String [ Language = python ]
{
import json, floorloop.suppliers as S
return json.dumps(S.refresh(), default=str)
}

ClassMethod Promises() As %String [ Language = python ]
{
import json, floorloop.promise as P
return json.dumps(P.refresh())
}

ClassMethod Late() As %String [ Language = python ]
{
import json, floorloop.late as L
return json.dumps(L.refresh(), default=str)
}

ClassMethod BuildCubes()
{
	set list = $listfromstring(..#CUBES)
	for i=1:1:$listlength(list) {
		set sc = ##class(%DeepSee.Utils).%BuildCube($list(list,i), 0, 0)
		if $$$ISERR(sc) do ..Log("cube "_$list(list,i)_": "_$system.Status.GetErrorText(sc))
	}
}

/// Creates (or replaces) the SCO Business KPIs from data/kpis.json through SCO's own KPI API class.
/// SCO's API classes expect a CSP request/response; give them one when called from a terminal or the production.
ClassMethod EnsureCSP()
{
	if '$isobject($get(%response)) set %response = ##class(%CSP.Response).%New()
	if '$isobject($get(%request)) set %request = ##class(%CSP.Request).%New()
}

ClassMethod CreateKPIs() As %String
{
	do ..EnsureCSP()
	set file = ..Dir()_"/data/kpis.json"
	set stream = ##class(%Stream.FileCharacter).%New()
	do stream.LinkToFile(file)
	set arr = [].%FromJSON(stream)
	set n = 0, it = arr.%GetIterator()
	while it.%GetNext(.k, .def) {
		if ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiIdByName(def.name)'="" {
			do ##class(SC.Core.API.KPI.KpiApiImpl).DeleteKpiDefinition(def.name)
		}
		set r = ##class(SC.Core.API.KPI.KpiApiImpl).CreateKpiDefinition(def)
		set n = n + 1
	}
	quit n
}

/// Asks SCO to (re)raise one Issue per object listed by each issue KPI, and close the ones no longer listed.
ClassMethod RaiseIssues() As %String
{
	do ..EnsureCSP()
	set out = {}
	set list = $listfromstring(..#ISSUEKPIS)
	for i=1:1:$listlength(list) {
		set name = $list(list,i)
		set def = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiDefinitionByName(name)
		continue:'$isobject(def)
		set sc = ##class(SC.Core.Util.KpiIssueUtil).updateIssuesForKpi(def, .total, .new, .exist, .closed)
		do out.%Set(name, {"total":(+$get(total)), "new":(+$get(new)), "closed":(+$get(closed)), "ok":($$$ISOK(sc))})
	}
	quit out.%ToJSON()
}

/// For reviewers after an install (docker or IPM): one line per check, then "ALL OK" or the count that failed.
/// do ##class(FloorLoop.Setup).Verify()
ClassMethod Verify() As %Integer
{
	set bad = 0
	&sql(SELECT COUNT(*) INTO :n FROM SC_Data.SupplyShipment)
	do ..Check(n>0, "dataset in SCO's tables: "_n_" supply shipments in SC_Data.SupplyShipment", .bad)
	&sql(SELECT COUNT(*) INTO :n FROM SC_Data.ProductInventory)
	do ..Check(n>0, "inventory lots in SC_Data.ProductInventory: "_n, .bad)
	&sql(SELECT COUNT(*) INTO :n FROM FloorLoop_Data.WeatherHour)
	do ..Check(n>0, "weather hours stored in FloorLoop_Data.WeatherHour: "_n, .bad)
	for i=1:1:$length(..#CUBES, ",") {
		set c = $piece(..#CUBES, ",", i)
		set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM ["_c_"]", , .sc)
		set facts = $select($$$ISOK(sc):+rs.%GetOrdinalValue(), 1:0)
		do ..Check(facts>0, "IRIS BI cube "_c_": "_facts_" facts", .bad)
	}
	for i=1:1:$length(..#KPIS, ",") {
		set k = $piece(..#KPIS, ",", i), v = ##class(FloorLoop.REST).KpiValue(k, "")
		set ok = $isobject(v) && $isobject(v.values) && (v.values.%Size()>0)
		do ..Check(ok, "SCO Business KPI "_k_$select(ok:" = "_v.values.%Get(0).value, 1:" has no value"), .bad)
	}
	for i=1:1:$length(..#ISSUEKPIS, ",") {
		set k = $piece(..#ISSUEKPIS, ",", i)
		&sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE triggerObjectId = :k AND status = 'open')
		do ..Check(n>0, "open SCO Issues raised by "_k_": "_n, .bad)
	}
	set d = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem("FloorLoop/Sam.dashboard", .sc)
	do ..Check($isobject(d), "IRIS BI dashboard FloorLoop/Sam"_$select($isobject(d):" with "_d.widgets.Count()_" widgets", 1:" missing"), .bad)
	set prod = ##class(Ens.Director).GetActiveProductionName()
	for item = "FloorLoop Weather Feed", "FloorLoop Floor Planner", "FloorLoop Issue Operation" {
		&sql(SELECT COUNT(*) INTO :n FROM Ens_Config.Item WHERE Production = :prod AND Name = :item)
		do ..Check(n>0, "production item """_item_""" in "_prod, .bad)
	}
	new $namespace  set $namespace = "%SYS"
	for app = "/api/floorloop", "/floorloop", "/01", "/bi" { do ..Check(##class(Security.Applications).Exists(app), "web application "_app, .bad) }
	write !, $select(bad:bad_" check(s) failed", 1:"ALL OK"), !
	quit bad
}

ClassMethod Check(ok As %Boolean, what As %String, ByRef bad As %Integer)
{
	write $select(ok:"  ok    ", 1:"  FAIL  "), what, !
	set:'ok bad = bad + 1
}

ClassMethod WebApps() As %Status
{
	set dir = ..Dir()
	new $namespace
	set $namespace = "%SYS"
	set apps = [
	  {"name":"/api/floorloop", "DispatchClass":"FloorLoop.REST", "desc":"Floor Loop API (FEFO lot API, Monday list, scans)"},
	  {"name":"/01", "DispatchClass":"FloorLoop.GS1", "desc":"GS1 Digital Link resolver for Floor Loop lot labels"},
	  {"name":"/floorloop", "Path":(dir_"/web/"), "desc":"Floor Loop web app"},
	  {"name":"/bi", "roles":":FloorLoopBIViewer", "desc":"Floor Loop IRIS BI dashboard, view only (no Analyzer, no edit rights)"}
	]
	// view-only BI role for the public dashboard: open dashboards, no Analyzer, no Architect, no edit
	set res = "%DeepSee_Portal:U,%DB_SC:RW"
	if ##class(Security.Roles).Exists("FloorLoopBIViewer") { kill r  set r("Resources") = res  do ##class(Security.Roles).Modify("FloorLoopBIViewer", .r) }
	else { do ##class(Security.Roles).Create("FloorLoopBIViewer", "Floor Loop: view IRIS BI dashboards", res) }
	set it = apps.%GetIterator()
	while it.%GetNext(.k, .a) {
		kill p
		set p("NameSpace") = "SC", p("Enabled") = 1, p("AutheEnabled") = 64, p("MatchRoles") = $select(a.roles'="":a.roles, 1:":%All"), p("Description") = a.desc
		if a.DispatchClass'="" set p("DispatchClass") = a.DispatchClass
		if a.Path'="" set p("Path") = a.Path, p("ServeFiles") = 1, p("ServeFilesTimeout") = 60
		if a.name = "/bi" set p("DeepSeeEnabled") = 1
		if ##class(Security.Applications).Exists(a.name) {
			set sc = ##class(Security.Applications).Modify(a.name, .p)
		} else {
			set sc = ##class(Security.Applications).Create(a.name, .p)
		}
		if $$$ISERR(sc) write "webapp ", a.name, ": ", $system.Status.GetErrorText(sc), !
	}
	quit $$$OK
}

/// Adds the Floor Loop items to SCO's own production (SC.Core.BP.SCDefaultProduction): weather feed, planner, issue operation.
ClassMethod Production() As %Status
{
	set prodName = ##class(Ens.Director).GetActiveProductionName()
	if prodName="" set prodName = "SC.Core.BP.SCDefaultProduction"
	set prod = ##class(Ens.Config.Production).%OpenId(prodName)
	quit:'$isobject(prod) $$$ERROR($$$GeneralError, "no production "_prodName)
	set items = $listbuild($listbuild("FloorLoop Weather Feed","FloorLoop.Interop.WeatherService","CallInterval",3600),
	                       $listbuild("FloorLoop Floor Planner","FloorLoop.Interop.FloorPlanner","",""),
	                       $listbuild("FloorLoop Issue Operation","FloorLoop.Interop.IssueOperation","",""))
	set changed = 0
	for i=1:1:$listlength(items) {
		set it = $list(items, i), name = $list(it,1)
		set found = 0
		for j=1:1:prod.Items.Count() { if prod.Items.GetAt(j).Name=name set found = 1 }
		continue:found
		set item = ##class(Ens.Config.Item).%New()
		set item.Name = name, item.ClassName = $list(it,2), item.PoolSize = 1, item.Enabled = 1
		if $list(it,3)'="" {
			set s = ##class(Ens.Config.Setting).%New(), s.Name = $list(it,3), s.Value = $list(it,4), s.Target = "Adapter"
			do item.Settings.Insert(s)
		}
		do prod.Items.Insert(item)
		set changed = 1
	}
	if changed {
		set sc = prod.%Save()  quit:$$$ISERR(sc) sc
		set sc = prod.SaveToClass()  quit:$$$ISERR(sc) sc
		if ##class(Ens.Director).IsProductionRunning() set sc = ##class(Ens.Director).UpdateProduction()
	}
	quit $$$OK
}

}
