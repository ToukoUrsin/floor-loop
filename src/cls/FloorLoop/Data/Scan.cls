/// Scan — Floor Loop state kept next to SCO's own data model.
Class FloorLoop.Data.Scan Extends %Persistent [ SqlTableName = Scan ]
{

Property at As %TimeStamp [ InitialExpression = {$ZDATETIME($ZTIMESTAMP,3,1,3)} ];
/// lot | line | gs1
Property kind As %String(MAXLEN = 20);
Property code As %String(MAXLEN = 200);
Property result As %String(MAXLEN = 400);
Property ms As %Double;
Property agent As %String(MAXLEN = 300);


}
