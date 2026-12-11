/// GS1 Digital Link resolver (web application /01): https://<host>/01/<GTIN-14>/10/<lot>
/// A phone camera opens the Floor Loop lot page; a client asking for JSON gets the lot verdict directly.
Class FloorLoop.GS1 Extends %CSP.REST
{

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/:gtin/10/:lot" Method="GET" Call="Resolve"/>
<Route Url="/:gtin" Method="GET" Call="Item"/>
</Routes>
}

ClassMethod Resolve(gtin As %String, lot As %String) As %Status
{
	set item = ..ItemFor(gtin)
	if item="" { set %response.Status = "404 Not Found"  write "unknown GTIN"  quit $$$OK }
	if $get(%request.CgiEnvs("HTTP_ACCEPT"))["application/json" {
		set %response.ContentType = "application/json"
		write ##class(FloorLoop.FEFO).Verdict(lot).%ToJSON()
		quit $$$OK
	}
	set %response.Redirect = "/floorloop/m.html#lot="_$zconvert(lot,"O","URL")
	quit $$$OK
}

ClassMethod Item(gtin As %String) As %Status
{
	set item = ..ItemFor(gtin)
	if item="" { set %response.Status = "404 Not Found"  write "unknown GTIN"  quit $$$OK }
	set %response.ContentType = "application/json"
	write ##class(FloorLoop.FEFO).Next(item).%ToJSON()
	quit $$$OK
}

ClassMethod ItemFor(gtin As %String) As %String [ Language = python ]
{
import floorloop.gs1 as G
return G.item_for(gtin) or ""
}

}
