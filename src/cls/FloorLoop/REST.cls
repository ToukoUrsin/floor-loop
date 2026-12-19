/// Floor Loop REST API (web application /api/floorloop).
Class FloorLoop.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/fefo/:item" Method="GET" Call="FEFO"/>
<Route Url="/fefo" Method="GET" Call="FEFONoItem"/>
<Route Url="/fefo/" Method="GET" Call="FEFONoItem"/>
<Route Url="/lot" Method="GET" Call="LotQ"/>
<Route Url="/lot/" Method="GET" Call="LotQ"/>
<Route Url="/lot/:code" Method="GET" Call="Lot"/>
<Route Url="/lot/(.+)" Method="GET" Call="Lot"/>
<Route Url="/lines" Method="GET" Call="Lines"/>
<Route Url="/lines/:key" Method="GET" Call="Line"/>
<Route Url="/lines/:key/done" Method="POST" Call="Done"/>
<Route Url="/lines/:key/undo" Method="POST" Call="Undo"/>
<Route Url="/issues" Method="GET" Call="Issues"/>
<Route Url="/issues/:uid" Method="GET" Call="Issue"/>
<Route Url="/scenario/:uid" Method="GET" Call="Scenario"/>
<Route Url="/dashboard" Method="GET" Call="Dashboard"/>
<Route Url="/kpi/:name" Method="GET" Call="KPI"/>
<Route Url="/qr" Method="GET" Call="QR"/>
<Route Url="/sheet.pdf" Method="GET" Call="Sheet"/>
<Route Url="/dashboard.pdf" Method="GET" Call="DashboardPDF"/>
<Route Url="/dashboard.json" Method="GET" Call="DashboardData"/>
<Route Url="/dashboards.json" Method="GET" Call="Dashboards"/>
<Route Url="/report.pdf" Method="GET" Call="ReportPDF"/>
<Route Url="/report.json" Method="GET" Call="ReportData"/>
<Route Url="/labels.pdf" Method="GET" Call="Labels"/>
<Route Url="/reset" Method="POST" Call="Reset"/>
<Route Url="/refresh" Method="POST" Call="Refresh"/>
<Route Url="/weather" Method="GET" Call="Weather"/>
<Route Url="/health" Method="GET" Call="Health"/>
<Route Url="/stats" Method="GET" Call="Stats"/>
</Routes>
}

ClassMethod Host() As %String
{
	set h = $get(%request.CgiEnvs("HTTP_X_FORWARDED_HOST"), $get(%request.CgiEnvs("HTTP_HOST")))
	set proto = $get(%request.CgiEnvs("HTTP_X_FORWARDED_PROTO"), $select(%request.Secure:"https", 1:"http"))
	quit proto_"://"_h
}

/// GET /fefo/:item?site=LOC-WARE-001&days=21  (task 2)
ClassMethod FEFONoItem() As %Status
{
	set item = $get(%request.Data("item",1))
	quit:item'="" ..FEFO(item)
	set %response.Status = "400 Bad Request"
	write {"error":"no item", "message":"Name the item: /fefo/PART003, /fefo/butter cookies or a GTIN, with ?days=21 if you like."}.%ToJSON()
	quit $$$OK
}

ClassMethod FEFO(item As %String) As %Status
{
	set site = $get(%request.Data("site",1), "LOC-WARE-001")
	// item as the floor types it ("candy canes", "part 14", a GTIN) and days as "21", "21d" or "3 weeks"
	set r = {}.%FromJSON(..ResolveItem(item, $get(%request.Data("days",1))))
	if r.daysError '= "" { set %response.Status = "400 Bad Request"  write {"error":"bad days", "message":(r.daysError)}.%ToJSON()  quit $$$OK }
	if r.item = "" {
		// more than one item matches ("cookies"): 400 with the matches to pick from, not a 404
		set amb = $isobject(r.didYouMean) && (r.didYouMean.%Size() > 1)
		set %response.Status = $select(amb:"400 Bad Request", 1:"404 Not Found")
		write {"error":($select(amb:"ambiguous item", 1:"unknown item")), "item":(item), "message":(r.message), "didYouMean":(r.didYouMean)}.%ToJSON()  quit $$$OK
	}
	&sql(SELECT COUNT(*) INTO :n FROM SC_Data.ProductInventory WHERE siteLocationId = :site)
	if 'n { set %response.Status = "404 Not Found"  write {"error":"unknown site", "site":(site), "message":("Floor Loop has no stock at "_site_". It covers LOC-WARE-001, CrunchCo's DC in Harrisburg PA.")}.%ToJSON()  quit $$$OK }
	set out = ##class(FloorLoop.FEFO).Next(r.item, site, r.days)
	set:r.how'="id" out.readAs = r.name
	write out.%ToJSON()
	quit $$$OK
}

ClassMethod ResolveItem(item As %String, days As %String) As %String [ Language = python ]
{
import json, floorloop.resolve as R
out = R.item(item)
n, err = R.days(days)
out["days"] = "" if n is None else n
out["daysError"] = err or ""
return json.dumps(out)
}

/// GET /lot/:code : what a scanned lot label answers
/// GET /lot?code=...&gtin=... : the same, for input with slashes in it (a pasted GS1 link)
ClassMethod LotQ() As %Status
{
	quit ..Lot($get(%request.Data("code",1)))
}

ClassMethod Lot(code As %String) As %Status
{
	set t0 = $zhorolog
	set site = $get(%request.Data("site",1))
	if site '= "" {
		&sql(SELECT COUNT(*) INTO :n FROM SC_Data.ProductInventory WHERE siteLocationId = :site)
		if 'n { set %response.Status = "404 Not Found"  write {"found":false, "error":"unknown site", "site":(site), "message":("Floor Loop has no stock at "_site_". It covers LOC-WARE-001, CrunchCo's DC in Harrisburg PA.")}.%ToJSON()  quit $$$OK }
	}
	if $zstrip(code,"<>W") = "" { set %response.Status = "400 Bad Request"  write {"found":false, "code":"", "message":"Type the lot code: the 8 characters after LOT on the label, e.g. 1c9129bd."}.%ToJSON()  quit $$$OK }
	set v = ##class(FloorLoop.FEFO).Verdict(code, $get(%request.Data("gtin",1)))
	set v.ms = $fnumber(($zhorolog - t0) * 1000, "", 2)
	do ..LogScan("lot", code, v.verdict, v.ms)
	// ?soft=1: the web page asks lot-or-item in one box, so a miss there is an answer, not an error
	if 'v.found, '%request.Get("soft") set %response.Status = "404 Not Found"
	write v.%ToJSON()
	quit $$$OK
}

/// GET /lines/:key : one open line, or why it is not open (done already, or no such line)
ClassMethod Line(key As %String) As %Status
{
	do ..Reopen()
	set host = ..Host(), all = {}.%FromJSON(..Freshen(..LinesCached(host), host)), it = all.lines.%GetIterator(), found = ""
	while it.%GetNext(.i, .l) { if $zconvert(l.key,"U") = $zconvert(key,"U") { set found = l, key = l.key  quit } }
	if $isobject(found) {
		set:found.done found.message = $select(found.accepted:"Closed as a decision: someone accepted the risk and nothing was fixed, so the money stays at stake. Undo puts the line back on the list.", 1:"Done: someone marked it done and its SCO Issue is closed. Nothing more to do here.")
		write found.%ToJSON()  quit $$$OK
	}
	if ..WasDone(key) { write {"key":(key), "done":true, "message":"Someone marked it done and its SCO Issue is closed. Nothing more to do here."}.%ToJSON()  quit $$$OK }
	set %response.Status = "404 Not Found"
	write {"key":(key), "error":"no line", "message":("No line "_key_" on the list. Check the QR code, or open the list on the main page.")}.%ToJSON()
	quit $$$OK
}

ClassMethod WasDone(key As %String) As %Boolean
{
	&sql(SELECT COUNT(*) INTO :n FROM FloorLoop_Data.Scan WHERE kind = 'line' AND code = :key AND result %STARTSWITH 'closed')
	quit +$get(n)
}

/// The list's own spelling of a line key typed in any case (keys like T-83cec37e mix cases).
ClassMethod Canon(key As %String) As %String [ Language = python ]
{
import floorloop.lines as L
k = (key or "").strip()
return next((l["key"] for l in L.build("") if l["key"].upper() == k.upper()), k)
}

ClassMethod Lines() As %Status
{
	do ..Reopen()
	set host = ..Host()
	write ..Freshen(..LinesCached(host), host)
	quit $$$OK
}

/// A line whose cached options are still being worked out is read again from SCO's own record of its issue analysis, so the
/// page offers the options as soon as SCO has them (whatever the cache missed: an Undo racing a Done, a rebuild cut short).
ClassMethod Freshen(json As %String, host As %String) As %String
{
	quit:json="" json
	set changed = 0
	try {
		set all = {}.%FromJSON(json), it = all.lines.%GetIterator()
		while it.%GetNext(.i, .l) {
			// an order line names SCO's current scenario run: a fresh run started since the list was built is read in, and a
			// done line shows the run as SCO resolved it with the option picked (not the cached state from before the Done)
			if (l.kind = "order") && $isobject(l.objects) && $isobject(l.facts) {
				set part = l.objects.%Get(0), cur = ""
				try { set cur = {}.%FromJSON($get(^FloorLoop("sam", "run", part), "{}")).run } catch { }
				set have = $select($isobject(l.facts.sam):l.facts.sam, 1:{})
				if (cur '= "") && ((have.run '= cur) || $select(l.done:(have.status '= "Resolved"), 1:(have.status '= "Complete"))) {
					try { set sm = ..SamSummary(part)  if sm '= "" { set sm = {}.%FromJSON(sm)  if (sm.status '= have.status) || (sm.run '= have.run) || (sm.chosen '= have.chosen) { set l.facts.sam = sm, changed = 1 } } } catch { }
				}
			}
			continue:l.done||'$isobject(l.analysis)||(l.analysis.status="workflow")||'$isobject(l.issues)||'l.issues.%Size()
			set uid = l.issues.%Get(0), id = "", st = ""
			&sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
			continue:SQLCODE
			&sql(SELECT TOP 1 status INTO :st FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = :id AND processName = 'FloorLoop Line Analysis' ORDER BY ID DESC)
			continue:SQLCODE||(st'="workflow")
			set a2 = {}.%FromJSON(..AnalysisFor(id))
			continue:a2.status'="workflow"
			set l.analysis = a2, changed = 1
			if (l.kind = "order") && $isobject(l.objects) && $isobject(l.facts) { try { set sm = ..SamSummary(l.objects.%Get(0))  set:sm'="" l.facts.sam = {}.%FromJSON(sm) } catch { } }
		}
		if changed {
			set out = all.%ToJSON()
			// the next reader gets it at once: kept in the cache unless the cache changed meanwhile
			lock +^FloorLoop("linesCache", host):1
			if $test { set c = $get(^FloorLoop("linesCache", host))  set:$listget(c, 2)=json ^FloorLoop("linesCache", host) = $listbuild($listget(c, 1), out)  lock -^FloorLoop("linesCache", host) }
			set json = out
		}
	} catch { }
	quit json
}

/// The state of the part's current SCO scenario analysis run ("" when there is none); a run resolved by a Done that was
/// undone since gets a fresh one first.
ClassMethod SamStatus(part As %String) As %String [ Language = python ]
{
import floorloop.sam as S
try:
    S.ensure(part)
    s = S.summary(part)
    return (s or {}).get("status") or ""
except Exception:
    return ""
}

ClassMethod SamSummary(part As %String) As %String [ Language = python ]
{
import json, floorloop.sam as S
s = S.summary(part)
return json.dumps(s, default=str) if s else ""
}

/// The list only changes when an Issue does or the hourly run reruns: keep the last answer per host until then.
ClassMethod CacheFP() As %String
{
	quit ..Fingerprint()_"|"_$get(^FloorLoop("reopenMinutes"), $system.Util.GetEnviron("FLOORLOOP_REOPEN_MINUTES"))
}

/// After a Done (or an Undo, done = 0): mark that one line done (or open) in every cached list (nothing else on the list
/// changes), so no visitor waits for a rebuild. A list that was already behind before this change is patched as well and
/// rebuilt in the background; a cached list is never dropped, so a reader always has one to show.
ClassMethod PatchDone(key As %String, fpBefore As %String, sco As %DynamicObject, done As %Boolean = 1)
{
	set host = ""
	for {
		set host = $order(^FloorLoop("linesCache", host))  quit:host=""
		set ok = 0, same = 0
		lock +^FloorLoop("linesCache", host):3
		if $test {
			try {
				set c = $get(^FloorLoop("linesCache", host))
				if $listget(c, 2) '= "" {
					set all = {}.%FromJSON($listget(c, 2)), it = all.lines.%GetIterator()
					while it.%GetNext(.i, .l) {
						continue:$zconvert(l.key, "U")'=$zconvert(key, "U")
						if done {
							do l.%Set("done", 1, "boolean")  set l.doneAt = sco.closed, l.sco = sco  do l.%Set("accepted", (sco.note [ "accepted the risk"), "boolean")
							if $isobject(l.analysis) && (sco.option '= "") { set l.analysis.status = "completed", l.analysis.chosen = sco.option }
						}
						else {
							do l.%Set("done", 0, "boolean")  do l.%Set("accepted", 0, "boolean")  do l.%Set("doneAt", "", "null")  set l.acted = []  set n = $select($isobject(l.issues):l.issues.%Size(), 1:0), l.sco = {"open":(n), "total":(n)}
							// SCO analyses the reopened Issues again: the page says so until the rebuilt list has the new options
							if $isobject(l.analysis) { set l.analysis.status = "created"  do l.analysis.%Set("chosen", "", "null") }
							// a part order undone: its replay is the plan without the order until FloorLoop.cover runs again (seconds)
							if $isobject(l.facts) && (+l.facts.ordered > 0) {
								set l.facts.ordered = 0, l.facts.lostAfter = l.facts.lost
								if $isobject(l.facts.series) { set l.facts.series.lostAfter = l.facts.series.lost, l.facts.series.usableAfter = l.facts.series.usable }
							}
						}
						set ok = 1  quit
					}
					// an Undo: the patched list is the list (the line open, its options being worked out); the next change rebuilds it
					set same = $select(done:($listget(c, 1) = fpBefore), 1:($listget(c, 1) '= ""))
					set:ok ^FloorLoop("linesCache", host) = $listbuild($select(same:..CacheFP(), 1:""), all.%ToJSON())
				}
			} catch { set ok = 0 }
			lock -^FloorLoop("linesCache", host)
		}
		job:'same ##class(FloorLoop.REST).WarmLines(host)
	}
}

/// What a pick did in SCO's data (a purchase order, lots on hold), shown on its line in every cached list at once.
ClassMethod PatchActed(uid As %String, act As %String)
{
	set host = ""
	for {
		set host = $order(^FloorLoop("linesCache", host))  quit:host=""
		lock +^FloorLoop("linesCache", host):3
		continue:'$test
		try {
			set c = $get(^FloorLoop("linesCache", host)), ok = 0
			if $listget(c, 2) '= "" {
				set all = {}.%FromJSON($listget(c, 2)), it = all.lines.%GetIterator()
				while it.%GetNext(.i, .l) {
					continue:'$isobject(l.issues)
					set j = l.issues.%GetIterator()
					while j.%GetNext(.k, .u) { if u = uid { set ok = 1  quit } }
					continue:'ok
					set l.acted = [({}.%FromJSON(act))]
					// a part order: the replay with the floor's order (FloorLoop.cover ran in Act, before this patch)
					if (l.kind = "order") && $isobject(l.objects) {
						set part = l.objects.%Get(0), f = "", s = ""
						&sql(SELECT facts, series INTO :f, :s FROM FloorLoop_Data.PartOrder WHERE part = :part)
						if 'SQLCODE && (f '= "") { try { set fo = {}.%FromJSON(f)  set:s'="" fo.series = {}.%FromJSON(s)  set:$isobject(l.facts)&&$isobject(l.facts.sam) fo.sam = l.facts.sam  set l.facts = fo } catch { } }
					}
					quit
				}
				set:ok ^FloorLoop("linesCache", host) = $listbuild($listget(c, 1), all.%ToJSON())
			}
		} catch { }
		lock -^FloorLoop("linesCache", host)
	}
}

/// Every cached list is behind (an Issue changed in a way a patch can't show): keep serving it and rebuild it in the background.
ClassMethod MarkStale()
{
	set host = ""
	for {
		set host = $order(^FloorLoop("linesCache", host))  quit:host=""
		set c = $get(^FloorLoop("linesCache", host))
		set:$listget(c, 2)'="" ^FloorLoop("linesCache", host) = $listbuild("", $listget(c, 2))
		job ##class(FloorLoop.REST).WarmLines(host)
	}
}

/// The last list built for this host, even if an Issue changed since (no rebuild): which Issues sit behind which line.
ClassMethod CachedLines(host As %String) As %String
{
	quit $listget($get(^FloorLoop("linesCache", host)), 2)
}

/// The list for this host. When an Issue changed since the last build, one process rebuilds it; a reader (fresh = 0) gets
/// the last list at once meanwhile (at most a moment behind) and the rebuild runs in the background, so a busy one-CPU
/// demo machine never runs several rebuilds at the same time. fresh = 1 waits for the rebuilt list.
ClassMethod LinesCached(host As %String, fresh As %Boolean = 0, wait As %Integer = 55) As %String
{
	set fp = ..CacheFP(), c = $get(^FloorLoop("linesCache", host))
	if ($listget(c, 1) = fp) && ($listget(c, 2) '= "") quit $listget(c, 2)
	// a reset is rebuilding every Issue (about a minute): the last whole list until it is done
	if $data(^FloorLoop("resetting")) && ($zhorolog - ^FloorLoop("resetting") < 400) && ($listget(c, 2) '= "") quit $listget(c, 2)
	if 'fresh && ($listget(c, 2) '= "") { job ##class(FloorLoop.REST).WarmLines(host)  quit $listget(c, 2) }
	// one list build at a time on the whole machine (a build takes the one CPU for seconds); another host's list comes from it
	lock +^FloorLoop("linesBuildAll"):wait
	set ok = $test
	// waited long enough for another process's rebuild: the last list (a moment behind) rather than another rebuild
	if 'ok { set c = $get(^FloorLoop("linesCache", host))  quit:$listget(c, 2)'="" $listget(c, 2) }
	try {
		// another process may have built it while this one waited
		set fp = ..CacheFP(), c = $get(^FloorLoop("linesCache", host))
		if ($listget(c, 1) = fp) && ($listget(c, 2) '= "") { set json = $listget(c, 2) }
		else {
			// another host's list built on the same data is this list with this host in the QR links: no second build
			set json = "", o = ""
			for { set o = $order(^FloorLoop("linesCache", o), 1, oc)  quit:o=""  if (o '= host) && ($listget(oc, 1) = fp) && ($listget(oc, 2) '= "") { set json = $replace($listget(oc, 2), """url"": """_o_"/floorloop/m.html#l=", """url"": """_host_"/floorloop/m.html#l=")  quit } }
			if json = "" {
				set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
				set json = ..LinesJSON(host)
				do ##class(FloorLoop.Util).Prof("lines.build", pc, pt)
			}
			set c2 = $get(^FloorLoop("linesCache", host))
			// a Done patched the list while this one was being built: keep the patched list (the next read rebuilds)
			if (c2 '= c) && ($listget(c2, 2) '= "") { set json = $listget(c2, 2) }
			else { set ^FloorLoop("linesCache", host) = $listbuild(fp, json) }
		}
	} catch e { lock:ok -^FloorLoop("linesBuildAll")  throw e }
	lock:ok -^FloorLoop("linesBuildAll")
	quit json
}

/// Rebuild one cube after a Done, then drop the cached KPI values so the next read has the new count.
ClassMethod BuildCube(cube As %String)
{
	set ^FloorLoop("building", cube) = ..Now()
	// a KPI rerun must never read a cube half built (SCO would close the Issues it can't see as no longer valid)
	lock +^FloorLoop("cubeKpi"):120
	set ok = $test
	try { do ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0) } catch {}
	lock:ok -^FloorLoop("cubeKpi")
	kill ^FloorLoop("building", cube)  set ^FloorLoop("dashCache", "fp") = ""
}

ClassMethod Now() As %Integer
{
	quit $piece($horolog, ",", 1) * 86400 + $piece($horolog, ",", 2)
}

/// A cube behind a KPI is being rebuilt (for at most two minutes): its KPI reads 0 until it is done.
ClassMethod Building() As %Boolean
{
	set c = "", now = ..Now(), on = 0
	for { set c = $order(^FloorLoop("building", c), 1, t)  quit:c=""  if now - t < 120 { set on = 1 } else { kill ^FloorLoop("building", c) } }
	quit on
}

/// One reopened Issue gets a new SCO issue analysis at once; SCO's status check runs every second until its options wait in
/// Workflow, then the cached lists are rebuilt so the page shows them.
/// A Done on this line succeeded in the last 60 s (the cached list may not show it yet). Older marks are ignored, so a
/// line can never stay locked as "done" by a mark alone.
ClassMethod RecentlyDone(lk As %String) As %Boolean
{
	set t = $get(^FloorLoop("doneKey", lk))
	quit (t '= "") && ($zdatetime($ztimestamp, -2) - t < 60)
}

ClassMethod ReAnalyse(uid As %String)
{
	try {
		do ##class(FloorLoop.Setup).EnsureCSP()
		set proc = "FloorLoop Line Analysis", id = ""
		&sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
		quit:SQLCODE
		do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET processName = ? WHERE ID = ?", proc, id)
		set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
		set r = ##class(SC.Core.API.KPI.IssueApiImpl).RunIssueAnalysis(uid, {"processName":(proc)}, .code)
		do ##class(FloorLoop.Util).Prof("reanalyse.run", pc, pt)
		set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
		for i=1:1:60 {
			hang 1
			set st = ""
			&sql(SELECT TOP 1 status INTO :st FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = :id AND processName = :proc ORDER BY ID DESC)
			quit:st="workflow"
			do ##class(SC.Core.Tasks.CheckIssueAnalysisStatus).%New().OnTask()
		}
		do ##class(FloorLoop.Util).Prof("reanalyse.wait", pc, pt)
		do ..MarkStale()
	} catch e { set ^FloorLoop("reAnalyseErr") = e.DisplayString() }
}

/// Heavy follow-up work after a Done or an Undo (cube builds, the plan replay, SCO's KPI rerun, the inbox tasks) runs in one
/// process, 6 s after the last change, so taps close together share it and the one-CPU demo machine stays responsive.
ClassMethod Kick(cube As %String, undo As %Boolean = 0)
{
	set ^FloorLoop("cubeDirty", cube) = 1, ^FloorLoop("settleAt") = $zhorolog
	set:undo ^FloorLoop("settleUndo") = 1
	lock +^FloorLoop("settle"):0
	if $test { lock -^FloorLoop("settle")  job ##class(FloorLoop.REST).Settle() }
}

ClassMethod Settle()
{
	lock +^FloorLoop("settle"):0  else  quit
	try {
		for round=1:1:20 {
			for { set w = 6 - ($zhorolog - $get(^FloorLoop("settleAt"), 0))  quit:w<=0  hang $select(w>1:1, 1:w) }
			set at = $get(^FloorLoop("settleAt")), undo = $get(^FloorLoop("settleUndo"))
			kill ^FloorLoop("settleUndo")
			if undo {
				set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog  try { do ##class(FloorLoop.Setup).Cover(0) } catch { }  do ##class(FloorLoop.Util).Prof("settle.cover", pc, pt)
				set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog  try { do ##class(FloorLoop.Setup).RaiseIssues(0) } catch { }  do ##class(FloorLoop.Util).Prof("settle.raiseIssues", pc, pt)
				set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog  try { do ##class(FloorLoop.Interop.Tasks).OpenAll() } catch { }  do ##class(FloorLoop.Util).Prof("settle.openAll", pc, pt)
			} else {
				lock +^FloorLoop("cubeKpi"):120
				set ok = $test
				set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
				set c = "" for { set c = $order(^FloorLoop("cubeDirty", c))  quit:c=""  kill ^FloorLoop("cubeDirty", c)  try { do ##class(%DeepSee.Utils).%BuildCube(c, 0, 0) } catch { }  kill ^FloorLoop("building", c) }
				do ##class(FloorLoop.Util).Prof("settle.cubes", pc, pt)
				lock:ok -^FloorLoop("cubeKpi")
			}
			set ^FloorLoop("dashCache", "fp") = ""
			quit:($get(^FloorLoop("settleAt"))=at)&&'$data(^FloorLoop("settleUndo"))&&'$data(^FloorLoop("cubeDirty"))
		}
	} catch e { set ^FloorLoop("settleErr") = e.DisplayString() }
	lock -^FloorLoop("settle")
}

ClassMethod AfterUndo(cube As %String)
{
	// one cube build and KPI rerun after another, never two at once (see BuildCube)
	// a part order undone: the plan is replayed without it (FloorLoop.cover), off the floor's request
	try { do ##class(FloorLoop.Setup).Cover(0) } catch { }
	try { do ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0) } catch { }
	kill ^FloorLoop("building", cube)  set ^FloorLoop("dashCache", "fp") = ""
	try { do ##class(FloorLoop.Setup).RaiseIssues(0) } catch { }
	do ##class(FloorLoop.Interop.Tasks).OpenAll()
}

ClassMethod WarmLines(host As %String)
{
	// one rebuild at a time: a rebuild already running covers this one
	lock +^FloorLoop("linesBuild", host):0  else  quit
	try { do ..LinesCached(host, 1) } catch { }
	lock -^FloorLoop("linesBuild", host)
}

/// Fill the caches once (the demo image does this at build time, so a machine waking from idle answers at once).
ClassMethod Prewarm(host As %String) As %Status
{
	set t0 = $zhorolog
	do ..LinesCached(host)
	// SCO's issue analysis for the lines that have none yet (after a cold start: the Issues raised at build time)
	job ##class(FloorLoop.Setup).Analyse()
	do ..DashboardJSON()
	for kind = "sheet", "labels" { do ..CachedPDF(kind, host) }
	// the IRIS BI dashboard PDF the page links (its widget queries and the PDF itself, so the first print after a wake is quick)
	do ..WarmPrint()
	write "prewarm ", host, " ", $justify($zhorolog - t0, 0, 1), " s", !
	quit $$$OK
}

ClassMethod LinesJSON(host As %String) As %String [ Language = python ]
{
import json, iris, floorloop.lines as L
return json.dumps({"lines": L.build(host), "asOf": L.asof().strftime("%Y-%m-%d"), "reopenMinutes": int(iris.gref("^FloorLoop").get(["reopenMinutes"]) or __import__("os").environ.get("FLOORLOOP_REOPEN_MINUTES") or 0)}, default=str)
}

/// POST /lines/:key/done  {"by":"phone"} : the floor did it; record it and close the SCO issues behind the line.
ClassMethod Done(key As %String) As %Status
{
	set t0 = $zhorolog
	set body = {}, raw = ""
	try { set:$isobject(%request.Content) raw = %request.Content.Read(32000) } catch {}
	// the body arrives as UTF-8 bytes: decode it, so a dash or an accent in a note reaches SCO as typed
	try { set raw = $zconvert(raw, "I", "UTF8") } catch {}
	if $zstrip(raw, "<>W") '= "" {
		try { set body = {}.%FromJSON(raw) } catch { set body = "" }
		if '$isobject(body) || 'body.%IsA("%DynamicObject") { set %response.Status = "400 Bad Request"  write {"key":(key), "error":"bad body", "message":"Send JSON like {\"option\": \"A\", \"note\": \"...\"} (option is required when the line has SCO options). Nothing was closed."}.%ToJSON()  quit $$$OK }
	}
	// who closed it: one of the app's own channels, never free text from the internet
	set byIn = body.by, by = $zconvert(byIn, "L")  set:'$listfind($listbuild("web", "phone", "qr", "sheet"), by) by = "api"
	// tags are dropped with their text inside the brackets, then any stray bracket
	// (the web gateway hands "&" over as "&amp;": the note goes to SCO as typed)
	set note = $translate($zstrip(##class(%Regex.Matcher).%New("<[^>]*>", $zconvert(body.note, "I", "HTML")).ReplaceAll(""), "<>W"), "<>", "")
	// who on the floor did it (optional, typed once and kept on the device): goes into SCO's resolutionUser and the note
	set who = $zstrip($translate($extract(##class(%Regex.Matcher).%New("<[^>]*>", body.who).ReplaceAll(""), 1, 30), "<>""&\/{}[]", ""), "<>WC")
	// a caller that puts a name in "by" (not one of the app's channels) gets that name on SCO's record
	if (who = "") && (by = "api") && '$listfind($listbuild("", "floor", "api"), $zconvert(byIn, "L")) { set who = $zstrip($translate($extract(##class(%Regex.Matcher).%New("<[^>]*>", byIn).ReplaceAll(""), 1, 30), "<>""&\/{}[]", ""), "<>WC") }
	if $length(note) > 200 { set %response.Status = "400 Bad Request"  write {"key":(key), "error":"note too long", "length":($length(note)), "max":200, "message":("The note is "_$length(note)_" characters; SCO keeps at most 200. Shorten it and tap Done again. Nothing was closed.")}.%ToJSON()  quit $$$OK }
	// the option the floor picked among SCO's action scenarios for this line (A, B, C); none: the recommended one
	set option = $zconvert($extract($zstrip(body.option, "*E'A"), 1, 2), "U")
	set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
	// the work runs in its own process: the answer comes within a few seconds, or as 202 "on its way" when the demo machine is
	// busy (the page then shows the steps as SCO does them); a slow machine never leaves the caller on a proxy timeout
	set tok = $system.Util.CreateGUID()
	job ##class(FloorLoop.REST).DoneJob(tok, key, by, who, note, ..Host(), option)
	set r = ..Await(tok, 12)
	do ##class(FloorLoop.Util).Prof("http.done", pc, pt)
	if r = "" { set %response.Status = "202 Accepted"  write {"key":(key), "pending":true, "option":{"n":(option)}, "message":"Sent to SCO's issue workflow; the line reads done in a moment."}.%ToJSON()  quit $$$OK }
	do ..Answer(r)
	quit $$$OK
}

ClassMethod DoneJob(tok As %String, key As %String, by As %String, who As %String, note As %String, host As %String, option As %String)
{
	set r = ""
	try { set r = ..CloseLine(key, by, who, note, host, option) } catch e {
		// a busy demo machine can fail a step (a read racing SCO's own rewrite of the line): try once more, then say so plainly
		set ^FloorLoop("doneErr") = $zdatetime($ztimestamp, 3)_" "_e.DisplayString()
		hang 1
		try { set r = ..CloseLine(key, by, who, note, host, option) } catch e2 {
			set ^FloorLoop("doneErr", 2) = $zdatetime($ztimestamp, 3)_" "_e2.DisplayString()
			set r = {"http":503, "body":{"key":(key), "busy":true, "message":"The demo server is busy and this Done did not finish. Look at the line again in a few seconds; tap Done again if it is still open."}}
		}
	}
	// SCO's issue workflow closes the Issues in its own process a few seconds after the call: answer once SCO's data says closed (8 s at most)
	try {
		set b = r.body
		if (r.http = 200) && $isobject(b) && $isobject(b.issues) && (+b.closed > 0) {
			set open = 0
			for k = 1:1:16 {
				set open = 0, it = b.issues.%GetIterator()
				while it.%GetNext(.i, .u) { set st = ""  &sql(SELECT status INTO :st FROM SC_Data.Issue WHERE uid = :u)  set:('SQLCODE)&&(st'="closed") open = open + 1 }
				quit:'open
				hang 0.5
			}
			set b.scoStatus = $select(open:"closing", 1:"closed")
		}
	} catch { }
	set ^FloorLoop("res", tok) = r.%ToJSON(), ^FloorLoop("res", tok, "t") = $zhorolog
}

/// Undo a Done tapped by mistake: the line goes back on the list, SCO raises its Issues again and the Workflow inbox gets its task back.
/// The work runs in its own process; the answer comes within a few seconds, or as 202 "on its way" when the demo machine is
/// busy (the page then waits for the line to read open). A slow machine never leaves the caller on a proxy timeout.
ClassMethod Undo(key As %String) As %Status
{
	set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
	set tok = $system.Util.CreateGUID()
	job ##class(FloorLoop.REST).UndoJob(tok, key, ..Host())
	set r = ..Await(tok, 6)
	do ##class(FloorLoop.Util).Prof("http.undo", pc, pt)
	if r = "" { set %response.Status = "202 Accepted"  write {"key":(key), "pending":true, "message":"Undo is on its way through SCO; the line reads open again in a moment."}.%ToJSON()  quit $$$OK }
	do ..Answer(r)
	quit $$$OK
}

ClassMethod UndoJob(tok As %String, key As %String, host As %String)
{
	// one Done or Undo per line at a time: a second tap waits for the first and then finds the line open
	set lk = $zconvert(key, "U"), r = ""
	lock +^FloorLoop("closing", lk):30
	if '$test { set ^FloorLoop("res", tok) = {"http":409, "body":{"key":(key), "busy":true, "message":"Someone is changing this line right now. Look again in a few seconds; nothing was undone by this tap."}}.%ToJSON()  quit }
	kill ^FloorLoop("doneKey", lk)
	// a busy demo machine can fail a step (a read racing SCO's own rewrite of the line): try once more, then say so plainly
	try { set r = ..Undo2(key, host) } catch e {
		set ^FloorLoop("undoErr") = $zdatetime($ztimestamp, 3)_" "_e.DisplayString()
		hang 1
		try { set r = ..Undo2(key, host) } catch e2 {
			set ^FloorLoop("undoErr", 2) = $zdatetime($ztimestamp, 3)_" "_e2.DisplayString()
			set r = {"http":503, "body":{"key":(key), "busy":true, "message":"The demo server is busy and this Undo did not finish. Look at the line again in a few seconds and tap Undo again if it still reads done."}}
		}
	}
	lock -^FloorLoop("closing", lk)
	set ^FloorLoop("res", tok) = r.%ToJSON(), ^FloorLoop("res", tok, "t") = $zhorolog
}

/// Waits up to secs for a job's answer ({http, body}); "" when it is not in yet.
ClassMethod Await(tok As %String, secs As %Integer) As %DynamicObject
{
	set t0 = $zhorolog, r = ""
	for { if $data(^FloorLoop("res", tok)) { set r = {}.%FromJSON(^FloorLoop("res", tok))  kill ^FloorLoop("res", tok)  quit }  quit:$zhorolog-t0>secs  hang 0.1 }
	// answers nobody waited for are dropped after an hour
	set o = "" for { set o = $order(^FloorLoop("res", o))  quit:o=""  kill:(($zhorolog-$get(^FloorLoop("res",o,"t"),$zhorolog))>3600) ^FloorLoop("res", o) }
	quit r
}

ClassMethod Answer(r As %DynamicObject)
{
	if r.http = 503 { set %response.Status = "503 Service Unavailable"  do %response.SetHeader("Retry-After", "5") }
	set:r.http=404 %response.Status = "404 Not Found"
	set:r.http=400 %response.Status = "400 Bad Request"
	set:r.http=409 %response.Status = "409 Conflict"
	write r.body.%ToJSON()
}

ClassMethod Undo2(key As %String, host As %String) As %DynamicObject
{
	set t0 = $zhorolog, line = ""
	// which Issues, objects and kind sit behind a line only change with the hourly run: the last list built is enough
	// (a fresh rebuild here made Undo wait 10 to 40 s on a busy demo machine)
	for src = ..CachedLines(host), "" {
		set:src="" src = ..LinesCached(host, 1, 8)
		continue:src=""
		set all = {}.%FromJSON(src), it = all.lines.%GetIterator()
		while it.%GetNext(.i, .l) { if $zconvert(l.key, "U") = $zconvert(key, "U") { set line = l  quit } }
		quit:$isobject(line)
	}
	if '$isobject(line) quit {"http":404, "body":{"error":("no line "_key), "message":("No line "_key_" on the list.")}}
	// a line can look open while its Done is still closing Issues (SCO's workflow call runs in its own process) or after
	// some of its Issues closed: Undo then reopens what was closed instead of saying the line is open
	if 'line.done {
		set part = $isobject(line.sco) && (line.sco.open < line.sco.total), it = line.issues.%GetIterator()
		while it.%GetNext(.k, .uid) { set:$data(^FloorLoop("completing", uid)) part = 1 }
		if 'part quit {"http":200, "body":{"key":(line.key), "already":true, "message":("Line "_line.n_" is open already.")}}
	}
	// a pick still on its way through SCO's completeissueworkflow (a few seconds) lands first, so it can't close the Issue again after the reopen
	set t1 = $zhorolog
	for {
		set busy = 0, it = line.issues.%GetIterator()
		while it.%GetNext(.k, .uid) { set:$data(^FloorLoop("completing", uid)) busy = 1 }
		quit:'busy||($zhorolog - t1 > 10)
		hang 0.1
	}
	set res = {}.%FromJSON(##class(FloorLoop.Setup).UndoPy(line.kind, line.objects.%ToJSON()))
	// an order or a hold its pick made in SCO's data goes too
	do ##class(FloorLoop.Interop.LineAnalysis).Unact(line.issues.%ToJSON())
	// the same SCO Issues open again: what the Done wrote on them stays in the resolution note, after the reopening.
	// Not while a KPI rerun is between its cube build and its Issue update (it would close them again)
	// (no wait: if a rerun holds the lock, it reopens these again after its update; see Setup.RaiseIssues)
	lock +^FloorLoop("cubeKpi"):0
	set kl = $test
	set at = $zdatetime($ztimestamp, 3, 1, 3), it = line.issues.%GetIterator(), res.issues = []
	while it.%GetNext(.k, .uid) {
		set id = ""
		&sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
		continue:SQLCODE
		set issue = ##class(SC.Data.Issue).%OpenId(id)
		continue:'$isobject(issue)||(issue.status="open")
		set issue.resolutionNote = $extract("Reopened "_$translate($piece(at,".",1),"T"," ")_" UTC with Undo on the page. Before that: "_issue.resolutionNote, 1, 512)
		set issue.status = "open", issue.closeTime = "", issue.resolutionUser = "", issue.resolutionType = "", issue.lastUpdatedTime = at
		do issue.%Save()
		do res.issues.%Push(uid)
		set ^FloorLoop("reopened", uid) = $zhorolog
	}
	lock:kl -^FloorLoop("cubeKpi")
	// the line open again in every cached list at once (the page's next read is quick); a full rebuild follows in the background
	do ..PatchDone(line.key, "", {}, 0)
	// the KPI cube, SCO's KPI issue rerun (which queues SCO's issue analysis of the reopened Issues: new options) and the
	// line's task in the inbox come back in their own process, so the floor never waits for them; the KPI tiles wait for the cube
	set ^FloorLoop("building", res.cube) = ..Now(), ^FloorLoop("cubeDirty", res.cube) = 1
	// SCO's issue analysis of the reopened line starts now, not after the cube and the KPI rerun (that took a minute or more)
	if res.issues.%Size() job ##class(FloorLoop.REST).ReAnalyse(res.issues.%Get(0))
	do ..Kick(res.cube, 1)
	set ms = $fnumber(($zhorolog - t0) * 1000, "", 1)
	do ..LogScan("undo", line.key, "reopened "_res.n, ms)
	quit {"http":200, "body":{"key":(line.key), "reopened":(res.n), "issues":(res.issues), "message":("Line "_line.n_" is open again: SCO reopened its "_$select(res.issues.%Size()=1:"Issue", 1:res.issues.%Size()_" Issues")_"."), "ms":(ms)}}
}

/// Close the SCO Issues behind one line of the list: from the page or phone (Done), or from the line's task in SCO's Workflow inbox (by = "inbox").
/// Returns {http, body}.
ClassMethod CloseLine(key As %String, by As %String, who As %String = "", note As %String = "", host As %String = "", option As %String = "") As %DynamicObject
{
	// one Done per line at a time: a second tap (or a second visitor) waits for the first, then reads the line as done
	set lk = $zconvert(key, "U"), task = ""
	lock +^FloorLoop("closing", lk):8
	set ok = $test
	// the first tap is still closing it: never a second close (the first one's answer says what happened)
	if 'ok {
		if ..RecentlyDone(lk) quit {"http":200, "body":{"key":(key), "already":true, "closed":0, "message":"Already done: someone marked this line done and its SCO Issue is closed."}}
		quit {"http":409, "body":{"key":(key), "busy":true, "message":"Someone is closing this line right now. Look again in a few seconds; nothing was changed by this tap."}}
	}
	// done a moment ago (the cached list may not show it yet): the same answer as a done line
	if ..RecentlyDone(lk) { lock -^FloorLoop("closing", lk)  quit {"http":200, "body":{"key":(key), "already":true, "closed":0, "message":"Already done: someone marked this line done and its SCO Issue is closed."}} }
	try { set r = ..CloseLine1(key, by, who, note, host, option, .task) } catch e { lock -^FloorLoop("closing", lk)  throw e }
	if (r.http = 200) && (+r.body.closed > 0) { set ^FloorLoop("doneKey", lk) = $zdatetime($ztimestamp, -2) }
	lock -^FloorLoop("closing", lk)
	// the line's task in SCO's Workflow inbox is done too (its business process then finds the Issues closed)
	if task '= "" { try { do ##class(FloorLoop.Interop.Tasks).Complete($list(task, 1), $list(task, 2)) } catch {} }
	quit r
}

ClassMethod CloseLine1(key As %String, by As %String, who As %String, note As %String, host As %String, option As %String, ByRef task As %List) As %DynamicObject
{
	set t0 = $zhorolog
	// find the line in the cached list (the same answer the page shows; rebuilt only when an Issue or the hourly run changes it)
	// a cache made stale by the last Done is still right about which Issues sit behind a line (closed ones are skipped below)
	set line = "", stale = $listget($get(^FloorLoop("linesCache", host)), 2)
	for src = stale, "" {
		set:src="" src = ..LinesCached(host)
		set all = {}.%FromJSON(src), it = all.lines.%GetIterator()
		while it.%GetNext(.i, .l) { if $zconvert(l.key, "U") = $zconvert(key, "U") { set line = l, key = l.key  quit } }
		// a key the list has never had is a 404 at once; a fresh list is built only when there is no cache or the line reads done
		quit:'$isobject(line)&&(src=stale)
		quit:$isobject(line)&&('line.done||(src'=stale))
		set line = ""
	}
	if '$isobject(line) {
		if ..WasDone(key) quit {"http":200, "body":{"key":(key), "already":true, "closed":0, "message":"Already done: someone marked this line done and its SCO Issue is closed."}}
		quit {"http":404, "body":{"error":("no open line "_key), "message":("No line "_key_" on the list. Check the QR code.")}}
	}
	if line.done { set tk = $select($isobject(line.analysis):line.analysis.chosen, 1:"")  quit {"http":200, "body":{"key":(key), "already":true, "closed":0, "taken":(tk), "message":("Already done: someone marked this line done"_$select(tk'="":" with option "_tk, 1:"")_" and its SCO Issue is closed. Your pick was not sent.")}} }
	// a part to order places a purchase order: never on a request that does not name the option
	if (line.kind = "order") && (option = "") && (by '= "inbox") quit {"http":400, "body":{"key":(key), "error":"option required", "message":("This line places a purchase order: send the option you picked, e.g. {""option"": ""A""} (the options are in analysis.options of GET /lines/"_key_"). Nothing was closed.")}}
	// any line with SCO options: a Done names the option it picked (a bare POST closes nothing)
	if (option = "") && (by '= "inbox") && $isobject(line.analysis) && $isobject(line.analysis.options) && line.analysis.options.%Size() quit {"http":400, "body":{"key":(key), "error":"option required", "message":("SCO's analysis gives this line options: send the one you picked, e.g. {""option"": ""A""} (they are in analysis.options of GET /lines/"_key_"). Nothing was closed.")}}
	// an option was picked but the list read here doesn't hold the line's finished analysis yet: read the list fresh once
	// (SCO's own record of the analysis, not a rebuilt list: a rebuild took 30 to 60 s on a busy demo machine)
	if (option '= "") && '($isobject(line.analysis) && (line.analysis.status = "workflow")) && $isobject(line.issues) && line.issues.%Size() {
		set uidA = line.issues.%Get(0), idA = ""
		&sql(SELECT ID INTO :idA FROM SC_Data.Issue WHERE uid = :uidA)
		if 'SQLCODE { set aA = {}.%FromJSON(..AnalysisFor(idA))  set:aA.status="workflow" line.analysis = aA }
	}
	// the option picked among SCO's action scenarios (from the line's SCO issue analysis); none offered: no option
	// an option SCO's analysis of this line doesn't offer is an error, not a silent switch to the recommended one
	if (option '= "") && $isobject(line.analysis) && $isobject(line.analysis.options) && line.analysis.options.%Size() {
		set has = 0, bad = "", it = line.analysis.options.%GetIterator()
		while it.%GetNext(.i, .o) { if o.n=option { set has = 1  set:'o.feasible bad = o } }
		if 'has quit {"http":400, "body":{"key":(key), "error":"no such option", "option":(option), "message":("SCO's analysis of this line has no option "_option_". Nothing was closed.")}}
		if $isobject(bad) quit {"http":400, "body":{"key":(key), "error":"option not feasible", "option":(option), "message":("SCO's analysis marks option "_option_" ("_bad.name_") not feasible here"_$select(bad.data'="":": "_bad.data, 1:"")_" Nothing was closed.")}}
	}
	// an order line's options are priced by SCO's scenario analysis: after an Undo SCO tries them again on a fresh run, and a
	// Done waits for it, so the run SCO resolves is always the one the pick came from
	if (line.kind = "order") && $isobject(line.objects) && line.objects.%Size() {
		set samSt = ..SamStatus(line.objects.%Get(0))
		if (samSt '= "") && (samSt '= "Complete") quit {"http":409, "body":{"key":(key), "busy":true, "message":"SCO's scenario analysis is trying this line's options again on a fresh copy of SCO's data (about a minute after an Undo). Tap Done again in a moment; nothing was changed."}}
	}
	set pick = ..Pick(line, option)
	// an order line acts only through SCO's analysis (its options carry the order): never a bare close that orders nothing.
	// Any other line whose analysis SCO is still (re)doing, after an Undo: wait for it, never close part of the line
	set redo = $isobject(line.analysis) && $listfind($listbuild("created", "running", "queued"), line.analysis.status)
	if ((line.kind = "order") && ('$isobject(line.analysis) || (line.analysis.status '= "workflow"))) || redo {
		set a2 = "", uid0 = $select($isobject(line.issues)&&line.issues.%Size():line.issues.%Get(0), 1:""), id0 = ""
		&sql(SELECT ID INTO :id0 FROM SC_Data.Issue WHERE uid = :uid0)
		if 'SQLCODE { set a2 = {}.%FromJSON(..AnalysisFor(id0)) }
		if '$isobject(a2) || (a2.status '= "workflow") quit {"http":409, "body":{"key":(key), "busy":true, "message":"SCO's issue analysis is still working out this line's options (up to a minute after a reopen, while SCO's scenario analysis runs them again). Tap Done again in a moment; nothing was changed."}}
		set line.analysis = a2, pick = ..Pick(line, option)
	}
	// the list read here has no finished analysis for the line, but SCO may have one waiting: read SCO's own record of it
	if (pick.n = "") && $isobject(line.issues) && line.issues.%Size() {
		set uid = line.issues.%Get(0), id = ""
		&sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
		if 'SQLCODE {
			set a2 = {}.%FromJSON(..AnalysisFor(id))
			if a2.status = "workflow" { set line.analysis = a2, pick = ..Pick(line, option) }
		}
	}
	set res = ..Act(line.kind, line.objects, $select(who'="":$extract(who_" ("_by_")", 1, 80), 1:by), $select((pick.n'="")&&'pick.recommended:"option "_pick.n_": "_pick.name, 1:""))
	set res.key = key, res.kind = line.kind, res.title = line.title, res.issues = line.issues
	set closed = 0, left = 0, total = 0, it = res.issues.%GetIterator(), fpBefore = ..CacheFP()
	set res.option = pick
	// an option that fixes nothing (wait, say nothing, unwrap as usual) closes the Issue as a decision, and the note says the risk stays
	set:pick.n'="" res.note = $select(pick.recommended:res.note_" (SCO option "_pick.n_")", pick.noop:"accepted the risk, nothing fixed (SCO option "_pick.n_": "_pick.name_")", 1:"chose SCO option "_pick.n_": "_pick.name)
	set comment = $extract("Floor Loop: "_res.note_$select(note="":"", $extract(res.note, *)=".":" "_note, 1:". "_note)_" ("_$select(who'="":"by "_who_" ", 1:"")_$case(by, "inbox":"in SCO's Workflow inbox", :"on "_by)_")", 1, 500), user = $extract("Floor Loop ("_by_$select(who'="":": "_who, 1:"")_")", 1, 50), at = $zdatetime($ztimestamp, 3, 1, 3)
	set wf = 0
	while it.%GetNext(.k, .uid) {
		set id = ""
		&sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
		continue:SQLCODE
		set issue = ##class(SC.Data.Issue).%OpenId(id)
		continue:'$isobject(issue)
		set total = total + 1
		continue:issue.status="closed"
		// SCO analysed the Issue and waits in its Workflow for the floor's pick: send it through SCO's own completeissueworkflow
		// (in a job: SCO's call takes about 5 s, and its business process closes the Issue right after; the floor doesn't wait)
		if (issue.status = "workflow") && (pick.n '= "") { set wf = wf + 1, closed = closed + 1, ^FloorLoop("completing", uid) = $zhorolog, ^FloorLoop("completing", uid, "t") = $zdatetime($ztimestamp, -2), ^FloorLoop("completing", uid, "note") = comment, ^FloorLoop("completing", uid, "user") = user, ^FloorLoop("completing", uid, "at") = at  job ##class(FloorLoop.REST).CompleteOption(uid, pick.n, comment, at, user)  continue }
		set sc = ##class(SC.Core.API.KPI.IssueApiImpl).closeIssueWithComment(issue, comment)
		if $$$ISOK(sc) { set closed = closed + 1, issue.closeTime = at, issue.resolutionUser = user  do issue.%Save() }
		else { set left = left + 1 }
	}
	set:wf res.workflow = {"process":"FloorLoop Line Analysis", "via":"SCO completeissueworkflow", "issues":(wf)}
	// the IRIS BI cube catches up in its own process, so the floor never waits for it
	if 'closed && ('left && total || ..WasDone(key)) quit {"http":200, "body":{"key":(key), "already":true, "closed":0, "message":"Already done: someone marked this line done and its SCO Issue is closed."}}
	set ^FloorLoop("building", res.cube) = ..Now()
	// the cube catches up in the one settle process, a few seconds after the last change (taps close together share one build)
	do ..Kick(res.cube, 0)
	// the list changes in this one line only: patch the cached list, so the next page load needs no rebuild
	if 'left { do ..PatchDone(key, fpBefore, {"note":(comment), "user":(user), "closed":(at), "open":0, "total":(total), "option":($select(pick.n'="":pick.n_": "_pick.name, 1:""))}) }
	else { do ..MarkStale() }
	// the line's task in SCO's Workflow inbox: completed by CloseLine once this line is no longer locked
	set:closed&&(by'="inbox") task = $listbuild(key, $select(who'="":who, 1:by))
	// res.note is what the line did; resolutionNote is the full text SCO keeps on the Issue (with the floor's own note)
	set res.closed = closed, res.resolutionNote = comment, res.ms = $fnumber(($zhorolog - t0) * 1000, "", 1)
	do ..LogScan("line", key, "closed "_closed, res.ms)
	quit {"http":200, "body":(res)}
}

/// SCO's latest analysis of one Issue, as the list shows it ({} when there is none).
ClassMethod AnalysisFor(id As %String) As %String [ Language = python ]
{
import json, floorloop.lines as L
return json.dumps(L.analysis([{"ID": id}]) or {}, default=str)
}

/// SCO options that fix nothing: picking one is a decision to live with the risk (analysis.py writes these names).
Parameter NOOPS = "Wait,Wait for the late trucks,Say nothing,Wait for new stock,Work the dock as usual,Unwrap at once,Ship them anyway";

/// The option to send to SCO for a Done: the one asked for if the line's SCO analysis offers it, else its recommended one.
ClassMethod Pick(line As %DynamicObject, option As %String) As %DynamicObject
{
	set a = line.analysis, out = {"n":""}
	quit:'$isobject(a)||'$isobject(a.options) out
	set it = a.options.%GetIterator()
	while it.%GetNext(.i, .o) {
		continue:'o.feasible
		if (option '= "") && (o.n = option) { set out = {"n":(o.n), "name":(o.name), "recommended":(''o.recommended), "noop":($listfind($listfromstring(..#NOOPS), o.name) > 0)}  quit }
		set:o.recommended&&(out.n="") rec = {"n":(o.n), "name":(o.name), "recommended":true}
	}
	quit $select(out.n'="":out, $data(rec):rec, 1:out)
}

/// SCO's completeissueworkflow for one Issue (the call behind POST /api/SC/scbi/v1/completeissueworkflow/:uid), in its own job.
/// SCO's process closes the Issue right after; then the floor's time and name go on it, as for the Issues closed directly.
ClassMethod CompleteOption(uid As %String, option As %String, comment As %String, at As %String = "", user As %String = "")
{
	set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
	set r = ##class(SC.Core.API.KPI.IssueApiImpl).CompleteWorkflow(uid, {"selectedOption":(option), "comment":(comment)}, .code)
	do ##class(FloorLoop.Util).Prof("done.completeWorkflow", pc, pt)
	set ^FloorLoop("completeLog", uid) = $listbuild($zdatetime($ztimestamp, 3, 1, 3), option, $get(code), $select($isobject(r):r.%ToJSON(), 1:r))
	if $get(code)'=200 { kill ^FloorLoop("completing", uid)  quit }
	for k=1:1:600 {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, status FROM SC_Data.Issue WHERE uid = ?", uid)
		quit:'rs.%Next()
		// only the two fields SCO leaves empty (its note and resolution type stay as its process wrote them); after an Undo or a
		// reopen SCO keeps the earlier note, so the floor's note goes in front of it
		if rs.status = "closed" {
			do:at'="" ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET closeTime = ?, resolutionUser = ? WHERE ID = ?", at, user, rs.ID)
			do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET resolutionNote = SUBSTRING(? || COALESCE(' ' || resolutionNote, ''), 1, 512) WHERE ID = ? AND (resolutionNote IS NULL OR NOT (resolutionNote %STARTSWITH 'Floor Loop'))", comment, rs.ID)
			// SCO's workflow call stores the comment HTML-escaped (&amp;): put the floor's own text back
			set e = $zconvert(comment, "O", "HTML")
			if e '= comment {
				set r2 = ##class(%SQL.Statement).%ExecDirect(, "SELECT resolutionNote FROM SC_Data.Issue WHERE ID = ?", rs.ID)
				if r2.%Next() && ($extract(r2.resolutionNote, 1, $length(e)) = e) { do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET resolutionNote = ? WHERE ID = ?", $extract(comment_$extract(r2.resolutionNote, $length(e) + 1, *), 1, 512), rs.ID) }
			}
			quit
		}
		quit:rs.status="open"
		hang 0.2
	}
	kill ^FloorLoop("completing", uid)
}

/// What a Done means in Floor Loop's own tables for one line (its kind and the objects behind it); returns the SCO note and the cube to rebuild.
/// ObjectScript on purpose: a Done may land in a web server job whose Python has not started yet.
ClassMethod Act(kind As %String, objs As %DynamicArray, by As %String, label As %String = "") As %DynamicObject
{
	set now = $zdatetime($ztimestamp, 3), it = objs.%GetIterator()
	// what the floor did: the line's own action, or the other SCO option it chose (label)
	set act = $extract($select(label'="":label, 1:$case(kind, "order":"ordered", "truck":"kept wrapped", "supplier":"called", "damp":"doors shut", "late":"shipped and confirmed", "store":"store called", :"pulled")), 1, 40)
	set sql = $case(kind,
		"truck": "UPDATE FloorLoop_Data.Truck SET action = ?, actionAt = ?, actionBy = ? WHERE shipment = ?",
		"supplier": "UPDATE FloorLoop_Data.SupplierCall SET action = ?, actionAt = ?, actionBy = ? WHERE supplierId = ?",
		"order": "UPDATE FloorLoop_Data.PartOrder SET action = ?, actionAt = ?, actionBy = ? WHERE part = ?",
		"damp": "UPDATE FloorLoop_Data.Damp SET action = ?, actionAt = ?, actionBy = ? WHERE site = ?",
		"late": "UPDATE FloorLoop_Data.LateShip SET action = ?, actionAt = ?, actionBy = ? WHERE site = ?",
		"store": "UPDATE FloorLoop_Data.Promise SET action = ?, actionAt = ?, actionBy = ? WHERE salesOrder = ?",
		: "")
	while it.%GetNext(.i, .o) {
		if sql '= "" { do ##class(%SQL.Statement).%ExecDirect(, sql, act, now, by, o)  continue }
		do ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM FloorLoop_Data.LotAction WHERE lot = ?", o)
		do ##class(%SQL.Statement).%ExecDirect(, "INSERT INTO FloorLoop_Data.LotAction (lot, action, actionAt, actionBy) VALUES (?, ?, ?, ?)", o, act, now, by)
	}
	quit $case(kind,
		"truck": {"note":"will keep the load wrapped on arrival", "cube":"FloorLoopTruck"},
		"supplier": {"note":"supplier called about the late trucks", "cube":"FloorLoopSupplierCall"},
		"order": {"note":"order placed for the part the plan runs short of", "cube":"FloorLoopPartOrder"},
		"damp": {"note":"dock doors kept shut and stock moved away from them", "cube":"FloorLoopSite"},
		"late": {"note":"late orders picked first and deliveries confirmed with the carriers", "cube":"FloorLoopSite"},
		"store": {"note":"store called about the delivery date", "cube":"FloorLoopPromise"},
		: {"note":"lots pulled from the pick face", "cube":"FloorLoopLot"})
}

/// Changes whenever a Floor Loop Issue opens or closes, or the hourly run reruns: what the cached answers are keyed on.
ClassMethod Fingerprint(analyses As %Boolean = 1) As %String
{
	set c = 0, m = ""
	&sql(SELECT COUNT(*), MAX(lastUpdatedTime) INTO :c, :m FROM SC_Data.Issue WHERE triggerObjectId %STARTSWITH 'FloorLoop')
	// SCO's issue analyses: a line shows its options once its analysis waits in Workflow (the paper sheets don't show them)
	if analyses {
		set a = 0, am = ""
		&sql(SELECT COUNT(*), MAX(ID) INTO :a, :am FROM SC_Core_Data_Internal.IssueAnalysis WHERE processName = 'FloorLoop Line Analysis' AND status = 'workflow')
		set m = m_"|"_a_"/"_am
		// an open line whose latest analysis failed or sat unstarted for 90 s: the list is rebuilt once a minute so lines.analysis
		// runs it again (the heal lives in the list build; an unchanged fingerprint would leave the line "working out" for good)
		set z = $ztimestamp, zd = +z, zs = $piece(z, ",", 2) \ 1 - 90  if zs < 0 { set zd = zd - 1, zs = zs + 86400 }
		set cut = $zdatetime(zd_","_zs, 3), st = 0
		&sql(SELECT COUNT(*) INTO :st FROM SC_Core_Data_Internal.IssueAnalysis a
			WHERE a.processName = 'FloorLoop Line Analysis' AND (a.status = 'failed' OR (a.status = 'created' AND a.recordCreatedTime < :cut))
			AND a.ID = (SELECT MAX(b.ID) FROM SC_Core_Data_Internal.IssueAnalysis b WHERE b.issueId = a.issueId AND b.processName = 'FloorLoop Line Analysis')
			AND a.issueId IN (SELECT ID FROM SC_Data.Issue WHERE status = 'open' AND triggerObjectId %STARTSWITH 'FloorLoop'))
		set:st m = m_"|heal"_st_"@"_($zhorolog \ 60)
	}
	// the hourly run rewrites the planner's tables; a rerun on the same data leaves the same sums, so the caches hold
	set (s1, s2, s3, s4, s5, s6) = ""
	&sql(SELECT COUNT(*)||'/'||SUM(lost)||'/'||MIN(stopDate) INTO :s6 FROM FloorLoop_Data.PartOrder)
	&sql(SELECT COUNT(*)||'/'||ROUND(SUM(atStake),2) INTO :s1 FROM FloorLoop_Data.SupplierCall)
	&sql(SELECT COUNT(*)||'/'||ROUND(SUM(odds),3) INTO :s2 FROM FloorLoop_Data.Promise)
	&sql(SELECT COUNT(*)||'/'||ROUND(SUM(atStake),2)||'/'||SUM(hours) INTO :s3 FROM FloorLoop_Data.Damp)
	&sql(SELECT COUNT(*)||'/'||ROUND(SUM(wrapHours),2)||'/'||ROUND(SUM(margin),2) INTO :s4 FROM FloorLoop_Data.Truck)
	&sql(SELECT COUNT(*)||'/'||SUM(fromStock)||'/'||SUM(confirm)||'/'||ROUND(SUM(atStake),2) INTO :s5 FROM FloorLoop_Data.LateShip)
	quit c_"|"_m_"|"_s1_"|"_s2_"|"_s3_"|"_s4_"|"_s5_"|"_s6_"|"_$get(^FloorLoop("actedN"))_"|"_##class(FloorLoop.Util).AsOf()_"|"_$get(^FloorLoop("weatherSource"))
}

/// GET /dashboard : the SCO Business KPI values the web app shows (read through SCO's own KPI API class)
ClassMethod Dashboard() As %Status
{
	write ..DashboardJSON()
	quit $$$OK
}

ClassMethod DashboardJSON(fresh As %Boolean = 0) As %String
{
	// the KPI values only change when an Issue does or the hourly run reruns, so keep the last answer until then
	set fp = ..Fingerprint(), last = $get(^FloorLoop("dashCache", "json"))
	if (fp = $get(^FloorLoop("dashCache", "fp"))) && (last '= "") quit last
	// while a cube rebuilds after a Done, its KPI would read 0: answer with the last values and say so (the page asks again)
	if ..Building() && (last '= "") { set o = {}.%FromJSON(last)  do o.%Set("building", 1, "boolean")  quit o.%ToJSON() }
	// one process reads SCO's KPIs at a time; a reader meanwhile gets the last values, flagged so the page asks again
	if 'fresh && (last '= "") { job ##class(FloorLoop.REST).WarmDash()  set o = {}.%FromJSON(last)  do o.%Set("building", 1, "boolean")  quit o.%ToJSON() }
	lock +^FloorLoop("dashBuild"):30
	set ok = $test
	if 'ok { set last = $get(^FloorLoop("dashCache", "json"))  quit:last'="" last }
	try {
		set fp = ..Fingerprint(), last = $get(^FloorLoop("dashCache", "json"))
		if (fp = $get(^FloorLoop("dashCache", "fp"))) && (last '= "") { set json = last }
		else {
			set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
			set out = {}, prev = $select(last'="":{}.%FromJSON(last), 1:{})
			for name = "FloorLoopPartsToOrder","FloorLoopSupplierOnTime","FloorLoopSupplierLate","FloorLoopSuppliersToCall","FloorLoopDampAir","FloorLoopTrucksToHold","FloorLoopRHAlarmTrucks","FloorLoopLotsToPull","FloorLoopExpiringPct","FloorLoopPromisesAtRisk","FloorLoopLateOrders","FloorLoopLateToShip","FloorLoopRevenue" {
				set exp = $case(name, "FloorLoopSupplierLate":"supplier", "FloorLoopSupplierOnTime":"supplier", "FloorLoopRevenue":"product", "FloorLoopExpiringPct":"product", :"")
				set v = ..KpiValue(name, exp)
				// SCO's KPI API now and then fails on a read (an <INVALID OREF> inside SCO): ask once more, else keep the last value
				if $isobject(v) && (v.error '= "") { hang 0.3  set v = ..KpiValue(name, exp) }
				if $isobject(v) && (v.error '= "") && $isobject(prev.%Get(name)) && (prev.%Get(name).error = "") { set v = prev.%Get(name) }
				do out.%Set(name, v)
			}
			set out.asOf = ##class(FloorLoop.Util).AsOf()
			set out.lastRun = $get(^FloorLoop("lastRun"))
			set out.lastSession = $get(^FloorLoop("lastSession"))
			set out.weatherSource = $get(^FloorLoop("weatherSource"))
			set json = out.%ToJSON(), ^FloorLoop("dashCache", "json") = json, ^FloorLoop("dashCache", "fp") = fp
			do ##class(FloorLoop.Util).Prof("dashboard.kpis", pc, pt)
		}
	} catch e { lock:ok -^FloorLoop("dashBuild")  throw e }
	lock:ok -^FloorLoop("dashBuild")
	quit json
}

/// A line whose SCO issue analysis failed (it can race an Undo on a slow server) gets a new run, at most once a minute.
ClassMethod HealAnalysis()
{
	set now = ..Now(), last = $get(^FloorLoop("healAt"))
	quit:(last '= "")&&((now - last) < 60)
	set ^FloorLoop("healAt") = now
	job ##class(FloorLoop.Setup).Analyse()
}

ClassMethod WarmDash()
{
	lock +^FloorLoop("dashBuild"):0  else  quit
	try { do ..DashboardJSON(1)  kill ^FloorLoop("warmDashErr") } catch e { set ^FloorLoop("warmDashErr") = $zdatetime($horolog, 3)_" "_e.DisplayString() }
	lock -^FloorLoop("dashBuild")
}

ClassMethod KPI(name As %String) As %Status
{
	set r = {}.%FromJSON(..ResolveKPI(name))
	if r.name = "" { set %response.Status = "404 Not Found"  write {"error":"unknown KPI", "name":(name), "message":(r.message), "known":(r.known)}.%ToJSON()  quit $$$OK }
	// a filter this API doesn't have (a region, a date range) is an error, never silently ignored
	set q = "", bad = ""
	for { set q = $order(%request.Data(q))  quit:q=""  set:q'="expandDimension" bad = bad_$select(bad="":"", 1:", ")_q }
	if bad '= "" { set %response.Status = "400 Bad Request"  write {"error":"unknown parameter", "parameters":(bad), "message":("The KPI API takes only expandDimension (for "_r.name_": "_$case(r.name, "FloorLoopSupplierLate":"supplier", "FloorLoopSupplierOnTime":"supplier", "FloorLoopRevenue":"product", "FloorLoopExpiringPct":"product", :"none")_"). The data is CrunchCo's one DC in Harrisburg PA; there is no "_bad_" to filter on.")}.%ToJSON()  quit $$$OK }
	// a KPI that is read per supplier or per product comes broken down, as on the dashboard, unless the caller asks otherwise
	set exp = $get(%request.Data("expandDimension",1), $case(r.name, "FloorLoopSupplierLate":"supplier", "FloorLoopSupplierOnTime":"supplier", "FloorLoopRevenue":"product", "FloorLoopExpiringPct":"product", :""))
	set v = ..KpiValue(r.name, exp)
	if $isobject(v) && (v.error '= "") { hang 0.3  set v = ..KpiValue(r.name, exp) }
	if $isobject(v) && (r.name '= name) do v.%Set("readAs", r.name)
	write v.%ToJSON()
	quit $$$OK
}

ClassMethod ResolveKPI(name As %String) As %String [ Language = python ]
{
import json, floorloop.resolve as R
return json.dumps(R.kpi(name))
}

ClassMethod KpiValue(name As %String, expand As %String = "") As %DynamicAbstractObject
{
	do ##class(FloorLoop.Setup).EnsureCSP()
	set save = $get(%request.Data("expandDimension",1))
	kill %request.Data("expandDimension")
	if expand'="" set %request.Data("expandDimension",1) = expand
	// SCO 1.7.3's GetKpiValue zwrites %request to the current device; send that to /dev/null, keep the CSP redirect.
	// A jobbed warm-up has no redirectable device: ReDirectIO() throws <FUNCTION> there.
	set io = $io, redir = 0, mn = ""
	try { set redir = ##class(%Device).ReDirectIO(), mn = ##class(%Device).GetMnemonicRoutine() } catch { }
	open "/dev/null":"W":1
	use "/dev/null"
	try {
		set v = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiValue(name)
	} catch ex {
		set v = {"error":(ex.DisplayString())}
	}
	try { if mn'="" { use io::("^"_mn) } else { use io }  do ##class(%Device).ReDirectIO(redir) } catch { }
	close "/dev/null"
	kill %request.Data("expandDimension")
	if save'="" set %request.Data("expandDimension",1) = save
	quit v
}

/// GET /qr?d=<text> : QR code as SVG (segno, pure Python)
ClassMethod QR() As %Status
{
	set %response.ContentType = "image/svg+xml"
	write ..QRSVG($get(%request.Data("d",1)))
	quit $$$OK
}

ClassMethod QRSVG(data As %String) As %String [ Language = python ]
{
import segno, io
b = io.BytesIO()
segno.make(data or " ", error="m").save(b, kind="svg", scale=4, border=2, xmldecl=False, svgns=True, dark="#111")
return b.getvalue().decode()
}

/// GET /sheet.pdf : the Monday list as one printable A4 page, made by IRIS (Ideas Portal DPI-I-282, PDF reports for IRIS BI)
ClassMethod Sheet() As %Status
{
	set %response.ContentType = "application/pdf", %response.CharSet = "", %response.NoCharSetConvert = 1
	do %response.SetHeader("Content-Disposition", "inline; filename=floor-sheet.pdf")
	// the floor sheet is the list on paper: never hand out a print older than the list (a rebuild takes a few seconds)
	set file = ..CachedPDF("sheet", "", 1)
	set s = ##class(%Stream.FileBinary).%New()  do s.LinkToFile(file)  do s.OutputToDevice()
	quit $$$OK
}

/// DPI-I-282: any saved IRIS BI dashboard as a PDF; every pivot widget is run now. ?name=Folder/Name.dashboard
ClassMethod DashboardPDF() As %Status
{
	quit ..PrintPDF("dash", $get(%request.Data("name",1)))
}

/// A report built from widgets of any dashboards, in the order given, as a PDF (DPI-I-282: organise widgets on one list or several, print it).
ClassMethod ReportPDF() As %Status
{
	quit ..PrintPDF("report", $get(%request.Data("w",1)), $get(%request.Data("title",1)))
}

ClassMethod ReportData() As %Status
{
	set data = ##class(FloorLoop.BI.Print).Report($get(%request.Data("w",1)), $get(%request.Data("title",1)))
	if data.error'="" set %response.Status = "400 Bad Request"
	write data.%ToJSON()
	quit $$$OK
}

/// Every saved IRIS BI dashboard with its widgets: what the report builder on bi.html offers.
ClassMethod Dashboards() As %Status
{
	write ##class(FloorLoop.BI.Print).List().%ToJSON()
	quit $$$OK
}

/// Running every widget takes many seconds on the small demo server, so a print is made once and served again until an SCO
/// Issue changes (its stamp says when its widgets ran). A print waits for a cube rebuild after a Done to finish first.
ClassMethod PrintPDF(kind As %String, a As %String, b As %String = "") As %Status
{
	set c = ..PrintFile(kind, a, b)
	if $listget(c, 5) = "pending" {
		// 202: the print is being made; a browser reloads this page, a script retries after Retry-After
		set %response.ContentType = "text/html", %response.Status = "202 Accepted"
		do %response.SetHeader("Retry-After", "10")
		write "<!doctype html><meta charset=utf-8><meta http-equiv=refresh content=8><title>Printing</title><body style=""font:16px system-ui;margin:40px"">IRIS BI is running every widget for this print. This page reloads by itself in a few seconds.</body>"
		quit $$$OK
	}
	if $listget(c, 3) '= "" { set data = {}.%FromJSON($listget(c, 3)), %response.ContentType = "application/json", %response.Status = $select(data.report:"400 Bad Request", 1:"404 Not Found")  write data.%ToJSON()  quit $$$OK }
	set %response.ContentType = "application/pdf", %response.CharSet = "", %response.NoCharSetConvert = 1
	do %response.SetHeader("Content-Disposition", "inline; filename="_$listget(c, 4)_".pdf")
	set s = ##class(%Stream.FileBinary).%New()  do s.LinkToFile($listget(c, 2))  do s.OutputToDevice()
	quit $$$OK
}

/// $listbuild(fingerprint, file, error JSON, file name). A print laid out before the data last changed is laid out again in
/// the background; the new one is served if it is ready within wait seconds, else the last one (on the one-CPU demo
/// machine a layout takes half a minute, and the page should not hang on it).
ClassMethod PrintFile(kind As %String, a As %String, b As %String = "", wait As %Integer = 0) As %List
{
	// a dashboard that doesn't exist is answered at once (no layout, no wait for the print queue)
	if kind = "dash" {
		set nm = $select(a="":"FloorLoop/Sam.dashboard", 1:a)  set:$zcvt($e(nm,*-9,*),"L")'=".dashboard" nm = nm_".dashboard"
		set fd = $piece(nm, "/", 1, *-1), dn = $piece($piece(nm, "/", *), ".", 1, *-1), n = 0
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM %DeepSee_Dashboard.Definition WHERE name = ? AND COALESCE(folderName, '') = ?", dn, fd)
		set:rs.%Next() n = rs.n
		if 'n { set d = ##class(FloorLoop.BI.Print).Data(nm)  quit:d.error'="" $listbuild("", "", d.%ToJSON()) }
	}
	set key = kind_"|"_a_"|"_b, h = $system.Encryption.Base64Encode($system.Encryption.SHA1Hash(key))
	set c = $get(^FloorLoop("printCache", h))
	if ($listget(c, 1) = ..Fingerprint(0)) && (##class(%File).Exists($listget(c, 2))) { quit c }
	if (wait >= 0) && ($listget(c, 2) '= "") && (##class(%File).Exists($listget(c, 2))) {
		job ##class(FloorLoop.REST).PrintBuild(kind, a, b)
		for i=1:1:wait*5 { hang 0.2  quit:$get(^FloorLoop("printCache", h))'=c }
		set c2 = $get(^FloorLoop("printCache", h))
		quit $select(($listget(c2, 2) '= "") && (##class(%File).Exists($listget(c2, 2))):c2, 1:c)
	}
	quit:wait<0 ..PrintBuild(kind, a, b)
	// no print yet: lay it out in its own process and wait up to 12 s, then answer "printing" (the page reloads), well before
	// the proxy's 60 s even when the shared CPU is busy
	kill ^FloorLoop("printErr", h)
	job ##class(FloorLoop.REST).PrintBuild(kind, a, b)
	for i=1:1:60 { hang 0.2  quit:$data(^FloorLoop("printErr", h))  set c2 = $get(^FloorLoop("printCache", h))  quit:($listget(c2, 2)'="")&&##class(%File).Exists($listget(c2, 2)) }
	quit:$data(^FloorLoop("printErr", h)) ^FloorLoop("printErr", h)
	quit:($listget(c2, 2)'="")&&##class(%File).Exists($listget(c2, 2)) c2
	quit $listbuild("", "", "", "", "pending")
}

/// Lays out one print (one process per print at a time; the others wait for it and get its file).
ClassMethod PrintBuild(kind As %String, a As %String, b As %String = "") As %List
{
	set key = kind_"|"_a_"|"_b, h = $system.Encryption.Base64Encode($system.Encryption.SHA1Hash(key))
	lock +^FloorLoop("dashPdfBuild", h):50
	set ok = $test
	// one print laid out at a time on the whole machine (each takes the one CPU for half a minute)
	lock +^FloorLoop("heavyPdf"):50
	set hv = $test
	try {
		set c = $get(^FloorLoop("printCache", h)), old = $listget(c, 2)
		if ($listget(c, 1) '= ..Fingerprint(0)) || '##class(%File).Exists($listget(c, 2)) {
			for i=1:1:25 { quit:'..Building()  hang 1 }
			set fp = ..Fingerprint(0), stale = ..Building()
			set pc = ##class(FloorLoop.Util).CPU(), pt = $zhorolog
			set data = $select(kind="dash":##class(FloorLoop.BI.Print).Data(a), 1:##class(FloorLoop.BI.Print).Report(a, b))
			do ##class(FloorLoop.Util).Prof("print.data."_kind, pc, pt)
			if data.error '= "" { set c = $listbuild("", "", data.%ToJSON()), ^FloorLoop("printErr", h) = c }
			else {
				// one file per layout: a request still sending the last one is not cut off
				set c = $listbuild(fp, ..DashboardFilePy(data.%ToJSON(), key_"|"_fp), "", $translate($piece(data.name,".",1),"/ ","--"))
				if 'stale {
					set ^FloorLoop("printCache", h) = c
					if (old '= "") && (old '= $listget(c, 2)) { hang 2  do ##class(%File).Delete(old) }
				}
			}
		}
	} catch e { lock:hv -^FloorLoop("heavyPdf")  lock:ok -^FloorLoop("dashPdfBuild", h)  throw e }
	lock:hv -^FloorLoop("heavyPdf")
	lock:ok -^FloorLoop("dashPdfBuild", h)
	quit c
}

/// After a reset or a start: lay out the default dashboard print, so the first click on "print it" is quick.
ClassMethod WarmPrint()
{
	try { do ..PrintFile("dash", "")  do ..PrintFile("dash", "FloorLoop/Sam.dashboard") } catch { }
}

/// The same data as JSON: the widgets, their MDX and the cells the PDF prints.
ClassMethod DashboardData() As %Status
{
	set data = ##class(FloorLoop.BI.Print).Data($get(%request.Data("name",1)))
	if data.error'="" set %response.Status = "404 Not Found"
	write data.%ToJSON()
	quit $$$OK
}

ClassMethod DashboardFilePy(json As %String, key As %String = "") As %String [ Language = python ]
{
import json as J, floorloop.pdf as P
return P.dashboard(J.loads(json), key)
}

ClassMethod Labels() As %Status
{
	set %response.ContentType = "application/pdf", %response.CharSet = "", %response.NoCharSetConvert = 1
	do %response.SetHeader("Content-Disposition", "inline; filename=lot-labels.pdf")
	set file = ..CachedPDF("labels")
	set s = ##class(%Stream.FileBinary).%New()  do s.LinkToFile(file)  do s.OutputToDevice()
	quit $$$OK
}

/// The PDF made last time, while nothing on the list changed (making one takes seconds on a small server).
/// Like the list: one process makes a new PDF after a change, and meanwhile a request gets the last one (fresh = 1 waits).
ClassMethod CachedPDF(kind As %String, host As %String = "", fresh As %Boolean = 0) As %String
{
	set:host="" host = ..Host()
	set fp = ..Fingerprint(0)_"|"_host, c = $get(^FloorLoop("pdfCache", kind, host))
	if ($listget(c, 1) = fp) && ##class(%File).Exists($listget(c, 2)) quit $listget(c, 2)
	if 'fresh && ##class(%File).Exists($listget(c, 2)) { job ##class(FloorLoop.REST).WarmPDF(kind, host)  quit $listget(c, 2) }
	lock +^FloorLoop("pdfBuild", kind, host):55
	set ok = $test
	try {
		set fp = ..Fingerprint(0)_"|"_host, c = $get(^FloorLoop("pdfCache", kind, host))
		if ($listget(c, 1) = fp) && ##class(%File).Exists($listget(c, 2)) { set file = $listget(c, 2) }
		else {
			lock +^FloorLoop("heavyPdf"):50
			set hv = $test
			try { set file = ..SheetFile(host, kind), ^FloorLoop("pdfCache", kind, host) = $listbuild(fp, file) } catch e2 { lock:hv -^FloorLoop("heavyPdf")  throw e2 }
			lock:hv -^FloorLoop("heavyPdf")
		}
	} catch e { lock:ok -^FloorLoop("pdfBuild", kind, host)  throw e }
	lock:ok -^FloorLoop("pdfBuild", kind, host)
	quit file
}

ClassMethod WarmPDF(kind As %String, host As %String)
{
	lock +^FloorLoop("pdfBuild", kind, host):0  else  quit
	try { do ..CachedPDF(kind, host, 1) } catch { }
	lock -^FloorLoop("pdfBuild", kind, host)
}

ClassMethod SheetFile(host As %String, kind As %String) As %String [ Language = python ]
{
import floorloop.pdf as P
return P.sheet(host) if kind == "sheet" else P.labels(host)
}

ClassMethod Reset() As %Status
{
	// a reset rebuilds every cube and reruns every KPI (a minute on the demo machine): it runs in its own process, one at a time
	lock +^FloorLoop("resetRun"):0
	if '$test { write {"resetting":true, "message":"A reset is already running; the list is whole again in about a minute."}.%ToJSON()  quit $$$OK }
	lock -^FloorLoop("resetRun")
	job ##class(FloorLoop.REST).ResetJob()
	write {"resetting":true, "message":"Every line reopens; the list is whole again in about a minute."}.%ToJSON()
	quit $$$OK
}

ClassMethod ResetJob()
{
	lock +^FloorLoop("resetRun"):0  else  quit
	set ^FloorLoop("resetting") = $zhorolog
	try { do ##class(FloorLoop.Setup).Reset()  do ##class(FloorLoop.Setup).AnalysesReady(240) } catch e { set ^FloorLoop("resetErr") = e.DisplayString() }
	kill ^FloorLoop("resetting")
	do ..MarkStale()
	lock -^FloorLoop("resetRun")
}

/// POST /refresh: start what the hourly run does. It runs in the background (a run takes a minute or more on the demo
/// machine), one at a time and at most one every 5 minutes, since anyone on the public demo can call it.
ClassMethod Refresh() As %Status
{
	set now = ..Now(), last = $get(^FloorLoop("refreshAt"))
	if (last '= "") && ((now - last) < 300) {
		set %response.Status = "429 Too Many Requests"
		write {"started":false, "message":("A run started "_(now - last)_" s ago; the next one can start in "_(300 - (now - last))_" s.")}.%ToJSON()
		quit $$$OK
	}
	set ^FloorLoop("refreshAt") = now
	job ##class(FloorLoop.REST).RefreshJob()
	set %response.Status = "202 Accepted"
	write {"started":true, "message":"The run started in the background: weather, trucks, damp air, suppliers, store orders, cubes, then SCO Issues. The list shows it in a minute or two."}.%ToJSON()
	quit $$$OK
}

ClassMethod RefreshJob()
{
	lock +^FloorLoop("refreshRun"):0  else  quit
	try { do ##class(FloorLoop.Setup).Refresh(##class(FloorLoop.Setup).FeedLive()) } catch e { set ^FloorLoop("refreshErr") = e.DisplayString() }
	lock -^FloorLoop("refreshRun")
}

/// GET /stats : the counts the README and numbers.json quote, straight from the tables
ClassMethod Stats() As %Status
{
	write ..StatsJSON()
	quit $$$OK
}

ClassMethod StatsJSON() As %String [ Language = python ]
{
import json, iris
from floorloop import db
def one(sql, *a):
    v = db.one(sql, *a)
    try:
        f = float(v); return int(f) if f == int(f) else f
    except (TypeError, ValueError):
        return v
kpis = ["FloorLoopSuppliersToCall", "FloorLoopDampAir", "FloorLoopTrucksToHold", "FloorLoopLotsToPull", "FloorLoopPromisesAtRisk"]
out = {
  "asOf": iris.cls("FloorLoop.Util").AsOf(),
  "weatherHours": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.WeatherHour"),
  "weatherPoints": one("SELECT COUNT(DISTINCT point) AS n FROM FloorLoop_Data.WeatherHour"),
  "weatherSource": one("SELECT TOP 1 source FROM FloorLoop_Data.WeatherHour"),
  "trucksInTransit": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck"),
  "trucksHold": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'HOLD'"),
  "trucksWatch": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'WATCH'"),
  "trucksRH80": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck WHERE rhAlarm = 1"),
  "trucks": db.q("SELECT shipment AS s, origin AS o, verdict AS v, rhAlarm AS rh, ROUND(margin, 2) AS m, ROUND(cargoC, 1) AS c, ROUND(dockDewC, 1) AS dew, ROUND(dockRH, 0) AS drh, ROUND(wrapHours, 1) AS w FROM FloorLoop_Data.Truck ORDER BY margin DESC"),
  "holdMarginMin": one("SELECT MIN(margin) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'HOLD'"),
  "holdMarginMax": one("SELECT MAX(margin) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'HOLD'"),
  "suppliersLate": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.SupplierCall"),
  "suppliersToCall": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.SupplierCall WHERE callNow = 1"),
  "lateTrucks": one("SELECT SUM(lateTrucks) AS n FROM FloorLoop_Data.SupplierCall"),
  "dampSpell": (db.q("SELECT spellFrom, spellTo, hours, maxRH, maxDewC, indoorRH FROM FloorLoop_Data.Damp WHERE damp = 1") or [None])[0],
  "lotsInStock": one("SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE quantity > 0"),
  "ordersDue7d": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Promise"),
  "ordersAtRisk": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Promise WHERE callNow = 1"),
  "lotCodes": [r["c"] for r in db.q("SELECT lotNumber AS c FROM SC_Data.ProductInventory WHERE quantity > 0 ORDER BY lotNumber")],
  "openIssues": {k: one("SELECT COUNT(*) AS n FROM SC_Data.Issue WHERE status IN ('open', 'workflow') AND triggerObjectId = ?", k) for k in kpis},
}
return json.dumps(out, default=str)
}

/// GET /issues?line=KEY : SCO's own records of the Issues behind a line (or every Floor Loop Issue), read-only
ClassMethod Issues() As %Status
{
	set line = $get(%request.Data("line",1))
	set line = $zstrip(line, "<>W")
	// a line's Issues come from the cached list (the same one the page shows), so this answers without rebuilding it
	set uids = ""
	if line'="" {
		set all = {}.%FromJSON(..LinesCached(..Host())), it = all.lines.%GetIterator()
		while it.%GetNext(.i, .l) { if $zconvert(l.key, "U") = $zconvert(line, "U") { set uids = l.issues.%ToJSON(), line = l.key  quit } }
	}
	set out = ..IssuesJSON(line, "", uids)
	set:(line'="")&&({}.%FromJSON(out).error'="") %response.Status = "404 Not Found"
	write out
	quit $$$OK
}

/// GET /scenario/:uid : one run of SCO's scenario analysis for a part to order, as SCO's API returns it
/// (SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl:GetScenarioAnalysisById, the call behind GET /api/SC/scsam/v1/scenarioanalysis/:uid)
ClassMethod Scenario(uid As %String) As %Status
{
	set r = {}.%FromJSON(##class(FloorLoop.SAM.Order).Api("get", uid))
	if '$isobject(r.body) || (r.body.templateName '= "FloorLoopPartOrder") {
		set %response.Status = "404 Not Found"
		write {"error":"no run", "uid":(uid), "message":("SCO has no Floor Loop scenario analysis run "_uid_". The order lines name theirs in facts.sam.run.")}.%ToJSON()
		quit $$$OK
	}
	write r.body.%ToJSON()
	quit $$$OK
}

/// GET /issues/:uid : one SCO Issue record as SCO stores it (SC_Data.Issue)
ClassMethod Issue(uid As %String) As %Status
{
	set out = {}.%FromJSON(..IssuesJSON("", uid))
	if out.issues.%Size()=0 { set %response.Status = "404 Not Found"  write {"error":"no issue", "uid":(uid), "message":("SCO has no Issue "_uid_".")}.%ToJSON()  quit $$$OK }
	write out.issues.%Get(0).%ToJSON()
	quit $$$OK
}

ClassMethod IssuesJSON(line As %String, uid As %String, uids As %String = "") As %String [ Language = python ]
{
import json, floorloop.db as db
cols = "ID, uid, status, severity, urgency, triggerType, triggerObjectId, impactedObjectType, impactedObjectId, description, recordCreatedTime, lastUpdatedTime, closeTime, resolutionType, resolutionUser, resolutionNote"
if uid:
    rows = db.q("SELECT " + cols + " FROM SC_Data.Issue WHERE uid = ?", uid)
elif uids:
    rows = [r for u in json.loads(uids) for r in db.q("SELECT " + cols + " FROM SC_Data.Issue WHERE uid = ?", u)]
elif line:
    import floorloop.lines as L
    l = next((x for x in L.build("") if x["key"] == line), None)
    if not l:
        return json.dumps({"line": line, "error": "no line", "issues": [], "message": "No line %s on the list." % line})
    rows = [r for u in l["issues"] for r in db.q("SELECT " + cols + " FROM SC_Data.Issue WHERE uid = ?", u)]
else:
    rows = db.q("SELECT " + cols + " FROM SC_Data.Issue WHERE triggerObjectId %STARTSWITH 'FloorLoop' ORDER BY recordCreatedTime DESC")
if uid or uids or line:
    import floorloop.analysis as A
    for r in rows:
        a = A.record(r["ID"])
        if a:
            r["analysis"] = a
for r in rows:
    r.pop("ID", None)
return json.dumps({"line": line or None, "source": "SC_Data.Issue (SCO Issue Management)", "count": len(rows), "issues": rows}, default=str)
}

/// GET /weather : the hourly forecast the Weather Feed stored for the Harrisburg DC, as-of day plus 4 days, with the
/// indoor RH of the same air at 15 C and the damp spell the KPI FloorLoopDampAir is watching
ClassMethod Weather() As %Status
{
	write ..WeatherJSON()
	quit $$$OK
}

ClassMethod WeatherJSON() As %String [ Language = python ]
{
import json, datetime as dt, iris, floorloop.weather as W, floorloop.damp as D, floorloop.config as C, floorloop.db as db
# the weather changes only with the hourly run: one answer per run, kept in the global
g = iris.gref("^FloorLoop")
stamp = "%s|%s" % (g.get(["lastRun"], ""), db.one("SELECT COUNT(*) FROM FloorLoop_Data.WeatherHour"))
if g.get(["cache", "weather", "stamp"]) == stamp and g.get(["cache", "weather", "json"]):
    return g.get(["cache", "weather", "json"])
a = dt.datetime.strptime(iris.cls("FloorLoop.Util").AsOf(), "%Y-%m-%d")
start, end = a, a + dt.timedelta(days=5)
S = W.series("WARE")
hours = [{"t": t.strftime("%Y-%m-%d %H:%M"), "tempC": v[0], "rh": v[1], "dewC": v[2], "indoorRH": round(min(100, D.rh_at(C.INDOOR_C, v[2])))}
         for t, v in sorted(S.items()) if start <= t < end and v[2] is not None]
d = (db.q("SELECT damp, spellFrom, spellTo, hours, maxRH, maxDewC, indoorRH FROM FloorLoop_Data.Damp") or [{}])[0]
src = db.one("SELECT TOP 1 source FROM FloorLoop_Data.WeatherHour WHERE point = 'WARE'")
out = json.dumps({"site": C.WAREHOUSE, "from": str(start), "to": str(end), "source": src, "fetched": iris.gref("^FloorLoop").get(["lastRun"], ""),
                   "rhHigh": D.RH_HIGH, "indoorC": C.INDOOR_C, "indoorDamp": D.INDOOR_DAMP, "spell": d, "hours": hours}, default=str)
g.set(["cache", "weather", "stamp"], stamp)
g.set(["cache", "weather", "json"], out)
return out
}

/// Public demo: lines marked done reopen after ^FloorLoop("reopenMinutes") minutes (else env FLOORLOOP_REOPEN_MINUTES; the Fly image sets 10), so every visitor finds a full list.
/// The public demo's reopen runs in the production (FloorLoop.Interop.DemoReopen, every minute): a process a web request
/// starts does not keep the web application's roles, so it could not write SCO's Issues.
ClassMethod Reopen()
{
	quit
}

ClassMethod Health() As %Status
{
	&sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE status IN ('open', 'workflow') AND triggerObjectId %STARTSWITH 'FloorLoop')
	write {"ok":true, "openIssues":(n), "asOf":(##class(FloorLoop.Util).AsOf())}.%ToJSON()
	quit $$$OK
}

ClassMethod LogScan(kind As %String, code As %String, result As %String, ms As %Double)
{
	set s = ##class(FloorLoop.Data.Scan).%New()
	set s.kind = kind, s.code = $extract(code,1,200), s.result = $extract(result,1,400), s.ms = ms
	set s.agent = $select($isobject($get(%request)):$extract($get(%request.CgiEnvs("HTTP_USER_AGENT")),1,300), 1:"SCO Workflow inbox (FloorLoop Floor Tasks)")
	do s.%Save()
}

}
