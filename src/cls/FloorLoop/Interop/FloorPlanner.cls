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
	set req.cover = ##class(FloorLoop.Setup).Cover()
	set sc = ..SendRequestSync("FloorLoop Issue Operation", req, .resp)
	quit:$$$ISERR(sc) sc
	set pResponse = resp
	// every open line without a task gets one in SCO's Workflow inbox (FloorLoop Floor Tasks)
	set p = ##class(FloorLoop.Interop.Tasks).Pending(), it = p.%GetIterator()
	while it.%GetNext(.i, .t) {
		set task = ##class(FloorLoop.Interop.OpenTask).%New(), task.LineKey = t.key, task.Subject = t.subject, task.Message = t.message
		do ..SendRequestAsync("FloorLoop Floor Tasks", task, 0)
	}
	quit $$$OK
}

Storage Default
{
<Type>%Storage.Persistent</Type>
}

}
