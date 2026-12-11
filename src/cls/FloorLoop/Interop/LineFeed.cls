/// Hands the open lines that have no Workflow task yet to the FloorLoop Floor Tasks process. Called after a reset or a
/// reopen (outside the hourly run, which does the same from the Floor Planner).
Class FloorLoop.Interop.LineFeed Extends Ens.BusinessService
{

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
	set n = 0, p = ##class(FloorLoop.Interop.Tasks).Pending(), it = p.%GetIterator()
	while it.%GetNext(.i, .t) {
		set req = ##class(FloorLoop.Interop.OpenTask).%New(), req.LineKey = t.key, req.Subject = t.subject, req.Message = t.message
		set sc = ..SendRequestAsync("FloorLoop Floor Tasks", req)
		set:$$$ISOK(sc) n = n + 1
	}
	set pOutput = n
	quit $$$OK
}

}
