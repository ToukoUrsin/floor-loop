/// Function set for FloorLoop.SAM.Rule (a rule expression calls functions, not classes).
Class FloorLoop.SAM.Functions Extends Ens.Rule.FunctionSet
{

/// "A" when option A leaves fewer units short (by one or more), or as many and costs less; "B" the other way round; else "equal".
/// The options carry the impact rule names as keys.
ClassMethod FloorLoopOrderBetter(a As %DynamicObject, b As %DynamicObject) As %String
{
	set sa = +a.ShortUnits, sb = +b.ShortUnits, ca = +a.OrderUSD, cb = +b.OrderUSD
	if (sb - sa) '< 1 { quit "A" }
	if (sa - sb) '< 1 { quit "B" }
	if ca < cb { quit "A" }
	if cb < ca { quit "B" }
	quit "equal"
}

}
