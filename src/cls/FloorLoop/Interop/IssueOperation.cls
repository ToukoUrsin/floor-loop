/// Rebuilds the Floor Loop cubes and runs SCO's KPI issue update (SC.Core.Util.KpiIssueUtil) for the three issue KPIs.
Class FloorLoop.Interop.IssueOperation Extends Ens.BusinessOperation
{

XData MessageMap
{
<MapItems>
<MapItem MessageType="FloorLoop.Interop.RaiseIssues"><Method>Raise</Method></MapItem>
<MapItem MessageType="FloorLoop.Interop.CloseLine"><Method>CloseLine</Method></MapItem>
</MapItems>
}

Method Raise(pRequest As FloorLoop.Interop.RaiseIssues, Output pResponse As FloorLoop.Interop.Result) As %Status
{
	do ##class(FloorLoop.Setup).BuildCubes()
	set pResponse = ##class(FloorLoop.Interop.Result).%New()
	set pResponse.summary = {"trucks":({}.%FromJSON(pRequest.trucks)), "promises":({}.%FromJSON(pRequest.promises)), "damp":({}.%FromJSON($select(pRequest.damp="":"{}",1:pRequest.damp))), "suppliers":({}.%FromJSON($select(pRequest.suppliers="":"{}",1:pRequest.suppliers))), "late":({}.%FromJSON($select(pRequest.late="":"{}",1:pRequest.late))), "issues":({}.%FromJSON(##class(FloorLoop.Setup).RaiseIssues()))}.%ToJSON()
	set ^FloorLoop("lastRun") = $zdatetime($ztimestamp, 3)_"Z"
	quit $$$OK
}

/// A line's task was marked Done in SCO's Workflow inbox: close its SCO Issues, as Done on the page would.
Method CloseLine(pRequest As FloorLoop.Interop.CloseLine, Output pResponse As FloorLoop.Interop.Result) As %Status
{
	set who = pRequest.Who, pResponse = ##class(FloorLoop.Interop.Result).%New()
	// a task Floor Loop completed itself (user "Floor Loop (...)") was done on the page or phone, which closed the Issues already
	if $extract(who, 1, 12) = "Floor Loop (" { set pResponse.summary = {"key":(pRequest.LineKey), "already":true, "message":("Done on the page by "_$extract(who, 13, *-1)_"; its Issues were closed there.")}.%ToJSON()  quit $$$OK }
	set note = $translate($zstrip(##class(%Regex.Matcher).%New("<[^>]*>", pRequest.Note).ReplaceAll(""), "<>WC"), "<>", "")
	set r = ##class(FloorLoop.REST).CloseLine(pRequest.LineKey, "inbox", who, note, ##class(FloorLoop.Interop.Tasks).Host())
	set pResponse.summary = r.body.%ToJSON()
	quit $$$OK
}

}
