/// A Business Operation that completes a Workflow task of the desk with the
/// answer it was given: the process that waits for the task
/// (AdventDesk.Scenario.TruckCall) goes on from there.
Class AdventDesk.Scenario.TaskOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Complete(request As AdventDesk.Scenario.TaskRequest, Output response As Ens.Response) As %Status
{
    set task = ##class(EnsLib.Workflow.TaskResponse).%OpenId(request.TaskId)
    if '$isobject(task) quit $$$ERROR($$$GeneralError, "No Workflow task "_request.TaskId)
    if task.%TaskStatus.IsComplete quit $$$ERROR($$$GeneralError, "Workflow task "_request.TaskId_" is completed already")
    do task.%FormValues.SetAt(request.NewDate, "NewDate")
    do task.%FormValues.SetAt(request.Note, "Note")
    set task.%UserName = request.By
    quit ##class(EnsLib.Workflow.Engine).CompleteTask(task, request.Action)
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="AdventDesk.Scenario.TaskRequest">
    <Method>Complete</Method>
  </MapItem>
</MapItems>
}

}
