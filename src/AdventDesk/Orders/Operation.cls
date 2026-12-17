/// A Business Operation that writes purchase orders with the SCO Data API
/// (AdventDesk.Orders.Sco): it creates the orders of a placement, all or none,
/// and gives an order that is taken back the status Cancelled. It always answers:
/// what SCO refused is in the response, not in an error of the production.
Class AdventDesk.Orders.Operation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Write(request As AdventDesk.Orders.Request, Output response As AdventDesk.Orders.Response) As %Status
{
    set response = ##class(AdventDesk.Orders.Response).%New()
    try {
        set body = {}.%FromJSON($select(request.Body = "": "{}", 1: request.Body))
        if request.Action = "place" {
            set sc = ##class(AdventDesk.Orders.Sco).Create(body.orders, .orders)
        } elseif request.Action = "cancel" {
            set sc = ##class(AdventDesk.Orders.Sco).Cancel(body.orderId, .order)
            set orders = []
            if $isobject($get(order)) do orders.%Push(order)
        } elseif request.Action = "remove" {
            set sc = $$$OK, orders = [], iterator = body.orderIds.%GetIterator()
            while iterator.%GetNext(.index, .uid) {
                set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Orders.Sco).Delete(uid))
            }
        } else {
            set sc = $$$ERROR($$$GeneralError, "'"_request.Action_"' is nothing the desk does with a purchase order")
        }
        if $$$ISOK(sc) {
            set response.Done = 1, response.Body = {"orders": (orders)}.%ToJSON()
        } else {
            set response.Problem = $extract(..Reason(sc), 1, 2000)
        }
    } catch ex {
        set response.Done = 0, response.Problem = $extract(..Reason(ex.AsStatus()), 1, 2000)
    }
    $$$TRACE(request.Action_$select(request.By = "": "", 1: " by "_request.By)_": "_$select(response.Done: "done", 1: response.Problem))
    quit $$$OK
}

/// The text of an error without its number
ClassMethod Reason(sc As %Status) As %String
{
    set text = $system.Status.GetOneErrorText(sc)
    quit $select(text ? 1"ERROR #"1.N1": ".E: $piece(text, ": ", 2, *), 1: text)
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="AdventDesk.Orders.Request">
    <Method>Write</Method>
  </MapItem>
</MapItems>
}

}
