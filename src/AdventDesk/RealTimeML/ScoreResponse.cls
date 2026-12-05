/// What the model said about the record of a ScoreRequest
Class AdventDesk.RealTimeML.ScoreResponse Extends Ens.Response
{

Property Key As %String(MAXLEN = 200);

Property Model As %String(MAXLEN = 200);

/// PREDICT(model)
Property PredictedValue As %String(MAXLEN = 200);

/// PROBABILITY(model FOR value), 0 to 1. Empty when the operation asks for no probability.
Property Probability As %Numeric(SCALE = 6);

/// False when the source table has no record with the key
Property Found As %Boolean [ InitialExpression = 0 ];

}
