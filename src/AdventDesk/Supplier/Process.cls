/// The way of one question to a supplier, an item of the SCO production. The
/// whole of it is one session in Visual Trace:
///
///   1. the question goes out (AdventDesk.Supplier.AskOperation) and the process
///      waits for the answer, by a timer;
///   2. the answer, or its absence, is weighed (AdventDesk.Supplier.Desk.Decide):
///      a day the supplier named becomes a promise, priced by the desk and handed
///      to the scenario analysis of SCO;
///   3. no answer in time, "don't know", "not coming" or a day past the horizon:
///      the warehouse manager gets a Workflow task to call, and the process waits
///      until it is answered (POST /tasks/{id}/complete, the Workflow Inbox, or
///      the supplier answering after all).
Class AdventDesk.Supplier.Process Extends Ens.BusinessProcessBPL [ ClassType = persistent ]
{

/// BPL Definition
XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='AdventDesk.Supplier.AskRequest' response='Ens.Response' height='2000' width='2000' >
<context>
<property name='wait' type='%Integer' instantiate='0' />
<property name='verdict' type='%String' instantiate='0' >
<parameters>
<parameter name='MAXLEN'  value='16' />
</parameters>
</property>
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
<sequence xend='200' yend='1000' >
<code name='How long to wait' xpos='200' ypos='250' >
<![CDATA[ set row = ##class(AdventDesk.Data.Request).%OpenId(request.RequestId)
 set context.wait = $select($isobject(row) && (row.waitSeconds > 0): row.waitSeconds, 1: ##class(AdventDesk.Supplier.Desk).WaitSeconds())]]>
</code>
<call name='Ask the supplier' target='Advent Desk supplier request' async='1' xpos='200' ypos='350' >
<request type='AdventDesk.Supplier.AskRequest' >
<assign property='callrequest.RequestId' value='request.RequestId' action='set' />
</request>
<response type='AdventDesk.Supplier.Answer' />
</call>
<sync name='Wait for the answer' calls='Ask the supplier' timeout='context.wait' type='all' xpos='200' ypos='450' />
<code name='Weigh the answer' xpos='200' ypos='550' >
<![CDATA[ set context.verdict = ##class(AdventDesk.Supplier.Desk).Decide(request.RequestId, .subject, .message)
 set context.subject = subject, context.message = message]]>
</code>
<if name='Does the manager have to call' condition='context.verdict = "escalate"' xpos='200' ypos='650' xend='200' yend='900' >
<true>
<call name='Ask the warehouse manager' target='Warehouse manager' async='1' xpos='335' ypos='750' >
<request type='EnsLib.Workflow.TaskRequest' >
<assign property='callrequest.%Actions' value='##class(AdventDesk.Scenario.Desk).#ACTIONS' action='set' />
<assign property='callrequest.%Subject' value='context.subject' action='set' />
<assign property='callrequest.%Message' value='context.message' action='set' />
<assign property='callrequest.%FormFields' value='##class(AdventDesk.Scenario.Desk).#FORMFIELDS' action='set' />
<assign property='callrequest.%Command' value='##class(AdventDesk.Supplier.Desk).#COMMAND_request.RequestId' action='set' />
</request>
<response type='EnsLib.Workflow.TaskResponse' >
<assign property='context.action' value='callresponse.%Action' action='set' />
<assign property='context.newDate' value='callresponse.%FormValues.GetAt("NewDate")' action='set' />
<assign property='context.note' value='callresponse.%FormValues.GetAt("Note")' action='set' />
<assign property='context.user' value='callresponse.%UserName' action='set' />
</response>
</call>
<sync name='Wait for the call' calls='Ask the warehouse manager' type='all' xpos='335' ypos='850' />
<code name='Write the call down' xpos='335' ypos='950' >
<![CDATA[ do ##class(AdventDesk.Supplier.Desk).TaskDone(request.RequestId, context.action, context.newDate, context.note, context.user)]]>
</code>
</true>
</if>
</sequence>
</process>
}

}
