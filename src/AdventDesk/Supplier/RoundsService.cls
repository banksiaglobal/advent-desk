/// The rounds of the desk among the suppliers, an item of the SCO production.
/// Every quarter of a minute it asks about the trucks at risk that nobody was
/// asked about today (AdventDesk.Supplier.Desk.AskAll: only when the desk is told
/// to ask by itself), and reads the answers that came as messages of the Telegram
/// chat of the alerts (AdventDesk.Supplier.Telegram: only when the bot is
/// configured and the channel is on).
Class AdventDesk.Supplier.RoundsService Extends AdventDesk.Supplier.Door
{

Parameter ADAPTER = "Ens.InboundAdapter";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set sc = ##class(AdventDesk.Supplier.Desk).AskAll(.report)
    if $isobject(report) && (report.asked > 0) $$$LOGINFO("Asked the suppliers of "_report.asked_" truck(s) at risk")
    if $$$ISERR(sc) $$$LOGSTATUS(sc)
    // Answers in the chat: "A1B2C3 2026-12-17"
    // No question goes to a chat that is kept for the alerts, so no answer is read there
    if ##class(AdventDesk.Supplier.Desk).Over("telegram") {
        do ##class(AdventDesk.Supplier.Telegram).Read(.replies)
        for n = 1:1:+$get(replies) {
            do ..Hand(replies(n), .result)
            if $isobject(result) do ##class(AdventDesk.Supplier.Telegram).Confirm(replies(n).Code, result)
        }
    }
    quit $$$OK
}

}
