/// Data Integration: pulls hourly weather (Open-Meteo, no key; bundled snapshot if offline) for the warehouse
/// and the supplier routes, stores it in FloorLoop_Data.WeatherHour and hands it to the Floor Planner.
Class FloorLoop.Interop.WeatherService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// 0 (default) = the weather snapshot taken on the dataset's day (11 Dec 2026), so every install sees the same Monday;
/// 1 = call Open-Meteo now (real use; falls back to the snapshot if the call fails)
Property Live As %Boolean [ InitialExpression = 0 ];

Parameter SETTINGS = "Live:Basic";

/// set once the service has been polled after the production started
Property Polled As %Boolean [ InitialExpression = 0, Transient ];

/// A machine stopped while SC's one-minute master task ran leaves that task suspended, and then SCO never moves an
/// issue analysis that waits on a workflow task to "workflow". The demo machine stops when idle, so resume it here.
Method OnInit() As %Status
{
	try {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM %SYS.Task WHERE NameSpace = ? AND Suspended <> 0", $namespace)
		while rs.%Next() { do ##class(%SYS.Task).Resume(rs.ID) }
	} catch { }
	quit $$$OK
}

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
	// FLOORLOOP_SKIP_BOOT_RUN=1 (the one-CPU public demo): the image already holds a finished run, so the first poll after
	// a start does nothing and the machine answers visitors instead of rebuilding the same cubes; the hourly runs go on
	if '..Polled {
		set ..Polled = 1
		if ($system.Util.GetEnviron("FLOORLOOP_SKIP_BOOT_RUN") = 1) && ($get(^FloorLoop("lastRun")) '= "") quit $$$OK
	}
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
