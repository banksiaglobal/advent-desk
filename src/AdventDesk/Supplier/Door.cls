/// What every service that takes answers of suppliers in shares: the answer is
/// looked at (AdventDesk.Supplier.Desk.Take) and handed on inside the production,
/// to the process that waits for it or to the task of the warehouse manager.
Class AdventDesk.Supplier.Door Extends Ens.BusinessService [ Abstract ]
{

/// Seconds the production gets to complete a task
Parameter TIMEOUT = 20;

Method Hand(reply As AdventDesk.Supplier.ReplyRequest, Output result As AdventDesk.Supplier.ReplyResult) As %Status
{
    do ##class(AdventDesk.Supplier.Desk).Take(reply, .deferToken, .answer, .task, .result)
    set sc = $$$OK
    // The process that waits goes on with the answer: the response its question deferred
    if deferToken '= "" set sc = ..SendDeferredResponse(deferToken, answer)
    // The desk had stopped waiting: the answer completes the task to call
    if $isobject(task) set sc = ..SendRequestSync(##class(AdventDesk.Setup.Production).#TASKOPERATION, task, .done, ..#TIMEOUT)
    if $$$ISERR(sc) {
        set result.Code = "error", result.Message = "The answer could not be handed on."
        $$$LOGSTATUS(sc)
    }
    quit $$$OK
}

}
