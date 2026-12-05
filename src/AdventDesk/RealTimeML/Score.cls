/// What a model said about a record, written by the real-time IntegratedML utility
/// (AdventDesk.RealTimeML.Engine). SQL table AdventDesk_RealTimeML.Score.
/// One row per model and record: scoring a record again replaces its row.
/// A row stays after the record leaves the watched set (a shipment arrives), so
/// predictions can be compared with what happened.
Class AdventDesk.RealTimeML.Score Extends %Persistent [ SqlTableName = Score ]
{

/// Name of the IntegratedML model
Property model As %String(MAXLEN = 200) [ Required ];

/// Key of the scored record in the source table
Property recordKey As %String(MAXLEN = 200) [ Required ];

/// The trained version of the model that gave the answer. When the model is
/// trained again, records scored by an older version count as not scored.
Property trainedModel As %String(MAXLEN = 220);

/// PREDICT(model)
Property predictedValue As %String(MAXLEN = 200);

/// PROBABILITY(model FOR value), 0 to 1. Empty when no value was asked for.
Property probability As %Numeric(SCALE = 6);

/// When the record was scored, UTC
Property scoredAt As %TimeStamp;

Index RecordIndex On (model, recordKey) [ PrimaryKey, Unique ];

}
