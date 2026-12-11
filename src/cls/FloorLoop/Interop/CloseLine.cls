/// The floor marked a line done in SCO's Workflow inbox: close the SCO Issues behind it.
Class FloorLoop.Interop.CloseLine Extends Ens.Request
{

Property LineKey As %String(MAXLEN = 40);

/// the IRIS user who completed the task
Property Who As %String(MAXLEN = 128);

/// the note typed in the task's Note field, if any
Property Note As %String(MAXLEN = 200);

Storage Default
{
<Data name="CloseLineDefaultData">
<Subscript>"CloseLine"</Subscript>
<Value name="1">
<Value>LineKey</Value>
</Value>
<Value name="2">
<Value>Who</Value>
</Value>
<Value name="3">
<Value>Note</Value>
</Value>
</Data>
<DefaultData>CloseLineDefaultData</DefaultData>
<Type>%Storage.Persistent</Type>
}

}
