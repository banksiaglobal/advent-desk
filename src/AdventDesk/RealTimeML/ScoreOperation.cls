/// A Business Operation that asks an IntegratedML model about a record and keeps
/// the answer in a table. It is configured entirely by settings, so the same class
/// serves any model: add it to a production, pick the model from the list, name the
/// key column, and send it AdventDesk.RealTimeML.ScoreRequest messages.
/// The response carries the prediction, so a business process can also call it
/// synchronously and decide on the answer.
Class AdventDesk.RealTimeML.ScoreOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

/// The IntegratedML model to ask
Property Model As %String(MAXLEN = 200);

/// The target value whose probability is kept, for example 1 for "late".
/// Leave it empty for a model that predicts a number: only the prediction is kept.
Property ProbabilityOf As %String(MAXLEN = 200) [ InitialExpression = "1" ];

/// The table or view the record is read from. Empty: the table the model was created on.
Property SourceTable As %String(MAXLEN = 200);

/// The column of the source table that holds the record key
Property KeyColumn As %String(MAXLEN = 200);

/// The table the answer is written to. Empty: AdventDesk_RealTimeML.Score.
Property ResultTable As %String(MAXLEN = 200);

Parameter SETTINGS = "Model:Prediction:selector?context={AdventDesk.RealTimeML.ContextSearch/Models},ProbabilityOf:Prediction,SourceTable:Prediction,KeyColumn:Prediction,ResultTable:Prediction";

Method Score(request As AdventDesk.RealTimeML.ScoreRequest, Output response As AdventDesk.RealTimeML.ScoreResponse) As %Status
{
    set response = ##class(AdventDesk.RealTimeML.ScoreResponse).%New()
    set response.Key = request.Key, response.Model = ..Model
    set sc = ##class(AdventDesk.RealTimeML.Engine).Score(..Model, request.Key, ..KeyColumn, ..ProbabilityOf, ..SourceTable, ..ResultTable, .result)
    if $$$ISERR(sc) quit sc
    set response.Found = result("found")
    set response.PredictedValue = result("predicted")
    set response.Probability = result("probability")
    quit $$$OK
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="AdventDesk.RealTimeML.ScoreRequest">
    <Method>Score</Method>
  </MapItem>
</MapItems>
}

}
