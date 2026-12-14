/// The door of the production for the questions to suppliers. The REST API and
/// the answer page ask here: a new question starts its process, an answer is
/// handed to the process that waits for it. The service has no adapter: it only
/// runs when Start() or Reply() is called.
Class AdventDesk.Supplier.DeskService Extends AdventDesk.Supplier.Door
{

/// Starts the process of a question. session is the session of the production,
/// for Visual Trace.
ClassMethod Start(requestId As %Integer, Output session As %String) As %Status
{
    set sc = $$$OK, session = ""
    try {
        set sc = ##class(Ens.Director).CreateBusinessService(##class(AdventDesk.Setup.Production).#SUPPLIERSERVICE, .service)
        if $$$ISERR(sc) quit
        set request = ##class(AdventDesk.Supplier.AskRequest).%New()
        set request.RequestId = requestId
        set sc = service.ProcessInput(request)
        set session = service.%SessionId
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Hands an answer in. result says how it went.
ClassMethod Reply(token As %String, code As %String, answer As %String, date As %String = "", note As %String = "", via As %String = "link", Output result As AdventDesk.Supplier.ReplyResult) As %Status
{
    set sc = $$$OK, result = ""
    try {
        set sc = ##class(Ens.Director).CreateBusinessService(##class(AdventDesk.Setup.Production).#SUPPLIERSERVICE, .service)
        if $$$ISERR(sc) quit
        set reply = ##class(AdventDesk.Supplier.ReplyRequest).%New()
        set reply.Token = token, reply.Code = code, reply.Answer = answer, reply.Date = date, reply.Note = $extract(note, 1, 500), reply.Via = via
        set sc = service.ProcessInput(reply, .result)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    if pInput.%IsA("AdventDesk.Supplier.AskRequest") quit ..SendRequestAsync(##class(AdventDesk.Supplier.Desk).#PROCESS, pInput)
    quit ..Hand(pInput, .pOutput)
}

}
