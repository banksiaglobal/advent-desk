/// The letter to a store whose baskets will be short: a template filled with the
/// figures of the basket board (AdventDesk.Core.Baskets). The desk writes it as a
/// draft; it leaves only after a person approves it, and only where the server
/// was told to send letters (AdventDesk.Night.Policy.LettersLeave).
Class AdventDesk.Night.Letter
{

/// "12 Classic Holiday Basket: the plan to Dec 24 needs 1,200, the shelf and every
/// truck on the road build 860, held back by Dark Chocolate Santas"
/// lines(basket) = the baskets the store has on order
ClassMethod Rows(ByRef board, ByRef lines, by As %String, Output rows)
{
    kill rows
    set basket = ""
    for {
        set basket = $order(lines(basket), 1, units)
        quit:basket=""
        set demand = board("basket", basket, "demand"), built = board("basket", basket, "withTrucks"), part = board("basket", basket, "limiting")
        set text = units_" x "_board("basket", basket, "name")_": the plan to "_by_" needs "_##class(AdventDesk.API.Impact).Count(demand)_", the shelf and every truck on the road build "_##class(AdventDesk.API.Impact).Count(built)
        if part '= "" set text = text_", held back by "_##class(AdventDesk.API.Today).PlainName(board("part", part, "name"))
        set rows($increment(rows)) = text
    }
}

/// Why the desk writes: the facts and the figure
ClassMethod Why(ByRef board, ByRef lines, name As %String, by As %String) As %String
{
    do ..Rows(.board, .lines, by, .rows)
    set why = name_" has open orders due by "_by_" for baskets the warehouse cannot build in full even if every truck on the road arrives: "
    for n = 1:1:+$get(rows) {
        set why = why_$select(n > 1: "; ", 1: "")_rows(n)
    }
    quit why_". Which orders go short is not decided, so the store hears early. The figure is what the store has on order of these baskets."
}

/// The draft: {"to", "toName", "subject", "text"}. The dataset has no addresses
/// of stores, so "to" is null: a server that sends letters sends them to the
/// address of the alerts.
ClassMethod Draft(ByRef board, ByRef lines, name As %String, by As %String) As %DynamicObject
{
    do ..Rows(.board, .lines, by, .rows)
    set total = 0, basket = ""
    for {
        set basket = $order(lines(basket), 1, units)
        quit:basket=""
        set total = total + units
    }
    set warehouse = ##class(AdventDesk.API.Meta).Warehouse().name
    set nl = $char(10)
    set text = "Dear "_name_","_nl_nl
    set text = text_"we are writing early, so that you can plan. You have "_##class(AdventDesk.API.Impact).Plural(total, "basket")_" on order with us for delivery by "_by_" that we may not be able to send in full. Even if every truck on the road to us arrives, the warehouse cannot build every basket of these kinds that the season asks for:"_nl_nl
    for n = 1:1:+$get(rows) {
        set text = text_"- "_rows(n)_"."_nl
    }
    set text = text_nl_"Part of your order may arrive late or incomplete. Tell us which of these baskets matter most to you, or whether another basket would do instead, and we will pack with that in mind."_nl_nl
    set text = text_"The warehouse desk"_$select(warehouse = "": "", 1: ", "_warehouse)_nl
    set draft = {"toName": (name), "subject": ("Your order for "_by_": "_##class(AdventDesk.API.Impact).Plural(total, "basket")_" may be short"), "text": (text)}
    do draft.%Set("to", "", "null")
    quit draft
}

}
