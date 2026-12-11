/// Ideas Portal DPI-I-282 "PDF reports for IRIS BI": print a saved IRIS BI dashboard as a PDF.
/// Data() opens the dashboard definition, runs each pivot widget's MDX now (through %DeepSee.ResultSet, so the same
/// cube and security as the User Portal) and returns plain JSON; floorloop.pdf.dashboard() lays it out with fpdf2.
/// GET /api/floorloop/dashboard.pdf?name=FloorLoop/Sam.dashboard  (any dashboard in the namespace; ?name= lists them on a miss)
Class FloorLoop.BI.Print
{

ClassMethod Data(name As %String) As %DynamicObject
{
	if name="" set name = "FloorLoop/Sam.dashboard"
	if $zcvt($e(name,*-9,*),"L")'=".dashboard" set name = name_".dashboard"
	set out = {"name":(name), "widgets":[]}
	set d = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(name, .sc)
	if '$isobject(d) {
		set out.error = "no dashboard called "_name, out.known = []
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT folderName, name FROM %DeepSee_Dashboard.Definition ORDER BY folderName, name")
		while rs.%Next() { do out.known.%Push($select(rs.folderName'="":rs.folderName_"/",1:"")_rs.name_".dashboard") }
		quit out
	}
	set out.title = $select(d.title'="":d.title, 1:d.name), out.description = d.description
	// widgets in reading order: by grid row, then column
	for i=1:1:d.widgets.Count() { set w = d.widgets.GetAt(i)  set order($fn(+w.homeRowL,"",0)+1000, +w.homeColL+1000, i) = w }
	set r = "" for { set r = $o(order(r)) quit:r=""  set c = "" for { set c = $o(order(r,c)) quit:c=""  set i = "" for { set i = $o(order(r,c,i),1,w) quit:i=""
		set wo = {"title":(w.title), "type":(w.type), "subtype":(w.subtype), "dataSource":(w.dataSource)}
		// a chart's own series colours, so the print matches the dashboard
		set ok = ""  for { set ov = w.overrides.GetNext(.ok)  quit:ok=""  set:ov["seriesColorsOverride:'" wo.colors = $piece($piece(ov, "seriesColorsOverride:'", 2), "'", 1) }
		do out.widgets.%Push(wo)
		if $zcvt($p(w.dataSource,".",*),"L")="kpi" { do ..RunKPI($p(w.dataSource,".",1,*-1), wo)  continue }
		if $zcvt($p(w.dataSource,".",*),"L")'="pivot" { set wo.skipped = "pivot tables, charts and KPI widgets print; this one shows "_w.dataSource  continue }
		set p = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(w.dataSource, .sc)
		if '$isobject(p) { set wo.skipped = "pivot "_w.dataSource_" not found"  continue }
		set mdx = $select(p.userMDX'="":p.userMDX, p.mdx'="":p.mdx, 1:"")
		if mdx="" { set mdx = ##class(%DeepSee.Utils).%GetMDXFromPivot(w.dataSource, .sc, 0) }
		set wo.mdx = mdx
		do ..Run(mdx, wo)
	} } }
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
	set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect(mdx, , .sc)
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
