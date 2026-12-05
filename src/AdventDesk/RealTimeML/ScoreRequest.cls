/// Asks AdventDesk.RealTimeML.ScoreOperation to score one record.
/// Which model, table and column are meant is set on the operation, so a sender
/// only needs the key of the record.
Class AdventDesk.RealTimeML.ScoreRequest Extends Ens.Request
{

/// Key of the record in the source table of the operation
Property Key As %String(MAXLEN = 200) [ Required ];

}
