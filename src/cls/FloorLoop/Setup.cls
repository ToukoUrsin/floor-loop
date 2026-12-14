/// Installs and refreshes Floor Loop inside SCO's SC namespace. Idempotent: run it again any time.
/// do ##class(FloorLoop.Setup).Run()       full install (dataset, weather, models, cubes, KPIs, issues, web apps, production)
/// do ##class(FloorLoop.Setup).Refresh()   what the hourly production run does
/// do ##class(FloorLoop.Setup).Reset()     demo reset: forget floor actions and re-raise the issues
Class FloorLoop.Setup
{

Parameter KPIS = "FloorLoopPartsToOrder,FloorLoopSupplierOnTime,FloorLoopSupplierLate,FloorLoopSuppliersToCall,FloorLoopDampAir,FloorLoopTrucksToHold,FloorLoopRHAlarmTrucks,FloorLoopLotsToPull,FloorLoopExpiringPct,FloorLoopPromisesAtRisk,FloorLoopLateOrders,FloorLoopLateToShip,FloorLoopRevenue";

Parameter ISSUEKPIS = "FloorLoopPartsToOrder,FloorLoopSuppliersToCall,FloorLoopDampAir,FloorLoopTrucksToHold,FloorLoopLotsToPull,FloorLoopPromisesAtRisk,FloorLoopLateToShip";

Parameter CUBES = "FloorLoopPartOrder,FloorLoopSupplier,FloorLoopSupplierCall,FloorLoopSite,FloorLoopTruck,FloorLoopLot,FloorLoopPromise,FloorLoopRevenue";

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
		do ..Log("parts to order: "_..Cover())
		do ..BuildCubes()
		do ..Log("kpis: "_..CreateKPIs())
		do ..Log("issues: "_..RaiseIssues())
		do ..WebApps()
		do ..Production()
		do ..Log("SCO scenario analysis: "_##class(FloorLoop.SAM.Order).Install())
		do ..Log("SCO scenario analysis runs started: "_##class(FloorLoop.SAM.Order).StartAll())
		do ..Log("SCO issue analyses queued: "_..Analyse())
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
	set out.cover = {}.%FromJSON(..Cover())
	set out.scenarioRuns = ##class(FloorLoop.SAM.Order).StartAll()
	do ..BuildCubes()
	set out.issues = {}.%FromJSON(..RaiseIssues())
	quit out
}

ClassMethod Reset() As %String
{
	// orders and holds the floor's picks made in SCO's data go first
	do ##class(FloorLoop.Interop.LineAnalysis).UnactAll()
	&sql(UPDATE FloorLoop_Data.Truck SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.Promise SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.SupplierCall SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.Damp SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.LateShip SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(UPDATE FloorLoop_Data.PartOrder SET action = NULL, actionAt = NULL, actionBy = NULL)
	&sql(DELETE FROM FloorLoop_Data.LotAction)
	&sql(DELETE FROM FloorLoop_Data.Scan)
	kill ^FloorLoop("doneKey")
	// SCO's option tasks for the Issues about to go: cancelled, so their analysis processes end without closing anything
	set role = ##class(FloorLoop.Interop.LineAnalysis).#ROLE
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_Workflow.TaskResponse WHERE %RoleName = ? AND TaskStatus_IsComplete = 0", role)
	while rs.%Next() { set t = ##class(EnsLib.Workflow.TaskResponse).%OpenId(rs.ID)  do:$isobject(t) ##class(EnsLib.Workflow.Engine).CompleteTask(t, "") }
	// analyses SCO has not started yet: dropped, so its queue never runs one for an Issue that is gone
	do ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM SC_Core_Data_Internal.IssueAnalysis WHERE processName = ? AND status = 'created'", "FloorLoop Line Analysis")
	set list = $listfromstring(..#ISSUEKPIS)
	for i=1:1:$listlength(list) {
		set k = $list(list, i)
		&sql(DELETE FROM SC_Data.Issue WHERE triggerObjectId = :k)
	}
	do ..BuildCubes()
	set out = ..RaiseIssues()
	do ##class(FloorLoop.Interop.Tasks).CancelAll()
	do ##class(FloorLoop.Interop.Tasks).OpenAll()
	quit out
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
	do ##class(FloorLoop.Interop.Tasks).OpenAll()
	kill ^FloorLoop("doneKey")
	quit res.%ToJSON()
}

ClassMethod ReopenPy(m As %Integer) As %String [ Language = python ]
{
import json, datetime as dt, floorloop.db as db, floorloop.act as A
cut = (dt.datetime.utcnow() - dt.timedelta(minutes=int(m))).strftime("%Y-%m-%d %H:%M:%S")
now = dt.datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")
T = [("FloorLoop_Data.Truck", "shipment", "FloorLoopTrucksToHold", "FloorLoopTruck"),
     ("FloorLoop_Data.Promise", "salesOrder", "FloorLoopPromisesAtRisk", "FloorLoopPromise"),
     ("FloorLoop_Data.SupplierCall", "supplierId", "FloorLoopSuppliersToCall", "FloorLoopSupplierCall"),
     ("FloorLoop_Data.Damp", "site", "FloorLoopDampAir", "FloorLoopSite"),
     ("FloorLoop_Data.LateShip", "site", "FloorLoopLateToShip", "FloorLoopSite"),
     ("FloorLoop_Data.PartOrder", "part", "FloorLoopPartsToOrder", "FloorLoopPartOrder"),
     ("FloorLoop_Data.LotAction", "lot", "FloorLoopLotsToPull", "FloorLoopLot")]
n = 0; cubes = []
for t, k, kpi, cube in T:
    keys = [r["k"] for r in db.q("SELECT %s AS k FROM %s WHERE action IS NOT NULL AND actionAt < ?" % (k, t), cut)]
    for key in keys:
        if t.endswith("LotAction"):
            db.run("DELETE FROM FloorLoop_Data.LotAction WHERE lot = ?", key)
        else:
            db.run("UPDATE %s SET action = NULL, actionAt = NULL, actionBy = NULL WHERE %s = ?" % (t, k), key)
        # an order or a hold its pick made in SCO's data goes, then the same Issues open again, keeping what the Done wrote on them
        A.undo([r["u"] for r in db.q("SELECT uid AS u FROM SC_Data.Issue WHERE triggerObjectId = ? AND impactedObjectId = ? AND status <> 'open'", kpi, key)])
        db.run("UPDATE SC_Data.Issue SET status = 'open', closeTime = NULL, resolutionUser = NULL, lastUpdatedTime = ?, "
               "resolutionNote = SUBSTRING(? || resolutionNote, 1, 512) WHERE triggerObjectId = ? AND impactedObjectId = ? AND status <> 'open'",
               now, "Reopened %s UTC: the public demo reopens a done line after %d minutes. Before that: " % (now, int(m)), kpi, key)
    if keys:
        n += len(keys); cubes.append(cube)
return json.dumps({"n": n, "cubes": cubes})
}

/// One line's Done undone: its floor action is forgotten (REST.Undo reopens its SCO Issues, keeping what was written on them).
ClassMethod UndoPy(kind As %String, objs As %String) As %String [ Language = python ]
{
import json, floorloop.db as db
T = {"truck": ("FloorLoop_Data.Truck", "shipment", "FloorLoopTrucksToHold", "FloorLoopTruck"),
     "store": ("FloorLoop_Data.Promise", "salesOrder", "FloorLoopPromisesAtRisk", "FloorLoopPromise"),
     "supplier": ("FloorLoop_Data.SupplierCall", "supplierId", "FloorLoopSuppliersToCall", "FloorLoopSupplierCall"),
     "damp": ("FloorLoop_Data.Damp", "site", "FloorLoopDampAir", "FloorLoopSite"),
     "late": ("FloorLoop_Data.LateShip", "site", "FloorLoopLateToShip", "FloorLoopSite"),
     "order": ("FloorLoop_Data.PartOrder", "part", "FloorLoopPartsToOrder", "FloorLoopPartOrder")}
t, k, kpi, cube = T.get(kind, ("FloorLoop_Data.LotAction", "lot", "FloorLoopLotsToPull", "FloorLoopLot"))
n = 0
for key in json.loads(objs):
    if t.endswith("LotAction"):
        db.run("DELETE FROM FloorLoop_Data.LotAction WHERE lot = ?", key)
    else:
        db.run("UPDATE %s SET action = NULL, actionAt = NULL, actionBy = NULL WHERE %s = ?" % (t, k), key)
    n += 1
return json.dumps({"n": n, "cube": cube})
}

ClassMethod LoadDataset() As %String [ Language = python ]
{
import json, floorloop.loader as L
return json.dumps(L.load())
}

/// One weather refresh at a time: the production's Weather Feed and POST /refresh may start one together.
ClassMethod Weather(live As %Boolean = 1) As %String
{
	lock +^FloorLoop("weatherRun"):120
	set ok = $test
	try { set r = ..WeatherPy(live) } catch e { lock:ok -^FloorLoop("weatherRun")  throw e }
	lock:ok -^FloorLoop("weatherRun")
	quit r
}

ClassMethod WeatherPy(live As %Boolean = 1) As %String [ Language = python ]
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

/// mc=0 after a Done or Undo: skips the 200-run delay replay and keeps its last odds (same order, same supplier).
/// Inside the cube/KPI lock: the table is rewritten, and a cube build or KPI rerun must never read it half-written.
ClassMethod Cover(mc As %Boolean = 1) As %String
{
	lock +^FloorLoop("cubeKpi"):120
	set ok = $test
	try { set r = ..CoverPy(mc) } catch e { lock:ok -^FloorLoop("cubeKpi")  throw e }
	lock:ok -^FloorLoop("cubeKpi")
	quit r
}

ClassMethod CoverPy(mc As %Boolean = 1) As %String [ Language = python ]
{
import json, floorloop.cover as C
return json.dumps(C.refresh(mc=bool(int(mc or 0))), default=str)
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
/// all=1 (setup, the hourly run): every issue cube is built again inside the lock first. all=0 (after a Done or Undo): only
/// the cubes that changed.
ClassMethod RaiseIssues(all As %Boolean = 1) As %String
{
	do ..EnsureCSP()
	// an option the floor just picked is on its way through SCO's completeissueworkflow (a few seconds): let SCO close
	// those Issues first, or this rerun of the KPIs would close them as no longer valid, without the floor's note
	set t0 = $zhorolog
	for {
		set u = "", busy = 0
		for { set u = $order(^FloorLoop("completing", u), 1, t)  quit:u=""  if $zhorolog - t > 90 { kill ^FloorLoop("completing", u) } else { set busy = 1 } }
		quit:'busy||($zhorolog - t0 > 60)
		hang 0.2
	}
	set out = {}
	// never while a cube is being built (its KPI would list fewer objects and SCO would close their Issues)
	lock +^FloorLoop("cubeKpi"):180
	set lk = $test
	// the cubes are built again first, inside the lock, so this rerun never reads one mid-build or from before the last change
	// (an Undo that lands during the rerun is reopened again below)
	if all { for c = "FloorLoopPartOrder","FloorLoopSupplierCall","FloorLoopSite","FloorLoopTruck","FloorLoopLot","FloorLoopPromise" { set ^FloorLoop("cubeDirty", c) = 1 } }
	set c = "" for { set c = $order(^FloorLoop("cubeDirty", c))  quit:c=""  kill ^FloorLoop("cubeDirty", c)  try { do ##class(%DeepSee.Utils).%BuildCube(c, 0, 0) } catch { }  kill ^FloorLoop("building", c) }
	// an Issue still on its way through SCO's workflow (status workflow, or a Done in flight) is left alone
	set list = $listfromstring(..#ISSUEKPIS)
	for i=1:1:$listlength(list) {
		set name = $list(list,i)
		set def = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiDefinitionByName(name)
		continue:'$isobject(def)
		set sc = ##class(SC.Core.Util.KpiIssueUtil).updateIssuesForKpi(def, .total, .new, .exist, .closed)
		do out.%Set(name, {"total":(+$get(total)), "new":(+$get(new)), "closed":(+$get(closed)), "ok":($$$ISOK(sc))})
	}
	// an Undo that reopened Issues while this rerun held the lock: a cube built before it may have closed them as no longer valid
	set u = "", re = 0
	for { set u = $order(^FloorLoop("reopened", u), 1, t)  quit:u=""
		if $zhorolog - t > 300 { kill ^FloorLoop("reopened", u)  continue }
		set id = ""  &sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :u)
		continue:SQLCODE
		set issue = ##class(SC.Data.Issue).%OpenId(id)
		continue:'$isobject(issue)||(issue.resolutionType'="noLongerValid")
		set issue.status = "open", issue.closeTime = "", issue.resolutionType = "", issue.resolutionUser = "", issue.lastUpdatedTime = $zdatetime($ztimestamp, 3, 1, 3)
		do issue.%Save()  set re = re + 1
	}
	do:re out.%Set("reopenedAgain", re)
	// an Issue SCO closed as no longer valid while its object still meets the KPI (its cube was read mid-build) is opened
	// again: SCO raises no new Issue for an object whose Issue is closed, so without this the line would stay off the list
	set heal = 0, rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, triggerObjectId, impactedObjectId FROM SC_Data.Issue WHERE triggerObjectId %STARTSWITH 'FloorLoop' AND resolutionType = 'noLongerValid'")
	while rs.%Next() {
		set k = rs.triggerObjectId, o = rs.impactedObjectId
		continue:'..StillListed(k, o)
		set n = 0  &sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE triggerObjectId = :k AND impactedObjectId = :o AND status IN ('open', 'workflow'))
		continue:n
		set issue = ##class(SC.Data.Issue).%OpenId(rs.ID)
		continue:'$isobject(issue)
		set issue.status = "open", issue.closeTime = "", issue.resolutionType = "", issue.resolutionUser = "", issue.lastUpdatedTime = $zdatetime($ztimestamp, 3, 1, 3)
		do issue.%Save()  set heal = heal + 1
	}
	do:heal out.%Set("reopenedStillListed", heal)
	lock:lk -^FloorLoop("cubeKpi")
	// SCO's issue analysis for the lines that need one, in its own process (nobody waits for it)
	job ##class(FloorLoop.Setup).Analyse()
	quit out.%ToJSON()
}

/// Whether the object still meets the issue KPI's condition (the same function its cube dimension uses).
ClassMethod StillListed(kpi As %String, obj As %String) As %Boolean
{
	set ok = 0
	try {
		if kpi = "FloorLoopLotsToPull" {
			set e = "", q = ""  &sql(SELECT expirationDate, quantity INTO :e, :q FROM SC_Data.ProductInventory WHERE uid = :obj)
			set:'SQLCODE ok = (##class(FloorLoop.Util).LotPull(obj, e, q) = "Pull")
		}
		elseif kpi = "FloorLoopPromisesAtRisk" { set ok = (##class(FloorLoop.Util).PromiseState(obj) = "At risk") }
		elseif kpi = "FloorLoopTrucksToHold" { set ok = (##class(FloorLoop.Util).TruckVerdict(obj) = "HOLD") }
		elseif kpi = "FloorLoopDampAir" { set ok = (##class(FloorLoop.Util).SiteDamp(obj) = "Damp") }
		elseif kpi = "FloorLoopLateToShip" { set ok = (##class(FloorLoop.Util).SiteLate(obj) = "Ship") }
		elseif kpi = "FloorLoopSuppliersToCall" { set ok = (##class(FloorLoop.Util).SupplierCall(obj) = "Call") }
		elseif kpi = "FloorLoopPartsToOrder" { set ok = (##class(FloorLoop.Util).PartOrder(obj) = "Order") }
	} catch { set ok = 0 }
	quit ok
}

/// SCO's issue analysis for each Floor Loop line still to do: one run per line, on its first open Issue (the line's Issues all
/// share the same facts). The Issue names the business process FloorLoop.Interop.LineAnalysis in processName and gets a run
/// through SCO's analytics API (IssueApiImpl:RunIssueAnalysis, the call behind POST /api/SC/scbi/v1/runissueanalysis/:uid);
/// SCO's Queue Issue Analysis service starts it. Also keeps SCO's states in step: an open Issue whose analysis already waits
/// in Workflow is put in status workflow, and a closed Issue whose option task still waits gets that task cancelled.
/// Returns the runs queued.
ClassMethod Analyse() As %Integer
{
	set proc = "FloorLoop Line Analysis", n = 0
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM Ens_Config.Item WHERE Name = ? AND Enabled = 1", proc)
	quit:'rs.%Next()||'rs.n||'##class(Ens.Director).IsProductionRunning() 0
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT issueId, status, workflowId FROM SC_Core_Data_Internal.IssueAnalysis WHERE processName = ? ORDER BY issueId, ID", proc)
	while rs.%Next() { set last(rs.issueId) = $listbuild(rs.status, rs.workflowId) }
	set busy = $listbuild("created", "in progress", "running custom bp", "awaiting sam run", "running sam", "workflow")
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, uid, status, processName FROM SC_Data.Issue WHERE triggerObjectId %STARTSWITH 'FloorLoop'")
	while rs.%Next() {
		set id = rs.ID, st = rs.status, a = $get(last(id)), ast = $listget(a, 1), task = $listget(a, 2)
		set iss(rs.uid) = $listbuild(id, st, rs.processName, ast)
		if (st = "closed") && (ast = "workflow") && (task '= "") { set t = ##class(EnsLib.Workflow.TaskResponse).%OpenId(task)  do:$isobject(t)&&'t.%TaskStatus.IsComplete ##class(EnsLib.Workflow.Engine).CompleteTask(t, "") }
		if (st = "open") && (ast = "workflow") { do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET status = 'workflow' WHERE ID = ? AND status = 'open'", id) }
	}
	// the lines as the floor sees them (the cached list, rebuilt only if an Issue changed)
	set all = {}.%FromJSON(##class(FloorLoop.REST).LinesCached(##class(FloorLoop.Interop.Tasks).Host(), 1)), it = all.lines.%GetIterator()
	while it.%GetNext(.i, .l) {
		continue:l.done
		set lead = "", wait = 0, jt = l.issues.%GetIterator()
		while jt.%GetNext(.j, .uid) {
			set x = $get(iss(uid))  continue:x=""
			if $listfind(busy, $list(x, 4)) { set wait = 1  quit }
			set:(lead="")&&($list(x, 2)="open") lead = uid
		}
		continue:wait||(lead="")
		set x = iss(lead)
		do:$list(x, 3)'=proc ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET processName = ? WHERE ID = ?", proc, $list(x, 1))
		set r = ##class(SC.Core.API.KPI.IssueApiImpl).RunIssueAnalysis(lead, {"processName":(proc)}, .code)
		set:$get(code)=201 n = n + 1
	}
	// SCO moves an analysis that waits on its workflow task from "running custom bp" to "workflow" in its one-minute master
	// task. Run that check here every 2 s until our runs got there, so the floor sees the options within seconds; it also
	// covers a demo machine that stopped in the middle of the master task, which leaves that task suspended.
	lock +^FloorLoop("analysePoll"):0 else  quit n
	try {
		for i=1:1:150 {
			set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Core_Data_Internal.IssueAnalysis WHERE processName = ? AND status IN ('created', 'in progress', 'running custom bp')", proc)
			quit:'rs.%Next()||'rs.n
			hang 2
			do ##class(SC.Core.Tasks.CheckIssueAnalysisStatus).%New().OnTask()
		}
	} catch { }
	lock -^FloorLoop("analysePoll")
	quit n
}

/// Waits until no Floor Loop issue analysis is still starting (at most timeout seconds); returns the seconds waited.
/// The demo image calls it at build time, so a fresh machine starts with every line's options ready.
ClassMethod AnalysesReady(timeout As %Integer = 180) As %Integer
{
	for i=1:1:timeout {
		hang 1
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Core_Data_Internal.IssueAnalysis WHERE processName = 'FloorLoop Line Analysis' AND status IN ('created', 'in progress', 'running custom bp')")
		quit:(i>5)&&rs.%Next()&&'rs.n
	}
	quit i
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
	// a weather refresh in progress (the production's first run) replaces the rows point by point: count after it
	lock +^FloorLoop("weatherRun"):120  set wl=$test
	&sql(SELECT COUNT(*) INTO :n FROM FloorLoop_Data.WeatherHour)
	lock:wl -^FloorLoop("weatherRun")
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
		set dt = $select(ok:v.values.%Get(0).details, 1:"")
		do ..Check(ok, "SCO Business KPI "_k_$select(ok:" = "_v.values.%Get(0).value_$select($isobject(dt)&&(+dt.baseValue>0):" ("_dt.rawValue_" of "_dt.baseValue_", "_$fnumber(100*dt.rawValue/dt.baseValue, "", 1)_"%; SCO rounds the share up)", 1:""), 1:" has no value"), .bad)
	}
	set (w, c, q) = 0, rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status, COUNT(*) AS n FROM SC_Core_Data_Internal.IssueAnalysis WHERE processName = 'FloorLoop Line Analysis' GROUP BY status")
	while rs.%Next() { if rs.status = "workflow" { set w = rs.n } elseif rs.status = "completed" { set c = c + rs.n } elseif $listfind($listbuild("created", "in progress", "running custom bp"), rs.status) { set q = q + rs.n } }
	do ..Check(w+c+q>0, "SCO issue analyses by FloorLoop.Interop.LineAnalysis: "_w_" lines wait for the floor's pick, "_c_" done, "_q_" queued (the first run takes about a minute)", .bad)
	// SCO's scenario analysis: the template, and a finished run for each part to order (one snapshot per option)
	set t = {}.%FromJSON(##class(FloorLoop.SAM.Order).Api("template", "FloorLoopPartOrder"))
	do ..Check(t.code=200, "SCO scenario analysis template FloorLoopPartOrder"_$select(t.code=200:" (3 options, 4 impacts, rule FloorLoop.SAM.Rule)", 1:" missing"), .bad)
	set (sr, sp) = 0, rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status, COUNT(*) AS n FROM SC_Core_Analytics_SAM_Data.ScenarioAnalysis WHERE templateName = 'FloorLoopPartOrder' GROUP BY status")
	while rs.%Next() { if $listfind($listbuild("Complete", "Resolved"), rs.status) { set sr = sr + rs.n } else { set sp = sp + rs.n } }
	&sql(SELECT COUNT(*) INTO :np FROM FloorLoop_Data.PartOrder)
	do ..Check(sr+sp>0, "SCO scenario analysis runs of FloorLoopPartOrder: "_sr_" finished, "_sp_" running, for "_np_" parts to order", .bad)
	for i=1:1:$length(..#ISSUEKPIS, ",") {
		set k = $piece(..#ISSUEKPIS, ",", i)
		&sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE triggerObjectId = :k AND status IN ('open', 'workflow'))
		set v = ##class(FloorLoop.REST).KpiValue(k, ""), kv = $select($isobject(v)&&$isobject(v.values)&&v.values.%Size():+v.values.%Get(0).value, 1:-1)
		do ..Check((n>0)&&(n=kv), "open SCO Issues raised by "_k_": "_n_$select(n=kv:" (one per object the KPI lists)", 1:" but the KPI lists "_kv), .bad)
	}
	set d = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem("FloorLoop/Sam.dashboard", .sc)
	do ..Check($isobject(d), "IRIS BI dashboard FloorLoop/Sam"_$select($isobject(d):" with "_d.widgets.Count()_" widgets", 1:" missing"), .bad)
	set prod = ##class(Ens.Director).GetActiveProductionName()
	for item = "FloorLoop Weather Feed", "FloorLoop Floor Planner", "FloorLoop Issue Operation", "FloorLoop Floor Tasks", "FloorLoop Floor", "FloorLoop Line Feed", "FloorLoop Line Analysis", "FloorLoop Issue Options", "FloorLoop Demo Reopen" {
		&sql(SELECT COUNT(*) INTO :n FROM Ens_Config.Item WHERE Production = :prod AND Name = :item)
		do ..Check(n>0, "production item """_item_""" in "_prod, .bad)
	}
	set n = 0  &sql(SELECT COUNT(*) INTO :n FROM EnsLib_Workflow.TaskResponse WHERE %RoleName = 'FloorLoop Floor' AND TaskStatus_IsComplete = 0)
	do ..Check(##class(EnsLib.Workflow.RoleDefinition).%ExistsId("FloorLoop Floor"), "Workflow role ""FloorLoop Floor"": "_n_" open tasks in its inbox (one per open line once the production has run)", .bad)
	new $namespace  set $namespace = "%SYS"
	for app = "/api/floorloop", "/floorloop", "/01", "/bi" { do ..Check(##class(Security.Applications).Exists(app), "web application "_app, .bad) }
	write !, $select(bad:bad_" check(s) failed", 1:"ALL OK"), !
	quit bad
}

/// Public demo (fly/Dockerfile): a read-only login for judges, user judge. It opens the Interoperability pages of
/// namespace SC (SCO's production, Message Viewer, Visual Trace, Event Log) and SCO's own data API read-only
/// (/api/SC/scdata/v1, role SC_SC_API_RO): no production changes, no resend, no SQL page, no writes to SC.
/// lockDefaults=1 also gives the image's default logins random passwords and turns off SuperUser, _SYSTEM and Admin.
ClassMethod JudgeAccess(password As %String = "floorloop", lockDefaults As %Boolean = 0) As %Status
{
	new $namespace  set $namespace = "%SYS"
	set res = "%DeepSee_Portal:U,%Ens_Portal:U,%Ens_Dashboard:U,%Ens_MessageHeader:U,%Ens_MessageTrace:U,%Ens_MessageContent:U,%Ens_EventLog:U,%Ens_ProductionConfig:R,%Ens_Queues:R,%Ens_Jobs:R,%Ens_RuleLog:U,%Ens_LookupTables:R,%Ens_SystemDefaultConfig:R,%DB_SC:R,%DB_SCSECONDARY:R"
	if ##class(Security.Roles).Exists("FloorLoopJudge") { kill r  set r("Resources") = res  set sc = ##class(Security.Roles).Modify("FloorLoopJudge", .r) }
	else { set sc = ##class(Security.Roles).Create("FloorLoopJudge", "Floor Loop demo: read-only look at SCO's production and data", res) }
	quit:$$$ISERR(sc) sc
	set roles = "FloorLoopJudge,SC_SC_API_RO"
	if '##class(Security.Users).Exists("judge") { set sc = ##class(Security.Users).Create("judge", roles, password, "Judge (read-only)")  quit:$$$ISERR(sc) sc }
	kill u  set u("Roles") = roles, u("Password") = password, u("ChangePassword") = 0, u("Enabled") = 1, u("PasswordNeverExpires") = 1, u("NameSpace") = "SC"
	set sc = ##class(Security.Users).Modify("judge", .u)  quit:$$$ISERR(sc) sc
	// SQL read on SCO's and Ensemble's tables so the Message Viewer, Visual Trace and Event Log can query them
	set $namespace = "SC"
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT TABLE_SCHEMA FROM INFORMATION_SCHEMA.TABLES WHERE NOT (TABLE_SCHEMA %STARTSWITH '%') AND NOT (TABLE_SCHEMA %STARTSWITH 'INFORMATION')")
	while rs.%Next() {
		set g = ##class(%SQL.Statement).%ExecDirect(, "GRANT SELECT ON SCHEMA "_rs.%Get("TABLE_SCHEMA")_" TO FloorLoopJudge")
		write:g.%SQLCODE<0 "grant ", rs.%Get("TABLE_SCHEMA"), ": ", g.%Message, !
	}
	set $namespace = "%SYS"
	if lockDefaults {
		for name = "SuperUser", "_SYSTEM", "Admin", "irisowner" {
			continue:'##class(Security.Users).Exists(name)
			kill u  set u("Password") = $system.Encryption.Base64Encode($system.Encryption.GenCryptRand(24))
			set:name'="irisowner" u("Enabled") = 0
			set sc = ##class(Security.Users).Modify(name, .u)  quit:$$$ISERR(sc)
		}
	}
	quit sc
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
	// SCO's own web app opens the User Portal too, so a Floor Loop Floor member can work the Workflow inbox there
	if ##class(Security.Applications).Exists("/csp/sc") { kill p  set p("DeepSeeEnabled") = 1  do ##class(Security.Applications).Modify("/csp/sc", .p) }
	quit $$$OK
}

/// The Live setting of the production's FloorLoop Weather Feed (0 when unset): /refresh runs with the same weather source as the hourly run.
ClassMethod FeedLive() As %Boolean
{
	set prodName = ##class(Ens.Director).GetActiveProductionName()
	if prodName="" set prodName = "SC.Core.BP.SCDefaultProduction"
	set prod = ##class(Ens.Config.Production).%OpenId(prodName)
	quit:'$isobject(prod) 0
	for j=1:1:prod.Items.Count() {
		set item = prod.Items.GetAt(j)
		continue:item.Name'="FloorLoop Weather Feed"
		for k=1:1:item.Settings.Count() { set s = item.Settings.GetAt(k)  return:s.Name="Live" +s.Value }
	}
	quit 0
}

/// Adds the Floor Loop items to SCO's own production (SC.Core.BP.SCDefaultProduction): weather feed, planner, issue operation.
ClassMethod Production() As %Status
{
	set prodName = ##class(Ens.Director).GetActiveProductionName()
	if prodName="" set prodName = "SC.Core.BP.SCDefaultProduction"
	set prod = ##class(Ens.Config.Production).%OpenId(prodName)
	quit:'$isobject(prod) $$$ERROR($$$GeneralError, "no production "_prodName)
	// the Workflow role whose inbox gets one task per open line (the operation below carries the role's name)
	do ##class(FloorLoop.Interop.Tasks).Role("judge,SuperUser,_SYSTEM,irisowner,admin")
	// the role of SCO's issue-analysis option tasks (one per Issue, no members: the floor picks with Done)
	if '##class(EnsLib.Workflow.RoleDefinition).%ExistsId(##class(FloorLoop.Interop.LineAnalysis).#ROLE) { do ##class(EnsLib.Workflow.RoleDefinition).CreateRole(##class(FloorLoop.Interop.LineAnalysis).#ROLE) }
	set items = $listbuild($listbuild("FloorLoop Weather Feed","FloorLoop.Interop.WeatherService","CallInterval",3600),
	                       $listbuild("FloorLoop Floor Planner","FloorLoop.Interop.FloorPlanner","",""),
	                       $listbuild("FloorLoop Issue Operation","FloorLoop.Interop.IssueOperation","",""),
	                       $listbuild("FloorLoop Floor Tasks","FloorLoop.Interop.FloorTasks","",""),
	                       $listbuild("FloorLoop Floor","EnsLib.Workflow.Operation","",""),
	                       $listbuild("FloorLoop Line Feed","FloorLoop.Interop.LineFeed","",""),
	                       $listbuild("FloorLoop Line Analysis","FloorLoop.Interop.LineAnalysis","",""),
	                       $listbuild("FloorLoop Issue Options","EnsLib.Workflow.Operation","",""),
	                       $listbuild("FloorLoop Demo Reopen","FloorLoop.Interop.DemoReopen","CallInterval",60),
	                       $listbuild("FloorLoop.SAM.Applied","FloorLoop.SAM.Applied","",""))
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
	// SCO's Queue Issue Analysis service starts one queued analysis per call: every second, so a fresh floor is analysed in a minute;
	// its Queue Scenario Analysis service every 2 s (default 30), so the parts' scenario runs are done before their issue analysis reads them
	for j=1:1:prod.Items.Count() {
		set item = prod.Items.GetAt(j)
		continue:(item.Name'="Queue Issue Analysis")&&(item.Name'="Queue Scenario Analysis")
		set want = $select(item.Name="Queue Scenario Analysis":2, 1:1)
		set has = 0
		for k=1:1:item.Settings.Count() { set st = item.Settings.GetAt(k)  if st.Name="CallInterval" { set has = 1  if st.Value'=want { set st.Value = want, changed = 1 } } }
		if 'has { set st = ##class(Ens.Config.Setting).%New(), st.Name = "CallInterval", st.Value = want, st.Target = "Adapter"  do item.Settings.Insert(st)  set changed = 1 }
	}
	if changed {
		set sc = prod.%Save()  quit:$$$ISERR(sc) sc
		set sc = prod.SaveToClass()  quit:$$$ISERR(sc) sc
		if ##class(Ens.Director).IsProductionRunning() set sc = ##class(Ens.Director).UpdateProduction()
	}
	quit $$$OK
}

}
