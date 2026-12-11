/// The Workflow side of the list: which open lines still need a task in the FloorLoop Floor inbox, and completing a
/// line's task when the floor marks it done on the page or phone.
Class FloorLoop.Interop.Tasks
{

Parameter ROLE = "FloorLoop Floor";

/// A host the line cache is kept under (lines are the same for every host; only their phone links differ).
ClassMethod Host() As %String
{
	set h = $order(^FloorLoop("linesCache", ""))
	quit $select(h'="":h, 1:"http://localhost:52773")
}

/// [{key, subject, message}] for each line that is not done and has no open task, last line first: the inbox lists the newest
/// task on top, so line 1 is created last.
ClassMethod Pending() As %DynamicArray
{
	set out = [], all = {}.%FromJSON(##class(FloorLoop.REST).LinesCached(..Host())), it = all.lines.%GetIterator()
	while it.%GetNext(.i, .l) {
		continue:l.done
		continue:..OpenTasks(l.key)
		set msg = l.do_$select(l.do'="":" ", 1:"")_l.detail_$select(l.atStakeText'="":" At stake: "_l.atStakeText_".", 1:"")
		do out.%Push({"key":(l.key), "subject":($extract("Line "_l.n_": "_l.title, 1, 250)), "message":($extract(msg, 1, 2000))})
	}
	set rev = []
	for i = out.%Size()-1:-1:0 { do rev.%Push(out.%Get(i)) }
	quit rev
}

ClassMethod OpenTasks(key As %String) As %Integer
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM EnsLib_Workflow.TaskResponse r JOIN FloorLoop_Interop.LineTask t ON t.ID = r.TaskStatus_Request WHERE r.TaskStatus_IsComplete = 0 AND t.LineKey = ?", key)
	quit:rs.%SQLCODE<0 0
	do rs.%Next()
	quit +rs.%Get("n")
}

/// The floor did the line on the page or phone: complete its open task(s) with the Done action, as that person.
ClassMethod Complete(key As %String, who As %String) As %Integer
{
	set n = 0
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT r.ID AS id FROM EnsLib_Workflow.TaskResponse r JOIN FloorLoop_Interop.LineTask t ON t.ID = r.TaskStatus_Request WHERE r.TaskStatus_IsComplete = 0 AND t.LineKey = ?", key)
	quit:rs.%SQLCODE<0 0
	while rs.%Next() {
		set task = ##class(EnsLib.Workflow.TaskResponse).%OpenId(rs.%Get("id"))
		continue:'$isobject(task)
		// CompleteTask takes the response's user from the task's AssignedTo (the inbox sets it when someone takes the task)
		set task.%TaskStatus.AssignedTo = $extract("Floor Loop ("_who_")", 1, 128)
		set sc = ##class(EnsLib.Workflow.Engine).CompleteTask(task, "Done")
		set:$$$ISOK(sc) n = n + 1
	}
	quit n
}

/// Reset: cancel every open Floor Loop task (its process ends without closing anything), so the inbox is rebuilt in the new line order.
ClassMethod CancelAll() As %Integer
{
	set n = 0
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT r.ID AS id FROM EnsLib_Workflow.TaskResponse r JOIN FloorLoop_Interop.LineTask t ON t.ID = r.TaskStatus_Request WHERE r.TaskStatus_IsComplete = 0")
	quit:rs.%SQLCODE<0 0
	while rs.%Next() {
		set task = ##class(EnsLib.Workflow.TaskResponse).%OpenId(rs.%Get("id"))
		continue:'$isobject(task)
		set:$$$ISOK(##class(EnsLib.Workflow.Engine).CompleteTask(task, "")) n = n + 1
	}
	quit n
}

/// After a reset or a reopen: hand the lines without a task to the process, through the Line Feed service.
ClassMethod OpenAll() As %Integer
{
	quit:'##class(Ens.Director).IsProductionRunning() 0
	set sc = ##class(Ens.Director).CreateBusinessService("FloorLoop Line Feed", .bs)
	quit:$$$ISERR(sc)||'$isobject(bs) 0
	set sc = bs.ProcessInput("", .n)
	quit +$get(n)
}

/// The FloorLoop Floor role, with the given IRIS users as members (their Workflow inbox in the User Portal shows the tasks).
ClassMethod Role(users As %String = "") As %Status
{
	if '##class(EnsLib.Workflow.RoleDefinition).%ExistsId(..#ROLE) {
		set sc = ##class(EnsLib.Workflow.RoleDefinition).CreateRole(..#ROLE)  quit:$$$ISERR(sc) sc
	}
	for i=1:1:$length(users, ",") {
		set u = $piece(users, ",", i)  continue:u=""
		if '##class(EnsLib.Workflow.UserDefinition).%ExistsId(u) do ##class(EnsLib.Workflow.UserDefinition).CreateUser(u)
		do ##class(EnsLib.Workflow.RoleDefinition).AddUserToRole(..#ROLE, u)
	}
	quit $$$OK
}

}
