/// Rebuilds the Floor Loop cubes and runs SCO's KPI issue update (SC.Core.Util.KpiIssueUtil) for the three issue KPIs.
Class FloorLoop.Interop.IssueOperation Extends Ens.BusinessOperation
{

XData MessageMap
{
<MapItems>
<MapItem MessageType="FloorLoop.Interop.RaiseIssues"><Method>Raise</Method></MapItem>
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

}
