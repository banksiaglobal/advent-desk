/// "Who keeps their word": what the promises of a supplier and its answers to the
/// questions of the desk add up to. Counted from AdventDesk.Data.Promise (kept
/// and broken as the daily check decided them) and AdventDesk.Data.Request, on
/// the day asked; nothing is stored.
Class AdventDesk.Supplier.Word
{

/// From this share of kept promises a supplier keeps its word, percent
Parameter KEEPS = 80;

/// Below this share it does not
Parameter BREAKS = 50;

/// The SupplierWord of the contract for one supplier
ClassMethod Of(supplierId As %String, name As %String, todayH As %Integer) As %DynamicObject
{
    set (open, kept, broken, shifts, shiftDays, lates, lateDays, own) = 0
    do ##class(AdventDesk.Data.Promise).Rows(supplierId, .rows)
    for n = 1:1:+$get(rows) {
        do ##class(AdventDesk.Core.Promises).State(rows(n), todayH, .state)
        if state("status") = "open" { set open = open + 1 } elseif state("status") = "kept" { set kept = kept + 1 } else { set broken = broken + 1 }
        // How far the promised day is from the committed one
        set committedH = ##class(AdventDesk.Core.Dates).ToH($list(rows(n), 5))
        if committedH '= "" set shifts = shifts + 1, shiftDays = shiftDays + (state("promisedH") - committedH)
        if (state("status") = "broken") && (state("days") '= "") set lates = lates + 1, lateDays = lateDays + state("days")
        if $listget(rows(n), 15) = "supplier" set own = own + 1
    }
    set (asked, answered, silent, waiting, late, seconds, timed) = 0
    do ##class(AdventDesk.Data.Request).Rows(supplierId, 2000, .ids)
    for n = 1:1:+$get(ids) {
        set request = ##class(AdventDesk.Data.Request).%OpenId(ids(n))
        continue:'$isobject(request)||(request.status="failed")||(request.via="desk")
        set asked = asked + 1
        if request.status = "waiting" {
            set waiting = waiting + 1
        } elseif (request.answer '= "") && 'request.late {
            set answered = answered + 1
            if request.answeredAt '= "" set timed = timed + 1, seconds = seconds + $system.SQL.DATEDIFF("s", request.askedAt, request.answeredAt)
        } elseif request.reason = "silent" {
            set silent = silent + 1
            if request.late set late = late + 1
        }
    }
    set decided = kept + broken

    set word = {"supplierId": (supplierId), "supplierName": (name)}
    set word.promises = {}
    do word.promises.%Set("made", decided + open, "number")
    do word.promises.%Set("kept", kept, "number")
    do word.promises.%Set("broken", broken, "number")
    do word.promises.%Set("open", open, "number")
    do word.promises.%Set("bySupplier", own, "number")
    do word.%Set("keptPct", $select(decided = 0: "", 1: +$fnumber(kept / decided * 100, "", 0)), $select(decided = 0: "null", 1: "number"))
    do word.%Set("averageShiftDays", $select(shifts = 0: "", 1: +$fnumber(shiftDays / shifts, "", 1)), $select(shifts = 0: "null", 1: "number"))
    do word.%Set("averageDaysLate", $select(lates = 0: "", 1: +$fnumber(lateDays / lates, "", 1)), $select(lates = 0: "null", 1: "number"))
    set word.requests = {}
    do word.requests.%Set("asked", asked, "number")
    do word.requests.%Set("answered", answered, "number")
    do word.requests.%Set("silent", silent, "number")
    do word.requests.%Set("answeredLate", late, "number")
    do word.requests.%Set("waiting", waiting, "number")
    do word.%Set("averageAnswerMinutes", $select(timed = 0: "", 1: +$fnumber(seconds / timed / 60, "", 1)), $select(timed = 0: "null", 1: "number"))
    set word.grade = ..Grade(kept, broken)
    set word.verdict = ..Verdict(kept, broken, open, answered, silent, $select(shifts = 0: "", 1: +$fnumber(shiftDays / shifts, "", 1)))
    quit word
}

/// keeps-word, mixed, breaks-word, or no-record while no promise is decided
ClassMethod Grade(kept As %Integer, broken As %Integer) As %String
{
    set decided = kept + broken
    if decided = 0 quit "no-record"
    set pct = kept / decided * 100
    quit $select(pct >= ..#KEEPS: "keeps-word", pct >= ..#BREAKS: "mixed", 1: "breaks-word")
}

/// "Kept 3 of 4 promises. Names a day 1.5 days after the committed one on
/// average. Answered 4 of 5 questions of the desk, silent once."
ClassMethod Verdict(kept As %Integer, broken As %Integer, open As %Integer, answered As %Integer, silent As %Integer, shift As %String) As %String
{
    set decided = kept + broken, asked = answered + silent
    if (decided = 0) && (open = 0) && (asked = 0) quit "No record yet: nothing promised, nothing asked."
    set text = $select(decided = 0: $select(open = 0: "No promise yet.", 1: open_" promise"_$select(open = 1: " is", 1: "s are")_" open, none checked yet."), 1: "Kept "_kept_" of "_decided_" promise"_$select(decided = 1: "", 1: "s")_".")
    if (shift '= "") && (shift '= 0) set text = text_" Names a day "_$zabs(shift)_" day"_$select($zabs(shift) = 1: "", 1: "s")_$select(shift > 0: " after", 1: " before")_" the committed one on average."
    if asked > 0 set text = text_" Answered "_answered_" of "_asked_" question"_$select(asked = 1: "", 1: "s")_" of the desk"_$select(silent = 0: ".", silent = 1: ", silent once.", 1: ", silent "_silent_" times.")
    quit text
}

/// The SupplierWordList of the contract: every supplier, the one that keeps its
/// word best first, those without a record last
ClassMethod ListBody() As %DynamicObject
{
    set todayH = ##class(AdventDesk.Config).TodayH()
    set body = {"today": (##class(AdventDesk.Core.Dates).ToISO(todayH))}
    set body.note = "A promise is kept when the truck is here by the promised day, as the daily check decided. averageShiftDays is how far the promised day is from the committed one. A question counts as silent when no answer came within the wait of the desk."
    set body.suppliers = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, name FROM SC_Data.Supplier ORDER BY uid")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set word = ..Of(rs.%Get("uid"), $select(rs.%Get("name") = "": rs.%Get("uid"), 1: rs.%Get("name")), todayH)
        set decided = word.promises.kept + word.promises.broken
        // Without a decided promise: whoever has said or been asked anything before those with nothing
        set sorted($select(decided = 0: 1, 1: 0), -$select(decided = 0: word.promises.open + word.requests.answered, 1: word.keptPct), -decided, word.requests.silent, word.supplierId) = word
    }
    set (a, b, c, d, e) = ""
    for {
        set a = $order(sorted(a))
        quit:a=""
        for {
            set b = $order(sorted(a, b))
            quit:b=""
            for {
                set c = $order(sorted(a, b, c))
                quit:c=""
                for {
                    set d = $order(sorted(a, b, c, d))
                    quit:d=""
                    for {
                        set e = $order(sorted(a, b, c, d, e), 1, word)
                        quit:e=""
                        do body.suppliers.%Push(word)
                    }
                }
            }
        }
    }
    quit body
}

}
