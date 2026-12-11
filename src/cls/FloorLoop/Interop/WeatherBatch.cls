/// One weather fetch for the Harrisburg DC and the six supplier routes.
Class FloorLoop.Interop.WeatherBatch Extends Ens.Request
{
Property source As %String(MAXLEN = 200);
Property points As %Integer;
Property hours As %Integer;
Property error As %String(MAXLEN = 400);
Property fetchedAt As %TimeStamp;
Storage Default
{
<Type>%Storage.Persistent</Type>
}
}
