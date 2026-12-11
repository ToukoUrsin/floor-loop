/// Promise — Floor Loop state kept next to SCO's own data model.
Class FloorLoop.Data.Promise Extends %Persistent [ SqlTableName = Promise ]
{

/// SC_Data.SalesOrder.uid
Property salesOrder As %String(MAXLEN = 64) [ Required ];
Property customerId As %String(MAXLEN = 64);
Property customerName As %String(MAXLEN = 128);
Property committed As %TimeStamp;
/// Monte Carlo probability of arriving by the committed delivery date
Property odds As %Double;
Property lines As %Integer;
Property driver As %String(MAXLEN = 300);
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index OrderIdx On salesOrder [ Unique ];
Index CustomerIdx On customerId;


}
