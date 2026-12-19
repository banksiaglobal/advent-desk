/// The two ways an alert leaves the desk: e-mail over SMTP and a message of a
/// Telegram bot. Both are off until they are configured, and they are configured
/// from the environment (.env, see README "Alerts"):
///
///   ADVENT_DESK_SMTP_HOST, ADVENT_DESK_ALERT_TO     e-mail is on when both are set
///   ADVENT_DESK_SMTP_PORT                           25 unless set
///   ADVENT_DESK_SMTP_SECURITY                       none, starttls or tls; by the port unless set
///   ADVENT_DESK_SMTP_USER, ADVENT_DESK_SMTP_PASSWORD  for a server that asks who is sending
///   ADVENT_DESK_ALERT_FROM                          the sender, advent-desk@localhost unless set
///   ADVENT_DESK_TELEGRAM_TOKEN, ADVENT_DESK_TELEGRAM_CHAT_ID   Telegram is on when both are set
///   ADVENT_DESK_PUBLIC_URL                          where the web interface is, for the links
///
/// A channel that is configured can be switched off and on from the desk
/// (PUT /alerts/settings); a channel that is not configured cannot be switched on.
/// Nothing here answers with a password, a token or a whole address: the settings
/// show a mask. A message that could not be sent is written down with the reason
/// (^AdventDesk.Alerts("channel")) and fails nothing else.
Class AdventDesk.Alerts.Channels
{

Parameter CHANNELS = "email,telegram";

/// Seconds a mail server or Telegram may take
Parameter TIMEOUT = 20;

Parameter TELEGRAMURL = "https://api.telegram.org";

/// The longest text Telegram takes in one message is 4096 characters
Parameter TELEGRAMMAX = 3900;

/// The most alerts one message lists: the rest are counted and wait on the desk
Parameter LISTED = 8;

/// A setting: from the environment, else from the settings of the desk. A test
/// puts its own values into %AdventDeskAlertSetting(name) and reaches neither.
ClassMethod Setting(variable As %String, name As %String, default As %String = "") As %String
{
    if $data(%AdventDeskAlertSetting(name), value) quit value
    set value = $system.Util.GetEnviron(variable)
    if value = "" set value = ##class(AdventDesk.Config).Get(name)
    quit $select(value = "": default, 1: value)
}

ClassMethod SmtpHost() As %String [ CodeMode = expression ]
{
..Setting("ADVENT_DESK_SMTP_HOST", "alertSmtpHost")
}

ClassMethod SmtpPort() As %Integer [ CodeMode = expression ]
{
+..Setting("ADVENT_DESK_SMTP_PORT", "alertSmtpPort", 25)
}

/// none, starttls or tls. Unless it is set: tls on port 465, starttls on 587, none otherwise.
ClassMethod SmtpSecurity() As %String
{
    set security = $zconvert(..Setting("ADVENT_DESK_SMTP_SECURITY", "alertSmtpSecurity"), "L")
    if $listfind($listbuild("none", "starttls", "tls"), security) quit security
    quit $case(..SmtpPort(), 465: "tls", 587: "starttls", : "none")
}

ClassMethod EmailFrom() As %String [ CodeMode = expression ]
{
..Setting("ADVENT_DESK_ALERT_FROM", "alertFrom", "advent-desk@localhost")
}

/// The recipients, separated by commas
ClassMethod EmailTo() As %String [ CodeMode = expression ]
{
$zstrip(..Setting("ADVENT_DESK_ALERT_TO", "alertTo"), "*W")
}

ClassMethod TelegramToken() As %String [ CodeMode = expression ]
{
..Setting("ADVENT_DESK_TELEGRAM_TOKEN", "alertTelegramToken")
}

/// Where the bot writes: the number of a chat (-1001234567890), or the public
/// name of a channel with its @ (@advent_desk_alerts). It goes to Telegram as it
/// is, a text in both cases.
ClassMethod TelegramChat() As %String [ CodeMode = expression ]
{
$zstrip(..Setting("ADVENT_DESK_TELEGRAM_CHAT_ID", "alertTelegramChat"), "<>W")
}

/// Are the channels the server's alone? With ADVENT_DESK_ALERTS_LOCKED=1 a
/// configured channel is on and the API switches none off or on: what the
/// operator set in the environment stands, whatever was switched before. For a
/// server whose account is public, as the online demo, where anyone could
/// otherwise switch the alerts off.
ClassMethod Locked() As %Boolean
{
    set value = $zconvert($zstrip(..Setting("ADVENT_DESK_ALERTS_LOCKED", "alertsLocked"), "<>W"), "L")
    quit (value '= "") && '$listfind($listbuild("0", "false", "no", "off"), value)
}

/// Test messages a channel sends in an hour at most (POST /alerts/test), unless
/// ADVENT_DESK_ALERT_TESTS_HOURLY says otherwise
Parameter TESTSHOURLY = 6;

ClassMethod TestsHourly() As %Integer
{
    set limit = $zstrip(..Setting("ADVENT_DESK_ALERT_TESTS_HOURLY", "alertTestsHourly", ..#TESTSHOURLY), "<>W")
    quit $select((limit ? 1.4N): +limit, 1: ..#TESTSHOURLY)
}

/// The hour of the clock, UTC, as one number
ClassMethod Hour() As %Integer [ CodeMode = expression ]
{
(+$ztimestamp * 24) + ($piece($ztimestamp, ",", 2) \ 3600)
}

/// Seconds after which to ask again when the count of the tests of a channel is
/// held by another request
Parameter TESTBUSYWAIT = 5;

/// May the channel send one more test message this hour? When it may, the
/// message is counted. When not, wait is the seconds until the next hour.
/// The count is read and written under its lock. When another request holds
/// that for timeout seconds, the count is neither read nor changed and no test
/// goes out: busy is 1 and wait is TESTBUSYWAIT, the seconds after which to ask
/// again.
ClassMethod TakeTest(channel As %String, Output wait As %Integer, Output busy As %Boolean, timeout As %Integer = 5) As %Boolean
{
    set wait = 0, busy = 0, hour = ..Hour()
    lock +^AdventDesk.Alerts("tests", channel):timeout
    if '$test {
        set busy = 1, wait = ..#TESTBUSYWAIT
        quit 0
    }
    set sent = +$get(^AdventDesk.Alerts("tests", channel, hour)), may = sent < ..TestsHourly()
    kill ^AdventDesk.Alerts("tests", channel)
    set ^AdventDesk.Alerts("tests", channel, hour) = sent + may
    lock -^AdventDesk.Alerts("tests", channel)
    if 'may set wait = 3600 - ($piece($ztimestamp, ",", 2) # 3600) \ 1
    quit may
}

/// Where the Bot API is: only a test of the request has a reason to set it
ClassMethod TelegramUrl() As %String [ CodeMode = expression ]
{
..Setting("ADVENT_DESK_TELEGRAM_URL", "alertTelegramUrl", ..#TELEGRAMURL)
}

/// Where the web interface is, without the page: "http://localhost:52773/advent-desk"
ClassMethod PublicUrl() As %String
{
    set url = ..Setting("ADVENT_DESK_PUBLIC_URL", "publicUrl")
    if $extract(url, *-9, *) = "index.html" set url = $extract(url, 1, *-10)
    quit $zstrip(url, ">", "/")
}

ClassMethod Known(channel As %String) As %Boolean [ CodeMode = expression ]
{
$listfind($listfromstring(..#CHANNELS), channel) > 0
}

/// Has the channel what it needs to send?
ClassMethod Configured(channel As %String) As %Boolean
{
    if channel = "email" quit (..SmtpHost() '= "") && (..EmailTo() '= "")
    if channel = "telegram" quit (..TelegramToken() '= "") && (..TelegramChat() '= "")
    quit 0
}

/// Is the switch of the desk on? It is, until somebody switches the channel off.
ClassMethod SwitchedOn(channel As %String) As %Boolean [ CodeMode = expression ]
{
..Locked() || '##class(AdventDesk.Config).Get("alertOff."_channel, 0)
}

/// Does the channel send: is it configured and not switched off?
ClassMethod Enabled(channel As %String) As %Boolean [ CodeMode = expression ]
{
..Configured(channel) && ..SwitchedOn(channel)
}

/// Switches a configured channel off or on
ClassMethod Switch(channel As %String, on As %Boolean) As %Status
{
    if '..Known(channel) quit $$$ERROR($$$GeneralError, "No channel '"_channel_"'")
    if ..Locked() quit $$$ERROR($$$GeneralError, ..#LOCKED)
    if on && '..Configured(channel) quit $$$ERROR($$$GeneralError, ..Needs(channel))
    quit ##class(AdventDesk.Config).Set("alertOff."_channel, 'on)
}

/// What a request to switch a channel is told on a server that keeps its channels
Parameter LOCKED = "The channels of this server are set by its operator and are not switched here. The thresholds can be changed.";

/// What to do about a channel that is not configured
ClassMethod Needs(channel As %String) As %String
{
    if channel = "email" quit "E-mail is not configured: the operator of the server gives it a mail server and the address the alerts go to, and starts the stack again."
    quit "Telegram is not configured: the operator of the server gives it the token of a bot and the chat the alerts go to, and starts the stack again."
}

/// The state of a channel for GET /alerts/settings. "to" is a mask of where the
/// messages go, never the address itself.
ClassMethod State(channel As %String) As %DynamicObject
{
    set configured = ..Configured(channel), enabled = ..Enabled(channel)
    set state = {}
    do state.%Set("configured", configured, "boolean")
    do state.%Set("enabled", enabled, "boolean")
    set state.state = $select('configured: "not configured", enabled: "on", 1: "off")
    set to = $select('configured: "", channel = "email": ..MaskAddresses(..EmailTo()), 1: ..MaskChat(..TelegramChat()))
    do state.%Set("to", to, $select(to = "": "null", 1: "string"))
    for name = "lastSentAt", "lastError", "lastErrorAt" {
        set value = $get(^AdventDesk.Alerts("channel", channel, name))
        do state.%Set(name, value, $select(value = "": "null", 1: "string"))
    }
    do state.%Set("hint", $select(configured: "", 1: ..Needs(channel)), $select(configured: "null", 1: "string"))
    do state.%Set("locked", ..Locked(), "boolean")
    quit state
}

/// "s***@crunchco.example, o***@crunchco.example"
ClassMethod MaskAddresses(addresses As %String) As %String
{
    set masked = ""
    for i = 1:1:$length(addresses, ",") {
        set address = $piece(addresses, ",", i)
        continue:address=""
        set masked = masked_$select(masked = "": "", 1: ", ")_$select(address [ "@": $extract(address)_"***@"_$piece(address, "@", 2, *), 1: $extract(address)_"***")
    }
    quit masked
}

/// "chat ***789": the last three characters of the chat id. The public name of a
/// channel, "@advent_desk_alerts", is no secret and is shown as it is.
ClassMethod MaskChat(chat As %String) As %String [ CodeMode = expression ]
{
$select($extract(chat) = "@": chat, 1: "chat ***"_$select($length(chat) > 5: $extract(chat, *-2, *), 1: ""))
}

/// Sends the alerts that have not had their turn over every channel that is on:
/// one message per channel for all of them. ids: only these alerts ($list).
/// report says how many alerts, and how each channel did: sent, failed or off.
ClassMethod Deliver(Output report As %DynamicObject, ids As %List = "") As %Status
{
    set report = {"alerts": 0, "email": "off", "telegram": "off"}
    if ##class(AdventDesk.Config).Preview() quit $$$OK
    lock +^AdventDesk.Alerts("deliver"):5
    if '$test quit $$$OK
    set sc = $$$OK
    try {
        $$$ThrowOnError(##class(AdventDesk.Data.Alert).Pending(.pending))
        // As the desk lists them: the most severe first, then the most revenue, then the newest
        for n = 1:1:pending {
            set row = pending(n)
            continue:(ids'="")&&'$listfind(ids, $list(row, 1))
            set sorted(-$case($list(row, 5), "high": 3, "medium": 2, : 1), -$list(row, 16), -$list(row, 1)) = row
        }
        set rows = 0, weight = ""
        for {
            set weight = $order(sorted(weight))
            quit:weight=""
            set revenue = ""
            for {
                set revenue = $order(sorted(weight, revenue))
                quit:revenue=""
                set id = ""
                for {
                    set id = $order(sorted(weight, revenue, id), 1, row)
                    quit:id=""
                    set rows($increment(rows)) = row
                }
            }
        }
        if rows = 0 quit
        do report.%Set("alerts", rows, "number")
        for channel = "email", "telegram" {
            if '..Enabled(channel) {
                set how(channel) = "off"
                continue
            }
            do ..Message(.rows, channel, .subject, .text)
            set how(channel) = $select(..Send(channel, subject, text, .error): "sent", 1: "failed")
            do report.%Set(channel, how(channel))
        }
        for n = 1:1:rows {
            do ##class(AdventDesk.Data.Alert).Delivered($list(rows(n), 1), how("email"), how("telegram"))
        }
    } catch ex {
        set sc = ex.AsStatus()
        do ..Log("delivery stopped: "_$system.Status.GetOneErrorText(sc))
    }
    lock -^AdventDesk.Alerts("deliver")
    quit sc
}

/// The subject and the text for a run of alerts (rows of AdventDesk.Data.Alert.Row()):
/// what happened, the price, the link to the screen. Short: one alert is told in
/// full, several are listed, and of many only the first LISTED.
ClassMethod Message(ByRef rows, channel As %String, Output subject As %String, Output text As %String)
{
    set nl = $char(10), first = rows(1)
    if rows = 1 {
        set subject = "Advent Desk: "_$list(first, 6)
        set text = $list(first, 6)_nl_nl_$list(first, 7)_nl
        set price = ..Price($list(first, 10)), link = ..Link($list(first, 8), $list(first, 9))
        if price '= "" set text = text_nl_"Price: "_price
        if link '= "" set text = text_nl_"Open: "_link
        if (price '= "") || (link '= "") set text = text_nl
    } else {
        set subject = "Advent Desk: "_rows_" new alerts, first: "_$list(first, 6)
        set text = rows_" new alerts, the most severe first."_nl
        for n = 1:1:$select(rows > ..#LISTED: ..#LISTED, 1: rows) {
            set row = rows(n)
            set text = text_nl_n_". "_$list(row, 6)
            set price = ..Price($list(row, 10)), link = ..Link($list(row, 8), $list(row, 9))
            if price '= "" set text = text_nl_"   Price: "_price
            if link '= "" set text = text_nl_"   Open: "_link
            set text = text_nl
        }
        if rows > ..#LISTED {
            set link = ..Link("today", "")
            set text = text_nl_"And "_(rows - ..#LISTED)_" more"_$select(link = "": " on the desk.", 1: " on the desk: "_link)_nl
        }
    }
    set subject = $extract(subject, 1, 200)
    set text = text_nl_"Advent Desk, "_##class(AdventDesk.Core.Dates).LongLabel(##class(AdventDesk.Config).TodayH())
    if channel = "telegram" {
        // Telegram has no subject line
        if rows > 1 set text = subject_nl_nl_text
        if $length(text) > ..#TELEGRAMMAX set text = $extract(text, 1, ..#TELEGRAMMAX)_nl_"..."
    }
}

/// "81 baskets, $4,629" from the stored impact of an alert, "" without a figure
ClassMethod Price(impact As %String) As %String
{
    if impact = "" quit ""
    set display = ""
    try {
        set object = {}.%FromJSON(impact)
        if (object.kind = "revenue") && (object.baskets > 0) set display = object.display
    } catch ex {
    }
    quit display
}

/// The address of the screen of an alert in the web interface, "" when the desk
/// does not know where the interface is. The paths are those of the interface
/// (frontend/src/lib/routes.ts).
ClassMethod Link(target As %String, params As %String) As %String
{
    set base = ..PublicUrl()
    if base = "" quit ""
    set object = {}
    try {
        set object = {}.%FromJSON(params)
    } catch ex {
    }
    set path = $case(target,
        "today": "/",
        "lots": "/lots"_$select(object.item = "": "", 1: "?item="_$zconvert($zconvert(object.item, "O", "UTF8"), "O", "URL")),
        "suppliers": "/suppliers"_$select(object.supplier = "": "", 1: "/"_$zconvert($zconvert(object.supplier, "O", "UTF8"), "O", "URL")),
        "baskets": "/baskets"_$select(object.basket = "": "", 1: "/"_$zconvert($zconvert(object.basket, "O", "UTF8"), "O", "URL")),
        "issues": "/issues"_$select(object.issue = "": "", 1: "?status=all&issue="_$zconvert($zconvert(object.issue, "O", "UTF8"), "O", "URL")),
        : "/"_target)
    quit base_"/index.html#"_path
}

/// Sends one message over a channel and writes down how it went. 0 and the
/// reason when it was not sent. A test names its own class in
/// %AdventDeskAlertSender, and Send(channel, subject, text, .error) of that class
/// is called instead of the network.
ClassMethod Send(channel As %String, subject As %String, text As %String, Output error As %String) As %Boolean
{
    set error = "", ok = 0
    try {
        if $get(%AdventDeskAlertSender) '= "" {
            set ok = ''$classmethod(%AdventDeskAlertSender, "Send", channel, subject, text, .error)
        } else {
            if channel = "email" {
                set answer = ..Smtp(..SmtpHost(), ..SmtpPort(), ..SmtpSecurity(), ..Setting("ADVENT_DESK_SMTP_USER", "alertSmtpUser"), ..Setting("ADVENT_DESK_SMTP_PASSWORD", "alertSmtpPassword"), ..EmailFrom(), ..EmailTo(), subject, text, ..#TIMEOUT)
            } else {
                set answer = ..Telegram(..TelegramUrl(), ..TelegramToken(), ..TelegramChat(), text, ..#TIMEOUT)
            }
            set answer = {}.%FromJSON(answer)
            set ok = ''answer.ok
            if 'ok set error = answer.error
        }
    } catch ex {
        set ok = 0, error = ex.DisplayString()
    }
    if 'ok && (error = "") set error = "not sent"
    set error = ..Clean(error)
    do ..Record(channel, ok, error)
    quit ok
}

/// A reason without the secrets: the token of the bot is part of the address
/// Telegram is asked at, and a library may repeat the address in its message.
/// The mail server and its account are not for the screen either: GET
/// /alerts/settings shows the reason to whoever opens the desk.
ClassMethod Clean(error As %String) As %String
{
    for secret = ..TelegramToken(), ..Setting("ADVENT_DESK_SMTP_PASSWORD", "alertSmtpPassword"), ..Setting("ADVENT_DESK_SMTP_USER", "alertSmtpUser"), ..SmtpHost() {
        if $length(secret) > 3 set error = $replace(error, secret, "***")
    }
    quit $extract($translate(error, $char(13, 10), "  "), 1, 300)
}

/// Writes down how a message went: when the last one left, why the last one did not
ClassMethod Record(channel As %String, ok As %Boolean, error As %String = "")
{
    set now = $translate($zdatetime($ztimestamp, 3, 1), " ", "T")_"Z"
    if ok {
        set ^AdventDesk.Alerts("channel", channel, "lastSentAt") = now
        // The channel works again: the old reason is history
        kill ^AdventDesk.Alerts("channel", channel, "lastError"), ^AdventDesk.Alerts("channel", channel, "lastErrorAt")
    } else {
        set ^AdventDesk.Alerts("channel", channel, "lastError") = error
        set ^AdventDesk.Alerts("channel", channel, "lastErrorAt") = now
        // The failure a test stages is not one for the log of the server
        if $get(%AdventDeskAlertSender) = "" do ..Log($select(channel = "email": "e-mail", 1: "Telegram")_" not sent: "_error)
    }
}

/// Into messages.log of IRIS. Never onto the device of the caller: for a request
/// of the API that is the answer.
ClassMethod Log(text As %String)
{
    try {
        do ##class(%SYS.System).WriteToConsoleLog("Advent Desk alerts: "_text, 0, 1)
    } catch ex {
    }
}

/// Sends one e-mail and returns JSON: {"ok": true} or {"ok": false, "error": ...}.
/// recipients are separated by commas. security: none, starttls or tls.
ClassMethod Smtp(host As %String, port As %Integer, security As %String, user As %String, password As %String, sender As %String, recipients As %String, subject As %String, text As %String, timeout As %Integer) As %String [ Language = python ]
{
    import json
    import smtplib
    import ssl
    from email.message import EmailMessage
    from email.utils import formatdate, make_msgid

    to = [address.strip() for address in recipients.split(",") if address.strip()]
    message = EmailMessage()
    message["Subject"] = subject
    message["From"] = sender
    message["To"] = ", ".join(to)
    message["Date"] = formatdate(localtime=False)
    message["Message-ID"] = make_msgid(domain="advent-desk")
    message.set_content(text)
    try:
        if security == "tls":
            server = smtplib.SMTP_SSL(host, int(port), timeout=float(timeout), context=ssl.create_default_context())
        else:
            server = smtplib.SMTP(host, int(port), timeout=float(timeout))
        with server:
            if security == "starttls":
                server.starttls(context=ssl.create_default_context())
            if user:
                server.login(user, password)
            server.send_message(message, from_addr=sender, to_addrs=to)
    except (smtplib.SMTPException, OSError, ValueError) as error:
        return json.dumps({"ok": False, "error": type(error).__name__ + ": " + str(error)[:300]})
    return json.dumps({"ok": True})
}

/// Sends one message of the bot to the chat (Bot API, sendMessage) and returns
/// JSON: {"ok": true} or {"ok": false, "error": ...}, the error without the token.
ClassMethod Telegram(url As %String, token As %String, chat As %String, text As %String, timeout As %Integer) As %String [ Language = python ]
{
    import json
    import requests

    try:
        response = requests.post(
            url.rstrip("/") + "/bot" + token + "/sendMessage",
            json={"chat_id": chat, "text": text, "disable_web_page_preview": True},
            timeout=float(timeout),
        )
    except requests.exceptions.RequestException as error:
        # The message of a requests error holds the address, and the address holds the token
        return json.dumps({"ok": False, "error": type(error).__name__ + ": " + str(error).replace(token, "***")[:300]})
    try:
        data = response.json()
    except ValueError:
        data = None
    if response.status_code != 200 or not isinstance(data, dict) or not data.get("ok"):
        description = str(data.get("description", "")) if isinstance(data, dict) else response.text[:200]
        return json.dumps({"ok": False, "error": ("HTTP " + str(response.status_code) + " " + description).replace(token, "***")[:300]})
    return json.dumps({"ok": True})
}

}
