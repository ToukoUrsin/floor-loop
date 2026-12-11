/// One open line of the list, handed to the FloorLoop Floor Tasks process.
Class FloorLoop.Interop.OpenTask Extends Ens.Request
{

Property LineKey As %String(MAXLEN = 40);

Property Subject As %String(MAXLEN = 250);

Property Message As %String(MAXLEN = 2000);

Storage Default
{
<Data name="OpenTaskDefaultData">
<Subscript>"OpenTask"</Subscript>
<Value name="1">
<Value>LineKey</Value>
</Value>
<Value name="2">
<Value>Subject</Value>
</Value>
<Value name="3">
<Value>Message</Value>
</Value>
</Data>
<DefaultData>OpenTaskDefaultData</DefaultData>
<Type>%Storage.Persistent</Type>
}

}
