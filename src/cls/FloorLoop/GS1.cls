/// GS1 Digital Link resolver (web application /01): https://<host>/01/<GTIN-14>/10/<lot>
/// A phone camera opens the Floor Loop lot page; a client asking for JSON gets the lot verdict directly.
Class FloorLoop.GS1 Extends %CSP.REST
{

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/:gtin/10/:lot" Method="GET" Call="Resolve"/>
<Route Url="/:gtin" Method="GET" Call="Item"/>
<Route Url="/:gtin/10/:lot" Method="HEAD" Call="Resolve"/>
<Route Url="/:gtin" Method="HEAD" Call="Item"/>
</Routes>
}

ClassMethod Resolve(gtin As %String, lot As %String) As %Status
{
	// an unknown or mismatched GTIN still answers for the lot, with a warning to check the label
	if $get(%request.CgiEnvs("HTTP_ACCEPT"))["application/json" {
		set %response.ContentType = "application/json"
		set v = ##class(FloorLoop.FEFO).Verdict(lot, gtin)
		set:'v.found %response.Status = "404 Not Found"
		write v.%ToJSON()
		quit $$$OK
	}
	set %response.Redirect = "/floorloop/m.html#lot="_$zconvert(lot,"O","URL")_"&gtin="_$zconvert(gtin,"O","URL")
	quit $$$OK
}

ClassMethod Item(gtin As %String) As %Status
{
	set item = ..ItemFor(gtin)
	set %response.ContentType = "application/json"
	if item="" { set %response.Status = "404 Not Found"  write {"error":"unknown GTIN", "gtin":(gtin), "message":(..Why(gtin))}.%ToJSON()  quit $$$OK }
	write ##class(FloorLoop.FEFO).Next(item).%ToJSON()
	quit $$$OK
}

ClassMethod ItemFor(gtin As %String) As %String [ Language = python ]
{
import floorloop.gs1 as G
return G.item_for(gtin) or ""
}


ClassMethod Why(gtin As %String) As %String [ Language = python ]
{
import floorloop.gs1 as G
g = (gtin or "").strip()
if not g.isdigit() or not 8 <= len(g) <= 14:
    return "%s is not a GTIN: a GTIN is 8 to 14 digits." % g[:30]
g = g.zfill(14)
if G.check_digit(g[:13]) != g[13]:
    return "GTIN %s has a wrong check digit (the last digit should be %s). Re-scan the label." % (g, G.check_digit(g[:13]))
return "No CrunchCo item has GTIN %s. Check the label before it ships." % g
}

}
