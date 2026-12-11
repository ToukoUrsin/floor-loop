/// LateShip — the store orders already past their date, for the warehouse (FloorLoop.late); the KPI FloorLoopLateToShip
/// raises an SCO Issue for the site while ship = 1 (a late order stock can ship now, or a delivery to confirm) and no one has acted.
Class FloorLoop.Data.LateShip Extends %Persistent [ SqlTableName = LateShip ]
{

/// SC_Data.Location.uid
Property site As %String(MAXLEN = 64) [ Required ];
Property ship As %Boolean;
/// store orders past their committed delivery date and not closed
Property orders As %Integer;
/// late orders with lines that never left the DC and that shippable stock covers now
Property fromStock As %Integer;
/// late orders with lines waiting for a part
Property waiting As %Integer;
/// late orders on a truck whose ETA is still ahead
Property onRoad As %Integer;
/// late orders on a truck whose ETA passed with no arrival in SCO
Property confirm As %Integer;
Property atStake As %Double;
Property title As %String(MAXLEN = 250);
Property doLine As %String(MAXLEN = 500);
Property detail As %String(MAXLEN = 2000);
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index SiteIdx On site [ Unique ];

}
