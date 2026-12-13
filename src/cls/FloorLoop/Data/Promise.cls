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
/// days from the as-of day to the committed delivery date
Property slack As %Integer;
/// on today's call list: among the 20% of orders due in the next 7 days with the fewest days left, leaving out orders whose odds are 90% or more (ties: lowest odds)
Property callNow As %Boolean;
Property driver As %String(MAXLEN = 300);
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index OrderIdx On salesOrder [ Unique ];
Index CustomerIdx On customerId;


}
