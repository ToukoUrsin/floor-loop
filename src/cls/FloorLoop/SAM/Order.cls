/// SCO scenario analysis (scsam) template FloorLoopPartOrder: the entry points SCO calls for each option of a part the
/// plan runs short of (transformations, validation, impacts), and the calls Floor Loop makes to SCO's scenario analysis
/// API classes. The logic is in floorloop/sam.py; see its docstring.
Class FloorLoop.SAM.Order
{

/// SCO's scenario analysis API classes, called in-process (the same classes behind /api/SC/scsam/v1). Returns
/// {"code": HTTP-style status, "body": SCO's answer} as JSON.
ClassMethod Api(what As %String, a As %String = "", b As %String = "") As %String
{
	do ##class(FloorLoop.Setup).EnsureCSP()
	set code = "", r = ""
	try {
		if what = "run" { set r = ##class(SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl).RunScenarioAnalysis({}.%FromJSON(a), .code) }
		elseif what = "get" { set r = ##class(SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl).GetScenarioAnalysisById(a, .code) }
		elseif what = "resolve" { set r = ##class(SC.Core.Analytics.SAM.API.ScenarioAnalysisApiImpl).ResolveScenarioAnalysis({"scenarioanalysisId":(a), "snapshotId":(b)}, .code, .trig) }
		elseif what = "template" { set r = ##class(SC.Core.Analytics.SAM.API.TemplateApiImpl).GetTemplateByName(a, .code) }
		elseif what = "create" { set r = ##class(SC.Core.Analytics.SAM.API.TemplateApiImpl).CreateTemplate({}.%FromJSON(a), .code) }
		else { quit }
	} catch e { set code = 500, r = e.DisplayString() }
	set out = {"code":(code)}
	if $isobject(r) { set out.body = r } else { set out.error = r }
	quit out.%ToJSON()
}

/// Deletes the template and its parts, so a new version can be registered.
ClassMethod Remove(name As %String)
{
	do ##class(FloorLoop.Setup).EnsureCSP()
	try { do ##class(SC.Core.Analytics.SAM.API.TemplateApiImpl).DeleteTemplate(name, .c) } catch { }
	for p = "transformations:FloorLoopOrderOptions", "validations:FloorLoopOrderChecks", "impacts:FloorLoopOrderImpacts" {
		try { do ##class(SC.Core.Analytics.SAM.API.TemplateComponentApiImpl).DeleteTemplateComponent($piece(p, ":"), $piece(p, ":", 2), .c) } catch { }
	}
	for p = "transformationrules:FLOrderToJan31", "transformationrules:FLOrderChristmasOnly", "transformationrules:FLOrderNothing", "validationrules:FLOrderPossible",
	        "impactrules:ShortUnits", "impactrules:BasketsLostUSD", "impactrules:OrderUSD", "impactrules:NothingShortPct" {
		try { do ##class(SC.Core.Analytics.SAM.API.RuleApiImpl).DeleteRule($piece(p, ":"), $piece(p, ":", 2), .c) } catch { }
	}
}

ClassMethod Install() As %String [ Language = python ]
{
import floorloop.sam as S
return S.install()
}

/// Starts SCO runs for the parts on the list that need one (after the list is computed). Returns how many.
ClassMethod StartAll(force As %Boolean = 0) As %Integer [ Language = python ]
{
import floorloop.sam as S
try:
    return S.ensure(force=bool(force))
except Exception as e:
    import iris
    iris.gref("^FloorLoop").set(["sam", "err", "ensure"], repr(e)[:500])
    return 0
}

/// Done picked option rule on the part's line: resolve SCO's run with that option's snapshot.
ClassMethod Choose(part As %String, rule As %String, note As %String = "") As %String [ Language = python ]
{
import floorloop.sam as S
return S.choose(part, rule, note)
}

/// Done on an order line (in its own job, after the BPL recorded the pick): resolve SCO's run with the picked option.
ClassMethod ChooseFor(uid As %String, actionTaken As %String, act As %String = "") As %String [ Language = python ]
{
import json, iris, floorloop.sam as S, floorloop.db as db
part = db.one("SELECT impactedObjectId FROM SC_Data.Issue WHERE uid = ? AND triggerObjectId = 'FloorLoopPartsToOrder'", uid)
if not part:
    return "not an order line"
note = ""
try:
    note = json.loads(act).get("message") or "" if act else ""
except Exception:
    pass
r = S.choose(part, S.rule_for(actionTaken), note or ("No order placed: " + (actionTaken or "")))
iris.gref("^FloorLoop").set(["sam", "chosen", part], r)
return r
}

ClassMethod AppliedNote(run As %String) As %String [ Language = python ]
{
import floorloop.sam as S
return S.applied_note(run)
}

/// Transformation FLOrderToJan31, called by SCO's Run Scenario Analysis job on the option's own snapshot.
ClassMethod OrderAll(productId As %String, supplierId As %String, warehouseId As %String, deliveriesAll As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Status [ Language = python ]
{
import floorloop.sam as S
return S.order(productId, supplierId, warehouseId, deliveriesAll, "all", snapshot, samRunContext)
}

ClassMethod OrderXmas(productId As %String, supplierId As %String, warehouseId As %String, deliveriesXmas As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Status [ Language = python ]
{
import floorloop.sam as S
return S.order(productId, supplierId, warehouseId, deliveriesXmas, "xmas", snapshot, samRunContext)
}

ClassMethod OrderNothing(productId As %String, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Status [ Language = python ]
{
import floorloop.sam as S
return S.nothing(snapshot)
}

ClassMethod Possible(mode, orderUid, lineKey, productId, supplierId, warehouseId, deliveriesAll, deliveriesXmas, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %Boolean [ Language = python ]
{
import floorloop.sam as S
return S.possible(mode, orderUid, supplierId, snapshot)
}

ClassMethod Short(mode, orderUid, lineKey, productId, supplierId, warehouseId, deliveriesAll, deliveriesXmas, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String [ Language = python ]
{
import floorloop.sam as S
return str(S.measure(mode, orderUid, productId, supplierId, snapshot)["ShortUnits"])
}

ClassMethod BasketsLost(mode, orderUid, lineKey, productId, supplierId, warehouseId, deliveriesAll, deliveriesXmas, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String [ Language = python ]
{
import floorloop.sam as S
return str(S.measure(mode, orderUid, productId, supplierId, snapshot)["BasketsLostUSD"])
}

ClassMethod OrderCost(mode, orderUid, lineKey, productId, supplierId, warehouseId, deliveriesAll, deliveriesXmas, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String [ Language = python ]
{
import floorloop.sam as S
return str(S.measure(mode, orderUid, productId, supplierId, snapshot)["OrderUSD"])
}

ClassMethod Odds(mode, orderUid, lineKey, productId, supplierId, warehouseId, deliveriesAll, deliveriesXmas, samRunContext As %DynamicObject, snapshot As SC.Core.Analytics.SAM.Data.Internal.Snapshot) As %String [ Language = python ]
{
import floorloop.sam as S
return str(S.measure(mode, orderUid, productId, supplierId, snapshot)["NothingShortPct"])
}

}
