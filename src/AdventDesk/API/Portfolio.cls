/// The portfolio of decisions in the shapes of the contract: GET /portfolio (what
/// to pay for under a budget), GET /portfolio/curve (what every budget saves) and
/// POST /portfolio/run (count it again now). The counting is
/// AdventDesk.Portfolio.Count, what is kept for the day AdventDesk.Portfolio.Plan;
/// the two GETs read what is kept and count nothing.
Class AdventDesk.API.Portfolio Extends AdventDesk.API.Base
{

/// The most a budget can be
Parameter MAXBUDGET = 100000000;

/// What both answers say about how the figures came to be
Parameter RULE = "A set of actions is worth the revenue of the baskets that are built with it and not without it, on average over the scenarios. Under a budget the desk takes the set that saves the most among those that cost no more; `net` is what it saves less what it costs.";

/// GET /portfolio?budget=: the set to take under a budget. Without a budget, the
/// set that leaves the most after its own cost.
ClassMethod Get() As %Status
{
    set budget = ""
    if $data(%request.Data("budget", 1), given) {
        set budget = $zstrip(given, "<>W")
        if '(budget?1.9N) && '(budget?1.9N1"."1.2N) quit ..BadRequest("'budget' is an amount of money from 0 to "_$fnumber(..#MAXBUDGET, ",")_", written as 1500 or 1500.50.")
        set budget = +budget
        if budget > ..#MAXBUDGET quit ..BadRequest("'budget' is an amount of money from 0 to "_$fnumber(..#MAXBUDGET, ",")_", written as 1500 or 1500.50.")
    }
    set sc = ##class(AdventDesk.Portfolio.Plan).Kept(.doc, .stale)
    if $$$ISERR(sc) quit ..SendError("500 Internal Server Error", "internal", $system.Status.GetOneErrorText(sc))
    quit ..Send(..Choice(doc, budget, stale))
}

/// GET /portfolio/curve: every set worth its money, cheapest first, with the
/// actions, how they interact and what was assumed
ClassMethod Curve() As %Status
{
    set sc = ##class(AdventDesk.Portfolio.Plan).Kept(.doc, .stale)
    if $$$ISERR(sc) quit ..SendError("500 Internal Server Error", "internal", $system.Status.GetOneErrorText(sc))
    quit ..Send(..CurveBody(doc, stale))
}

/// POST /portfolio/run: counts the portfolio again from the data as it is now
ClassMethod Run() As %Status
{
    set sc = ##class(AdventDesk.Portfolio.Plan).Run(.doc)
    if $$$ISERR(sc) quit ..SendError("500 Internal Server Error", "internal", $system.Status.GetOneErrorText(sc))
    quit ..Send(..CurveBody(doc, 0))
}

/// The head of both answers
ClassMethod Head(doc As %DynamicObject, stale As %Boolean) As %DynamicObject
{
    set body = {"today": (doc.today), "horizon": (doc.horizon), "currency": (doc.currency), "computedAt": (doc.computedAt)}
    do body.%Set("stale", stale, "boolean")
    if stale set body.staleNote = "The demand, the shelf, a truck, a chance or a price has changed since this was counted. It is counted again every night, and at once by POST /portfolio/run."
    set body.method = doc.method
    set body.scenarios = doc.scenarios
    set body.baseline = doc.baseline
    quit body
}

/// The PortfolioCurve of the contract
ClassMethod CurveBody(doc As %DynamicObject, stale As %Boolean) As %DynamicObject
{
    set body = ..Head(doc, stale)
    set body.actions = doc.actions
    set body.points = [], best = doc.best
    set iterator = doc.points.%GetIterator()
    while iterator.%GetNext(.i, .point) {
        if i > 0 set point.step = ..Step(doc, i)
        do point.%Set("best", (i = best), "boolean")
        do body.points.%Push(point)
    }
    do body.%Set("best", best, "number")
    set body.bestNote = $select(best = 0: "No set saves more than it costs: the best is to pay for nothing.", 1: "Point "_best_" leaves the most after its own cost, "_..Dollars(doc.points.%Get(best).net, doc.currency)_". "_$select(best < (doc.points.%Size() - 1): "The points after it save more revenue, but less than the extra money they cost.", 1: "No larger budget buys anything more."))
    do body.%Set("degenerate", doc.degenerate, "boolean")
    if doc.degenerateNote '= "" set body.degenerateNote = doc.degenerateNote
    if doc.shapeNote '= "" set body.shapeNote = doc.shapeNote
    set body.interactions = doc.interactions
    set body.interactionsNote = doc.interactionsNote
    set body.trucksNote = doc.trucksNote
    set body.leftOut = doc.leftOut
    set body.assumptions = doc.assumptions
    set body.fromData = doc.fromData
    set body.rule = ..#RULE
    do body.%Set("seconds", doc.seconds, "number")
    quit body
}

/// What a point adds to the one before, in words
ClassMethod Step(doc As %DynamicObject, i As %Integer) As %String
{
    set point = doc.points.%Get(i), before = doc.points.%Get(i - 1)
    set more = point.cost - before.cost, gain = point.saved.expected - before.saved.expected
    quit ..Dollars(more, doc.currency, 2)_" more saves "_..Dollars(gain, doc.currency)_" more on average: "_$select(gain > more: "the step pays for itself.", 1: "less than it costs.")
}

/// The PortfolioChoice of the contract: the last point that costs no more than
/// the budget, or the best point when there is no budget
ClassMethod Choice(doc As %DynamicObject, budget As %String, stale As %Boolean) As %DynamicObject
{
    set body = ..Head(doc, stale), last = doc.points.%Size() - 1
    if budget = "" {
        set at = doc.best
        do body.%Set("budget", "", "null")
    } else {
        set at = 0
        for i = 1:1:last {
            if doc.points.%Get(i).cost <= budget set at = i
        }
        do body.%Set("budget", budget, "number")
    }
    set point = doc.points.%Get(at)
    set chosen = {}
    do chosen.%Set("cost", point.cost, "number")
    if budget = "" { do chosen.%Set("left", "", "null") } else { do chosen.%Set("left", +$fnumber(budget - point.cost, "", 2), "number") }
    set chosen.saved = point.saved
    do chosen.%Set("net", point.net, "number")
    set chosen.actions = [], taken = ""
    set iterator = doc.actions.%GetIterator()
    while iterator.%GetNext(.k, .action) {
        set in = 0, ids = point.actions.%GetIterator()
        while ids.%GetNext(.n, .id) {
            if id = action.id set in = 1
        }
        if in {
            do chosen.actions.%Push(action)
            set taken = taken_$select(taken = "": "", 1: "; ")_action.title
        }
    }
    set chosen.summary = $select(at = 0: $select(last = 0: "There is nothing to pay for: "_$select(doc.degenerateNote '= "": doc.degenerateNote, 1: "no action saves a basket."), budget = "": "No set saves more than it costs: pay for nothing.", 1: "With "_..Dollars(budget, doc.currency, 2)_" there is nothing to pay for: the cheapest set that saves anything costs "_..Dollars(doc.points.%Get(1).cost, doc.currency, 2)_"."), 1: "Spend "_..Dollars(point.cost, doc.currency, 2)_": "_taken_". It saves "_..Dollars(point.saved.expected, doc.currency)_" of revenue on average ("_..Dollars(point.saved.p10, doc.currency)_" to "_..Dollars(point.saved.p90, doc.currency)_" in eight scenarios of ten), about "_$fnumber(point.saved.baskets, ",", 0)_" baskets, and leaves "_..Dollars(point.net, doc.currency)_" after its own cost.")
    set body.recommended = chosen
    set body.rule = $select(budget = "": "No budget was given: this is the set that leaves the most after its own cost. ", 1: "")_..#RULE
    // Past the best point every further dollar brings back less than a dollar
    if (budget '= "") && (at > doc.best) set body.warning = "This set saves more revenue than the one for "_..Dollars(doc.points.%Get(doc.best).cost, doc.currency, 2)_", but the extra "_..Dollars(point.cost - doc.points.%Get(doc.best).cost, doc.currency, 2)_" bring back only "_..Dollars(point.saved.expected - doc.points.%Get(doc.best).saved.expected, doc.currency)_" on average."

    // The actions that are not taken, and why
    set body.notChosen = []
    set iterator = doc.actions.%GetIterator()
    while iterator.%GetNext(.k, .action) {
        set in = 0, ids = point.actions.%GetIterator()
        while ids.%GetNext(.n, .id) {
            if id = action.id set in = 1
        }
        continue:in
        set other = {"id": (action.id), "title": (action.title)}
        do other.%Set("cost", action.cost, "number")
        if budget = "" {
            set other.reason = "not-worth-it", other.note = "On top of the set it would cost more than it adds."
        } elseif action.cost > budget {
            set other.reason = "over-budget", other.note = "It costs more than the budget by itself."
        } elseif (point.cost + action.cost) > budget {
            set other.reason = "no-room", other.note = "It fits the budget alone, but not together with the set, and the set saves more."
        } else {
            set other.reason = "adds-nothing", other.note = "It fits, but on top of the set it saves nothing more"_$select(doc.method.name = "greedy": " as far as the sets were counted.", 1: ".")
        }
        do body.notChosen.%Push(other)
    }

    // The next step of the curve
    if at < last {
        set next = doc.points.%Get(at + 1), step = {}
        do step.%Set("budget", next.cost, "number")
        do step.%Set("more", +$fnumber(next.cost - $select(budget = "": point.cost, 1: budget), "", 2), "number")
        set step.saved = next.saved
        do step.%Set("net", next.net, "number")
        set step.actions = next.actions
        set step.note = "With "_..Dollars(next.cost, doc.currency, 2)_" the set saves "_..Dollars(next.saved.expected, doc.currency)_" on average, "_..Dollars(next.saved.expected - point.saved.expected, doc.currency)_" more than this one."
        set body.next = step
    } else {
        do body.%Set("next", "", "null")
    }
    set body.notes = []
    if doc.degenerateNote '= "" do body.notes.%Push(doc.degenerateNote)
    if doc.shapeNote '= "" do body.notes.%Push(doc.shapeNote)
    do body.notes.%Push(doc.trucksNote)
    do body.notes.%Push("Three figures of every cost are assumptions and are named in GET /portfolio/curve: what an expedite costs, the premium of a rush order, and how far the demand may differ from the plan.")
    quit body
}

ClassMethod Dollars(value As %Numeric, currency As %String = "USD", decimals As %Integer = 0) As %String [ CodeMode = expression ]
{
##class(AdventDesk.API.Impact).Money(value, currency, decimals)
}

}
