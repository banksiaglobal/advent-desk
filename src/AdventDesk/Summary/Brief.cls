/// The morning brief for Sam: three sentences on what the Today screen shows.
/// The numbers are the ones of GET /today, nothing is computed here. With an API
/// key the sentences are written by a language model (AdventDesk.Summary.Llm) and
/// every number in them is checked against the data (AdventDesk.Summary.Numbers).
/// Without a key, or when the model fails the check, the sentences are put
/// together from the same numbers by a fixed template, so the brief is always there.
/// A brief written by the model is kept in ^AdventDesk.Summary until the numbers
/// change, so the model is asked once per set of numbers and not on every visit.
Class AdventDesk.Summary.Brief
{

/// Seconds a failed call to the model is remembered: the template is served
/// meanwhile, so a broken key or network does not slow every visit down
Parameter RETRYAFTER = 600;

/// Seconds to wait for another request that is asking the model right now
Parameter LOCKWAIT = 60;

/// The answer of GET /summary
ClassMethod Body() As %DynamicObject
{
    set facts = ..Facts()
    set template = ..Template(facts)
    // A look at a later day or at a played scenario asks no model and keeps nothing
    if ##class(AdventDesk.Config).Preview() || ##class(AdventDesk.Weather.Forecast).Playing() quit ..Answer(facts, "template", template, "preview")
    if '##class(AdventDesk.Summary.Llm).Configured() quit ..Answer(facts, "template", template, "no_key")

    set factsJson = facts.%ToJSON()
    set signature = ..Signature(factsJson)
    if ..Kept(signature, .body) quit body
    if ..Failed(signature, .reason) quit ..Answer(facts, "template", template, reason)

    // One request at a time asks the model. The others wait and read what it kept.
    lock +^AdventDesk.Summary("brief"):..#LOCKWAIT
    if '$test quit ..Answer(facts, "template", template, "llm_unavailable")
    try {
        if ..Kept(signature, .body) quit
        if ..Failed(signature, .reason) {
            set body = ..Answer(facts, "template", template, reason)
            quit
        }
        set reason = ##class(AdventDesk.Summary.Llm).Write(factsJson, .sentences, .info)
        if reason = "" {
            set body = ..Answer(facts, "llm", sentences, "", info("model"))
            do body.%Set("checkedNumbers", ##class(AdventDesk.Summary.Numbers).Count(..Text(sentences)), "number")
            do ..Keep(signature, body)
        } else {
            do ..KeepFailure(signature, reason, $get(info("error")))
            set body = ..Answer(facts, "template", template, reason)
        }
    } catch ex {
        set body = ..Answer(facts, "template", template, "llm_unavailable")
        do ..KeepFailure(signature, "llm_unavailable", $system.Status.GetOneErrorText(ex.AsStatus()))
    }
    lock -^AdventDesk.Summary("brief")
    quit body
}

/// What the brief is written from: the date, the coupons and the to-do list of
/// the Today screen, with the numbers formatted the way the screen shows them.
/// This JSON is what the model gets, and what its numbers are checked against.
ClassMethod Facts(today As %DynamicObject = "") As %DynamicObject
{
    if '$isobject(today) set today = ##class(AdventDesk.API.Today).Body()
    set h = ##class(AdventDesk.Core.Dates).ToH(today.today)
    set facts = {"today": (today.today), "date": ($zdate(h, 12)_", "_##class(AdventDesk.Core.Dates).LongLabel(h))}
    do facts.%Set("daysToChristmasEve", today.daysToChristmasEve, "number")

    set facts.numbers = []
    set flagged = 0
    set iterator = today.coupons.%GetIterator()
    while iterator.%GetNext(, .coupon) {
        do facts.numbers.%Push({"label": (coupon.label), "value": (coupon.display), "note": (coupon.note), "status": (coupon.status)})
        if coupon.status '= "ok" set flagged = flagged + 1
    }
    // How many numbers there are and how many are past a threshold: a brief may
    // say "4 of the 6 numbers", and its numbers are checked against these facts
    do facts.%Set("numbersOnTheDesk", facts.numbers.%Size(), "number")
    do facts.%Set("numbersThatNeedALook", flagged, "number")
    set facts.todo = []
    set iterator = today.todos.%GetIterator()
    while iterator.%GetNext(, .todo) {
        set line = {"title": (todo.title), "why": (todo.why), "status": (todo.status)}
        // What the line is worth, when baskets depend on it: "96 baskets, $5,489"
        if $isobject(todo.impact) && (todo.impact.baskets > 0) set line.worth = todo.impact.display
        // A line that was marked done today (PUT /today/todos/{key}/done) says so
        if $isobject(todo.done) do line.%Set("done", 1, "boolean")
        do facts.todo.%Push(line)
    }
    quit facts
}

/// The brief without a model: how the day looks, the numbers that need a look
/// (warnings first), what to do first and what it is worth
ClassMethod Template(facts As %DynamicObject) As %DynamicArray
{
    set total = facts.numbers.%Size(), count = 0
    for status = "warning", "watching" {
        set iterator = facts.numbers.%GetIterator()
        while iterator.%GetNext(, .number) {
            continue:number.status'=status
            set count = count + 1
            set flagged(count) = number.label_": "_number.value_$select(number.note = "": "", 1: " ("_number.note_")")
        }
    }

    set days = facts.daysToChristmasEve
    set first = days_" day"_$select(days = 1: "", 1: "s")_" to Christmas Eve, and "
    set first = first_$case(count, 0: "every number on the desk is fine", total: "every number on the desk needs a look", : count_" of the "_total_" numbers on the desk need a look")_"."

    set second = "Nothing is past its threshold today."
    if count > 0 {
        set second = ""
        for i = 1:1:$select(count > 3: 3, 1: count) {
            set second = second_$select(i = 1: "", 1: "; ")_flagged(i)
        }
        set second = second_"."
    }

    // What to start with: the first three lines that are not done yet, in the order
    // of the list. The lines marked done today are named after them.
    set third = "The to-do list is empty."
    if facts.todo.%Size() > 0 {
        set start = "", open = 0, finished = ""
        set iterator = facts.todo.%GetIterator()
        while iterator.%GetNext(, .line) {
            set title = $zconvert($extract(line.title), "L")_$extract(line.title, 2, *)
            if line.done set finished = finished_$select(finished = "": "", 1: "; ")_title continue
            set open = open + 1
            if open <= 3 set start = start_$select(open = 1: "", 1: "; then ")_title_$select(line.worth = "": "", 1: " ("_line.worth_")")
        }
        set third = $select(open = 0: "Every line of the to-do list is done today: "_finished_".", 1: "Start with: "_start_"."_$select(finished = "": "", 1: " Done today: "_finished_"."))
    }

    set sentences = []
    do sentences.%Push(first), sentences.%Push(second), sentences.%Push(third)
    quit sentences
}

/// reason says why the template was used and is left out when the model wrote the brief
ClassMethod Answer(facts As %DynamicObject, source As %String, sentences As %DynamicArray, reason As %String = "", model As %String = "") As %DynamicObject
{
    set body = {"today": (facts.today), "source": (source)}
    if reason '= "" set body.reason = reason
    if model '= "" set body.model = model
    set body.sentences = sentences
    set body.text = ..Text(sentences)
    set body.generatedAt = ..Now()
    do body.%Set("cached", 0, "boolean")
    quit body
}

ClassMethod Text(sentences As %DynamicArray) As %String
{
    set text = ""
    set iterator = sentences.%GetIterator()
    while iterator.%GetNext(, .sentence) {
        set text = text_$select(text = "": "", 1: " ")_sentence
    }
    quit text
}

/// Identifies the numbers the brief was written from and the model asked for it
ClassMethod Signature(factsJson As %String) As %String
{
    quit $system.Encryption.Base64Encode($system.Encryption.SHA1Hash($zconvert(factsJson, "O", "UTF8")_"|"_##class(AdventDesk.Summary.Llm).Model()))
}

/// The brief the model wrote for these numbers, when there is one
ClassMethod Kept(signature As %String, Output body As %DynamicObject) As %Boolean
{
    if $get(^AdventDesk.Summary("brief", "signature")) '= signature quit 0
    set body = ##class(%DynamicAbstractObject).%FromJSON(^AdventDesk.Summary("brief", "body"))
    do body.%Set("cached", 1, "boolean")
    quit 1
}

ClassMethod Keep(signature As %String, body As %DynamicObject)
{
    kill ^AdventDesk.Summary("failed")
    set ^AdventDesk.Summary("brief", "body") = body.%ToJSON()
    set ^AdventDesk.Summary("brief", "signature") = signature
}

/// True while a failed call for these numbers is not to be repeated yet
ClassMethod Failed(signature As %String, Output reason As %String) As %Boolean
{
    set reason = ""
    if $get(^AdventDesk.Summary("failed", "signature")) '= signature quit 0
    if ..Seconds() >= +$get(^AdventDesk.Summary("failed", "until")) quit 0
    set reason = $get(^AdventDesk.Summary("failed", "reason"), "llm_unavailable")
    quit 1
}

/// The error text is kept for whoever looks into it (zwrite ^AdventDesk.Summary)
/// and is not sent to the browser
ClassMethod KeepFailure(signature As %String, reason As %String, error As %String = "")
{
    set ^AdventDesk.Summary("failed", "signature") = signature
    set ^AdventDesk.Summary("failed", "reason") = reason
    set ^AdventDesk.Summary("failed", "until") = ..Seconds() + ..#RETRYAFTER
    set ^AdventDesk.Summary("failed", "at") = ..Now()
    set ^AdventDesk.Summary("failed", "error") = $extract(error, 1, 2000)
}

/// Forgets the kept brief and the last failure, so the next request asks the model again
ClassMethod Forget()
{
    kill ^AdventDesk.Summary
}

/// Seconds on the server clock (UTC), for the time a failure is remembered
ClassMethod Seconds() As %Integer
{
    set now = $ztimestamp
    quit (+now * 86400) + ($piece(now, ",", 2) \ 1)
}

/// "2026-12-11T07:00:00Z"
ClassMethod Now() As %String
{
    set now = $ztimestamp
    quit $translate($zdatetime(+now_","_($piece(now, ",", 2) \ 1), 3, 1), " ", "T")_"Z"
}

}
