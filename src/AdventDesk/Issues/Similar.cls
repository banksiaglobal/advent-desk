/// Similar past cases for an issue: what went wrong before that looks like it, and
/// what was done about it. For GET /issues/{id}/similar.
///
/// The past cases are in AdventDesk_Data.PastCase, each with a vector of its text
/// in a VECTOR column. They come from two places:
///   casebook   own-dataset/past-cases.csv, the cases of earlier seasons, loaded by
///              the installation
///   issue      the SCO issues a person closed with a note of what was done. The
///              table is brought up to date with SC_Data.Issue on every question,
///              so an issue closed in SCO Workbench is found too. An issue the
///              desk closed itself is no case, whoever logged it: its note says
///              that the truck arrived or that an analysis is over, and there is
///              nothing in it to do again.
/// The vector of the issue is made the same way, and IRIS Vector Search ranks the
/// cases by VECTOR_COSINE.
///
/// The vectors are not made by a language model: the SCO image has none, and the
/// answer must not depend on a service outside. A text becomes a bag of word stems,
/// every stem is hashed into one of 256 places with a sign (the hashing trick), the
/// kind of the issue is one more feature, and the vector is scaled to length 1. Two
/// texts are similar when they share words: "Dark Chocolate Santas: lot expired"
/// finds the expired Santas of last year, not a text that says the same in other
/// words.
Class AdventDesk.Issues.Similar
{

/// Changes with the way a vector is made, so the cases made from issues are made again
Parameter VERSION = 1;

/// The most cases an answer has
Parameter CASES = 3;

/// A case less similar than this, in percent, is not shown
Parameter FLOORPCT = 30;

/// The weight of the kind of the issue (supplier, expiry, humidity, basket) in the
/// vector, next to 1 for a word
Parameter KINDWEIGHT = 1.5;

/// Words that say nothing about what happened
Parameter STOPWORDS = ",the,and,for,with,from,that,this,was,were,are,has,had,have,been,not,but,until,since,then,than,when,which,who,what,where,how,their,they,them,our,its,into,onto,off,out,per,all,any,every,each,one,two,three,four,both,more,most,less,still,also,too,same,own,only,just,there,after,before,over,about,while,will,would,can,could,did,does,day,days,week,weeks,today,jan,feb,mar,apr,may,jun,jul,aug,sep,sept,oct,nov,dec,january,february,march,april,june,july,august,september,october,november,december,monday,tuesday,wednesday,thursday,friday,saturday,sunday,";

/// Words that mean the same for the desk: word:stem
Parameter SYNONYMS = ",missed:late,overdue:late,delayed:late,damp:humid,fog:humid,foggy:humid,wet:humid,moist:humid,shipment:deliv,shortbread:shbread,";

/// The stems of a text: words(stem) = "". Lower case, letters only, words of three
/// letters and more, no stop words, no plural s, the first five letters.
ClassMethod Words(text As %String, Output words)
{
    kill words
    set text = $zconvert($translate(text, "'’"), "L"), clean = ""
    for i = 1:1:$length(text) {
        set ch = $extract(text, i)
        set clean = clean_$select(ch?1A: ch, 1: " ")
    }
    for i = 1:1:$length(clean, " ") {
        set word = $piece(clean, " ", i)
        continue:$length(word)<3
        continue:(..#STOPWORDS[(","_word_","))
        if ($length(word) > 3) && ($extract(word, *) = "s") && ($extract(word, *-1) '= "s") set word = $extract(word, 1, *-1)
        set synonym = $piece($piece(..#SYNONYMS, ","_word_":", 2), ",", 1)
        set words($select(synonym '= "": synonym, 1: $extract(word, 1, 5))) = ""
    }
}

/// The vector of an issue or a case as the list of numbers TO_VECTOR takes, ""
/// when the text has no words to go by
ClassMethod Vector(kind As %String, text As %String) As %String
{
    do ..Words(text, .words)
    if '$data(words) quit ""
    set dimensions = ##class(AdventDesk.Data.PastCase).#DIMENSIONS
    set stem = ""
    for {
        set stem = $order(words(stem))
        quit:stem=""
        do ..Add(.vector, "w:"_stem, 1, dimensions)
    }
    // "manual" says who logged the issue, not what it is about
    if (kind '= "") && (kind '= "manual") do ..Add(.vector, "kind:"_kind, ..#KINDWEIGHT, dimensions)
    set (length, place) = ""
    for {
        set place = $order(vector(place), 1, value)
        quit:place=""
        set length = length + (value * value)
    }
    if 'length quit ""
    set length = $zsqr(length), list = ""
    for place = 0:1:(dimensions - 1) {
        set value = $get(vector(place)) / length
        set list = list_$select(place: ",", 1: "")_$select(value = 0: 0, 1: $fnumber(value, "", 6))
    }
    quit list
}

/// One feature of a vector: its hash says where it goes and with which sign
ClassMethod Add(ByRef vector, feature As %String, weight As %Numeric, dimensions As %Integer) [ Private ]
{
    set hash = $zcrc($zconvert(feature, "O", "UTF8"), 7)
    set place = hash # dimensions
    set vector(place) = $get(vector(place)) + $select((hash \ dimensions) # 2: weight, 1: -weight)
}

/// The past cases most similar to an issue, most similar first, in the shape of
/// the contract. Returns 0 when SCO has no such issue.
ClassMethod For(uid As %String, Output cases As %DynamicArray) As %Boolean
{
    set cases = []
    set issue = ##class(AdventDesk.API.Issues).IssueBody(uid)
    if '$isobject(issue) quit 0
    // Without the latest closed issues the casebook still answers
    try { do ..Sync() } catch ex { }
    set vector = ..Vector(issue.source, issue.title)
    if vector = "" quit 1
    $$$ThrowOnError(##class(AdventDesk.Data.PastCase).Nearest(vector, issue.id, ..#CASES, .found))
    for n = 1:1:+$order(found(""), -1) {
        set $listbuild(caseId, source, kind, happenedIn, what, fix, cosine) = found(n)
        set pct = $fnumber(cosine * 100, "", 0) + 0
        quit:pct<..#FLOORPCT
        set case = {"when": (happenedIn), "what": (what), "fix": (fix)}
        do case.%Set("similarityPct", $select(pct > 100: 100, 1: pct), "number")
        set case.source = source
        if source = "issue" { do case.%Set("issueId", caseId) } else { do case.%Set("issueId", "", "null") }
        do cases.%Push(case)
    }
    quit 1
}

/// Brings the cases made from SCO issues up to date: every issue a person closed
/// with a note of what was done is a case, and nothing else is. An issue SCO closed
/// by itself, because its record stopped matching, has no note and teaches nothing.
/// Neither does an issue the desk closed itself (AdventDesk.Issues.Sco.ClosedByDesk):
/// the night shift closes the issue of a truck that arrived, and there would be
/// three such notes in front of every case of the casebook for the next truck.
ClassMethod Sync(Output stored As %Integer)
{
    set stored = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, resolutionNote, resolutionUser, closeTime, lastUpdatedTime FROM SC_Data.Issue WHERE status = 'closed' AND resolutionType = 'manual' AND resolutionNote IS NOT NULL")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set uid = rs.%Get("uid"), note = $zstrip(rs.%Get("resolutionNote"), "<>W")
        continue:(uid="")||(note="")
        // Not seen: a case made of such an issue earlier is taken out below
        continue:##class(AdventDesk.Issues.Sco).ClosedByDesk(rs.%Get("resolutionUser"), note)
        set seen(uid) = ""
        set stamp = ..#VERSION_"|"_rs.%Get("lastUpdatedTime")
        continue:(##class(AdventDesk.Data.PastCase).Stamp(uid)=stamp)
        set issue = ##class(AdventDesk.API.Issues).IssueBody(uid)
        continue:'$isobject(issue)
        set vector = ..Vector(issue.source, issue.title)
        continue:vector=""
        set closed = $select(rs.%Get("closeTime") '= "": rs.%Get("closeTime"), 1: rs.%Get("lastUpdatedTime"))
        $$$ThrowOnError(##class(AdventDesk.Data.PastCase).Store(uid, "issue", issue.source, $extract(closed, 1, 7), issue.title, note, stamp, vector))
        set stored = stored + 1
    }
    // An issue that was deleted or opened again is not a past case any more, and
    // neither is one the desk closed itself
    do ##class(AdventDesk.Data.PastCase).Ids("issue", .ids)
    set uid = ""
    for {
        set uid = $order(ids(uid))
        quit:uid=""
        if '$data(seen(uid)) do ##class(AdventDesk.Data.PastCase).Remove(uid)
    }
}

/// Loads the casebook of the own dataset. Header: CaseId,When,Kind,What,Fix
/// A case that is there already is replaced, and a case the file no longer has is
/// taken out: the table follows the file.
ClassMethod LoadCasebook(file As %String, Output loaded As %Integer) As %Status
{
    set loaded = 0
    set sc = $$$OK
    try {
        $$$ThrowOnError(##class(AdventDesk.Setup.OwnDataset).OpenCsv(file, .stream, .col))
        for name = "caseid", "when", "kind", "what", "fix" {
            if '$data(col(name)) $$$ThrowStatus($$$ERROR($$$GeneralError, file_" has no '"_name_"' column"))
        }
        while 'stream.AtEnd {
            set line = $zstrip(stream.ReadLine(), "*C")
            continue:line=""
            set row = ##class(AdventDesk.Setup.Dataset).SplitCsvLine(line)
            set caseId = ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "caseid")
            set kind = $zconvert(##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "kind"), "L")
            set what = ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "what")
            continue:(caseId="")||(what="")
            set vector = ..Vector(kind, what)
            if vector = "" $$$ThrowStatus($$$ERROR($$$GeneralError, "Past case "_caseId_" has no words to search by"))
            $$$ThrowOnError(##class(AdventDesk.Data.PastCase).Store(caseId, "casebook", kind, ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "when"), what, ##class(AdventDesk.Setup.OwnDataset).Cell(row, .col, "fix"), ..#VERSION_"|casebook", vector))
            set seen(caseId) = "", loaded = loaded + 1
        }
        do ##class(AdventDesk.Data.PastCase).Ids("casebook", .ids)
        set caseId = ""
        for {
            set caseId = $order(ids(caseId))
            quit:caseId=""
            if '$data(seen(caseId)) do ##class(AdventDesk.Data.PastCase).Remove(caseId)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

}
