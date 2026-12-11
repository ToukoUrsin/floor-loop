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
<Route Url="/lot" Method="GET" Call="LotQ"/>
<Route Url="/lot/" Method="GET" Call="LotQ"/>
<Route Url="/lot/:code" Method="GET" Call="Lot"/>
<Route Url="/lot/(.+)" Method="GET" Call="Lot"/>
<Route Url="/lines" Method="GET" Call="Lines"/>
<Route Url="/lines/:key" Method="GET" Call="Line"/>
<Route Url="/lines/:key/done" Method="POST" Call="Done"/>
<Route Url="/dashboard" Method="GET" Call="Dashboard"/>
<Route Url="/kpi/:name" Method="GET" Call="KPI"/>
<Route Url="/qr" Method="GET" Call="QR"/>
<Route Url="/sheet.pdf" Method="GET" Call="Sheet"/>
<Route Url="/labels.pdf" Method="GET" Call="Labels"/>
<Route Url="/reset" Method="POST" Call="Reset"/>
<Route Url="/refresh" Method="POST" Call="Refresh"/>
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
ClassMethod FEFO(item As %String) As %Status
{
	set site = $get(%request.Data("site",1), "LOC-WARE-001")
	// item as the floor types it ("candy canes", "part 14", a GTIN) and days as "21", "21d" or "3 weeks"
	set r = {}.%FromJSON(..ResolveItem(item, $get(%request.Data("days",1))))
	if r.daysError '= "" { set %response.Status = "400 Bad Request"  write {"error":"bad days", "message":(r.daysError)}.%ToJSON()  quit $$$OK }
	if r.item = "" { set %response.Status = "404 Not Found"  write {"error":"unknown item", "item":(item), "message":(r.message), "didYouMean":(r.didYouMean)}.%ToJSON()  quit $$$OK }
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
	if 'v.found set %response.Status = "404 Not Found"
	write v.%ToJSON()
	quit $$$OK
}

/// GET /lines/:key : one open line, or why it is not open (done already, or no such line)
ClassMethod Line(key As %String) As %Status
{
	set all = {}.%FromJSON(..LinesJSON(..Host())), it = all.lines.%GetIterator()
	while it.%GetNext(.i, .l) { if l.key = key { write l.%ToJSON()  quit } }
	quit:$isobject($get(l))&&(l.key=key) $$$OK
	if ..WasDone(key) { write {"key":(key), "done":true, "message":"Someone marked it done and its SCO Issue is closed. Nothing more to do here."}.%ToJSON()  quit $$$OK }
	set %response.Status = "404 Not Found"
	write {"key":(key), "error":"no line", "message":("No line "_key_" on Monday's list. Check the QR code, or open the list on the main page.")}.%ToJSON()
	quit $$$OK
}

ClassMethod WasDone(key As %String) As %Boolean
{
	&sql(SELECT COUNT(*) INTO :n FROM FloorLoop_Data.Scan WHERE kind = 'line' AND code = :key AND result %STARTSWITH 'closed')
	quit +$get(n)
}

ClassMethod Lines() As %Status
{
	write ..LinesJSON(..Host())
	quit $$$OK
}

ClassMethod LinesJSON(host As %String) As %String [ Language = python ]
{
import json, floorloop.lines as L
return json.dumps({"lines": L.build(host), "asOf": L.asof().strftime("%Y-%m-%d")}, default=str)
}

/// POST /lines/:key/done  {"by":"phone"} : the floor did it; record it and close the SCO issues behind the line.
ClassMethod Done(key As %String) As %Status
{
	set t0 = $zhorolog
	set body = {}
	try { set:$isobject(%request.Content)&&(%request.Content.Size>0) body = {}.%FromJSON(%request.Content) } catch {}
	set:'$isobject(body) body = {}
	set by = $extract($select(body.by'="":body.by, 1:"floor"), 1, 60)
	set res = {}.%FromJSON(..DoneJSON(key, by))
	if res.error'="" {
		if ..WasDone(key) { write {"key":(key), "already":true, "closed":0, "message":"Already done: someone marked this line done and its SCO Issue is closed."}.%ToJSON()  quit $$$OK }
		set %response.Status = "404 Not Found"  write {"error":(res.error), "message":("No line "_key_" on Monday's list. Check the QR code.")}.%ToJSON()  quit $$$OK
	}
	set closed = 0, it = res.issues.%GetIterator()
	while it.%GetNext(.k, .uid) {
		set id = ""
		&sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
		continue:SQLCODE
		set issue = ##class(SC.Data.Issue).%OpenId(id)
		continue:'$isobject(issue)
		continue:issue.status="closed"
		set sc = ##class(SC.Core.API.KPI.IssueApiImpl).closeIssueWithComment(issue, "Floor Loop: "_res.note_" (by "_by_")")
		set:$$$ISOK(sc) closed = closed + 1
	}
	do ##class(%DeepSee.Utils).%BuildCube(res.cube, 0, 0)
	set res.closed = closed, res.ms = $fnumber(($zhorolog - t0) * 1000, "", 1)
	do ..LogScan("line", key, "closed "_closed, res.ms)
	write res.%ToJSON()
	quit $$$OK
}

ClassMethod DoneJSON(key As %String, by As %String) As %String [ Language = python ]
{
import json, datetime as dt, floorloop.lines as L, floorloop.db as db
line = next((l for l in L.build("") if l["key"] == key), None)
if not line:
    return json.dumps({"error": "no open line " + key})
now = dt.datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")
if line["kind"] == "truck":
    for o in line["objects"]:
        db.run("UPDATE FloorLoop_Data.Truck SET action = 'kept wrapped', actionAt = ?, actionBy = ? WHERE shipment = ?", now, by, o)
    note, cube = "load kept wrapped on arrival", "FloorLoopTruck"
elif line["kind"] == "store":
    for o in line["objects"]:
        db.run("UPDATE FloorLoop_Data.Promise SET action = 'store called', actionAt = ?, actionBy = ? WHERE salesOrder = ?", now, by, o)
    note, cube = "store called about the delivery date", "FloorLoopPromise"
else:
    for o in line["objects"]:
        db.run("DELETE FROM FloorLoop_Data.LotAction WHERE lot = ?", o)
        db.run("INSERT INTO FloorLoop_Data.LotAction (lot, action, actionAt, actionBy) VALUES (?, 'pulled', ?, ?)", o, now, by)
    note, cube = "lots pulled from the pick face", "FloorLoopLot"
return json.dumps({"key": key, "kind": line["kind"], "title": line["title"], "issues": line["issues"], "note": note, "cube": cube})
}

/// GET /dashboard : the SCO Business KPI values the web app shows (read through SCO's own KPI API class)
ClassMethod Dashboard() As %Status
{
	set out = {}
	for name = "FloorLoopSupplierLate","FloorLoopTrucksToHold","FloorLoopRHAlarmTrucks","FloorLoopLotsToPull","FloorLoopExpiringPct","FloorLoopPromisesAtRisk","FloorLoopLateOrders","FloorLoopRevenue" {
		do out.%Set(name, ..KpiValue(name, $case(name, "FloorLoopSupplierLate":"supplier", "FloorLoopRevenue":"product", "FloorLoopExpiringPct":"product", :"")))
	}
	set out.asOf = ##class(FloorLoop.Util).AsOf()
	set out.lastRun = $get(^FloorLoop("lastRun"))
	set out.lastSession = $get(^FloorLoop("lastSession"))
	set out.weatherSource = $get(^FloorLoop("weatherSource"))
	write out.%ToJSON()
	quit $$$OK
}

ClassMethod KPI(name As %String) As %Status
{
	set r = {}.%FromJSON(..ResolveKPI(name))
	if r.name = "" { set %response.Status = "404 Not Found"  write {"error":"unknown KPI", "name":(name), "message":(r.message), "known":(r.known)}.%ToJSON()  quit $$$OK }
	set v = ..KpiValue(r.name, $get(%request.Data("expandDimension",1)))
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
	set io = $io, redir = ##class(%Device).ReDirectIO(), mn = ##class(%Device).GetMnemonicRoutine()
	open "/dev/null":"W":1
	use "/dev/null"
	try {
		set v = ##class(SC.Core.API.KPI.KpiApiImpl).GetKpiValue(name)
	} catch ex {
		set v = {"error":(ex.DisplayString())}
	}
	if mn'="" { use io::("^"_mn) } else { use io }
	do ##class(%Device).ReDirectIO(redir)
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
	set file = ..SheetFile(..Host(), "sheet")
	set s = ##class(%Stream.FileBinary).%New()  do s.LinkToFile(file)  do s.OutputToDevice()
	quit $$$OK
}

ClassMethod Labels() As %Status
{
	set %response.ContentType = "application/pdf", %response.CharSet = "", %response.NoCharSetConvert = 1
	do %response.SetHeader("Content-Disposition", "inline; filename=lot-labels.pdf")
	set file = ..SheetFile(..Host(), "labels")
	set s = ##class(%Stream.FileBinary).%New()  do s.LinkToFile(file)  do s.OutputToDevice()
	quit $$$OK
}

ClassMethod SheetFile(host As %String, kind As %String) As %String [ Language = python ]
{
import floorloop.pdf as P
return P.sheet(host) if kind == "sheet" else P.labels(host)
}

ClassMethod Reset() As %Status
{
	write ##class(FloorLoop.Setup).Reset()
	quit $$$OK
}

ClassMethod Refresh() As %Status
{
	write ##class(FloorLoop.Setup).Refresh(1).%ToJSON()
	quit $$$OK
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
kpis = ["FloorLoopTrucksToHold", "FloorLoopLotsToPull", "FloorLoopPromisesAtRisk"]
out = {
  "asOf": iris.cls("FloorLoop.Util").AsOf(),
  "weatherHours": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.WeatherHour"),
  "weatherPoints": one("SELECT COUNT(DISTINCT point) AS n FROM FloorLoop_Data.WeatherHour"),
  "weatherSource": iris.gref("^FloorLoop").get(["weatherSource"], ""),
  "trucksInTransit": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck"),
  "trucksHold": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'HOLD'"),
  "trucksWatch": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'WATCH'"),
  "trucksRH80": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Truck WHERE rhAlarm = 1"),
  "holdMarginMin": one("SELECT MIN(margin) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'HOLD'"),
  "holdMarginMax": one("SELECT MAX(margin) AS n FROM FloorLoop_Data.Truck WHERE verdict = 'HOLD'"),
  "lotsInStock": one("SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE quantity > 0"),
  "ordersDue7d": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Promise"),
  "ordersAtRisk": one("SELECT COUNT(*) AS n FROM FloorLoop_Data.Promise WHERE odds < 0.3"),
  "lotCodes": [r["c"] for r in db.q("SELECT lotNumber AS c FROM SC_Data.ProductInventory WHERE quantity > 0 ORDER BY lotNumber")],
  "openIssues": {k: one("SELECT COUNT(*) AS n FROM SC_Data.Issue WHERE status = 'open' AND triggerObjectId = ?", k) for k in kpis},
}
return json.dumps(out, default=str)
}

ClassMethod Health() As %Status
{
	&sql(SELECT COUNT(*) INTO :n FROM SC_Data.Issue WHERE status = 'open' AND triggerObjectId %STARTSWITH 'FloorLoop')
	write {"ok":true, "openIssues":(n), "asOf":(##class(FloorLoop.Util).AsOf())}.%ToJSON()
	quit $$$OK
}

ClassMethod LogScan(kind As %String, code As %String, result As %String, ms As %Double)
{
	set s = ##class(FloorLoop.Data.Scan).%New()
	set s.kind = kind, s.code = $extract(code,1,200), s.result = $extract(result,1,400), s.ms = ms
	set s.agent = $extract($get(%request.CgiEnvs("HTTP_USER_AGENT")),1,300)
	do s.%Save()
}

}
