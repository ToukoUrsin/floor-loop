/// Call action of the scenario template FloorLoopPartOrder. SCO calls it when a run is resolved, which Floor Loop does
/// with the option the floor picked (Done). The order itself is written into SC_Data by the floor's Done (FloorLoop.Interop
/// .LineAnalysis, floorloop/act.py); this reports to SCO that the action ran, with what it wrote.
Class FloorLoop.SAM.Applied Extends Ens.BusinessProcess
{

Method OnRequest(request As SC.Core.BP.Message.CallActionRequest, Output response As Ens.Response) As %Status
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Core_Analytics_SAM_Data.ScenarioAnalysis WHERE contextId = ?", request.contextId)
	quit:'rs.%Next() $$$OK
	quit ##class(SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl).CallActionStatus(rs.uid, $$$OK, ##class(FloorLoop.SAM.Order).AppliedNote(rs.uid))
}

}
