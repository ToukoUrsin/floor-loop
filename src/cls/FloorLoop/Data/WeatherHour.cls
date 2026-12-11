/// WeatherHour — Floor Loop state kept next to SCO's own data model.
Class FloorLoop.Data.WeatherHour Extends %Persistent [ SqlTableName = WeatherHour ]
{

/// WARE = Harrisburg DC; SUP-000n = supplier DC; SUP-000n@0.5 = halfway along the straight line to Harrisburg
Property point As %String(MAXLEN = 40) [ Required ];
/// Local time, America/New_York
Property ts As %TimeStamp [ Required ];
Property tempC As %Double;
Property rh As %Double;
Property dewC As %Double;
Property source As %String(MAXLEN = 80);
Index PointTs On (point, ts) [ Unique ];


}
