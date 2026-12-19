/// A question to the desk in plain words: decides who answers it, keeps the
/// limits and puts the answer of POST /ask together.
/// The language model answers when a key is configured (the key of the morning
/// brief, AdventDesk.Summary.Llm) and the limits allow it. Without a key, or when
/// the model fails, the rules of AdventDesk.Ask.Template answer, and the answer
/// says so in "mode". Nothing here changes the data of the warehouse: the only
/// thing written is the count of the day in ^AdventDesk.Ask, the questions the
/// model answered and the tokens they took.
/// The limits, from the environment of the container or from the application
/// settings (AdventDesk.Config) when the environment has none:
///   ADVENT_DESK_ASK_DAILY_LIMIT / askDailyLimit   questions a day the model answers,
///                                                 for the whole desk, 50 unless set.
///                                                 0 switches the model off.
///   ADVENT_DESK_ASK_PER_MINUTE  / askPerMinute    questions a minute, 10 unless set
/// A day is a day of UTC. Answers of the template count against neither.
Class AdventDesk.Ask.Desk
{

/// The longest question, in characters
Parameter MAXLENGTH = 500;

Parameter DAILYLIMIT = 50;

Parameter PERMINUTE = 10;

/// Questions the model answers at the same time. A question holds a process of
/// the web server for up to a minute, and the desk has few of them.
Parameter SLOTS = 2;

/// How many links an answer has at most
Parameter MAXLINKS = 4;

/// The answer of POST /ask, or "" when a limit refuses the question: refusal is
/// then {"limit": "daily", "minute" or "busy", "retryAfter": seconds, "message": ...}
ClassMethod Answer(question As %String, Output refusal As %DynamicObject) As %DynamicObject
{
    set refusal = ""
    do ##class(AdventDesk.Ask.Tools).Begin()
    set body = {"question": (question)}
    set reason = ..TemplateReason()
    set (text, model, figures) = "", first = []
    if reason = "" {
        if '..Admit(.refusal, .slot) quit ""
        try {
            set reply = ##class(AdventDesk.Ask.Model).Answer(question)
        } catch ex {
            set reply = {"reason": "unavailable", "error": ($system.Status.GetOneErrorText(ex.AsStatus()))}
        }
        do ..Release(slot)
        do ..Spent(reply.inputTokens, reply.outputTokens)
        if reply.ok {
            set text = reply.text, model = reply.model, figures = ..Figures(text, reply.corrected)
        } else {
            // The rules answer instead, from a clean sheet of sources
            set reason = "model_failed"
            do ..Log("the model did not answer ("_reply.reason_"): "_reply.error)
            do ##class(AdventDesk.Ask.Tools).Begin()
        }
    }
    set topic = ""
    if text = "" {
        set template = ##class(AdventDesk.Ask.Template).Answer(question)
        set text = template.answer, topic = template.topic, first = template.links
    }

    set body.answer = text
    set body.mode = $select(reason = "": "model", 1: "template")
    do body.%Set("reason", reason, $select(reason = "": "null", 1: "string"))
    do body.%Set("topic", topic, $select(topic = "": "null", 1: "string"))
    do body.%Set("model", model, $select(model = "": "null", 1: "string"))
    set body.links = ..Links(text, first)
    set body.sources = ##class(AdventDesk.Ask.Tools).Sources()
    // Only a model has figures to check: the rules copy theirs from the sources
    if $isobject(figures) {
        set body.figures = figures
    } else {
        do body.%Set("figures", "", "null")
    }
    set body.limit = ..Limit()
    quit body
}

/// What the answer of POST /ask says about the figures of a model's answer. The
/// answer is here because it passed the check of AdventDesk.Ask.Model.Unfounded():
/// every number in it is in what the tools returned for the question, in the
/// question or in the opening message. "checked" is how many different numbers
/// that was, "corrected" whether the model had to write the answer again because
/// its first one had a number that was not there.
ClassMethod Figures(text As %String, corrected As %Boolean) As %DynamicObject [ Private ]
{
    set figures = {}
    do figures.%Set("checked", ##class(AdventDesk.Summary.Numbers).Count(text), "number")
    do figures.%Set("corrected", ''corrected, "boolean")
    quit figures
}

/// The answer of GET /ask/examples: who would answer a question now, questions
/// that have an answer on today's data, and where the limits stand
ClassMethod Examples() As %DynamicObject
{
    set reason = ..TemplateReason()
    set body = {"mode": ($select(reason = "": "model", 1: "template"))}
    do body.%Set("reason", reason, $select(reason = "": "null", 1: "string"))
    do body.%Set("maxLength", ..#MAXLENGTH, "number")
    set body.examples = ##class(AdventDesk.Ask.Template).Examples()
    set body.limit = ..Limit()
    quit body
}

/// Why the rules answer and not the model: no_key, model_off (a daily limit of
/// 0), or "" when the model answers
ClassMethod TemplateReason() As %String
{
    // A test answers for the model with its own replies, or says there is no key
    if $get(%AdventDeskAskScript) = "no_key" quit "no_key"
    if $data(%AdventDeskAskScript) quit $select(..DailyLimit() = 0: "model_off", 1: "")
    if '##class(AdventDesk.Summary.Llm).Configured() quit "no_key"
    if ..DailyLimit() = 0 quit "model_off"
    quit ""
}

/// The links of an answer: those the rules put first, then the screens of the
/// names the answer uses, each screen once
ClassMethod Links(text As %String, first As %DynamicArray) As %DynamicArray
{
    set links = []
    set named = ##class(%DynamicAbstractObject).%FromJSON(##class(AdventDesk.Ask.Words).Links(text, ##class(AdventDesk.Ask.Tools).Entities().%ToJSON(), ..#MAXLINKS))
    for list = first, named {
        set iterator = list.%GetIterator()
        while iterator.%GetNext(, .link) {
            quit:links.%Size()>=..#MAXLINKS
            set params = $select($isobject(link.params): link.params, 1: {})
            set key = link.target_" "_params.%ToJSON()
            if $data(seen(key)) continue
            set seen(key) = ""
            do links.%Push({"label": (link.label), "target": (link.target), "params": (params)})
        }
    }
    quit links
}

ClassMethod DailyLimit() As %Integer
{
    quit ..Whole($get(%AdventDeskAskLimit("daily"), ##class(AdventDesk.Summary.Llm).Setting("ADVENT_DESK_ASK_DAILY_LIMIT", "askDailyLimit")), ..#DAILYLIMIT)
}

ClassMethod PerMinute() As %Integer
{
    set limit = ..Whole($get(%AdventDeskAskLimit("minute"), ##class(AdventDesk.Summary.Llm).Setting("ADVENT_DESK_ASK_PER_MINUTE", "askPerMinute")), ..#PERMINUTE)
    quit $select(limit < 1: ..#PERMINUTE, 1: limit)
}

/// A setting that is a whole number of at most seven digits, the default otherwise
ClassMethod Whole(value As %String, default As %Integer) As %Integer [ Private ]
{
    set value = $zstrip(value, "<>W")
    quit $select(value ? 1.7N: +value, 1: default)
}

/// Where the count is kept: ^AdventDesk.Ask(scope). A test counts in its own scope.
ClassMethod Scope() As %String [ Private ]
{
    quit $get(%AdventDeskAskScope, "desk")
}

/// The moment in UTC: the day number, the second of the day
ClassMethod Now(Output day As %Integer, Output second As %Integer) [ Private ]
{
    set now = $get(%AdventDeskAskNow, $ztimestamp)
    set day = +now, second = $piece(now, ",", 2) \ 1
}

/// Where the daily limit stands, for the screen:
/// {"daily": ..., "used": ..., "remaining": ..., "resetsAt": "2026-12-14T00:00:00Z", "perMinute": ...}
ClassMethod Limit() As %DynamicObject
{
    do ..Now(.day, .second)
    set daily = ..DailyLimit(), used = +$get(^AdventDesk.Ask(..Scope(), "day", day))
    if used > daily set used = daily
    set limit = {}
    do limit.%Set("daily", daily, "number")
    do limit.%Set("used", used, "number")
    do limit.%Set("remaining", daily - used, "number")
    set limit.resetsAt = $zdate(day + 1, 3)_"T00:00:00Z"
    do limit.%Set("perMinute", ..PerMinute(), "number")
    quit limit
}

/// Counts a question for the model, or refuses it: the day is used up, the minute
/// is full, or as many questions as the desk takes at once are being answered.
/// slot is what Release() gives back.
ClassMethod Admit(Output refusal As %DynamicObject, Output slot As %Integer) As %Boolean
{
    set refusal = "", slot = ""
    set scope = ..Scope()
    do ..Now(.day, .second)
    set minute = second \ 60
    lock +^AdventDesk.Ask(scope, "count"):5
    if '$test {
        set refusal = ..Refusal("busy", 5, "The desk is answering other questions right now. Ask again in a few seconds.")
        quit 0
    }
    set daily = ..DailyLimit()
    if +$get(^AdventDesk.Ask(scope, "day", day)) >= daily {
        set refusal = ..Refusal("daily", 86400 - second, "The desk has used its "_daily_" questions to the language model for today. They are back at midnight UTC; until then the screens have the same figures.")
    } elseif +$get(^AdventDesk.Ask(scope, "minute", day, minute)) >= ..PerMinute() {
        set refusal = ..Refusal("minute", 60 - (second # 60), "That is more than "_..PerMinute()_" questions in a minute. Ask again in "_(60 - (second # 60))_" seconds.")
    } else {
        for i = 1:1:..#SLOTS {
            lock +^AdventDesk.Ask(scope, "slot", i):0
            if $test set slot = i  quit
        }
        if slot = "" {
            set refusal = ..Refusal("busy", 5, "The desk is answering other questions right now. Ask again in a few seconds.")
        } else {
            // Only today and this minute are kept
            set old = ""
            for {
                set old = $order(^AdventDesk.Ask(scope, "day", old))  quit:old=""
                if old '= day kill ^AdventDesk.Ask(scope, "day", old), ^AdventDesk.Ask(scope, "minute", old), ^AdventDesk.Ask(scope, "tokens", old)
            }
            set old = ""
            for {
                set old = $order(^AdventDesk.Ask(scope, "minute", day, old))  quit:old=""
                if old '= minute kill ^AdventDesk.Ask(scope, "minute", day, old)
            }
            set ^AdventDesk.Ask(scope, "day", day) = $get(^AdventDesk.Ask(scope, "day", day)) + 1
            set ^AdventDesk.Ask(scope, "minute", day, minute) = $get(^AdventDesk.Ask(scope, "minute", day, minute)) + 1
        }
    }
    lock -^AdventDesk.Ask(scope, "count")
    quit refusal = ""
}

/// Adds what a question took to the tokens of the day, kept as a list of input
/// and output tokens next to the count of questions. For whoever pays for the
/// key: zwrite ^AdventDesk.Ask in an IRIS terminal shows the day.
/// The sum is read and written under the lock of the count. When that is held
/// for timeout seconds, the sum is left as it is and the tokens of this
/// question go to the console log instead.
ClassMethod Spent(sent As %Integer, written As %Integer, timeout As %Integer = 5)
{
    if (+sent = 0) && (+written = 0) quit
    do ..Now(.day)
    set scope = ..Scope()
    lock +^AdventDesk.Ask(scope, "count"):timeout
    if '$test {
        do ..Log("the tokens of a question were not added to those of the day, the count was held: "_+sent_" sent, "_+written_" written")
        quit
    }
    set had = $get(^AdventDesk.Ask(scope, "tokens", day))
    set ^AdventDesk.Ask(scope, "tokens", day) = $listbuild($listget(had, 1) + sent, $listget(had, 2) + written)
    lock -^AdventDesk.Ask(scope, "count")
}

ClassMethod Release(slot As %Integer)
{
    if slot '= "" lock -^AdventDesk.Ask(..Scope(), "slot", slot)
}

ClassMethod Refusal(limit As %String, retryAfter As %Integer, message As %String) As %DynamicObject [ Private ]
{
    set refusal = {"limit": (limit), "message": (message)}
    do refusal.%Set("retryAfter", $select(retryAfter < 1: 1, 1: retryAfter), "number")
    quit refusal
}

/// Into messages.log of IRIS, never onto the device of the caller. The question
/// itself is not written anywhere.
ClassMethod Log(text As %String)
{
    try {
        do ##class(%SYS.System).WriteToConsoleLog("Advent Desk ask: "_text, 0, 1)
    } catch ex {
    }
}

}
