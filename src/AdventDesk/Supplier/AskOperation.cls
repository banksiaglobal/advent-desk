/// A Business Operation that writes to a supplier: the question about a truck
/// goes out over the channels of the alerts that are on (e-mail, Telegram), with
/// the link to answer by. It then defers its response: the process that asked
/// waits until the answer comes in at the door of the production
/// (AdventDesk.Supplier.Door), or until its timer runs out.
Class AdventDesk.Supplier.AskOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Ask(request As AdventDesk.Supplier.AskRequest, Output response As AdventDesk.Supplier.Answer) As %Status
{
    set sc = ##class(AdventDesk.Supplier.Desk).Send(request.RequestId, .sent)
    if $$$ISERR(sc) quit sc
    // It left by no way at all: nobody can answer, and the process need not wait
    if 'sent {
        set response = ##class(AdventDesk.Supplier.Answer).%New()
        set response.RequestId = request.RequestId
        quit $$$OK
    }
    set sc = ..DeferResponse(.token)
    if $$$ISERR(sc) quit sc
    quit ##class(AdventDesk.Supplier.Desk).Deferred(request.RequestId, token)
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="AdventDesk.Supplier.AskRequest">
    <Method>Ask</Method>
  </MapItem>
</MapItems>
}

}
