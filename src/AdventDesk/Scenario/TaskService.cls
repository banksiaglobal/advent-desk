/// The door of the production for an answered task: POST /tasks/{id}/complete
/// asks here, and the production completes the Workflow task
/// (AdventDesk.Scenario.TaskOperation). The user of the API may not touch the
/// Workflow tables himself; the production may.
/// The service has no adapter: it only runs when Answer() is called.
Class AdventDesk.Scenario.TaskService Extends Ens.BusinessService
{

/// The item that does the work
Property TargetConfigName As %String(MAXLEN = 128);

Parameter SETTINGS = "TargetConfigName:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

/// Seconds the production gets to complete the task
Parameter TIMEOUT = 20;

/// Hands the answer to the production and waits until the task is completed
ClassMethod Answer(taskId As %String, action As %String, date As %String = "", note As %String = "", by As %String = "") As %Status
{
    set sc = $$$OK
    try {
        set sc = ##class(Ens.Director).CreateBusinessService(##class(AdventDesk.Setup.Production).#TASKSERVICE, .service)
        if $$$ISERR(sc) quit
        set request = ##class(AdventDesk.Scenario.TaskRequest).%New()
        set request.TaskId = taskId, request.Action = action, request.NewDate = date, request.Note = note, request.By = by
        set sc = service.ProcessInput(request)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

Method OnProcessInput(pInput As AdventDesk.Scenario.TaskRequest, Output pOutput As %RegisteredObject) As %Status
{
    quit ..SendRequestSync(..TargetConfigName, pInput, .pOutput, ..#TIMEOUT)
}

}
