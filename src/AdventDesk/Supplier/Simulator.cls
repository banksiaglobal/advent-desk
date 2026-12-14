/// Simulated suppliers, an item of the SCO production. THIS IS A SIMULATOR: no
/// supplier is behind its answers. It is off unless ADVENT_DESK_SUPPLIER_SIMULATOR
/// is set, and it exists so that the way of a question can be seen end to end
/// where no supplier can be written to, the online demo above all.
///
/// Every few seconds it looks at the questions that wait, and answers each one
/// as the supplier would: through the same door of the production as a real
/// answer (AdventDesk.Supplier.Door), marked "simulator". What it answers
/// and after how many seconds follows from the seed, the truck and the day of the
/// question alone: the same question gets the same answer on every machine. A
/// question whose link somebody holds to answer himself is left alone.
Class AdventDesk.Supplier.Simulator Extends AdventDesk.Supplier.Door
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// The seed unless ADVENT_DESK_SUPPLIER_SIMULATOR_SEED names another
Parameter SEED = "advent";

/// Of 100 questions: so many are answered "on time", with a day by the horizon,
/// with a day after it, "don't know" and "not coming"; the rest get no answer
Parameter ONTIME = 30;

Parameter NEWDATE = 35;

Parameter TOOLATE = 10;

Parameter DONTKNOW = 7;

Parameter NOTCOMING = 3;

/// An answer comes after 5 to 34 seconds
Parameter MINSECONDS = 5;

Parameter SPREAD = 30;

ClassMethod Seed() As %String [ CodeMode = expression ]
{
##class(AdventDesk.Supplier.Desk).Setting("ADVENT_DESK_SUPPLIER_SIMULATOR_SEED", "supplierSimulatorSeed", ..#SEED)
}

/// A number from 0 to of - 1 that follows from the seed, the truck, the day of
/// the question and what the number is for
ClassMethod Draw(seed As %String, shipmentId As %String, askedOn As %String, what As %String, of As %Integer) As %Integer [ CodeMode = expression ]
{
$zcrc(seed_"|"_shipmentId_"|"_askedOn_"|"_what, 7) # of
}

/// What the simulated supplier says about a truck: answer is one of the answers
/// the truck can be given or "" for silence, date the day it names, after the
/// seconds returned. answers are those of the card of the question
/// ($list), todayH the day of the question, horizonH the horizon of the plan.
ClassMethod Says(seed As %String, shipmentId As %String, askedOn As %String, answers As %List, committedH As %String, todayH As %Integer, horizonH As %Integer, Output answer As %String, Output date As %String) As %Integer
{
    set answer = "", date = ""
    set draw = ..Draw(seed, shipmentId, askedOn, "answer", 100)
    set from = $select((committedH '= "") && (committedH > todayH): committedH, 1: todayH)
    if draw < ..#ONTIME {
        // A truck past its date cannot be on time: it names tomorrow
        if $listfind(answers, "on-time") { set answer = "on-time" } else { set answer = "new-date", date = todayH + 1 }
    } elseif draw < (..#ONTIME + ..#NEWDATE) {
        set answer = "new-date", date = from + 1 + ..Draw(seed, shipmentId, askedOn, "days", 3)
        if date > horizonH set date = $select(horizonH >= todayH: horizonH, 1: todayH)
    } elseif draw < (..#ONTIME + ..#NEWDATE + ..#TOOLATE) {
        set answer = "new-date", date = $select(horizonH > from: horizonH, 1: from) + 1 + ..Draw(seed, shipmentId, askedOn, "days", 3)
    } elseif draw < (..#ONTIME + ..#NEWDATE + ..#TOOLATE + ..#DONTKNOW) {
        set answer = "dont-know"
    } elseif draw < (..#ONTIME + ..#NEWDATE + ..#TOOLATE + ..#DONTKNOW + ..#NOTCOMING) {
        set answer = "not-coming"
    }
    if date '= "" set date = ##class(AdventDesk.Core.Dates).ToISO(date)
    quit ..#MINSECONDS + ..Draw(seed, shipmentId, askedOn, "seconds", ..#SPREAD)
}

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    if '##class(AdventDesk.Supplier.Desk).Simulated() quit $$$OK
    set seed = ..Seed(), now = ##class(AdventDesk.Supplier.Desk).Now()
    do ##class(AdventDesk.Data.Request).Waiting(.ids)
    for n = 1:1:+$get(ids) {
        set request = ##class(AdventDesk.Data.Request).%OpenId(ids(n))
        continue:'$isobject(request)||request.held||(request.answer'="")||(request.deferToken="")
        set card = {}.%FromJSON(request.card), answers = "", iterator = card.answers.%GetIterator()
        while iterator.%GetNext(.index, .each) {
            set answers = answers_$listbuild(each)
        }
        set todayH = ##class(AdventDesk.Core.Dates).ToH(request.askedOn)
        set after = ..Says(seed, request.shipmentId, request.askedOn, answers, ##class(AdventDesk.Core.Dates).ToH(card.committedDeliveryDate), todayH, ##class(AdventDesk.Core.Baskets).Horizon(todayH), .answer, .date)
        // Silence is an answer too: the timer of the process deals with it
        continue:answer=""
        continue:$system.SQL.DATEDIFF("s", request.askedAt, now)<after
        set reply = ##class(AdventDesk.Supplier.ReplyRequest).%New()
        set reply.Token = request.token, reply.Answer = answer, reply.Date = date, reply.Via = "simulator", reply.Note = "Simulated answer: no supplier wrote this."
        do ..Hand(reply, .result)
        if $isobject(result) && (result.Code '= "ok") $$$LOGWARNING("Simulated answer to question "_ids(n)_": "_result.Message)
    }
    quit $$$OK
}

}
