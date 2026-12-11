/// The task an SCO issue analysis of a Floor Loop line waits on (the FloorLoop Issue Options role). It goes to nobody's inbox:
/// the floor picks an option with Done on the page, the phone or the line's task in the FloorLoop Floor inbox, and Floor Loop
/// passes it to SCO's completeissueworkflow, which completes this task.
Class FloorLoop.Interop.OptionTask Extends EnsLib.Workflow.TaskResponse
{

/// No users to hand it to, on purpose: SCO's completeissueworkflow completes it (the default handler logs an error instead).
Method OnNewTask(pRequest As EnsLib.Workflow.TaskRequest) As %Status
{
	quit $$$OK
}

}
