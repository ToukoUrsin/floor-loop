/// Planner -> Issue Operation: new truck and promise assessments are in; rebuild cubes and let the KPIs raise Issues.
Class FloorLoop.Interop.RaiseIssues Extends Ens.Request
{
/// counts by verdict, e.g. {"HOLD":3,"WATCH":5,"OK":102}
Property trucks As %String(MAXLEN = 400);
Property promises As %String(MAXLEN = 400);
Property damp As %String(MAXLEN = 1000);
Property suppliers As %String(MAXLEN = 1000);
/// late store orders, e.g. {"late":89,"ship":10,"confirm":69,...}
Property late As %String(MAXLEN = 1000);
/// parts the plan runs short of, e.g. {"parts":3,"first":"Dark Chocolate Santas","stop":"2026-12-23"}
Property cover As %String(MAXLEN = 1000);
Storage Default
{
<Type>%Storage.Persistent</Type>
}
}
