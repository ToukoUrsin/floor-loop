/// BPL: every open line of the list becomes a task in SCO's Workflow inbox for the FloorLoop Floor role. When someone
/// marks the task Done there, the process asks the Issue Operation to close the line's SCO Issues. When the floor taps
/// Done on the page or phone instead, Floor Loop completes the task, and the process finds the Issues already closed.
Class FloorLoop.Interop.FloorTasks Extends Ens.BusinessProcessBPL
{

XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='FloorLoop.Interop.OpenTask' response='Ens.Response' height='2000' width='2000' >
<context>
<property name='Action' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='50' />
</parameters>
</property>
<property name='Note' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='200' />
</parameters>
</property>
<property name='User' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='128' />
</parameters>
</property>
</context>
<sequence xend='200' yend='650' >
<call name='Floor inbox' target='FloorLoop Floor' async='1' xpos='200' ypos='250' >
<annotation><![CDATA[A task in SCO's Workflow inbox for the FloorLoop Floor role]]></annotation>
<request type='FloorLoop.Interop.LineTask' >
<assign property="callrequest.%Subject" value="request.Subject" action="set" />
<assign property="callrequest.%Message" value="request.Message" action="set" />
<assign property="callrequest.%Actions" value="&quot;Done&quot;" action="set" />
<assign property="callrequest.%FormFields" value="&quot;Note&quot;" action="set" />
<assign property="callrequest.LineKey" value="request.LineKey" action="set" />
</request>
<response type='EnsLib.Workflow.TaskResponse' >
<assign property="context.Action" value="callresponse.%Action" action="set" />
<assign property="context.User" value="callresponse.%UserName" action="set" />
<assign property="context.Note" value="$extract(callresponse.%FormValues.GetAt(&quot;Note&quot;),1,200)" action="set" />
</response>
</call>
<sync name='Wait for the floor' calls='Floor inbox' type='all' xpos='200' ypos='350' />
<if name='Done?' condition='context.Action="Done"' xpos='200' ypos='450' xend='200' yend='600' >
<true>
<call name='Close in SCO' target='FloorLoop Issue Operation' async='0' xpos='335' ypos='550' >
<annotation><![CDATA[Close the line's SCO Issues (no-op when the page already did)]]></annotation>
<request type='FloorLoop.Interop.CloseLine' >
<assign property="callrequest.LineKey" value="request.LineKey" action="set" />
<assign property="callrequest.Who" value="context.User" action="set" />
<assign property="callrequest.Note" value="context.Note" action="set" />
</request>
<response type='FloorLoop.Interop.Result' />
</call>
</true>
</if>
</sequence>
</process>
}

Storage Default
{
<Type>%Storage.Persistent</Type>
}

}
