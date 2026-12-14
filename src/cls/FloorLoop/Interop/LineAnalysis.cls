/// SCO's issue analysis for a Floor Loop Issue: the business process every Floor Loop Issue names in its processName.
/// SCO's Run Issue Analysis job starts it (SC.Core.BP.Message.IssueAnalysisRequest). It writes the root cause, impact,
/// recommendation and the options (SCO action scenarios A, B, C) on the run SCO opened, then waits in SCO's Workflow for
/// the floor's choice. Done on the page, the phone or the line's inbox task sends that choice through SCO's own
/// completeissueworkflow (SC.Core.API.KPI.IssueApiImpl:CompleteWorkflow), which completes this process's task; the
/// process records the chosen option on the analysis and tells SCO the action succeeded (IssueUtil:WorkflowActionStatus),
/// and SCO closes the Issue with the floor's note.
Class FloorLoop.Interop.LineAnalysis Extends Ens.BusinessProcessBPL
{

/// The Workflow role of the option tasks. It has no members: people pick an option with Done on the page, the phone
/// or the line's task in the FloorLoop Floor inbox, and Floor Loop passes the choice to SCO.
Parameter ROLE = "FloorLoop Issue Options";

XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='SC.Core.BP.Message.IssueAnalysisRequest' response='Ens.Response' contextsuperclass='SC.Core.BP.IssueContext' height='2000' width='2000' >
<context>
<property name='uid' type='%String' instantiate='0' >
<annotation><![CDATA[The Issue's uid (as in the request)]]></annotation>
<parameters><parameter name='MAXLEN' value='64' /></parameters>
</property>
<property name='options' type='%String' instantiate='0' >
<annotation><![CDATA[The option numbers offered to the floor, comma-separated]]></annotation>
<parameters><parameter name='MAXLEN' value='50' /></parameters>
</property>
<property name='subject' type='%String' instantiate='0' >
<parameters><parameter name='MAXLEN' value='250' /></parameters>
</property>
<property name='message' type='%String' instantiate='0' >
<parameters><parameter name='MAXLEN' value='2000' /></parameters>
</property>
</context>
<sequence xend='200' yend='1050' >
<assign name='Which Issue' property='context.issueId' value='request.issueId' action='set' xpos='200' ypos='250' />
<assign name='Its uid' property='context.uid' value='request.issueId' action='set' xpos='200' ypos='300' />
<code name='The run SCO opened' xpos='200' ypos='350' >
<annotation><![CDATA[Write on the analysis record SCO's job created for this run (not a new one)]]></annotation>
<![CDATA[ if request.issueAnalysisId '= "" { set a = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(request.issueAnalysisId)  set:$isobject(a) context.analysis = a } ]]>
</code>
<assign name='Which analysis' property='context.analysis.processName' value='request.targetProcess' action='set' xpos='200' ypos='450' />
<code name='Analyse the line' xpos='200' ypos='550' >
<annotation><![CDATA[Root cause, impact, recommendation and options A, B, C from the Issue's line on Sam's list]]></annotation>
<![CDATA[ $$$ThrowOnError(##class(FloorLoop.Interop.LineAnalysis).Analyse(context)) ]]>
</code>
<code name='Save it on the Issue' xpos='200' ypos='650' >
<![CDATA[ $$$ThrowOnError(context.saveAnalysisToIssue()) ]]>
</code>
<if name='Any options?' condition='context.options&apos;=""' xpos='200' ypos='750' xend='200' yend='1000' >
<true>
<call name='Wait for the floor' target='FloorLoop Issue Options' async='1' xpos='335' ypos='850' >
<request type='EnsLib.Workflow.TaskRequest' >
<assign property="callrequest.%Subject" value="context.subject" action="set" />
<assign property="callrequest.%Message" value="context.message" action="set" />
<assign property="callrequest.%Actions" value="context.options" action="set" />
<assign property="callrequest.%Command" value="context.uid" action="set" />
<assign property="callrequest.%TaskHandler" value='"FloorLoop.Interop.OptionTask"' action="set" />
</request>
<response type='EnsLib.Workflow.TaskResponse' >
<assign property="context.analysis.actionTaken" value="callresponse.%Action" action="set" />
</response>
</call>
<sync name='Until an option is picked' calls='Wait for the floor' type='all' xpos='335' ypos='950' />
<code name='Close it in SCO' xpos='335' ypos='1000' >
<annotation><![CDATA[Record the chosen option and tell SCO the workflow action succeeded: SCO closes the Issue]]></annotation>
<![CDATA[ do ##class(FloorLoop.Interop.LineAnalysis).Chosen(context) ]]>
</code>
</true>
</if>
</sequence>
</process>
}

/// Fills context.analysis and its scenarios (options) for the line whose Issue this is.
ClassMethod Analyse(context As SC.Core.BP.IssueContext) As %Status
{
	set a = {}.%FromJSON(..Facts(context.uid)), an = context.analysis
	if a.none '= "" { set an.statusMessage = a.none  quit $$$OK }
	set an.urgency = a.urgency, an.severity = $select(context.issue.severity'="":context.issue.severity, 1:2)
	set an.rootCauseAnalysis = a.rootCauseAnalysis, an.impactAnalysis = a.impactAnalysis, an.recommendation = a.recommendation, an.supportingData = a.supportingData
	set opts = "", it = a.options.%GetIterator()
	while it.%GetNext(.i, .o) {
		$$$ThrowOnError(context.createNewScenario())
		set s = context.newScenario
		set s.optionNumber = o.optionNumber, s.optionName = o.optionName, s.description = o.description, s.recommended = o.recommended
		set s.feasibility = o.feasibility, s.supportingData = o.supportingData, s.costImpact = o.costImpact, s.timeImpact = o.timeImpact
		$$$ThrowOnError(context.addScenarioToAnalysis())
		set:o.feasibility opts = opts_$select(opts="":"", 1:",")_o.optionNumber
	}
	set context.options = opts, context.subject = $extract(a.title, 1, 250)
	set context.message = $extract(a.rootCauseAnalysis_" "_a.impactAnalysis_" Recommended: "_a.recommendation, 1, 2000)
	quit $$$OK
}

/// Carries out the picked option in SCO's data when it is an order or a hold (floorloop/act.py); "" when it changes no data.
ClassMethod Act(uid As %String, pick As %String) As %String [ Language = python ]
{
import floorloop.act as A
return A.apply(uid, pick)
}

/// Takes what the picks on these Issues (a JSON array of uids) did back out of SCO's data: Undo, reopen, reset.
ClassMethod Unact(uids As %String) As %Integer [ Language = python ]
{
import json, floorloop.act as A
return A.undo(json.loads(uids or "[]"))
}

ClassMethod UnactAll() As %Integer [ Language = python ]
{
import floorloop.act as A
return A.undo_all()
}

ClassMethod Facts(uid As %String) As %String [ Language = python ]
{
import time, iris, floorloop.analysis as A
c0, t0 = time.process_time(), time.time()
r = A.analyse(uid)
try:
    iris.cls("FloorLoop.Util").ProfAdd("bpl.facts", int((time.process_time() - c0) * 1000), time.time() - t0)
except Exception:
    pass
return r
}

/// The floor picked an option (Done, or a reset that cancels the task with no option): record it and let SCO close the Issue.
ClassMethod Chosen(context As SC.Core.BP.IssueContext)
{
	set an = context.analysis, pick = an.actionTaken
	if pick = "" { set an.status = "terminated", an.statusMessage = "Task cancelled (list reset): no option was chosen."  do an.%Save()  quit }
	for i=1:1:an.scenarios.Count() { set s = an.scenarios.GetAt(i)  if s.optionNumber = pick { set an.actionTaken = $extract(pick_": "_s.optionName, 1, 128)  quit } }
	set an.resolution = "workflowAction", an.status = "completed"
	// an order or a hold the floor picked is carried out in SCO's own data (purchase order, inventory status)
	set act = ..Act(context.uid, an.actionTaken)
	if act '= "" { try { set an.statusMessage = $extract({}.%FromJSON(act).message, 1, 250) } catch { } }
	do an.%Save()
	do:act'="" ##class(FloorLoop.REST).PatchActed(context.uid, act)
	// a part to order: SCO's scenario analysis run is resolved with the picked option's snapshot (its own job)
	job ##class(FloorLoop.SAM.Order).ChooseFor(context.uid, an.actionTaken, act)
	// SCO's completeissueworkflow marks the Issue "workflow action triggered" a few seconds after it completed this task;
	// the success report waits for that in its own job, so this process (one job for all lines) is free for the next pick
	job ##class(FloorLoop.Interop.LineAnalysis).Succeeded(context.uid)
}

/// Tells SCO the floor's option was carried out (IssueUtil:WorkflowActionStatus), which closes the Issue with the floor's
/// note, once completeissueworkflow has marked it "workflow action triggered". An Issue closed or reopened meanwhile
/// (a reset, or the KPIs rerun) is left as it is: WorkflowActionStatus would wait for it forever.
ClassMethod Succeeded(uid As %String)
{
	for k=1:1:300 {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status FROM SC_Data.Issue WHERE uid = ?", uid)
		quit:'rs.%Next()
		quit:(rs.status'="workflow")&&(rs.status'="workflow action triggered")
		if rs.status = "workflow action triggered" { do ##class(SC.Core.Util.IssueUtil).WorkflowActionStatus(uid, 1)  quit }
		hang 0.1
	}
}

}
