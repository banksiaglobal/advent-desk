/// Answers to a question without a language model: a few kinds of questions are
/// recognised by plain rules (AdventDesk.Ask.Words) and answered from the same
/// calculations the screens show, through the same tools the model would call
/// (AdventDesk.Ask.Tools), so sources and links come out the same way.
/// A question the rules do not know gets an honest answer that says what can be
/// asked. Used when no key is configured and when the model fails.
Class AdventDesk.Ask.Template
{

/// {"answer": the text, "topic": what the question was taken for, "links": the
/// screens that come first among the links}. topic is one of alerts, supplier,
/// basket, part, call, cost, first, late, day, other.
ClassMethod Answer(question As %String) As %DynamicObject
{
    set intent = ##class(%DynamicAbstractObject).%FromJSON(##class(AdventDesk.Ask.Words).Intent(question))
    set supplier = ##class(AdventDesk.Ask.Words).Mention(question, ##class(AdventDesk.Ask.Tools).SupplierNames().%ToJSON(), 0, , .supplierWords)
    set basket = ##class(AdventDesk.Ask.Words).Mention(question, ##class(AdventDesk.Ask.Tools).BasketNames().%ToJSON(), 0, , .basketWords)
    set item = ##class(AdventDesk.Ask.Words).Mention(question, ##class(AdventDesk.Ask.Tools).ItemNames().%ToJSON(), 0, , .itemWords)
    // A name that is only a piece of another name in the question is not meant:
    // "Dark Chocolate Santas" does not ask about the Chocolate Deluxe Basket
    if ##class(AdventDesk.Ask.Words).Within(supplierWords, basketWords) || ##class(AdventDesk.Ask.Words).Within(supplierWords, itemWords) set supplier = ""
    if ##class(AdventDesk.Ask.Words).Within(basketWords, supplierWords) || ##class(AdventDesk.Ask.Words).Within(basketWords, itemWords) set basket = ""
    if ##class(AdventDesk.Ask.Words).Within(itemWords, supplierWords) || ##class(AdventDesk.Ask.Words).Within(itemWords, basketWords) set item = ""

    set links = []
    if intent.alerts {
        set topic = "alerts", text = ..Alerts(links)
    } elseif supplier '= "" {
        set topic = "supplier", text = ..Supplier(supplier, intent, links)
    } elseif basket '= "" {
        set topic = "basket", text = ..Basket(basket, intent, links)
    } elseif item '= "" {
        set topic = "part", text = ..Part(item, links)
    } elseif intent.call {
        set topic = "call", text = ..Call(links)
    } elseif intent.cost {
        set topic = "cost", text = ..Cost(links)
    } elseif intent.first {
        set topic = "first", text = ..First(links)
    } elseif intent.overdue {
        set topic = "late", text = ..Late(links)
    } elseif intent.day {
        set topic = "day", text = ..Day(links)
    } else {
        set topic = "other", text = ..Other()
    }
    quit {"answer": (text), "topic": (topic), "links": (links)}
}

/// Questions that have an answer on today's data, for the buttons under the
/// question field: [{"question": ..., "topic": ...}]. The same with and without a model.
ClassMethod Examples() As %DynamicArray
{
    set examples = []
    do examples.%Push({"question": "Who should I call first?", "topic": "call"})

    // The supplier of the first call on today's list, or the one with most trucks on the road
    set supplier = ""
    set today = ##class(AdventDesk.API.Today).Body()
    set call = ..CallLine(today)
    if $isobject(call) set supplier = ##class(AdventDesk.Ask.Tools).NameOf(##class(AdventDesk.Ask.Tools).SupplierNames(), call.params.supplier)
    if supplier = "" {
        set most = 0, iterator = ##class(AdventDesk.API.Suppliers).ListBody().suppliers.%GetIterator()
        while iterator.%GetNext(, .row) {
            if row.inbound > most set most = row.inbound, supplier = row.name
        }
    }
    if supplier '= "" do examples.%Push({"question": ("What if "_supplier_" is two more days late?"), "topic": "supplier"})

    // The basket in most trouble, and the part it waits for
    set chosen = "", iterator = ##class(AdventDesk.API.Baskets).ListBody().baskets.%GetIterator()
    while iterator.%GetNext(, .row) {
        if chosen = "" set chosen = row
        if row.status '= "covered" set chosen = row  quit
    }
    if $isobject(chosen) {
        set part = $zstrip($piece(chosen.limitingItemName, " (", 1), "<>W")
        if (part '= "") && (chosen.status '= "covered") {
            do examples.%Push({"question": ("What happens to the "_chosen.name_" without more "_part_"?"), "topic": "basket"})
        } else {
            do examples.%Push({"question": ("How is the "_chosen.name_" doing?"), "topic": "basket"})
        }
    }
    do examples.%Push({"question": "What is the most expensive problem today?", "topic": "cost"})
    quit examples
}

/// Whom to call first: the first call on today's list, with what depends on it
ClassMethod Call(links As %DynamicArray) As %String
{
    set today = ##class(AdventDesk.Ask.Tools).Today()
    set line = ..CallLine(today)
    if '$isobject(line) {
        // No call on the list: the supplier with most trucks past the committed date
        set worst = "", iterator = ##class(AdventDesk.Ask.Tools).Suppliers().suppliers.%GetIterator()
        while iterator.%GetNext(, .row) {
            if (row.overdue > 0) && ('$isobject(worst) || (row.overdue > worst.overdue)) set worst = row
        }
        if '$isobject(worst) quit "No call to a supplier is on today's list, and no truck on the road is past its committed date."
        do links.%Push({"label": (worst.name), "target": "suppliers", "params": {"supplier": (worst.id)}})
        quit "No call to a supplier is on today's list. "_worst.name_" has the most trucks past the committed date: "_worst.overdue_" of the "_worst.inbound_" it has on the road."
    }

    set sheet = ##class(AdventDesk.Ask.Tools).CallSheet(line.params.supplier)
    do links.%Push({"label": (sheet.supplier.name), "target": "suppliers", "params": {"supplier": (sheet.supplier.id)}})
    set text = "Call "_sheet.supplier.name_" first. "_line.why
    // The call of an open task is about one truck, and so is its figure on the list
    set truck = (line.params.task '= "") && $isobject(line.impact)
    set impact = $select(truck: line.impact, 1: sheet.impact)
    if impact.baskets > 0 {
        set text = text_" "_impact.summary_" At stake: "_impact.display_"."
    } else {
        set text = text_$select(truck: " No basket of the plan waits for this truck.", 1: " No basket of the plan depends on its trucks.")
    }
    // The next call on the list, when there is one
    set next = ..CallLine(today, line.rank)
    if $isobject(next) set text = text_" Then: "_..Lower(next.title)_..Worth(next)_"."
    quit text
}

/// The first line of the to-do list that is a call to a supplier, after the line
/// of rank after when given. "" when there is none.
ClassMethod CallLine(today As %DynamicObject, after As %Integer = 0) As %DynamicObject
{
    set found = "", iterator = today.todos.%GetIterator()
    while iterator.%GetNext(, .line) {
        if (line.rank > after) && (line.target = "suppliers") && $isobject(line.params) && (line.params.supplier '= "") set found = line  quit
    }
    quit found
}

/// One supplier: how it stands, and for a "what if it is late" what that costs
ClassMethod Supplier(id As %String, intent As %DynamicObject, links As %DynamicArray) As %String
{
    set sheet = ##class(AdventDesk.Ask.Tools).CallSheet(id)
    set name = sheet.supplier.name
    set horizon = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(sheet.horizon))
    do links.%Push({"label": (name), "target": "suppliers", "params": {"supplier": (id)}})

    if 'intent.late {
        set text = name_": "_sheet.supplier.weekOnTime_" of "_sheet.supplier.weekDeliveries_" deliveries on time in the last "_##class(AdventDesk.Core.Dates).#REPORTDAYS_" days. "_sheet.headline
        if sheet.impact.baskets > 0 set text = text_" At stake: "_sheet.impact.display_"."
        if sheet.openPromises.%Size() > 0 set text = text_" "_..Count(sheet.openPromises.%Size(), "promise")_" on the phone "_$select(sheet.openPromises.%Size() = 1: "is", 1: "are")_" still open."
        quit text
    }

    // The trucks baskets wait for, the most expensive first
    set count = 0, iterator = sheet.trucks.%GetIterator()
    while iterator.%GetNext(, .truck) {
        if truck.notHere.impact.baskets > 0 set count = count + 1, costly(-truck.notHere.impact.revenue, count) = truck
    }
    set text = name_" has "_..Count(sheet.trucks.%Size(), "truck")_" on the road."
    if count = 0 quit text_" No basket of the plan to "_horizon_" waits for any of them: late or not, the plan holds."

    set first = "", revenue = $order(costly(""))
    if revenue '= "" set first = costly(revenue, $order(costly(revenue, "")))
    if intent.days '= "" {
        // The delay of the question, on every truck baskets wait for
        set days = intent.days, lost = 0, lostText = ""
        if days > ##class(AdventDesk.API.Shipments).#MAXDELAYDAYS set days = ##class(AdventDesk.API.Shipments).#MAXDELAYDAYS
        set revenue = ""
        for {
            set revenue = $order(costly(revenue))  quit:revenue=""
            set n = ""
            for {
                set n = $order(costly(revenue, n), 1, truck)  quit:n=""
                set delay = ##class(AdventDesk.Ask.Tools).Delay(truck.id, days, .error)
                if '$isobject(delay) continue
                set option = delay.options.%Get(0)
                if option.arrivesInTime continue
                set lost = lost + 1
                if lost <= 2 set lostText = lostText_$select(lostText = "": "", 1: "; ")_"the truck due "_..Date(truck.committedDeliveryDate)_" ("_option.impact.display_")"
            }
        }
        set late = ..Count(days, "day")_" late"
        if lost = 0 {
            set text = text_" "_late_" changes nothing for the plan to "_horizon_": every truck that baskets wait for still arrives by then."
            if $isobject(first) && (first.slackDays > 0) set text = text_" The one that matters most "_$select(first.pastDue: "was", 1: "is")_" due "_..Date(first.committedDeliveryDate)_" and can be "_..Count(first.slackDays, "day")_" late."
        } else {
            set text = text_" "_late_", "_..Count(lost, "truck")_" would miss "_horizon_": "_lostText_$select(lost > 2: " and "_(lost - 2)_" more", 1: "")_"."
        }
    } elseif $isobject(first) {
        set text = text_" The one that matters most "_$select(first.pastDue: "was", 1: "is")_" due "_..Date(first.committedDeliveryDate)_": "
        set text = text_$select(first.slackDays > 0: "it can be "_..Count(first.slackDays, "day")_" late and still be here by "_horizon_".", 1: "it has no day to spare.")
        set text = text_" Not here by then: "_first.notHere.impact.display_"."
    }
    quit text_" If none of its trucks arrives by "_horizon_": "_sheet.impact.display_"."
}

/// One basket: what the stores ordered, what the shelf and the trucks build
ClassMethod Basket(id As %String, intent As %DynamicObject, links As %DynamicArray) As %String
{
    set basket = ##class(AdventDesk.Ask.Tools).BasketDetail(id)
    do links.%Push({"label": (basket.name), "target": "baskets", "params": {"basket": (basket.id)}})
    set horizon = ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Baskets).Horizon(##class(AdventDesk.Config).TodayH()))

    set text = basket.name_": the stores ordered "_..N(basket.demand)_" by "_horizon_". The shelf builds "_..N(basket.canBuild)_" today"
    if basket.withTrucks > basket.canBuild set text = text_" and "_..N(basket.withTrucks)_" with the trucks on the road"
    set text = text_$select(basket.short > 0: ", so "_..N(basket.short)_" are short.", 1: ".")
    if basket.verdict '= "" set text = text_" "_basket.verdict
    if basket.limitingItem '= "" {
        do links.%Push({"label": (basket.limitingItemName), "target": "lots", "params": {"item": (basket.limitingItem)}})
        if basket.verdict '[ basket.limitingItemName set text = text_" The part that limits it: "_basket.limitingItemName_"."
    }
    if intent.late && (basket.withTrucks > basket.canBuild) set text = text_" If no truck arrives, it stays at "_..N(basket.canBuild)_"."
    quit text
}

/// One part: what can still ship, what is on the road, which baskets wait for it
ClassMethod Part(id As %String, links As %DynamicArray) As %String
{
    set name = ##class(AdventDesk.Ask.Tools).NameOf(##class(AdventDesk.Ask.Tools).ItemNames(), id)
    set lots = ##class(AdventDesk.Ask.Tools).Lots(id, name)
    do links.%Push({"label": (name), "target": "lots", "params": {"item": (id)}})
    set text = name_": "_..N(lots.usableQuantity)_" units on the shelf can still ship."

    set inbound = ##class(AdventDesk.Ask.Tools).Inbound("", id)
    set (trucks, quantity) = 0, first = ""
    set iterator = inbound.shipments.%GetIterator()
    while iterator.%GetNext(, .shipment) {
        set trucks = trucks + 1
        if first = "" set first = shipment
        set lines = shipment.lines.%GetIterator()
        while lines.%GetNext(, .line) {
            if line.item = id set quantity = quantity + line.quantity
        }
    }
    if trucks = 0 {
        set text = text_" No truck on the road brings more."
    } else {
        set text = text_" "_..Count(trucks, "truck")_" on the road "_$select(trucks = 1: "brings", 1: "bring")_" "_..N(quantity)_" more, the first from "_first.supplierName_", due "_..Date(first.committedDeliveryDate)_$select(first.pastDue: " and past due", 1: "")_"."
    }

    // The baskets it holds back
    set waiting = "", iterator = ##class(AdventDesk.Ask.Tools).Baskets().baskets.%GetIterator()
    while iterator.%GetNext(, .basket) {
        if (basket.limitingItem '= id) || (basket.status = "covered") continue
        set waiting = waiting_$listbuild(basket.name_$select(basket.short > 0: " ("_..N(basket.short)_" short)", 1: ""))
        if links.%Size() < 3 do links.%Push({"label": (basket.name), "target": "baskets", "params": {"basket": (basket.id)}})
    }
    if waiting '= "" {
        set text = text_" It is the part that limits "_##class(AdventDesk.Alerts.Rules).List(waiting)_"."
    } elseif lots.usedInBaskets.%Size() > 0 {
        set used = "", iterator = lots.usedInBaskets.%GetIterator()
        while iterator.%GetNext(, .basket) {
            set used = used_$listbuild(basket.name)
        }
        set text = text_" It goes into "_##class(AdventDesk.Alerts.Rules).List(used)_", and limits none of them today."
    }
    quit text
}

/// What is most expensive today: the line of the to-do list with most revenue behind it
ClassMethod Cost(links As %DynamicArray) As %String
{
    set today = ##class(AdventDesk.Ask.Tools).Today()
    set count = 0, iterator = today.todos.%GetIterator()
    while iterator.%GetNext(, .line) {
        if $isobject(line.impact) && (line.impact.kind = "revenue") && (line.impact.revenue > 0) set count = count + 1, ranked(-line.impact.revenue, count) = line
    }
    if count = 0 quit "No line on today's list has baskets at stake."

    set revenue = $order(ranked("")), top = ranked(revenue, $order(ranked(revenue, "")))
    do links.%Push({"label": (top.title), "target": (top.target), "params": (..Params(top))})
    set text = "The most expensive line on today's list: "_..Lower(top.title)_..Worth(top)_". "_top.why
    set revenue = $order(ranked(revenue))
    if revenue '= "" {
        set next = ranked(revenue, $order(ranked(revenue, "")))
        do links.%Push({"label": (next.title), "target": (next.target), "params": (..Params(next))})
        set text = text_" Next: "_..Lower(next.title)_..Worth(next)_"."
    }
    set head = today.todos.%Get(0)
    if $isobject(head.impact) && (head.impact.kind = "safety") set text = text_" The list itself starts with safety: "_..Lower(head.title)_"."
    quit text
}

/// What to do first: the to-do list in its own order
ClassMethod First(links As %DynamicArray) As %String
{
    set today = ##class(AdventDesk.Ask.Tools).Today()
    if today.todos.%Size() = 0 quit "The to-do list is empty today."
    set text = "", iterator = today.todos.%GetIterator()
    while iterator.%GetNext(.index, .line) {
        quit:index>2
        set text = text_$case(index, 0: "Start with: ", : "; then ")_..Lower(line.title)_..Worth(line)
        do links.%Push({"label": (line.title), "target": (line.target), "params": (..Params(line))})
    }
    quit text_". "_today.todos.%Get(0).why
}

/// Which trucks are late: the count per supplier, and the call the list asks for
ClassMethod Late(links As %DynamicArray) As %String
{
    set (overdue, inbound) = 0, worst = ""
    set iterator = ##class(AdventDesk.Ask.Tools).Suppliers().suppliers.%GetIterator()
    while iterator.%GetNext(, .row) {
        set overdue = overdue + row.overdue, inbound = inbound + row.inbound
        if (row.overdue > 0) && ('$isobject(worst) || (row.overdue > worst.overdue)) set worst = row
    }
    if overdue = 0 quit "No truck on the road is past its committed date: "_..Count(inbound, "truck")_" on the road."
    do links.%Push({"label": (worst.name), "target": "suppliers", "params": {"supplier": (worst.id)}})
    set text = ..Count(overdue, "truck")_" of the "_inbound_" on the road "_$select(overdue = 1: "is", 1: "are")_" past the committed date, most of them from "_worst.name_" ("_worst.overdue_")."
    set line = ..CallLine(##class(AdventDesk.Ask.Tools).Today())
    if $isobject(line) {
        set text = text_" Today's list asks for one call: "_..Lower(line.title)_..Worth(line)_"."
        do links.%Push({"label": (line.title), "target": (line.target), "params": (..Params(line))})
    }
    quit text
}

/// How the day looks: the morning brief without a model
ClassMethod Day(links As %DynamicArray) As %String
{
    set today = ##class(AdventDesk.Ask.Tools).Today()
    do links.%Push({"label": "Today", "target": "today", "params": {}})
    quit ##class(AdventDesk.Summary.Brief).Text(##class(AdventDesk.Summary.Brief).Template(##class(AdventDesk.Summary.Brief).Facts(today)))
}

/// The alerts of the desk, the unread and most severe first
ClassMethod Alerts(links As %DynamicArray) As %String
{
    set body = ##class(AdventDesk.Ask.Tools).Alerts(0)
    if body.total = 0 quit "No alerts on the desk."
    set text = $select(body.unread = 0: "No unread alerts", 1: ..Count(body.unread, "unread alert"))_", "_body.total_" on the desk in all."
    set iterator = body.alerts.%GetIterator()
    while iterator.%GetNext(.index, .alert) {
        quit:index>2
        set worth = ""
        if $isobject(alert.impact) && (alert.impact.baskets > 0) set worth = " ("_alert.impact.display_")"
        if $isobject(alert.noLongerTrue) set worth = " (no longer true)"
        set text = text_$case(index, 0: " The first: ", 1: " Then: ", : "; ")_alert.title_worth_$select(index = 0: ".", 1: "")
        if (alert.target '= "") && (links.%Size() < 3) do links.%Push({"label": (alert.title), "target": (alert.target), "params": (..Params(alert))})
    }
    quit text_$select(body.alerts.%Size() > 1: ".", 1: "")
}

/// The honest answer to a question the rules do not know
ClassMethod Other() As %String
{
    set text = "Without the language model the desk answers a few kinds of questions: whom to call first, what a late or missing supplier costs, how a basket or a part stands, what is most expensive today, what to do first, and which alerts are open. Try:"
    set iterator = ..Examples().%GetIterator()
    while iterator.%GetNext(.index, .example) {
        set text = text_$select(index = 0: " ", 1: "; ")_""""_example.question_""""
    }
    quit text_"."
}

/// ", worth" of a to-do line that has baskets behind it: " (96 baskets, $5,489)"
ClassMethod Worth(line As %DynamicObject) As %String [ Private ]
{
    if $isobject(line.impact) && (line.impact.baskets > 0) quit " ("_line.impact.display_")"
    quit ""
}

ClassMethod Params(row As %DynamicObject) As %DynamicObject [ Private ]
{
    quit $select($isobject(row.params): row.params, 1: {})
}

/// A title inside a sentence: "call North Pole Confections"
ClassMethod Lower(title As %String) As %String [ Private ]
{
    quit $zconvert($extract(title), "L")_$extract(title, 2, *)
}

/// "Dec 15" of 2026-12-15
ClassMethod Date(iso As %String) As %String [ Private ]
{
    quit ##class(AdventDesk.Core.Dates).ShortLabel(##class(AdventDesk.Core.Dates).ToH(iso))
}

/// "1,969"
ClassMethod N(number As %Numeric) As %String [ Private ]
{
    quit $fnumber(number, ",")
}

/// "1 truck", "13 trucks"
ClassMethod Count(number As %Integer, noun As %String) As %String [ Private ]
{
    quit ..N(number)_" "_noun_$select(number = 1: "", 1: "s")
}

}
