/// An answer as it comes in at the door of the production: it names its question
/// by the token of the link or by the code of a chat message.
Class AdventDesk.Supplier.ReplyRequest Extends Ens.Request
{

Property Token As %String(MAXLEN = 64);

Property Code As %String(MAXLEN = 8);

Property Answer As %String(MAXLEN = 16);

Property Date As %String(MAXLEN = 10);

Property Note As %String(MAXLEN = 500);

Property Via As %String(MAXLEN = 16);

}
