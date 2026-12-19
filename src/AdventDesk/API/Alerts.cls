/// The alerts of the desk (AdventDesk.Data.Alert, raised by AdventDesk.Alerts.Rules):
///   GET  /alerts            the list, the unread first and the most severe on top;
///                           an alert that is no longer true says so and is not unread
///   POST /alerts/read       marks alerts as read
///   GET  /alerts/settings   the thresholds of the rules and the state of the channels
///   PUT  /alerts/settings   changes a threshold, switches a configured channel off or on
///   POST /alerts/test       sends a test message over a channel
/// The read mark is one for the desk: the application has one account.
Class AdventDesk.API.Alerts Extends AdventDesk.API.Base
{

Parameter DEFAULTLIMIT = 100;

Parameter MAXLIMIT = 500;

ClassMethod List() As %Status
{
    set unread = $zconvert($get(%request.Data("unread", 1)), "L"), since = $get(%request.Data("since", 1)), limit = $get(%request.Data("limit", 1), ..#DEFAULTLIMIT)
    if '$listfind($listbuild("", "true", "false", "1", "0"), unread) quit ..BadRequest("'unread' is true or false.")
    set from = ..Moment(since)
    if (since '= "") && (from = "") quit ..BadRequest("'since' is a moment in UTC, as 2026-12-13T15:00:00Z, or a day, as 2026-12-13.")
    if (limit '? 1.3N) || (limit < 1) || (limit > ..#MAXLIMIT) quit ..BadRequest("'limit' is a whole number from 1 to "_..#MAXLIMIT_".")
    quit ..Send(..ListBody((unread = "true") || (unread = "1"), from, +limit))
}

/// "YYYY-MM-DD HH:MM:SS" (UTC) for 2026-12-13T15:00:00Z, 2026-12-13T15:00:00.123Z
/// or 2026-12-13 (the start of the day), "" for anything else
ClassMethod Moment(value As %String) As %String
{
    if value ? 4N1"-"2N1"-"2N set value = value_"T00:00:00Z"
    if value '? 4N1"-"2N1"-"2N1"T"2N1":"2N1":"2N.1(1"."1.9N)1"Z" quit ""
    set moment = $translate($extract(value, 1, 19), "T", " ")
    quit $select($zdatetimeh(moment, 3, 1, , , , , , , "") = "": "", 1: moment)
}

/// The AlertList of the contract. since is a moment as Moment() gives it.
ClassMethod ListBody(unread As %Boolean = 0, since As %String = "", limit As %Integer = 100) As %DynamicObject
{
    set body = {"today": (##class(AdventDesk.Config).Today())}
    do ##class(AdventDesk.Data.Alert).Counts(.unreadCount, .total)
    do body.%Set("unread", unreadCount, "number")
    do body.%Set("total", total, "number")
    set body.alerts = []
    $$$ThrowOnError(##class(AdventDesk.Data.Alert).Rows(.rows, unread, since, limit))
    for n = 1:1:rows {
        do body.alerts.%Push(..AlertObject(rows(n)))
    }
    quit body
}

/// The Alert of the contract from a row of AdventDesk.Data.Alert.Row()
ClassMethod AlertObject(row As %List) As %DynamicObject
{
    set alert = {}
    do alert.%Set("id", +$list(row, 1), "number")
    set alert.at = ..Stamp($list(row, 2)), alert.raisedOn = $list(row, 3)
    set alert.kind = $list(row, 4), alert.severity = $list(row, 5)
    set alert.title = $list(row, 6), alert.text = $list(row, 7), alert.target = $list(row, 8)
    set alert.params = ..Object($list(row, 9), {})
    set impact = ..Object($list(row, 10), "")
    if $isobject(impact) { set alert.impact = impact } else { do alert.%Set("impact", "", "null") }
    // An alert that is no longer true asks for no look: it is read, whoever read it or not
    set goneAt = $listget(row, 17)
    do alert.%Set("read", ($list(row, 11) '= "") || (goneAt '= ""), "boolean")
    do alert.%Set("readAt", ..Stamp($list(row, 11)), $select($list(row, 11) = "": "null", 1: "string"))
    if goneAt = "" {
        do alert.%Set("noLongerTrue", "", "null")
    } else {
        set alert.noLongerTrue = {"at": (..Stamp(goneAt)), "reason": ($listget(row, 18))}
    }
    set alert.delivery = {"email": ($select($list(row, 12) = "": "pending", 1: $list(row, 12))), "telegram": ($select($list(row, 13) = "": "pending", 1: $list(row, 13)))}
    quit alert
}

/// "2026-12-13T15:28:03Z" for a stored moment, "" for none
ClassMethod Stamp(moment As %String) As %String [ CodeMode = expression ]
{
$select(moment = "": "", 1: $translate($piece(moment, ".", 1), " ", "T")_"Z")
}

/// A stored JSON object, or the default when there is none
ClassMethod Object(json As %String, default) [ Private ]
{
    if json = "" quit default
    try {
        set object = {}.%FromJSON(json)
    } catch ex {
        set object = default
    }
    quit object
}

/// POST /alerts/read with {"ids": [3, 5]} or {"all": true}
ClassMethod Read() As %Status
{
    set request = ..JsonBody()
    set message = ..ReadRequest(request, .all, .ids, .missing)
    if message '= "" quit $select(missing: ..NotFound(message), 1: ..BadRequest(message))
    set marked = 0
    if all {
        set marked = ##class(AdventDesk.Data.Alert).MarkAllRead()
    } else {
        for n = 1:1:$listlength(ids) {
            if ##class(AdventDesk.Data.Alert).MarkRead($list(ids, n)) set marked = marked + 1
        }
    }
    set body = {}
    do body.%Set("marked", marked, "number")
    do ##class(AdventDesk.Data.Alert).Counts(.unread, .total)
    do body.%Set("unread", unread, "number")
    do body.%Set("total", total, "number")
    quit ..Send(body)
}

/// What a request to mark alerts as read asks for. Returns "" and all or the ids,
/// or what is wrong with it; missing is 1 when an alert it names does not exist.
ClassMethod ReadRequest(request As %DynamicObject, Output all As %Boolean, Output ids As %List, Output missing As %Boolean) As %String
{
    set all = 0, ids = "", missing = 0
    set shape = "The body is a JSON object: {""ids"": [3, 5]} for these alerts or {""all"": true} for every unread one."
    if '$isobject(request) quit shape
    if (request.%GetTypeOf("all") = "boolean") && request.all {
        set all = 1
        quit ""
    }
    if (request.%GetTypeOf("ids") '= "array") || (request.ids.%Size() = 0) quit shape
    set iterator = request.ids.%GetIterator()
    while iterator.%GetNext(.index, .id) {
        if (request.ids.%GetTypeOf(index) '= "number") || (id '? 1.15N) || (id < 1) return "'ids' holds the ids of alerts: whole numbers from 1."
        if '##class(AdventDesk.Data.Alert).Exists(id) {
            set missing = 1
            return "Alert "_id_" does not exist."
        }
        if '$listfind(ids, +id) set ids = ids_$listbuild(+id)
    }
    quit ""
}

ClassMethod Settings() As %Status
{
    quit ..Send(..SettingsBody())
}

/// The AlertSettings of the contract
ClassMethod SettingsBody() As %DynamicObject
{
    set body = {"thresholds": {}, "channels": {}}
    do body.thresholds.%Set("lateChancePct", ##class(AdventDesk.Alerts.Rules).LateChancePct(), "number")
    do body.thresholds.%Set("humidityPct", ##class(AdventDesk.Config).HumidityThreshold(), "number")
    do body.thresholds.%Set("shipWindowDays", ##class(AdventDesk.Config).ShipWindowDays(), "number")
    for channel = "email", "telegram" {
        do body.channels.%Set(channel, ##class(AdventDesk.Alerts.Channels).State(channel))
    }
    quit body
}

/// PUT /alerts/settings with any of
///   {"thresholds": {"lateChancePct": 60, "humidityPct": 85},
///    "channels": {"email": {"enabled": false}, "telegram": {"enabled": true}}}
/// A new threshold is applied at once: the rules look again, and the answer says
/// how many alerts that raised and how many alerts about damp air it left no
/// longer true.
ClassMethod SetSettings() As %Status
{
    set request = ..JsonBody()
    set message = ..SettingsRequest(request, .change)
    if message '= "" quit ..BadRequest(message)
    // On a server that keeps its channels nothing of the request is applied
    if $data(change("channel")) && ##class(AdventDesk.Alerts.Channels).Locked() quit ..SendError("409 Conflict", "conflict", ##class(AdventDesk.Alerts.Channels).#LOCKED)

    if $data(change("lateChancePct")) do ##class(AdventDesk.Config).Set("alertLateChancePct", change("lateChancePct"))
    if $data(change("humidityPct")) {
        // The threshold of the SCO Business KPI, as PUT /humidity/threshold sets it
        set sc = ##class(AdventDesk.API.Humidity).StoreThreshold(change("humidityPct"))
        if $$$ISERR(sc) quit ..SendError("500 Internal Server Error", "internal", $system.Status.GetOneErrorText(sc))
        do ##class(AdventDesk.Issues.UpdateService).Ask("humidity threshold "_change("humidityPct"))
    }
    for channel = "email", "telegram" {
        if $data(change("channel", channel)) do ##class(AdventDesk.Alerts.Channels).Switch(channel, change("channel", channel))
    }
    set (raised, gone) = 0
    if $data(change("lateChancePct")) || $data(change("humidityPct")) {
        do ##class(AdventDesk.Alerts.Rules).Run(, .report)
        if $isobject($get(report)) set raised = report.raised, gone = report.noLongerTrue
    }
    set body = ..SettingsBody()
    do body.%Set("raised", raised, "number")
    do body.%Set("noLongerTrue", gone, "number")
    quit ..Send(body)
}

/// What a request to change the settings asks for:
///   change("lateChancePct"), change("humidityPct"), change("channel", name) = 1 or 0
/// Returns "" or what is wrong with it; nothing is changed by looking.
ClassMethod SettingsRequest(request As %DynamicObject, Output change) As %String
{
    kill change
    if '$isobject(request) quit "The body is a JSON object with thresholds, channels or both."
    set iterator = request.%GetIterator()
    while iterator.%GetNext(.name, .value) {
        if '$listfind($listbuild("thresholds", "channels"), name) return "No setting '"_name_"': the settings are thresholds and channels."
        if request.%GetTypeOf(name) '= "object" return "'"_name_"' is a JSON object."
    }
    if request.%IsDefined("thresholds") {
        set iterator = request.thresholds.%GetIterator()
        while iterator.%GetNext(.name, .value) {
            set number = (request.thresholds.%GetTypeOf(name) = "number") && (value ? 1.3N)
            if name = "lateChancePct" {
                if 'number || (value < 1) || (value > 100) return "lateChancePct is a whole number from 1 to 100."
            } elseif name = "humidityPct" {
                if 'number || '##class(AdventDesk.API.Humidity).ValidThreshold(value) return "humidityPct is a whole number from 40 to 100."
            } elseif name = "shipWindowDays" {
                return "shipWindowDays is the rule of the lots, not a threshold of the alerts: it is not changed here."
            } else {
                return "No threshold '"_name_"': the thresholds are lateChancePct and humidityPct."
            }
            set change(name) = +value
        }
    }
    if request.%IsDefined("channels") {
        set iterator = request.channels.%GetIterator()
        while iterator.%GetNext(.name, .value) {
            if '##class(AdventDesk.Alerts.Channels).Known(name) return "No channel '"_name_"': the channels are email and telegram."
            if (request.channels.%GetTypeOf(name) '= "object") || (value.%GetTypeOf("enabled") '= "boolean") return "A channel is switched with {""enabled"": true} or {""enabled"": false}."
            if value.enabled && '##class(AdventDesk.Alerts.Channels).Configured(name) return ##class(AdventDesk.Alerts.Channels).Needs(name)
            set change("channel", name) = +value.enabled
        }
    }
    if '$data(change) quit "Nothing to change: name a threshold or a channel."
    quit ""
}

/// POST /alerts/test with {"channel": "email"}: sends one test message over a
/// configured channel, switched on or not, and says how it went. A channel sends
/// a few of them in an hour (AdventDesk.Alerts.Channels.TestsHourly()), then 429.
/// 429 for a few seconds too while another test of the channel is being counted.
ClassMethod Test() As %Status
{
    set request = ..JsonBody()
    set channel = $select($isobject(request) && (request.%GetTypeOf("channel") = "string"): request.channel, 1: "")
    if '##class(AdventDesk.Alerts.Channels).Known(channel) quit ..BadRequest("The body is {""channel"": ""email""} or {""channel"": ""telegram""}.")
    if '##class(AdventDesk.Alerts.Channels).Configured(channel) quit ..BadRequest(##class(AdventDesk.Alerts.Channels).Needs(channel))
    // A test message reaches real people: a channel sends a few in an hour, not more
    if '##class(AdventDesk.Alerts.Channels).TakeTest(channel, .wait, .busy) {
        do %response.SetHeader("Retry-After", wait)
        // Another test of this channel is being counted: none is sent uncounted
        if busy quit ..SendError("429 Too Many Requests", "rate_limited", "Another test message of this channel is being sent right now. Try again in "_wait_" s.")
        quit ..SendError("429 Too Many Requests", "rate_limited", "The channel has sent its "_##class(AdventDesk.Alerts.Channels).TestsHourly()_" test messages of this hour. Try again in "_((wait + 59) \ 60)_" min.")
    }
    set nl = $char(10)
    set text = "This is a test message of Advent Desk."_nl_nl_"Alerts of the desk arrive here: a truck that is likely late, a lot that can no longer ship, damp days ahead, a broken promise."
    set link = ##class(AdventDesk.Alerts.Channels).Link("today", "{}")
    if link '= "" set text = text_nl_nl_"Open: "_link
    set sent = ##class(AdventDesk.Alerts.Channels).Send(channel, "Advent Desk: test message", text, .error)
    set body = {"channel": (channel)}
    do body.%Set("sent", sent, "boolean")
    do body.%Set("error", error, $select(sent: "null", 1: "string"))
    set body.state = ##class(AdventDesk.Alerts.Channels).State(channel)
    quit ..Send(body)
}

}
