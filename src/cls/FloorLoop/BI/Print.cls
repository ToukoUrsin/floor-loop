/// Ideas Portal DPI-I-282 "PDF reports for IRIS BI": print a saved IRIS BI dashboard as a PDF.
/// Data() opens the dashboard definition, runs each pivot widget's MDX now (through %DeepSee.ResultSet, so the same
/// cube and security as the User Portal) and returns plain JSON; floorloop.pdf.dashboard() lays it out with fpdf2.
/// GET /api/floorloop/dashboard.pdf?name=FloorLoop/Sam.dashboard  (any dashboard in the namespace; ?name= lists them on a miss)
/// GET /api/floorloop/report.pdf?w=...  a report of widgets picked from any dashboards, in your order, split into pages (Report())
Class FloorLoop.BI.Print
{

ClassMethod Data(name As %String) As %DynamicObject
{
	if name="" set name = "FloorLoop/Sam.dashboard"
	if $zcvt($e(name,*-9,*),"L")'=".dashboard" set name = name_".dashboard"
	set out = {"name":(name), "widgets":[]}
	set d = ..Widgets(name, .ws)
	if '$isobject(d) {
		set out.error = "no dashboard called "_name, out.known = []
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT folderName, name FROM %DeepSee_Dashboard.Definition ORDER BY folderName, name")
		while rs.%Next() { do out.known.%Push($select(rs.folderName'="":rs.folderName_"/",1:"")_rs.name_".dashboard") }
		quit out
	}
	set out.title = $select(d.title'="":d.title, 1:d.name), out.description = d.description
	for i=1:1:$o(ws(""),-1) { do out.widgets.%Push(..Widget(ws(i))) }
	quit out
}

/// The widgets of a saved dashboard in reading order (by grid row, then column): ws(1..n). Returns the dashboard, or "".
ClassMethod Widgets(name As %String, Output ws) As %DeepSee.Dashboard.Definition
{
	kill ws
	set d = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(name, .sc)
	quit:'$isobject(d) ""
	quit:'d.%IsA("%DeepSee.Dashboard.Definition") ""
	for i=1:1:d.widgets.Count() { set w = d.widgets.GetAt(i)  set order($fn(+w.homeRowL,"",0)+1000, +w.homeColL+1000, i) = w }
	set n = 0, r = "" for { set r = $o(order(r)) quit:r=""  set c = "" for { set c = $o(order(r,c)) quit:c=""  set i = "" for { set i = $o(order(r,c,i),1,w) quit:i=""  set n = n + 1, ws(n) = w } } }
	quit d
}

/// One widget as JSON; with run=1 its pivot's MDX or its KPI runs now and the rows and columns come with it.
ClassMethod Widget(w, run As %Boolean = 1) As %DynamicObject
{
	set wo = {"title":(w.title), "type":(w.type), "subtype":(w.subtype), "dataSource":(w.dataSource)}
	set ext = $zcvt($p(w.dataSource,".",*),"L")
	do wo.%Set("prints", (ext="kpi")||(ext="pivot"), "boolean")
	quit:'run wo
	// a chart's own series colours, so the print matches the dashboard
	set ok = ""  for { set ov = w.overrides.GetNext(.ok)  quit:ok=""  set:ov["seriesColorsOverride:'" wo.colors = $piece($piece(ov, "seriesColorsOverride:'", 2), "'", 1) }
	if ext="kpi" { do ..RunKPI($p(w.dataSource,".",1,*-1), wo)  quit wo }
	if ext'="pivot" { set wo.skipped = "pivot tables, charts and KPI widgets print; this one shows "_w.dataSource  quit wo }
	set p = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(w.dataSource, .sc)
	if '$isobject(p) { set wo.skipped = "pivot "_w.dataSource_" not found"  quit wo }
	set mdx = $select(p.userMDX'="":p.userMDX, p.mdx'="":p.mdx, 1:"")
	if mdx="" { set mdx = ##class(%DeepSee.Utils).%GetMDXFromPivot(w.dataSource, .sc, 0) }
	set wo.mdx = mdx
	do ..Run(mdx, wo)
	quit wo
}

/// Every saved dashboard in the namespace with its widgets (not run): what the report builder offers.
ClassMethod List() As %DynamicObject
{
	set out = {"dashboards":[]}
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT folderName, name FROM %DeepSee_Dashboard.Definition ORDER BY folderName, name")
	while rs.%Next() {
		set name = $select(rs.folderName'="":rs.folderName_"/",1:"")_rs.name_".dashboard"
		set d = ..Widgets(name, .ws)  continue:'$isobject(d)
		set o = {"name":(name), "title":($select(d.title'="":d.title, 1:d.name)), "widgets":[]}
		for i=1:1:$o(ws(""),-1) { set wo = ..Widget(ws(i), 0), wo.i = i  do o.widgets.%Push(wo) }
		do out.dashboards.%Push(o)
	}
	quit out
}

/// DPI-I-282 asks to "organize widgets on a list or several, and then print this view in a PDF file".
/// spec lists the widgets in the order they print, from any dashboards: Folder/Name.dashboard:N (N = its place in reading order),
/// comma-separated; "|" starts a new page. GET /api/floorloop/report.pdf?w=FloorLoop/Sam.dashboard:2,FloorLoop/Sam.dashboard:1,|,...
ClassMethod Report(spec As %String, title As %String = "") As %DynamicObject
{
	set title = $zstrip($translate(##class(%Regex.Matcher).%New("<[^>]*>", title).ReplaceAll(""), "<>", ""), "<>WC")
	set out = {"name":"report", "title":($select(title'="":$e(title,1,120), 1:"IRIS BI report")), "report":true, "widgets":[], "from":[]}
	if $l(spec) > 4000 { set out.error = "the list is too long (at most 4000 characters)"  quit out }
	// "|" may stand alone between commas or sit between two widgets (a:1|b:2): either way it is a page break
	set spec = $replace(spec, "|", ",|,"), n = 0, good = 0
	for k=1:1:$l(spec,",") {
		set p = $zstrip($p(spec,",",k),"<>W")  continue:p=""
		if p="|" { do:n&&'out.widgets.%Get(out.widgets.%Size()-1).pagebreak out.widgets.%Push({"pagebreak":true})  continue }
		quit:n>=40
		set name = $p(p,":",1,*-1), i = +$p(p,":",*)
		if $zcvt($e(name,*-9,*),"L")'=".dashboard" set name = name_".dashboard"
		if '$d(seen(name)) { kill ws  set d = ..Widgets(name, .ws)  set seen(name) = $isobject(d)  merge seen(name) = ws  do:$isobject(d) out.from.%Push(name) }
		set n = n + 1
		if 'seen(name) { do out.widgets.%Push({"title":(p), "skipped":("no dashboard called "_name)})  continue }
		if '$d(seen(name, i), w) { do out.widgets.%Push({"title":(p), "skipped":("dashboard "_name_" has no widget "_i)})  continue }
		do out.widgets.%Push(..Widget(w))  set good = good + 1
	}
	set:n&&'good out.error = "none of these widgets exists: pass w=Folder/Name.dashboard:1,Folder/Other.dashboard:3; GET /api/floorloop/dashboards.json lists them"
	set:'n out.error = "no widgets: pass w=Folder/Name.dashboard:1,Folder/Other.dashboard:3 (| starts a new page); GET /api/floorloop/dashboards.json lists them"
	quit out
}

/// A KPI widget (scorecard, meter, KPI chart): run the KPI class now and print its series as rows, its properties as columns (empty columns dropped).
ClassMethod RunKPI(kpi As %String, wo As %DynamicObject)
{
	set cls = ##class(%DeepSee.Utils).%GetKPIClass(kpi)
	if cls="" { set wo.skipped = "KPI "_kpi_" not found"  quit }
	set wo.mdx = "KPI "_kpi_" ("_cls_")"
	kill p  set sc = $classmethod(cls, "%GetKPIPropertyInfo", .p)
	if $$$ISERR(sc) { set wo.error = $system.Status.GetErrorText(sc)  quit }
	set pl = "", i = "" for { set i = $o(p(i)) quit:i=""  set pl = pl_$lb(p(i)) }
	kill v  set sc = $classmethod(cls, "%GetKPIValueArray", kpi, .v, pl)
	if $$$ISERR(sc) { set wo.error = $system.Status.GetErrorText(sc)  quit }
	// column 1 of each series is its name; keep the property columns that have a value in some series
	set keep = ""  for c=2:1:$ll(pl) { set r = "", has = 0  for { set r = $o(v(r),1,row) quit:r=""  if $lg(row,c)'="" { set has = 1  quit } }  set:has keep = keep_$lb(c) }
	set wo.columns = [], wo.rows = []
	for j=1:1:$ll(keep) { do wo.columns.%Push($lg(pl, $lg(keep,j))) }
	set r = "" for { set r = $o(v(r),1,row) quit:r=""
		set o = {"label":($lg(row,1)), "cells":[]}
		for j=1:1:$ll(keep) { set x = $lg(row, $lg(keep,j))  do o.cells.%Push($select(x="":"", $isvalidnum(x):+x, 1:x)) }
		do wo.rows.%Push(o)
	}
	if '$ll(keep) set wo.note = "the KPI returned no values right now"
}

ClassMethod Run(mdx As %String, wo As %DynamicObject)
{
	// a cube rebuilt after a Done is locked for a few seconds (ERROR #5001 Cube is locked for rebuilding): wait for it
	for i=1:1:20 { set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect(mdx, , .sc)  quit:'$$$ISERR(sc)||($system.Status.GetErrorText(sc)'["locked")  hang 1 }
	if $$$ISERR(sc) { set wo.error = $system.Status.GetErrorText(sc)  quit }
	set nc = rs.%GetAxisSize(1), nr = rs.%GetAxisSize(2)
	set wo.columns = [], wo.rows = []
	for c=1:1:nc { kill lab  set n = rs.%GetOrdinalLabel(.lab, 1, c)  do wo.columns.%Push($g(lab(1))) }
	if nr=0 {
		set row = {"label":"", "cells":[]}
		for c=1:1:nc { set v = rs.%GetOrdinalValue(c)  do row.cells.%Push($select(v="":"",1:+v)) }
		do wo.rows.%Push(row)
		quit
	}
	for r=1:1:nr {
		kill lab  set n = rs.%GetOrdinalLabel(.lab, 2, r)
		set row = {"label":($g(lab(1))), "cells":[]}
		for c=1:1:nc { set v = rs.%GetOrdinalValue(c, r)  do row.cells.%Push($select(v="":"",1:+v)) }
		do wo.rows.%Push(row)
	}
}

}
