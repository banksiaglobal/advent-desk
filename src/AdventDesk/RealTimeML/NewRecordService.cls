/// A Business Service that watches a table and sends every record the model has not
/// answered about to a ScoreOperation. That is what makes the predictions real-time:
/// a record that appears in the table, however it got there, is scored a few seconds
/// later (the call interval of the service), and when the model is trained again
/// every watched record is scored again by the new version.
/// 
/// The model, the table and the key column are read from the settings of the target
/// operation, so they are configured in one place. The service adds only what to
/// watch: a filter over the source table.
Class AdventDesk.RealTimeML.NewRecordService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// The ScoreOperation that scores the records
Property TargetConfigName As %String(MAXLEN = 200);

/// SQL condition over the source table for the records to watch, for example
/// status = 'Shipped'. Empty: every record.
Property Filter As %String(MAXLEN = 1000);

/// Most records sent in one call interval
Property MaxPerCall As %Integer [ InitialExpression = 200 ];

Parameter SETTINGS = "TargetConfigName:Prediction:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId},Filter:Prediction,MaxPerCall:Prediction";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    if ..TargetConfigName = "" quit $$$OK
    set model = ..TargetSetting("Model"), keyColumn = ..TargetSetting("KeyColumn")
    if (model = "") || (keyColumn = "") quit $$$OK

    // A model that is not there or not trained yet is not an error: there is nothing to ask
    set sc = ##class(AdventDesk.RealTimeML.Engine).Describe(model, .info)
    if $$$ISERR(sc) || (info("trainedModel") = "") quit $$$OK

    set sc = ##class(AdventDesk.RealTimeML.Engine).Waiting(model, keyColumn, ..Filter, ..TargetSetting("SourceTable"), ..TargetSetting("ResultTable"), ..MaxPerCall, .keys)
    if $$$ISERR(sc) quit sc
    for i = 1:1:+$get(keys) {
        set request = ##class(AdventDesk.RealTimeML.ScoreRequest).%New()
        set request.Key = keys(i)
        // Synchronous, so the next call does not send the same record again
        set sc = ..SendRequestSync(..TargetConfigName, request, .response, 15)
        quit:$$$ISERR(sc)
    }
    quit sc
}

/// A setting of the target operation, as configured in the production
Method TargetSetting(name As %String) As %String
{
    quit ##class(Ens.Director).GetItemSettingValue(..TargetConfigName, "Host", name, .sc)
}

/// The line from the service to its target in the production diagram
ClassMethod OnGetConnections(Output pArray As %String, pItem As Ens.Config.Item)
{
    do ##super(.pArray, pItem)
    if pItem.GetModifiedSetting("TargetConfigName", .value) && (value '= "") set pArray(value) = ""
}

}
