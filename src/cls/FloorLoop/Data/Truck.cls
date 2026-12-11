/// Truck — Floor Loop state kept next to SCO's own data model.
Class FloorLoop.Data.Truck Extends %Persistent [ SqlTableName = Truck ]
{

/// SC_Data.SupplyShipment.uid
Property shipment As %String(MAXLEN = 64) [ Required ];
Property supplierId As %String(MAXLEN = 64);
Property supplierName As %String(MAXLEN = 128);
Property origin As %String(MAXLEN = 128);
Property status As %String(MAXLEN = 32);
Property shipped As %TimeStamp;
Property eta As %TimeStamp;
/// modelled carton temperature on arrival
Property cargoC As %Double;
Property dockC As %Double;
Property dockDewC As %Double;
Property dockRH As %Double;
/// dock dew point minus carton temperature; positive = water condenses on the cartons
Property margin As %Double;
/// HOLD (margin >= 1 C), WATCH (0..1 C), OK
Property verdict As %String(VALUELIST = ",HOLD,WATCH,OK");
/// what the usual RH > 80% rule would say at the same hour
Property rhAlarm As %Boolean;
/// hours to keep the load wrapped indoors before the cartons are 1 C above the dew point
Property wrapHours As %Integer;
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index ShipmentIdx On shipment [ Unique ];


}
