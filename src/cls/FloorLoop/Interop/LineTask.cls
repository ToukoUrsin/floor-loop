/// The task SCO's Workflow engine puts in the FloorLoop Floor inbox for one line of the list.
Class FloorLoop.Interop.LineTask Extends EnsLib.Workflow.TaskRequest
{

/// The line's key on Floor Loop's list (C-SUP-0002, T-83cec37e, ...)
Property LineKey As %String(MAXLEN = 40);

Storage Default
{
<Data name="LineTaskDefaultData">
<Subscript>"LineTask"</Subscript>
<Value name="1">
<Value>LineKey</Value>
</Value>
</Data>
<DefaultData>LineTaskDefaultData</DefaultData>
<Type>%Storage.Persistent</Type>
}

}
