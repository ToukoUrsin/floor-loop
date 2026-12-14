/// Recommendation rule of the scenario template FloorLoopPartOrder: the option with fewer units short to 31 Jan, then the
/// cheaper order (FloorLoop.SAM.Functions.FloorLoopOrderBetter).
Class FloorLoop.SAM.Rule Extends Ens.Rule.Definition
{

Parameter RULECONTEXT = "SC.Core.BP.Message.ComparatorContext";

XData RuleDefinition [ XMLNamespace = "http://www.intersystems.com/rule" ]
{
<ruleDefinition alias="" context="SC.Core.BP.Message.ComparatorContext" production="">
<ruleSet name="" effectiveBegin="" effectiveEnd="">
<rule name="fewerShortThenCheaper" disabled="false">
<when condition="1">
<return>FloorLoopOrderBetter(optionA,optionB)</return>
</when>
</rule>
</ruleSet>
</ruleDefinition>
}

}
