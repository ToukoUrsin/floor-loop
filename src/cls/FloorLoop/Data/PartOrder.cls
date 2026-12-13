/// PartOrder — one row per part the plan runs short of (FloorLoop.cover): the 21-day rule played forward to 31 Jan.
/// The KPI FloorLoopPartsToOrder raises an SCO Issue per row with orderNow = 1.
Class FloorLoop.Data.PartOrder Extends %Persistent [ SqlTableName = PartOrder ]
{

/// SC_Data.Product.uid of the part
Property part As %String(MAXLEN = 64) [ Required ];
Property name As %String(MAXLEN = 128);
Property orderNow As %Boolean;
/// first day the plan loses baskets for want of this part
Property stopDate As %String(MAXLEN = 10);
/// last day an order placed with the fastest supplier lands by stopDate
Property orderBy As %String(MAXLEN = 10);
/// when an order placed today (or on orderBy) lands
Property lands As %String(MAXLEN = 10);
/// units the plan is short of until 31 Jan
Property lost As %Integer;
/// units to order (weekly deliveries, rounded up to tens)
Property qty As %Integer;
/// what the order costs at CrunchCo's own purchase price, USD
Property cost As %Double;
/// baskets not built without the order, at store prices, USD
Property basketValue As %Double;
Property supplierId As %String(MAXLEN = 64);
Property supplierName As %String(MAXLEN = 128);
Property title As %String(MAXLEN = 250);
Property detail As %String(MAXLEN = 2000);
/// JSON: the numbers behind the line (stock, trucks, open orders, deliveries, baskets)
Property facts As %String(MAXLEN = 8000);
/// JSON: usable stock and lost units per day, before and after the floor's order
Property series As %String(MAXLEN = 16000);
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index PartIdx On part [ Unique ];

}
