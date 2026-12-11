/// LotAction — Floor Loop state kept next to SCO's own data model.
Class FloorLoop.Data.LotAction Extends %Persistent [ SqlTableName = LotAction ]
{

/// SC_Data.ProductInventory.uid
Property lot As %String(MAXLEN = 64) [ Required ];
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Index LotIdx On lot [ Unique ];


}
