/// Damp — the damp spell ahead at a site (FloorLoop.damp); the KPI FloorLoopDampAir raises an SCO Issue for the site while damp = 1.
Class FloorLoop.Data.Damp Extends %Persistent [ SqlTableName = Damp ]
{

/// SC_Data.Location.uid
Property site As %String(MAXLEN = 64) [ Required ];
/// 1 = a spell of 3+ hours at 85% RH or more is ahead whose air stays at 65% RH or more indoors at 15 C
Property damp As %Boolean;
Property spellFrom As %TimeStamp;
Property spellTo As %TimeStamp;
Property hours As %Integer;
Property maxRH As %Double;
Property maxDewC As %Double;
/// RH of the spell's air once warmed to the DC's 15 C
Property indoorRH As %Double;
Property trucks As %Integer;
Property holdTrucks As %Integer;
Property atStake As %Double;
Property title As %String(MAXLEN = 250);
Property detail As %String(MAXLEN = 2000);
Property action As %String(MAXLEN = 40);
Property actionAt As %TimeStamp;
Property actionBy As %String(MAXLEN = 80);
Property computedAt As %TimeStamp;
Index SiteIdx On site [ Unique ];

}
