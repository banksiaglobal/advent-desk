/// Tests of the portfolio of decisions: the counting on a problem small enough to
/// do by hand, that the same seed gives the same answer, and what must hold for
/// the portfolio of the data.
///
/// The small problem. The board is the one of AdventDesk.Test.Impact with less Q:
///   A   10 asked for, 2 P and 1 Q each, sells for 10.00
///   B    5 asked for, 4 P each, sells for 30.00
///   P   40 needed (20 for A, 20 for B): 20 on the shelf; a unit costs 1.00
///   Q   10 needed: 6 on the shelf; a unit costs 2.00
/// On the road: T1 with 8 P, committed in three days and always late (the model
/// says 100%) by three days, the only lateness the past knows, so it comes after
/// the horizon, which is in four days; T2 with 12 P, committed in two days and
/// never late. The demand does not move. So every scenario is the same:
///   nothing paid for    P 32, Q 6: A 6 (Q holds it), B 4                180.00
///   T1 paid for (4.00, half of its load of 8.00)   P 40: A 6, B 5       210.00   saves 30
///   8 P ordered (12.00, with the premium of 50%)   P 40: the same       210.00   saves 30
///   4 Q ordered (12.00)                            Q 10: A 8, B 4       200.00   saves 20
///   T1 and the 8 P      P 48: nothing more to build                     210.00   saves 30, not 60
///   T1 and the 4 Q      P 40, Q 10: A 10, B 5                           250.00   saves 70, not 50
/// The sets worth their money: T1 for 4.00, then T1 and the 4 Q for 16.00.
Class AdventDesk.Test.Portfolio Extends %UnitTest.TestCase
{

/// The small problem of the class comment
ClassMethod Small(Output p, scenarios As %Integer = 60)
{
    kill p
    set t = ##class(AdventDesk.Test.Impact).T()
    set p("board", "today") = t, p("board", "horizon") = t + 4
    set p("board", "basket", "A", "name") = "Basket A", p("board", "basket", "A", "demand") = 10
    set p("board", "basket", "A", "part", "P") = 2, p("board", "basket", "A", "part", "Q") = 1
    set p("board", "basket", "B", "name") = "Basket B", p("board", "basket", "B", "demand") = 5
    set p("board", "basket", "B", "part", "P") = 4
    set p("board", "part", "P", "needed") = 40, p("board", "part", "P", "onShelf") = 20
    set p("board", "part", "Q", "needed") = 10, p("board", "part", "Q", "onShelf") = 6
    set p("price", "A") = 10, p("price", "A", "currency") = "USD"
    set p("price", "B") = 30, p("price", "B", "currency") = "USD"
    set p("cost", "P") = 1, p("cost", "Q") = 2
    set p("truck", "T1") = $listbuild(t + 3, 100, "S1"), p("truck", "T1", "units", "P") = 8
    set p("truck", "T2") = $listbuild(t + 2, 0, "S2"), p("truck", "T2", "units", "P") = 12
    set p("late", 3) = 1, p("lateShare") = 40, p("transit", 1) = 1, p("history") = $listbuild(1, 1)
    set p("seed") = "test", p("scenarios") = scenarios
    set p("assume", "expediteSharePct") = 50, p("assume", "expediteMinimum") = 1
    set p("assume", "rushPremiumPct") = 50, p("assume", "orderHandlingDays") = 1
    set p("assume", "orderTransitDays") = 3, p("assume", "demandSpreadPct") = 0
}

/// A draw follows from the seed, the scenario and its purpose, and is spread evenly enough
Method TestDraws()
{
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Draw("a", 1, "x", 100), ##class(AdventDesk.Portfolio.Count).Draw("a", 1, "x", 100), "The same question gives the same number")
    set (low, differ) = 0
    for s = 1:1:1000 {
        set draw = ##class(AdventDesk.Portfolio.Count).Draw("a", s, "late|T1", 100)
        if (draw < 0) || (draw > 99) do $$$AssertTrue(0, "A draw of 100 is from 0 to 99: "_draw)
        if draw < 50 set low = low + 1
        if draw '= ##class(AdventDesk.Portfolio.Count).Draw("b", s, "late|T1", 100) set differ = differ + 1
    }
    do $$$AssertTrue((low > 440) && (low < 560), "About half of 1,000 draws are under 50: "_low)
    do $$$AssertTrue(differ > 900, "Another seed gives other numbers: "_differ_" of 1,000 differ")
    // Days from a history: only the days above the floor, in proportion to how often they came
    set spread(1) = 3, spread(2) = 1, spread(5) = 1
    set (ones, fives) = 0
    for s = 1:1:500 {
        set days = ##class(AdventDesk.Portfolio.Count).Days(.spread, 0, "a", s, "days")
        if '$data(spread(days)) do $$$AssertTrue(0, "A day of the history: "_days)
        if days = 1 set ones = ones + 1
        if ##class(AdventDesk.Portfolio.Count).Days(.spread, 2, "a", s, "days") '= 5 set fives = fives + 1
    }
    do $$$AssertTrue((ones > 250) && (ones < 350), "Three of five draws are the day that came three times of five: "_ones_" of 500")
    do $$$AssertEquals(fives, 0, "Above two days the history has only five")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Days(.spread, 5, "a", 1, "days"), "", "And nothing above five")
}

/// When a truck arrives in a scenario
Method TestArrivals()
{
    do ..Small(.p)
    set t = p("board", "today")
    for s = 1:1:20 {
        if ##class(AdventDesk.Portfolio.Count).Arrival(.p, s, "T1") '= (t + 6) do $$$AssertTrue(0, "A truck the model is sure about is late by the days of the past: "_(##class(AdventDesk.Portfolio.Count).Arrival(.p, s, "T1") - t))
        if ##class(AdventDesk.Portfolio.Count).Arrival(.p, s, "T2") '= (t + 2) do $$$AssertTrue(0, "A truck with no chance of a late arrival comes on its day")
    }
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Arrival(.p, 1, "T1"), t + 6, "Always late by three days: it comes in six")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).OnTime(.p, "T1"), t + 3, "Paid for, it comes on its committed day")
    // Past its date by two days: it comes as late as the trucks that were late for longer
    set p("truck", "T3") = $listbuild(t - 2, "", "S1"), p("late", 1) = 50
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Arrival(.p, 1, "T3"), t + 1, "Two days late already, and the past knows three: tomorrow")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).OnTime(.p, "T3"), t + 1, "Paid for, a truck past its date comes tomorrow")
    set p("truck", "T4") = $listbuild(t - 5, "", "S1")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Arrival(.p, 1, "T4"), t + 1, "Later than any truck of the past: tomorrow")
    set p("truck", "T5") = $listbuild("", "", "S1")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Arrival(.p, 1, "T5"), "", "A truck without a date has no day")
    // Half of the trucks with a chance of 50 are late
    set p("truck", "T6") = $listbuild(t + 1, 50, "S1"), late = 0
    kill p("late", 1)
    for s = 1:1:400 {
        if ##class(AdventDesk.Portfolio.Count).Arrival(.p, s, "T6") > (t + 1) set late = late + 1
    }
    do $$$AssertTrue((late > 160) && (late < 240), "A chance of 50% is about half of the scenarios: "_late_" of 400")
    // No model, no chance: the share of the past
    set p("truck", "T7") = $listbuild(t + 1, "", "S1"), late = 0
    for s = 1:1:400 {
        if ##class(AdventDesk.Portfolio.Count).Arrival(.p, s, "T7") > (t + 1) set late = late + 1
    }
    do $$$AssertTrue((late > 120) && (late < 200), "Without a chance of the model, the 40% of the past: "_late_" of 400")
}

/// The small problem, counted by hand in the class comment
Method TestSmall()
{
    do ..Small(.p)
    do ##class(AdventDesk.Portfolio.Count).Scenarios(.p, .sc)
    do $$$AssertEquals(sc, 60, "Sixty scenarios")
    do $$$AssertEquals($listtostring(sc(1, "base")), "180,10", "Nothing paid for: 6 A and 4 B, 180.00")
    do $$$AssertEquals(sc(1, "asked"), 250, "The stores ask for 250.00")
    do $$$AssertTrue($data(sc(1, "missing", "T1")) && '$data(sc(1, "missing", "T2")), "T1 is not in by the horizon, T2 is")
    do ##class(AdventDesk.Portfolio.Count).Candidates(.p, .sc)
    do $$$AssertEquals(p("action"), 3, "Three things to pay for")
    do $$$AssertEquals($listtostring(p("action", 1)), "expedite:T1,expedite,4", "T1 for half of its load of 8.00")
    do $$$AssertEquals($listtostring(p("action", 2)), "order:P:1,order,12", "The 8 P that are missing, with the premium")
    do $$$AssertEquals($listtostring(p("action", 3)), "order:Q:1,order,12", "The 4 Q that are missing, with the premium")
    do $$$AssertEquals(p("action", 1, "matters")_" "_p("action", 2, "matters"), "60 60", "Each changes something in every scenario")
    do $$$AssertEquals(sc(1, "act"), 7, "All three add supply in a scenario")
    for chosen = 1:1:7 {
        do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Value(.p, .sc, .memo, chosen, .baskets)_" "_baskets, $piece("30 1,30 1,30 1,20 2,70 5,70 5,70 5", ",", chosen), "Set "_chosen_" saves "_$piece("30 1,30 1,30 1,20 2,70 5,70 5,70 5", ",", chosen))
    }
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Cost(.p, 5), 16, "T1 and the 4 Q cost 16.00")
    do $$$AssertEquals($listtostring(##class(AdventDesk.Portfolio.Count).Stats(.p, .sc, .memo, 5)), "70,70,70,5", "The same in every scenario")
    do ##class(AdventDesk.Portfolio.Count).Frontier(.p, .sc, .memo, .front, .method, .counted)
    do $$$AssertEquals(method_" "_counted, "exact 7", "All seven sets were counted")
    do $$$AssertEquals(front, 2, "Two sets are worth their money")
    do $$$AssertEquals($listtostring(front(1)), "1,4,30", "T1 for 4.00 saves 30.00")
    do $$$AssertEquals($listtostring(front(2)), "5,16,70", "T1 and the 4 Q for 16.00 save 70.00: the 8 P for the same money would save nothing more")
    do ##class(AdventDesk.Portfolio.Count).Pairs(.p, .sc, .memo, .pairs)
    do $$$AssertEquals(pairs, 3, "Every pair interacts")
    do $$$AssertEquals($listtostring(pairs(1)), "1,2,30,30,30", "T1 and the 8 P bring the same part: 30 together, not 60")
    do $$$AssertEquals($listtostring(pairs(2)), "1,3,30,20,70", "T1 and the 4 Q build the baskets only together: 70, not 50")
    // The sets a budget buys when they are built one action at a time
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Greedy(.p, .sc, .memo, 3), 0, "3.00 buy nothing")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Greedy(.p, .sc, .memo, 12), 1, "12.00: T1, the most for its cost")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Greedy(.p, .sc, .memo, 16), 5, "16.00: T1 and the 4 Q")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Greedy(.p, .sc, .memo, 100), 5, "100.00: the same, the 8 P add nothing")
    // Without T1 on the road at all the order of P is the one that pays
    kill p("truck", "T1")
    do ##class(AdventDesk.Portfolio.Count).Scenarios(.p, .sc)
    do ##class(AdventDesk.Portfolio.Count).Candidates(.p, .sc)
    kill memo
    do $$$AssertEquals($listtostring(p("action", 1)), "order:P:1,order,12", "No truck to pay for: the orders")
    do ##class(AdventDesk.Portfolio.Count).Frontier(.p, .sc, .memo, .front, .method, .counted)
    do $$$AssertEquals($listtostring(front(1))_" / "_$listtostring(front(2)), "1,12,30 / 3,24,70", "The 8 P, then both orders")
}

/// Sets built one action at a time: an exchange finds what the first choice missed
Method TestGreedy()
{
    do ..Small(.p)
    // T1 costs 13.00 now: for 24.00 the two orders save 70, T1 with anything else does not fit
    set p("assume", "expediteMinimum") = 13
    do ##class(AdventDesk.Portfolio.Count).Scenarios(.p, .sc)
    do ##class(AdventDesk.Portfolio.Count).Candidates(.p, .sc)
    do $$$AssertEquals($list(p("action", 1), 3), 13, "T1 costs the minimum")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Greedy(.p, .sc, .memo, 24), 6, "24.00: the 8 P first (30 for 12.00), then the 4 Q")
    do $$$AssertEquals(##class(AdventDesk.Portfolio.Count).Greedy(.p, .sc, .memo, 13), 2, "13.00: the 8 P save as much as T1 for less")
    // The same answer as counting every set
    do ##class(AdventDesk.Portfolio.Count).Frontier(.p, .sc, .memo, .front, .method, .counted)
    do $$$AssertEquals($listtostring(front(1))_" / "_$listtostring(front(2)), "2,12,30 / 6,24,70", "As every set counted says")
}

/// The answer for the small problem: the curve, the best point, the choice under a budget
Method TestAnswer()
{
    do ..Small(.p)
    set doc = ##class(AdventDesk.Portfolio.Plan).Build(.p)
    set doc.computedAt = "2026-12-20T00:10:00Z"
    do $$$AssertEquals(doc.points.%Size(), 3, "Nothing, and two sets")
    do $$$AssertEquals(doc.points.%Get(0).cost_" "_doc.points.%Get(0).saved.expected, "0 0", "The curve starts at nothing")
    do $$$AssertEquals(doc.points.%Get(2).actions.%ToJSON(), "[""expedite:T1"",""order:Q:1""]", "The second set")
    do $$$AssertEquals(doc.points.%Get(2).adds.%ToJSON(), "[""order:Q:1""]", "adds the order of Q to the first")
    do $$$AssertEquals(doc.points.%Get(2).net, 54, "70 saved less 16 spent")
    do $$$AssertEquals(doc.best, 2, "It leaves the most after its cost")
    do $$$AssertEquals(doc.baseline.expected_" "_doc.baseline.asked_" "_doc.baseline.lost, "180 250 70", "Before anything is paid for")
    do $$$AssertEquals(doc.degenerate, 0, "Two steps are a curve")
    do $$$AssertEquals(doc.interactions.%Get(0).kind_" "_doc.interactions.%Get(0).difference, "overlap -30", "The largest interaction is an overlap")
    do $$$AssertEquals(doc.interactions.%Get(1).kind_" "_doc.interactions.%Get(1).difference, "together 20", "The next one works only together")
    do $$$AssertEquals(doc.actions.%Get(0).costHow, "50% of the $8.00 its load costs in the purchase orders (the share is an assumption).", "How the expedite is priced")
    do $$$AssertEquals(doc.actions.%Get(2).title, "Rush-order 4 units of Q", "The order by its name")

    set choice = ##class(AdventDesk.API.Portfolio).Choice(doc, "", 0)
    do $$$AssertEquals(choice.recommended.cost_" "_choice.recommended.saved.expected_" "_choice.recommended.actions.%Size(), "16 70 2", "Without a budget: the best point")
    do $$$AssertTrue(choice.%GetTypeOf("budget") = "null", "And the answer says that there was no budget")
    set choice = ##class(AdventDesk.API.Portfolio).Choice(doc, 3, 0)
    do $$$AssertEquals(choice.recommended.cost_" "_choice.recommended.left_" "_choice.recommended.actions.%Size(), "0 3 0", "3.00 buy nothing")
    do $$$AssertEquals(choice.recommended.summary, "With $3.00 there is nothing to pay for: the cheapest set that saves anything costs $4.00.", "And the answer says what would")
    do $$$AssertEquals(choice.next.budget_" "_choice.next.more, "4 1", "One dollar more buys the first set")
    set choice = ##class(AdventDesk.API.Portfolio).Choice(doc, 15.99, 0)
    do $$$AssertEquals(choice.recommended.cost_" "_choice.recommended.left, "4 11.99", "15.99: T1, a cent short of the second set")
    do $$$AssertEquals(choice.notChosen.%Get(0).reason_" "_choice.notChosen.%Get(1).reason, "no-room no-room", "The orders fit alone, not with T1")
    set choice = ##class(AdventDesk.API.Portfolio).Choice(doc, 16, 0)
    do $$$AssertEquals(choice.recommended.cost_" "_choice.recommended.saved.expected_" "_choice.recommended.net, "16 70 54", "16.00: both")
    do $$$AssertEquals(choice.notChosen.%Size()_" "_choice.notChosen.%Get(0).id_" "_choice.notChosen.%Get(0).reason, "1 order:P:1 no-room", "The 8 P fit alone, not on top of the set")
    do $$$AssertTrue(choice.%GetTypeOf("next") = "null", "Nothing more to buy")
    set choice = ##class(AdventDesk.API.Portfolio).Choice(doc, 1000, 0)
    do $$$AssertEquals(choice.recommended.cost_" "_choice.notChosen.%Get(0).reason, "16 adds-nothing", "1,000.00: the same set; the 8 P would add nothing")
    do $$$AssertEquals(choice.%GetTypeOf("warning"), "unassigned", "No warning: the set is the best one")
    set curve = ##class(AdventDesk.API.Portfolio).CurveBody(doc, 1)
    do $$$AssertEquals(curve.points.%Get(1).best_" "_curve.points.%Get(2).best, "0 1", "The curve marks the best point")
    do $$$AssertEquals(curve.points.%Get(2).step, "$12.00 more saves $40 more on average: the step pays for itself.", "And says what a step adds")
    do $$$AssertTrue(curve.stale && (curve.staleNote '= ""), "A stale answer says so")
}

/// The same data and the same seed give the same answer; nothing to save is said plainly
Method TestSameSeedSameAnswer()
{
    do ..Small(.p, 80)
    // Chances and a demand that move, so that the scenarios differ
    set p("truck", "T1") = $listbuild(p("board", "today") + 3, 55, "S1"), p("assume", "demandSpreadPct") = 10
    set p("late", 1) = 2, p("transit", 3) = 1
    merge again = p, other = p
    set first = ##class(AdventDesk.Portfolio.Plan).Build(.p), second = ##class(AdventDesk.Portfolio.Plan).Build(.again)
    do first.%Remove("seconds"), second.%Remove("seconds")
    do $$$AssertEquals(first.%ToJSON(), second.%ToJSON(), "Counted twice, the answer is the same to the letter")
    do $$$AssertTrue(first.baseline.p10 < first.baseline.p90, "The scenarios differ: "_first.baseline.p10_" to "_first.baseline.p90)
    set other("seed") = "another"
    set third = ##class(AdventDesk.Portfolio.Plan).Build(.other)
    do $$$AssertNotEquals(third.baseline.expected, first.baseline.expected, "Another seed, other scenarios: "_third.baseline.expected_" and "_first.baseline.expected)
    do $$$AssertNotEquals(third.signature, first.signature, "And the answer is marked as another")
    // Enough of everything on the shelf: nothing to save
    do ..Small(.p)
    set p("board", "part", "P", "onShelf") = 400, p("board", "part", "Q", "onShelf") = 100
    set none = ##class(AdventDesk.Portfolio.Plan).Build(.p)
    do $$$AssertEquals(none.actions.%Size()_" "_none.points.%Size()_" "_none.method.name, "0 1 none", "Nothing to pay for")
    do $$$AssertEquals(none.degenerate, 1, "The curve is said to be none")
    do $$$AssertEquals(none.degenerateNote, "In no scenario is a basket of the plan to Dec 24 left unbuilt, so there is nothing to save.", "In words")
    set choice = ##class(AdventDesk.API.Portfolio).Choice(none, 500, 0)
    do $$$AssertEquals(choice.recommended.cost_" "_choice.recommended.actions.%Size(), "0 0", "Any budget buys nothing")
    // A part that is short and has no price cannot be ordered, and the answer says so
    do ..Small(.p)
    kill p("cost", "Q")
    set unpriced = ##class(AdventDesk.Portfolio.Plan).Build(.p)
    do $$$AssertEquals(unpriced.leftOut.%Get(0).id, "order:Q", "Q is short and has no price")
    do $$$AssertEquals(unpriced.actions.%Size(), 2, "T1 and the order of P stay")
}

/// More actions than can be counted set by set: the answer says how it was found
Method TestManyActions()
{
    do ..Small(.p, 50)
    set t = p("board", "today")
    // Fourteen more trucks with one P each, always late past the horizon
    for n = 1:1:14 {
        set p("truck", "L"_n) = $listbuild(t + 4, 100, "S1"), p("truck", "L"_n, "units", "P") = 1
    }
    set doc = ##class(AdventDesk.Portfolio.Plan).Build(.p)
    do $$$AssertTrue(doc.actions.%Size() > ##class(AdventDesk.Portfolio.Count).#MAXEXACT, doc.actions.%Size()_" actions")
    do $$$AssertEquals(doc.method.name, "greedy", "Too many to count every set")
    do $$$AssertTrue(doc.method.note [ "Nothing proves that no better set exists", "And the answer says so")
    set before = doc.points.%Get(0), iterator = doc.points.%GetIterator(), ordered = 1
    while iterator.%GetNext(.i, .point) {
        continue:i=0
        if (point.cost <= before.cost) || (point.saved.expected <= before.saved.expected) set ordered = 0
        set before = point
    }
    do $$$AssertTrue(ordered, "Every point costs more and saves more than the one before")
    do $$$AssertEquals(before.saved.expected, 70, "The last point saves all there is to save")
}

/// The portfolio of the data: kept for the day, read without counting, and consistent
Method TestOnData()
{
    do $$$AssertStatusOK(##class(AdventDesk.Portfolio.Plan).Run(.doc), "The portfolio of the day is counted")
    do $$$AssertEquals(doc.today, ##class(AdventDesk.Config).Today(), "For the application date")
    do $$$AssertEquals(doc.scenarios.count_" "_doc.scenarios.seed, "300 advent-desk", "300 scenarios from the usual seed")
    do $$$AssertTrue(doc.baseline.expected <= doc.baseline.asked, "No more is built than is asked for")
    do $$$AssertTrue((doc.baseline.p10 <= doc.baseline.expected) && (doc.baseline.expected <= doc.baseline.p90), "The average lies between the tenth and the ninetieth scenario")
    set before = doc.points.%Get(0), iterator = doc.points.%GetIterator(), ordered = 1, known = 1
    do $$$AssertEquals(before.cost_" "_before.saved.expected, "0 0", "The curve starts at nothing")
    while iterator.%GetNext(.i, .point) {
        continue:i=0
        if (point.cost <= before.cost) || (point.saved.expected <= before.saved.expected) set ordered = 0
        if (point.saved.p10 > point.saved.expected) || (point.saved.expected > point.saved.p90) set ordered = 0
        set ids = point.actions.%GetIterator()
        while ids.%GetNext(.n, .id) {
            set found = 0, actions = doc.actions.%GetIterator()
            while actions.%GetNext(.k, .action) {
                if action.id = id set found = 1
            }
            if 'found set known = 0
        }
        set before = point
    }
    do $$$AssertTrue(ordered, "Every point costs more and saves more than the one before, between its tenth and ninetieth scenario")
    do $$$AssertTrue(known, "Every point is made of the actions of the answer")
    do $$$AssertTrue(before.saved.expected <= (doc.baseline.lost + 0.01), "No set saves more than is lost: "_before.saved.expected_" of "_doc.baseline.lost)
    do $$$AssertEquals(doc.degenerate, (doc.points.%Size() < 3), "A curve of fewer than two steps is called degenerate")
    do $$$AssertTrue(doc.assumptions.%Size() >= 6, "The assumptions are named")
    // What is kept is what was counted, and it is read without counting again
    set started = $zhorolog
    do $$$AssertStatusOK(##class(AdventDesk.Portfolio.Plan).Kept(.kept, .stale), "The portfolio of the day is kept")
    do $$$AssertEquals(kept.computedAt, doc.computedAt, "The kept answer, not a new one")
    do $$$AssertEquals(stale, 0, "Nothing has changed since")
    do $$$AssertEquals(kept.signature, doc.signature, "The same data")
    do $$$AssertTrue(($zhorolog - started) < 3, "Read in "_($zhorolog - started)_" s")
    do $$$AssertStatusOK(##class(AdventDesk.Portfolio.Plan).Run(.again), "Counted again")
    do doc.%Remove("seconds"), doc.%Remove("computedAt"), again.%Remove("seconds"), again.%Remove("computedAt")
    do $$$AssertEquals(again.%ToJSON(), doc.%ToJSON(), "The same data and the same seed: the same answer to the letter")
    // Another number of scenarios is another answer, counted at the next question
    set %AdventDeskAlertSetting("portfolioScenarios") = 50
    do $$$AssertStatusOK(##class(AdventDesk.Portfolio.Plan).Kept(.fewer, .stale), "Other settings")
    do $$$AssertEquals(fewer.scenarios.count, 50, "are counted anew")
    kill %AdventDeskAlertSetting("portfolioScenarios")
    do $$$AssertStatusOK(##class(AdventDesk.Portfolio.Plan).Kept(.usual, .stale), "The usual settings")
    do $$$AssertEquals(usual.scenarios.count, 300, "again")
}

}
