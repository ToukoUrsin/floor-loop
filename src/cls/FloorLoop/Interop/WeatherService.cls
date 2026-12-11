/// Data Integration: pulls hourly weather (Open-Meteo, no key; bundled snapshot if offline) for the warehouse
/// and the supplier routes, stores it in FloorLoop_Data.WeatherHour and hands it to the Floor Planner.
Class FloorLoop.Interop.WeatherService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// 0 (default) = the weather snapshot taken on the dataset's day (11 Dec 2026), so every install sees the same Monday;
/// 1 = call Open-Meteo now (real use; falls back to the snapshot if the call fails)
Property Live As %Boolean [ InitialExpression = 0 ];

Parameter SETTINGS = "Live:Basic";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
	set r = {}.%FromJSON(##class(FloorLoop.Setup).Weather(..Live))
	set msg = ##class(FloorLoop.Interop.WeatherBatch).%New()
	set msg.source = r.source, msg.points = r.points, msg.hours = r.hours, msg.error = r.error
	set msg.fetchedAt = $zdatetime($ztimestamp, 3)
	set ^FloorLoop("weatherSource") = r.source
	set sc = ..SendRequestAsync("FloorLoop Floor Planner", msg)
	set ^FloorLoop("lastSession") = ..%SessionId
	quit sc
}

}
