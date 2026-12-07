/// The door of the production for the REST API: after a write-off or a new
/// humidity threshold the API asks here, and the production has SCO look at the
/// issue KPIs at once (AdventDesk.Issues.UpdateOperation). The user of the API may
/// not run that SCO code himself; the production may.
/// The service has no adapter: it only runs when Ask() is called.
Class AdventDesk.Issues.UpdateService Extends Ens.BusinessService
{

/// The item that does the work
Property TargetConfigName As %String(MAXLEN = 128);

Parameter SETTINGS = "TargetConfigName:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

/// Leaves a request with the production and returns at once. An error when the
/// production does not run or has no such item: SCO still looks at the issue KPIs
/// by itself, every minute.
ClassMethod Ask(reason As %String = "") As %Status
{
    set sc = $$$OK
    try {
        set sc = ##class(Ens.Director).CreateBusinessService(##class(AdventDesk.Setup.Production).#ISSUESERVICE, .service)
        if $$$ISERR(sc) quit
        set sc = service.ProcessInput(##class(Ens.StringContainer).%New(reason))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

Method OnProcessInput(pInput As Ens.StringContainer, Output pOutput As %RegisteredObject) As %Status
{
    set request = ##class(AdventDesk.Issues.UpdateRequest).%New()
    set request.Reason = $select($isobject(pInput): pInput.StringValue, 1: "")
    quit ..SendRequestAsync(..TargetConfigName, request)
}

}
