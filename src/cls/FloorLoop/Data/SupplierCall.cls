/// SupplierCall — one row per supplier with late trucks (FloorLoop.suppliers); the KPI FloorLoopSuppliersToCall raises an SCO Issue per row with callNow = 1.
Class FloorLoop.Data.SupplierCall Extends %Persistent [ SqlTableName = SupplierCall ]
{

/// SC_Data.Supplier.uid
Property supplierId As %String(MAXLEN = 64) [ Required ];
Property supplierName As %String(MAXLEN = 128);
/// 1 = a late truck carries a part the DC is short of, its ETA has passed, or it is 2+ days late
Property callNow As %Boolean;
Property lateTrucks As %Integer;
Property lateUnits As %Integer;
/// cargo on the late trucks at CrunchCo's purchase price, USD
Property lateValue As %Double;
/// late cargo plus the store orders waiting for a part the DC is short of, USD
Property atStake As %Double;
/// parts on the late trucks that the DC is short of, comma separated
Property shortParts As %String(MAXLEN = 400);
/// share of the supplier's deliveries that arrived after the committed date
Property lateShare As %Double;
Property backupId As %String(MAXLEN = 64);
Property backupName As %String(MAXLEN = 128);
Property title As %String(MAXLEN = 250);
Property detail As %String(MAXLEN = 2000);
/// SC_Data.SupplyShipment.uid of the late trucks, comma separated
Property trucks As %String(MAXLEN = 4000);
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index SupplierIdx On supplierId [ Unique ];

}
