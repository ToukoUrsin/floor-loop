/// Business process: turns fresh weather into truck verdicts (condensation) and fresh history into store-order odds,
/// then asks the Issue Operation to let SCO's KPIs raise the Issues the floor will work from.
Class FloorLoop.Interop.FloorPlanner Extends Ens.BusinessProcess
{

Method OnRequest(pRequest As FloorLoop.Interop.WeatherBatch, Output pResponse As FloorLoop.Interop.Result) As %Status
{
	set req = ##class(FloorLoop.Interop.RaiseIssues).%New()
	set req.trucks = ##class(FloorLoop.Setup).AssessTrucks()
	set req.damp = ##class(FloorLoop.Setup).Damp()
	set req.suppliers = ##class(FloorLoop.Setup).Suppliers()
	set req.promises = ##class(FloorLoop.Setup).Promises()
	set req.late = ##class(FloorLoop.Setup).Late()
	set sc = ..SendRequestSync("FloorLoop Issue Operation", req, .resp)
	quit:$$$ISERR(sc) sc
	set pResponse = resp
	quit $$$OK
}

Storage Default
{
<Type>%Storage.Persistent</Type>
}

}
