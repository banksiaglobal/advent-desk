/// Answers of suppliers that come as messages in the Telegram chat of the alerts:
/// "A1B2C3 on time", "A1B2C3 2026-12-17", "A1B2C3 not coming", "A1B2C3 don't know",
/// where A1B2C3 is the code of the question. The bot is asked for what is new
/// (Bot API, getUpdates) by the rounds of the production
/// (AdventDesk.Supplier.RoundsService); only messages of the configured chat count.
///
/// A bot gives its updates to one reader: when the same bot has a webhook, or
/// another program reads its updates, this reader gets nothing.
Class AdventDesk.Supplier.Telegram
{

/// What a message says: 1 and the code, the answer and the day when it is an
/// answer to a question, 0 when it is anything else
ClassMethod Parse(text As %String, Output code As %String, Output answer As %String, Output date As %String) As %Boolean
{
    set (code, answer, date) = ""
    set text = $zstrip($translate(text, $char(9, 10, 13), "   "), "<=>W")
    set code = $zconvert($piece(text, " ", 1), "U"), rest = $zconvert($piece(text, " ", 2, *), "L")
    if code '? 6(1N,1"A",1"B",1"C",1"D",1"E",1"F") quit 0
    set rest = $zstrip($translate(rest, ".,!?’", "    '"), "<=>W")
    if rest ? 4N1"-"2N1"-"2N {
        set answer = "new-date", date = rest
    } elseif $listfind($listbuild("on time", "ontime", "ok", "yes"), rest) {
        set answer = "on-time"
    } elseif $listfind($listbuild("not coming", "no", "cancelled", "canceled"), rest) {
        set answer = "not-coming"
    } elseif $listfind($listbuild("don't know", "dont know", "do not know", "unknown", ""), rest) && (text [ " ") {
        set answer = "dont-know"
    }
    quit answer '= ""
}

/// The answers in the updates of the bot: replies(n) = AdventDesk.Supplier.ReplyRequest.
/// updates is the JSON of getUpdates; chat the chat that counts. next is the
/// offset to ask with the next time.
ClassMethod Replies(updates As %DynamicObject, chat As %String, Output replies, Output next As %String)
{
    kill replies
    set next = ""
    if '$isobject(updates) || '$isobject(updates.result) quit
    set iterator = updates.result.%GetIterator()
    while iterator.%GetNext(.index, .update) {
        if update.%Get("update_id") '= "" set next = update.%Get("update_id") + 1
        set message = update.message
        continue:'$isobject(message)||'$isobject(message.chat)
        continue:message.chat.id'=chat
        continue:'..Parse(message.text, .code, .answer, .date)
        set reply = ##class(AdventDesk.Supplier.ReplyRequest).%New()
        set reply.Code = code, reply.Answer = answer, reply.Date = date, reply.Via = "telegram"
        set replies($increment(replies)) = reply
    }
}

/// Asks the bot for what is new and gives the answers in it
ClassMethod Read(Output replies)
{
    kill replies
    try {
        set channels = "AdventDesk.Alerts.Channels"
        set offset = ##class(AdventDesk.Config).Get("supplierTelegramOffset")
        set json = ..Updates($classmethod(channels, "TelegramUrl"), $classmethod(channels, "TelegramToken"), offset, $parameter(channels, "TIMEOUT"))
        set updates = {}.%FromJSON(json)
        if 'updates.ok {
            do $classmethod(channels, "Log", "[supplier] Telegram getUpdates: "_$classmethod(channels, "Clean", updates.error))
            quit
        }
        do ..Replies(updates, $classmethod(channels, "TelegramChat"), .replies, .next)
        if next '= "" do ##class(AdventDesk.Config).Set("supplierTelegramOffset", next)
    } catch ex {
        do ##class(AdventDesk.Alerts.Channels).Log("[supplier] Telegram: "_$system.Status.GetOneErrorText(ex.AsStatus()))
    }
}

/// Says in the chat how an answer was taken
ClassMethod Confirm(code As %String, result As AdventDesk.Supplier.ReplyResult)
{
    do ##class(AdventDesk.Alerts.Channels).Send("telegram", "", code_": "_result.Message, .error)
}

/// getUpdates of the Bot API, as JSON: the answer of Telegram, or
/// {"ok": false, "error": ...} without the token
ClassMethod Updates(url As %String, token As %String, offset As %String, timeout As %Integer) As %String [ Language = python ]
{
import json
import urllib.error
import urllib.parse
import urllib.request

query = {"timeout": 0, "allowed_updates": json.dumps(["message"])}
if offset:
    query["offset"] = offset
try:
    address = url.rstrip("/") + "/bot" + token + "/getUpdates?" + urllib.parse.urlencode(query)
    with urllib.request.urlopen(address, timeout=int(timeout)) as answer:
        return answer.read().decode("utf-8")
except urllib.error.HTTPError as error:
    return json.dumps({"ok": False, "error": "HTTP " + str(error.code)})
except Exception as error:
    return json.dumps({"ok": False, "error": type(error).__name__})
}

}
