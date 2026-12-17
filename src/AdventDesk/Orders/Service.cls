/// The door of the production for the "order now" button: POST /baskets/{id}/order
/// and POST /orders/{id}/cancel ask here, and the production writes the purchase
/// order with the SCO Data API (AdventDesk.Orders.Operation). The user of the API
/// may read purchase orders and not write them: the role of a business user holds
/// SC_Data_API:R, and the code behind the Data API does not even read for him
/// outside the SCO web application. The production runs with the rights of the
/// instance.
/// The service has no adapter: it only runs when Ask() is called, and it waits
/// for the answer, because the caller shows the order as SCO holds it.
Class AdventDesk.Orders.Service Extends Ens.BusinessService
{

/// The item that does the work
Property TargetConfigName As %String(MAXLEN = 128);

Parameter SETTINGS = "TargetConfigName:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

/// Seconds the production gets to write the orders
Parameter TIMEOUT = 30;

/// Hands a request to the production and waits for what came of it. answer is
/// the JSON object of the response. An error when the production does not run,
/// does not answer in time, or SCO refused.
ClassMethod Ask(action As %String, body As %DynamicObject, by As %String = "", Output answer As %DynamicObject) As %Status
{
    set sc = $$$OK, answer = ""
    try {
        set sc = ##class(Ens.Director).CreateBusinessService(##class(AdventDesk.Setup.Production).#ORDERSERVICE, .service)
        if $$$ISERR(sc) quit
        set request = ##class(AdventDesk.Orders.Request).%New()
        set request.Action = action, request.Body = body.%ToJSON(), request.By = by
        set sc = service.ProcessInput(request, .response)
        if $$$ISERR(sc) quit
        if '$isobject(response) {
            set sc = $$$ERROR($$$GeneralError, "The SCO production did not answer in "_..#TIMEOUT_" seconds")
            quit
        }
        if 'response.Done {
            set sc = $$$ERROR($$$GeneralError, $select(response.Problem = "": "SCO did not do it", 1: response.Problem))
            quit
        }
        set answer = {}.%FromJSON($select(response.Body = "": "{}", 1: response.Body))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

Method OnProcessInput(pInput As AdventDesk.Orders.Request, Output pOutput As %RegisteredObject) As %Status
{
    quit ..SendRequestSync(..TargetConfigName, pInput, .pOutput, ..#TIMEOUT)
}

}
