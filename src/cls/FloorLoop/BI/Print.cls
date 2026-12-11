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
		do out.widgets.%Push(wo)
		if $zcvt($p(w.dataSource,".",*),"L")'="pivot" { set wo.skipped = "only pivot widgets print; this one shows "_w.dataSource  continue }
		set p = ##class(%DeepSee.UserLibrary.Utils).%OpenFolderItem(w.dataSource, .sc)
		if '$isobject(p) { set wo.skipped = "pivot "_w.dataSource_" not found"  continue }
		set mdx = $select(p.userMDX'="":p.userMDX, p.mdx'="":p.mdx, 1:"")
		if mdx="" { set mdx = ##class(%DeepSee.Utils).%GetMDXFromPivot(w.dataSource, .sc, 0) }
		set wo.mdx = mdx
		do ..Run(mdx, wo)
	} } }
	quit out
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
