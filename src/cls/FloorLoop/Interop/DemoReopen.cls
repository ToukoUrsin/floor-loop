/// Public demo only: lines marked done more than N minutes ago open again (^FloorLoop("reopenMinutes"), else the
/// environment's FLOORLOOP_REOPEN_MINUTES; the Fly image sets 10), so every visitor finds the full list. Not set: does nothing.
/// It runs in the production because the reopen writes SCO's Issues and rebuilds cubes: a web request's own process may,
/// a process it starts may not (the web application's roles stay with the request).
Class FloorLoop.Interop.DemoReopen Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
	set m = +$get(^FloorLoop("reopenMinutes"), $system.Util.GetEnviron("FLOORLOOP_REOPEN_MINUTES"))
	quit:m'>0 $$$OK
	lock +^FloorLoop("reopen"):0  else  quit $$$OK
	try { do ##class(FloorLoop.Setup).Reopen(m)  kill ^FloorLoop("reopenErr") } catch e { set ^FloorLoop("reopenErr") = $zdatetime($ztimestamp, 3)_" "_e.DisplayString() }
	lock -^FloorLoop("reopen")
	quit $$$OK
}

}
