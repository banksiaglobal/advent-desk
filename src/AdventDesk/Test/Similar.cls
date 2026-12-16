/// Tests of the similar past cases: the words and the vector of a text, the search
/// by IRIS Vector Search, the casebook of the own dataset, and the issues a person
/// closed that become cases, unlike those the desk closed itself.
/// A case or an issue a test adds is taken out again.
Class AdventDesk.Test.Similar Extends %UnitTest.TestCase
{

/// The number the next ISS coupon is counted from, as it was before the tests
Property IssueNumber As %Integer;

Method OnBeforeAllTests() As %Status
{
    set ..IssueNumber = $get(^AdventDesk.Config("issueNumber"))
    quit $$$OK
}

Method OnAfterAllTests() As %Status
{
    if ..IssueNumber = "" { kill ^AdventDesk.Config("issueNumber") } else { set ^AdventDesk.Config("issueNumber") = ..IssueNumber }
    quit $$$OK
}

Method TestWords()
{
    do $$$AssertEquals(..Stems("Dark Chocolate Santas: lot expired Dec 9, 350 units still on the shelf"), "choco dark expir lot santa shelf unit", "stems: no numbers, no month, no stop words, no plural")
    do $$$AssertEquals(..Stems("Milk Chocolate Truffles (12 ct)"), "choco milk truff", "the pack size says nothing")
    do $$$AssertEquals(..Stems("Golden Oven Bakery missed 6 of 9 deliveries in a week"), "baker deliv golde late oven", "missed is late")
    do $$$AssertEquals(..Stems("Three damp days, fog on Monday"), "humid", "damp and fog are humid")
    do $$$AssertEquals(..Stems("Shortbread Tin is short"), "shbread short tin", "shortbread is not short")
    do $$$AssertEquals(..Stems("The customers' glass"), "custo glass", "an apostrophe is no letter, and glass is no plural")
    do $$$AssertEquals(..Stems("12 – 34, of 5!"), "", "a text without words")
    do $$$AssertEquals(..Stems(""), "", "and no text")
}

Method TestVector()
{
    set dimensions = ##class(AdventDesk.Data.PastCase).#DIMENSIONS
    set vector = ##class(AdventDesk.Issues.Similar).Vector("expiry", "Caramel Popcorn Tin: lot expired Dec 2, 90 units still on the shelf")
    do $$$AssertEquals($length(vector, ","), dimensions, dimensions_" numbers")
    set length = 0
    for i = 1:1:dimensions {
        set length = length + ($piece(vector, ",", i) ** 2)
    }
    do $$$AssertTrue($zabs(length - 1) < 0.001, "of length 1: "_length)
    do $$$AssertEquals(##class(AdventDesk.Issues.Similar).Vector("expiry", "Caramel Popcorn Tin: lot expired Nov 14, 1,725 units still on the shelf"), vector, "another date and count, the same vector")
    do $$$AssertNotEquals(##class(AdventDesk.Issues.Similar).Vector("basket", "Caramel Popcorn Tin: lot expired Dec 2, 90 units still on the shelf"), vector, "another kind, another vector")
    do $$$AssertEquals(##class(AdventDesk.Issues.Similar).Vector("manual", "Dock door 3 sticks"), ##class(AdventDesk.Issues.Similar).Vector("", "Dock door 3 sticks"), "manual is no kind of trouble")
    do $$$AssertEquals(##class(AdventDesk.Issues.Similar).Vector("expiry", "12 – 34"), "", "no words, no vector")
    do $$$AssertTrue(##class(AdventDesk.Issues.Similar).Vector("manual", "Погрузчик не заводится") '= "", "a text in another alphabet has a vector too")
}

/// Vector Search over cases of the test's own
Method TestSearch()
{
    set before = ##class(AdventDesk.Data.PastCase).Count()
    try {
        do $$$AssertStatusOK(..Store("UNIT-TEST-1", "Unit test: conveyor belt squeaks and rattles", "Oiled it."), "a case")
        do $$$AssertStatusOK(..Store("UNIT-TEST-2", "Unit test: conveyor motor overheats", "Cleaned the fan."), "a case that shares some words")
        do $$$AssertStatusOK(..Store("UNIT-TEST-3", "Zebra printer jams", "Changed the ribbon."), "a case that shares none")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count(), before + 3, "three cases more")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("test"), 3, "three of the test")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Stamp("UNIT-TEST-1"), "unit test", "with what they were made from")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Stamp("UNIT-TEST-0"), "", "no case, no stamp")

        set vector = ##class(AdventDesk.Issues.Similar).Vector("manual", "Unit test: conveyor belt squeaks and rattles")
        do $$$AssertStatusOK(##class(AdventDesk.Data.PastCase).Nearest(vector, "", 2, .found), "the two nearest cases")
        do $$$AssertEquals($listget($get(found(1)))_" "_$listget($get(found(2)))_" "_$data(found(3)), "UNIT-TEST-1 UNIT-TEST-2 0", "the same text first, the related one next, and no more than asked for")
        do $$$AssertTrue($zabs($listget(found(1), 7) - 1) < 0.001, "the same text has cosine 1: "_$listget(found(1), 7))
        set cosine = $listget(found(2), 7)
        do $$$AssertTrue((cosine > 0.4) && (cosine < 0.9), "three of five words shared: "_cosine)
        do $$$AssertEquals($list(found(1), 2, 6), $listbuild("test", "manual", "2026-11", "Unit test: conveyor belt squeaks and rattles", "Oiled it."), "a case comes with all it has")
        do $$$AssertStatusOK(##class(AdventDesk.Data.PastCase).Nearest(vector, "UNIT-TEST-1", 1, .found), "the nearest but one")
        do $$$AssertEquals($listget($get(found(1))), "UNIT-TEST-2", "a case can be left out")

        do $$$AssertStatusOK(..Store("UNIT-TEST-2", "Zebra printer has no ribbon", "Ordered ribbons."), "a case stored again")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("test"), 3, "is replaced")
        do $$$AssertStatusOK(##class(AdventDesk.Data.PastCase).Nearest(##class(AdventDesk.Issues.Similar).Vector("manual", "Zebra printer ribbon"), "", 1, .found), "and found")
        do $$$AssertEquals($listget($get(found(1)))_" "_$listget($get(found(1)), 6), "UNIT-TEST-2 Ordered ribbons.", "by its new text")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for n = 1:1:3 {
        do ##class(AdventDesk.Data.PastCase).Remove("UNIT-TEST-"_n)
    }
    do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count(), before, "the cases of the test are gone")
}

/// The casebook of the own dataset as the installation loaded it
Method TestCasebook()
{
    set dir = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    if dir = "" {
        do $$$AssertSkipped("no own dataset on this server")
        quit
    }
    set file = dir_"past-cases.csv"
    do $$$AssertStatusOK(##class(AdventDesk.Setup.OwnDataset).OpenCsv(file, .stream, .col), "the casebook is there")
    set lines = 0
    while 'stream.AtEnd {
        if $zstrip(stream.ReadLine(), "*C") '= "" set lines = lines + 1
    }
    kill stream
    do $$$AssertTrue(lines >= 20, lines_" cases in the file")
    do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("casebook"), lines, "every one of them is in the table")
    set others = ##class(AdventDesk.Data.PastCase).Count() - lines
    do $$$AssertStatusOK(##class(AdventDesk.Issues.Similar).LoadCasebook(file, .loaded), "loading it again")
    do $$$AssertEquals(loaded_" "_##class(AdventDesk.Data.PastCase).Count("casebook")_" "_(##class(AdventDesk.Data.PastCase).Count() - lines), lines_" "_lines_" "_others, "replaces every case and adds none")
    do $$$AssertStatusNotOK(##class(AdventDesk.Issues.Similar).LoadCasebook(dir_"no-such-file.csv"), "no file, an error")
    do $$$AssertStatusNotOK(##class(AdventDesk.Issues.Similar).LoadCasebook(dir_"lots.csv"), "a file with other columns too")
    do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("casebook"), lines, "and the cases stay")

    // Every kind of issue has a case that looks like it
    for text = "expiry|Dark Chocolate Santas: lot expired Dec 9, 350 units still on the shelf|Dark Chocolate Santas", "supplier|North Pole Confections: 1 of 20 deliveries on time, Dec 7–11|North Pole Confections", "humidity|Loading dock: 92% humidity forecast for Tuesday, Dec 15|humidity", "basket|Chocolate Deluxe Basket: 240 of 517 short by Dec 24|Chocolate Deluxe Basket", "manual|The forklift battery is flat again|Forklift" {
        set kind = $piece(text, "|", 1)
        do $$$AssertStatusOK(##class(AdventDesk.Data.PastCase).Nearest(##class(AdventDesk.Issues.Similar).Vector(kind, $piece(text, "|", 2)), "", 1, .found), "the nearest case of "_kind)
        set $listbuild(caseId, source, caseKind, happenedIn, what, fix, cosine) = $get(found(1))
        do $$$AssertTrue((source = "casebook") && (caseKind = kind) && (what [ $piece(text, "|", 3)), kind_": "_caseId_", "_what)
        do $$$AssertTrue((happenedIn ? 4N1"-"2N) && (fix '= "") && (cosine >= 0.5), "from "_happenedIn_", with what was done, cosine "_cosine)
    }
}

/// An issue asks for its cases, and an issue closed with a note becomes one
Method TestIssues()
{
    set before = ##class(AdventDesk.Data.PastCase).Count("issue")
    set (first, second, third) = ""
    try {
        do $$$AssertEquals(##class(AdventDesk.Issues.Similar).For("ISS-NO-SUCH", .cases), 0, "no issue, no answer")
        do $$$AssertEquals(cases.%Size(), 0, "and no cases")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: xylophone quokka zeppelin", "manual", 5, "", "", .first), "an issue like nothing before")
        do $$$AssertEquals(##class(AdventDesk.Issues.Similar).For(first, .cases), 1, "has an answer")
        do $$$AssertEquals(cases.%Size(), 0, "without cases")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(first, "Sent the xylophone back."), "closed with what was done")
        do ##class(AdventDesk.Issues.Similar).Sync()
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("issue"), before + 1, "it is a past case now")
        do $$$AssertEquals(##class(AdventDesk.Issues.Similar).For(first, .cases), 1, "asked about itself")
        do $$$AssertEquals(cases.%Size(), 0, "it is not its own past case")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: a quokka in the xylophone again", "manual", 5, "", "", .second), "an issue like the first")
        do $$$AssertEquals(##class(AdventDesk.Issues.Similar).For(second, .cases), 1, "has an answer")
        do $$$AssertEquals(cases.%Size(), 1, "with one case")
        set case = cases.%Get(0)
        do $$$AssertEquals(case.source_"|"_case.issueId_"|"_case.what_"|"_case.fix, "issue|"_first_"|Unit test: xylophone quokka zeppelin|Sent the xylophone back.", "the first issue and what was done about it")
        do $$$AssertTrue(case.when ? 4N1"-"2N, "with the month it was closed: "_case.when)
        do $$$AssertTrue((case.%GetTypeOf("similarityPct") = "number") && (case.similarityPct >= ##class(AdventDesk.Issues.Similar).#FLOORPCT) && (case.similarityPct < 100), "and how similar it is: "_case.similarityPct)

        // An issue SCO closed by itself has no note and is no case
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: quokka zeppelin xylophone", "manual", 5, "", "", .third), "a third issue")
        set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", third)
        set issue.status = issue.#STATUSCLOSED, issue.resolutionType = "noLongerValid"
        do $$$AssertStatusOK(issue.%Save(), "closed as SCO closes an issue whose record stopped matching")
        do ##class(AdventDesk.Issues.Similar).Sync()
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("issue"), before + 1, "is no past case")

        // With a kind: the casebook answers
        if ##class(AdventDesk.Data.PastCase).Count("casebook") {
            set supplier = ..Text("SELECT uid FROM SC_Data.Supplier WHERE name = 'Golden Oven Bakery'")
            if supplier '= "" {
                do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(third), "the third issue is deleted")
                do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Golden Oven Bakery: 2 of 12 deliveries on time", "supplier", 1, "Supplier", supplier, .third), "an issue about a supplier")
                do $$$AssertEquals(##class(AdventDesk.Issues.Similar).For(third, .cases), 1, "has an answer")
                do $$$AssertTrue((cases.%Size() >= 1) && (cases.%Size() <= ##class(AdventDesk.Issues.Similar).#CASES), cases.%Size()_" cases, never more than "_##class(AdventDesk.Issues.Similar).#CASES)
                set case = cases.%Get(0)
                do $$$AssertTrue((case.source = "casebook") && (case.what [ "Golden Oven Bakery") && (case.%GetTypeOf("issueId") = "null"), "the bakery of the casebook first: "_case.what)
                set last = 101, ordered = 1
                set iterator = cases.%GetIterator()
                while iterator.%GetNext(.index, .each) {
                    if (each.similarityPct > last) || (each.similarityPct < ##class(AdventDesk.Issues.Similar).#FLOORPCT) set ordered = 0
                    set last = each.similarityPct
                }
                do $$$AssertTrue(ordered, "the most similar first, none below the floor")
            }
        }
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = first, second, third {
        if each '= "" do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(each), "the test issue "_each_" is deleted")
    }
    do ##class(AdventDesk.Issues.Similar).Sync()
    do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("issue"), before, "and with it the case made from it")
}

/// What the desk closed itself is no past case, with its signature or with the
/// wording of the time before it signed. What a person closed stays one, also when
/// the desk logged it.
Method TestDeskClosings()
{
    set sco = "AdventDesk.Issues.Sco", desk = ##class(AdventDesk.Issues.Sco).#DESK
    for note = "The truck arrived on Dec 15: closed by the night shift of the desk, which logged it.", "The truck arrived: closed by the night shift of the desk, which logged it.", "Withdrawn by sam: logged by the night shift of the desk.", "SCO did not take the scenario analysis.", "The scenario analysis did not work out. SCO did not answer within 10 minutes.", "SCO scenario analysis: 12 baskets, $1,840 at stake by option 2. The warehouse manager has a task to call about this truck already.", "SCO scenario analysis: no basket of the plan to Dec 24 is lost in any of the delays asked about, also when this truck does not arrive.", "Promise kept: arrived on Dec 15, the promised day.", "Promise kept: here by the promised Dec 15.", "Promise broken: arrived on Dec 16, 2 days after the promised Dec 14.", "Promise broken: promised for Dec 14 and not here on Dec 16.", "Every promised truck is here: 1 of 2 promises kept." {
        do $$$AssertTrue($classmethod(sco, "ClosedByDesk", "sam", note), "a note of the desk: "_note)
    }
    for note = "Called the dispatcher: the truck arrived a day later.", "The truck arrived, and maintenance fixed the dock door.", "Withdrawn by the supplier.", "The promise was kept: we moved the order.", "Promise kept: I called them twice.", "Sent the xylophone back.", "" {
        do $$$AssertTrue('$classmethod(sco, "ClosedByDesk", "sam", note), "a note of a person: "_note)
    }
    do $$$AssertTrue($classmethod(sco, "ClosedByDesk", desk, "Sent the xylophone back."), "whatever the note says, the signature of the desk decides")
    do $$$AssertTrue('$classmethod(sco, "ClosedByDesk", "", "Sent the xylophone back."), "and no user at all is not the desk")

    do ##class(AdventDesk.Issues.Similar).Sync()
    set before = ##class(AdventDesk.Data.PastCase).Count("issue")
    set (own, earlier, person, next) = ""
    try {
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: wombat yodels at the marimba, first", "manual", 5, "", "", .own), "an issue")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(own, "The wombat went home.", 1), "the desk closes itself")
        do $$$AssertEquals(..Text("SELECT resolutionType || '|' || resolutionNote || '|' || resolutionUser FROM SC_Data.Issue WHERE uid = ?", own), "manual|The wombat went home.|"_desk, "SCO has the desk as the one who closed it")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: wombat yodels at the marimba, second", "manual", 5, "", "", .earlier), "a second issue")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(earlier, "The truck arrived on Dec 12: closed by the night shift of the desk, which logged it."), "closed as the desk closed before it signed")
        do $$$AssertEquals(..Text("SELECT resolutionUser FROM SC_Data.Issue WHERE uid = ?", earlier), $username, "without the signature of the desk")
        // As it was before the rule: both were past cases then
        for each = own, earlier {
            do $$$AssertStatusOK(##class(AdventDesk.Data.PastCase).Store(each, "issue", "manual", "2026-12", "Unit test: wombat yodels at the marimba", "A note of the desk.", "unit test", ##class(AdventDesk.Issues.Similar).Vector("manual", "Unit test: wombat yodels at the marimba")), "a case made of "_each_" earlier")
        }
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("issue"), before + 2, "two cases of the time before")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: wombat yodels at the marimba, third", "manual", 5, "", "", .person), "a third issue")
        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Close(person, "Gave the wombat a ukulele."), "closed by a person with what was done")

        do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Create("Unit test: wombat yodels at the marimba again", "manual", 5, "", "", .next), "an issue like the three")
        do $$$AssertEquals(##class(AdventDesk.Issues.Similar).For(next, .cases), 1, "asks for its cases")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("issue"), before + 1, "one case is left: the question took the two of the desk out")
        do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Stamp(own)_"|"_##class(AdventDesk.Data.PastCase).Stamp(earlier), "|", "neither closing of the desk is a case")
        set found = ""
        set iterator = cases.%GetIterator()
        while iterator.%GetNext(.index, .case) {
            if case.source = "issue" set found = found_$listbuild(case.issueId_"|"_case.fix)
        }
        do $$$AssertEquals($listtostring(found), person_"|Gave the wombat a ukulele.", "the answer has what the person did, and no note of the desk")
    } catch ex {
        do $$$AssertStatusOK(ex.AsStatus(), "no error on the way")
    }
    for each = own, earlier, person, next {
        if each '= "" do $$$AssertStatusOK(##class(AdventDesk.Issues.Sco).Delete(each), "the test issue "_each_" is deleted")
    }
    do ##class(AdventDesk.Issues.Similar).Sync()
    do $$$AssertEquals(##class(AdventDesk.Data.PastCase).Count("issue"), before, "and no case of the test is left")
}

/// The stems of a text in alphabetical order, with a space between
Method Stems(text As %String) As %String
{
    do ##class(AdventDesk.Issues.Similar).Words(text, .words)
    set list = "", stem = ""
    for {
        set stem = $order(words(stem))
        quit:stem=""
        set list = list_$select(list = "": "", 1: " ")_stem
    }
    quit list
}

/// A case of the test
Method Store(caseId As %String, what As %String, fix As %String) As %Status
{
    quit ##class(AdventDesk.Data.PastCase).Store(caseId, "test", "manual", "2026-11", what, fix, "unit test", ##class(AdventDesk.Issues.Similar).Vector("manual", what))
}

Method Text(sql As %String, args...) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit rs.%GetData(1)
}

}
