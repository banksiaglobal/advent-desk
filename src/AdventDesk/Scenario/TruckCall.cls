/// The call action of the template "ShipmentDelay", an item of the SCO
/// production. SCO starts it when a possibility of a run is chosen for an issue:
/// the desk chooses the one SCO recommends when baskets are at stake
/// (AdventDesk.Scenario.Desk.Follow()).
///
/// The process hands the warehouse manager a Workflow task: "Call North Pole
/// Confections about the truck due Dec 15: 81 baskets, $4,629 at stake". It waits
/// until the task is answered (POST /tasks/{id}/complete, or the Workflow Inbox
/// of the Management Portal), writes the answer down, as a promise when the
/// supplier named a day, and tells SCO the action is done: SCO closes the issue.
Class AdventDesk.Scenario.TruckCall Extends Ens.BusinessProcessBPL [ ClassType = persistent ]
{

/// BPL Definition
XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='SC.Core.BP.Message.CallActionRequest' response='Ens.Response' height='2000' width='2000' >
<context>
<property name='subject' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='255' />
</parameters>
</property>
<property name='message' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='2000' />
</parameters>
</property>
<property name='action' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='64' />
</parameters>
</property>
<property name='newDate' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='64' />
</parameters>
</property>
<property name='note' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='500' />
</parameters>
</property>
<property name='user' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='160' />
</parameters>
</property>
</context>
<sequence xend='200' yend='750' >
<code name='What is at stake' xpos='200' ypos='250' >
<![CDATA[ do ##class(AdventDesk.Scenario.Desk).TaskText(request.scenarioAnalysisId, .subject, .message)
 set context.subject = subject, context.message = message]]>
</code>
<call name='Ask the warehouse manager' target='Warehouse manager' async='1' xpos='200' ypos='350' >
<request type='EnsLib.Workflow.TaskRequest' >
<assign property='callrequest.%Actions' value='##class(AdventDesk.Scenario.Desk).#ACTIONS' action='set' />
<assign property='callrequest.%Subject' value='context.subject' action='set' />
<assign property='callrequest.%Message' value='context.message' action='set' />
<assign property='callrequest.%FormFields' value='##class(AdventDesk.Scenario.Desk).#FORMFIELDS' action='set' />
<assign property='callrequest.%Command' value='request.scenarioAnalysisId' action='set' />
</request>
<response type='EnsLib.Workflow.TaskResponse' >
<assign property='context.action' value='callresponse.%Action' action='set' />
<assign property='context.newDate' value='callresponse.%FormValues.GetAt("NewDate")' action='set' />
<assign property='context.note' value='callresponse.%FormValues.GetAt("Note")' action='set' />
<assign property='context.user' value='callresponse.%UserName' action='set' />
</response>
</call>
<sync name='Wait for the answer' calls='Ask the warehouse manager' type='all' xpos='200' ypos='450' />
<code name='Write the answer down' xpos='200' ypos='550' >
<![CDATA[ do ##class(AdventDesk.Scenario.Desk).Answered(request.scenarioAnalysisId, context.action, context.newDate, context.note, context.user)]]>
</code>
<code name='Tell SCO the call is done' xpos='200' ypos='650' >
<![CDATA[ do ##class(AdventDesk.Scenario.Desk).Done(request.scenarioAnalysisId)]]>
</code>
</sequence>
</process>
}

}
