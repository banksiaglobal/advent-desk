/// The hands of Advent Desk in SCO Issue Management. Issues are SCO issues
/// (SC_Data.Issue): SCO raises them from the issue KPIs, the SCO APIs create and
/// close them, and the SCO production runs their analysis. This class calls those
/// APIs in process and adds the little SCO leaves out.
Class AdventDesk.Issues.Sco
{

/// The analysis process as an item of the SCO production. The issue KPIs name it
/// as their analysis service (AdventDesk.Analytics.Kpi).
Parameter PROCESS = "Advent Desk issue analysis";

/// The source of an issue logged from one of the screens
Parameter SOURCE = "Advent Desk";

/// The user of the resolution of an issue the desk closed itself: the night shift
/// tidying up, a scenario analysis that is over, promises that are settled
Parameter DESK = "Advent Desk";

/// SCO keeps the description of an issue in 128 characters and its data in 512
Parameter DESCRIPTIONLENGTH = 128;

Parameter DATALENGTH = 512;

/// Has SCO look at the issue KPIs now: one new issue per record that meets the
/// conditions of a KPI, and an open issue closed when its record no longer does.
/// SCO does the same every minute (task SC_MasterTask); this is for the moment
/// right after a change. A KPI whose cube is out of date is left to wait.
/// A record that has two open issues of a KPI is left with one (RemoveDuplicates).
/// report is {"<kpi>": {"new", "existing", "closed", "reopened", "duplicates"}, ...}.
ClassMethod Raise(Output report As %DynamicObject) As %Status
{
    set sc = $$$OK, report = {}
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set api = ##class(SC.Core.API.KPI.IssueApiImpl).%New()
        set kpis = ##class(AdventDesk.Analytics.Kpi).IssueKpis()
        for i = 1:1:$listlength(kpis) {
            set name = $list(kpis, i)
            continue:'##class(AdventDesk.Analytics.Kpi).IsCurrent(name)
            set definition = ##class(AdventDesk.Analytics.Kpi).Definition(name)
            continue:'$isobject(definition)||(+definition.issueKpi'=1)
            set answer = ##class(AdventDesk.Analytics.Kpi).Quietly(api, "UpdateKpiIssues", {"kpi": (name)})
            if '$isobject(answer) || (answer.Status = "Error") {
                set sc = $system.Status.AppendStatus(sc, $$$ERROR($$$GeneralError, "SCO did not update the issues of KPI "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer)))
                continue
            }
            set entry = {}
            do entry.%Set("new", +answer.newIssue, "number")
            do entry.%Set("existing", +answer.existIssue, "number")
            do entry.%Set("closed", +answer.closedIssue, "number")
            set sc = $system.Status.AppendStatus(sc, ..Reopen(definition, .reopened))
            do entry.%Set("reopened", +$get(reopened), "number")
            set sc = $system.Status.AppendStatus(sc, ..RemoveDuplicates(name, .removed))
            do entry.%Set("duplicates", +$get(removed), "number")
            do report.%Set(name, entry)
        }
    } catch ex {
        set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
    }
    quit sc
}

/// SCO raises one issue per record and KPI, once. When the record stops meeting
/// the conditions SCO closes the issue as no longer valid, and when the record
/// meets them again later (the humidity threshold went up and down again, a
/// supplier is back on the naughty list) SCO counts the closed issue as the issue
/// of that record and raises nothing. Such an issue is opened again here and gets
/// a fresh analysis. An issue a person closed stays closed.
ClassMethod Reopen(definition As %DynamicObject, Output reopened As %Integer) As %Status
{
    set sc = $$$OK, reopened = 0
    try {
        // Nothing to look for without an issue SCO closed by itself
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, impactedObjectId FROM SC_Data.Issue WHERE triggerType = 'KPI' AND triggerObjectId = ? AND status = 'closed' AND resolutionType = 'noLongerValid'", definition.name)
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        while rs.%Next() { set closed(rs.%Get("impactedObjectId")) = rs.%Get("uid") }
        quit:'$data(closed)

        $$$ThrowOnError(..Records(definition, .record))
        set id = ""
        for {
            set id = $order(closed(id), 1, uid)
            quit:id=""
            continue:'$data(record(id))
            continue:'..Exists(uid)
            $$$ThrowOnError(..OpenAgain(uid))
            set reopened = reopened + 1
            do ..Analyse(uid)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Opens a closed issue again: SCO has no call for that. Its resolution goes,
/// its history stays. For an issue whose record meets the conditions of its KPI
/// again (Reopen), and for one that an order had answered when the order is
/// taken back (AdventDesk.Orders.Desk).
ClassMethod OpenAgain(uid As %String) As %Status
{
    set sc = $$$OK
    try {
        set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", uid)
        if '$isobject(issue) {
            set sc = $$$ERROR($$$GeneralError, "SCO has no issue "_uid)
            quit
        }
        set issue.status = issue.#STATUSOPEN, issue.resolutionType = "", issue.resolutionUser = "", issue.resolutionNote = "", issue.closeTime = ""
        set sc = issue.%Save()
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// SCO keeps no rule of one issue per KPI and record. When two callers have it
/// look at a KPI in the same moment (the installer and SC_MasterTask, which looks
/// every minute), each raises an issue for every record and SCO keeps both. Here
/// the issues a KPI raised that are not closed are looked through, and a record
/// that has more than one is left with one: the others are deleted.
/// Kept is the issue a row of the desk points to (an order, a promise, a scenario
/// analysis, an action of the night shift) or that waits in a workflow of SCO;
/// failing that the one with a recommendation; failing that the oldest. An issue
/// the desk points to is never deleted, and one whose analysis runs at this very
/// moment is left for the next look. Issues logged by hand or by the night shift,
/// issues of another KPI and closed issues are not looked at.
/// One caller at a time: who comes meanwhile leaves, the work is being done.
/// removed is the number of issues deleted.
ClassMethod RemoveDuplicates(name As %String, Output removed As %Integer) As %Status
{
    set sc = $$$OK, removed = 0
    if name = "" quit sc
    lock +^AdventDesk.Issues("duplicates", name):5
    // Somebody else is removing them
    if '$test quit sc
    try {
        // Oldest first, so the first of a rank is the oldest of it
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %ID AS id, uid, status, impactedObjectType, impactedObjectId FROM SC_Data.Issue WHERE triggerType = 'KPI' AND triggerObjectId = ? ORDER BY recordCreatedTime, %ID", name)
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
        while rs.%Next() {
            continue:$zconvert(rs.%Get("status"), "L")="closed"
            continue:rs.%Get("impactedObjectId")=""
            set record = rs.%Get("impactedObjectType")_"|"_rs.%Get("impactedObjectId")
            set issue(record, $increment(issue(record))) = $listbuild(rs.%Get("uid"), rs.%Get("id"), rs.%Get("status"))
        }
        set record = ""
        for {
            set record = $order(issue(record), 1, count)
            quit:record=""
            continue:count<2
            kill rank, busy
            set keep = 0, best = -1
            for n = 1:1:count {
                set rank(n) = ..Rank($list(issue(record, n), 1), $list(issue(record, n), 2), $list(issue(record, n), 3), .running)
                set busy(n) = running
                if rank(n) > best set best = rank(n), keep = n
            }
            for n = 1:1:count {
                continue:n=keep
                continue:(rank(n)=2)||busy(n)
                set gone = ..Delete($list(issue(record, n), 1))
                if $$$ISOK(gone) { set removed = removed + 1 } else { set sc = $system.Status.AppendStatus(sc, gone) }
            }
        }
    } catch ex {
        set sc = $system.Status.AppendStatus(sc, ex.AsStatus())
    }
    lock -^AdventDesk.Issues("duplicates", name)
    quit sc
}

/// RemoveDuplicates for every issue KPI: for the end of the installation, when
/// the issues SCO raised at the same moment as the installer are all there.
ClassMethod RemoveAllDuplicates(Output removed As %Integer) As %Status
{
    set sc = $$$OK, removed = 0
    set kpis = ##class(AdventDesk.Analytics.Kpi).IssueKpis()
    for i = 1:1:$listlength(kpis) {
        set sc = $system.Status.AppendStatus(sc, ..RemoveDuplicates($list(kpis, i), .some))
        set removed = removed + $get(some)
    }
    quit sc
}

/// How much hangs on an issue, for RemoveDuplicates. 2: a row of the desk points
/// to it, or it waits in a workflow of SCO. 1: an analysis of it has ended with a
/// recommendation. 0: nothing. id is its row in SC_Data.Issue, which is what its
/// analyses know it by. running: an analysis of it is under way at this moment.
ClassMethod Rank(uid As %String, id As %Integer, status As %String, Output running As %Boolean) As %Integer [ Private ]
{
    set running = 0, rank = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status, recommendation FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = ?", id)
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set state = $zconvert(rs.%Get("status"), "L")
        if state = "completed" {
            if rs.%Get("recommendation") '= "" set rank = 1
        } elseif '$listfind($listbuild("created", "failed", "terminated"), state) {
            // Taken by the production: in progress, with a process, in a workflow
            set running = 1
        }
    }
    if (status '= "") && ($zconvert(status, "L") '= "open") quit 2
    if ##class(AdventDesk.Data.Order).HasIssue(uid) || ##class(AdventDesk.Data.Promise).HasIssue(uid) || ##class(AdventDesk.Data.Scenario).HasIssue(uid) || ##class(AdventDesk.Data.NightAction).HasIssue(uid) quit 2
    quit rank
}

/// The records that meet the conditions of a KPI now: record(uid) = 1.
/// A drill-through of the cube of the KPI, filtered by its conditions.
ClassMethod Records(definition As %DynamicObject, Output record) As %Status
{
    kill record
    set sc = $$$OK
    try {
        set spec = definition.deepseeKpiSpec
        set mdx = "DRILLTHROUGH SELECT FROM ["_spec.cube_"]"
        for list = spec.baseConditions, spec.kpiConditions {
            continue:'$isobject(list)
            set iterator = list.%GetIterator()
            while iterator.%GetNext(.index, .condition) { set mdx = mdx_" %FILTER "_condition }
        }
        set mdx = mdx_" RETURN uid"
        set rs = ##class(%DeepSee.ResultSet).%New()
        $$$ThrowOnError(rs.%PrepareMDX(mdx))
        $$$ThrowOnError(rs.%Execute())
        $$$ThrowOnError(rs.%GetListingResultSet(.listing))
        while listing.%Next() { set record(listing.%GetData(1)) = 1 }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Logs an issue with the SCO data API. SCO wants every issue to be about a record
/// that exists: an issue that names none is about the warehouse. The title goes
/// into the description; a title longer than SCO keeps there is kept whole in the
/// issue data. uid is the new issue.
ClassMethod Create(title As %String, kind As %String, severity As %Integer, objectType As %String = "", objectId As %String = "", Output uid As %String) As %Status
{
    set sc = $$$OK, uid = ""
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        if (objectType = "") || (objectId = "") set objectType = "Location", objectId = ##class(AdventDesk.Config).WarehouseId()
        set body = {"uid": (..NewUid()), "description": ($extract(title, 1, ..#DESCRIPTIONLENGTH)), "issueCategory": (kind), "source": (..#SOURCE), "triggerType": "API", "status": "open", "impactedObjectType": (objectType), "impactedObjectId": (objectId)}
        do body.%Set("severity", severity, "number")
        if $length(title) > ..#DESCRIPTIONLENGTH set body.issueData = $extract(title, 1, ..#DATALENGTH)
        set answer = ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.Data.IssueApiImpl).%New(), "CreateIssue", body)
        // SCO answers with the issue as JSON text, or with an object that says what is wrong
        if '$isobject(answer) && ($extract(answer) = "{") set answer = {}.%FromJSON(answer)
        if '$isobject(answer) || (answer.uid = "") {
            set sc = $$$ERROR($$$GeneralError, $select($isobject(answer) && (answer.Message '= ""): answer.Message, 1: "SCO did not create the issue"))
            quit
        }
        set uid = answer.uid
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// ISS-1001, ISS-1002, ...: the id of an issue logged from a screen. An issue SCO
/// raises from a KPI gets a GUID from SCO.
ClassMethod NewUid() As %String
{
    for {
        set uid = "ISS-"_(1000 + $increment(^AdventDesk.Config("issueNumber")))
        quit:'..Exists(uid)
    }
    quit uid
}

ClassMethod Exists(uid As %String) As %Boolean
{
    if uid = "" quit 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS issues FROM SC_Data.Issue WHERE uid = ?", uid)
    quit (rs.%SQLCODE = 0) && rs.%Next() && (rs.%Get("issues") > 0)
}

/// Closes an issue with the SCO issue API, with what was done about it, and notes
/// when it was closed and by whom. With own = 1 the desk closes the issue itself
/// (the night shift, a scenario analysis that is over, settled promises): SCO then
/// has the desk as the user of the resolution, whoever the desk was running as,
/// and the note says how the matter ended, not what a person did about it.
ClassMethod Close(uid As %String, comment As %String = "", own As %Boolean = 0) As %Status
{
    set sc = $$$OK
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set answer = ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.KPI.IssueApiImpl).%New(), "CloseIssue", uid, {"comment": ($extract(comment, 1, ..#DATALENGTH))})
        if '$isobject(answer) && ($extract(answer) = "{") set answer = {}.%FromJSON(answer)
        if $isobject(answer) && (answer.Status = "Error") {
            set sc = $$$ERROR($$$GeneralError, answer.Message)
            quit
        }
        if ..Status(uid) '= "closed" {
            set sc = $$$ERROR($$$GeneralError, "SCO did not close the issue"_$select($isobject(answer): ": "_answer.%ToJSON(), 1: ""))
            quit
        }
        // SCO 1.7.3 leaves the close time and the user of a closed issue empty.
        // Through the object: the user of the API may read SC_Data by SQL, not write it.
        set issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", uid)
        if $isobject(issue) && ((issue.closeTime = "") || own) {
            if issue.closeTime = "" set issue.closeTime = $zdatetime($ztimestamp, 3, 1, 3), issue.resolutionUser = $username
            if own set issue.resolutionUser = ..#DESK
            do issue.%Save()
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Did Close fail only because SCO has not finished analysing the issue? SCO closes
/// no issue meanwhile and says so in one of two ways: "Issue Analysis for [ISS-1004]
/// is in progress. Wait for the analysis to be completed." while the analysis waits
/// for its turn, and "Error getting status of Custom Business Process run", seen
/// once, right after a row of answers of the first kind. Both pass by themselves
/// within a minute or two. Any other error is a refusal that waiting does not mend.
ClassMethod Analysing(sc As %Status) As %Boolean
{
    if $$$ISOK(sc) quit 0
    set text = $system.Status.GetOneErrorText(sc)
    quit (text [ "is in progress") || (text [ "Error getting status of Custom Business Process run")
}

/// Did the desk close an issue itself? user and note are the user and the note of
/// its resolution. The desk signs what it closes (Close with own = 1). What it
/// closed before it did so is known by the wording of the note: these are the
/// sentences the desk wrote then, and nobody else writes them.
ClassMethod ClosedByDesk(user As %String, note As %String) As %Boolean
{
    if user = ..#DESK quit 1
    // The night shift: a truck that arrived, an issue taken back
    if note ? 1"The truck arrived".E1": closed by the night shift of the desk, which logged it." quit 1
    if note ? 1"Withdrawn by ".E1": logged by the night shift of the desk." quit 1
    // A scenario analysis that SCO did not take, that failed, or that is over
    if note = "SCO did not take the scenario analysis." quit 1
    if $extract(note, 1, 39) = "The scenario analysis did not work out." quit 1
    if $extract(note, 1, 23) = "SCO scenario analysis: " quit 1
    // The promises of an issue that are all decided, in the words of Promises.Verdict
    if note ? 1"Promise kept: "1(1"arrived on ",1"here by the promised ").E quit 1
    if note ? 1"Promise broken: "1(1"arrived on ",1"promised for ").E quit 1
    if note ? 1"Every promised truck is here: ".E1" promises kept." quit 1
    quit 0
}

/// open or closed, "" when SCO has no such issue. Any status but closed is open:
/// SCO has a few of its own for an issue that waits in a workflow.
ClassMethod Status(uid As %String) As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT status FROM SC_Data.Issue WHERE uid = ?", uid)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    quit $select($zconvert(rs.%Get("status"), "L") = "closed": "closed", 1: "open")
}

/// The newest open issue about a record, "" when there is none. With a kind
/// (supplier, expiry, ...) only an issue of that kind counts.
ClassMethod OpenAbout(objectType As %String, objectId As %String, kind As %String = "") As %String
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, status, issueCategory, triggerType, triggerObjectId, impactedObjectType FROM SC_Data.Issue WHERE impactedObjectType = ? AND impactedObjectId = ? ORDER BY recordCreatedTime DESC, %ID DESC", objectType, objectId)
    if rs.%SQLCODE < 0 quit ""
    set found = ""
    while rs.%Next() {
        continue:$zconvert(rs.%Get("status"), "L")="closed"
        set kpi = $select($zconvert(rs.%Get("triggerType"), "U") = "KPI": rs.%Get("triggerObjectId"), 1: "")
        continue:(kind'="")&&(##class(AdventDesk.Issues.Advice).Kind(rs.%Get("issueCategory"), kpi, rs.%Get("impactedObjectType"))'=kind)
        set found = rs.%Get("uid")
        quit
    }
    quit found
}

/// Asks SCO for an analysis of an issue by our process: SCO makes an analysis
/// record, and its production starts the process within half a minute. Never
/// more than a status for the caller: an issue without a recommendation is still
/// an issue.
ClassMethod Analyse(uid As %String) As %Status
{
    set sc = $$$OK
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set answer = ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.KPI.IssueApiImpl).%New(), "RunIssueAnalysis", uid, {"processName": (..#PROCESS)})
        if '$isobject(answer) && ($extract(answer) = "{") set answer = {}.%FromJSON(answer)
        if '$isobject(answer) || (answer.Status = "Error") set sc = $$$ERROR($$$GeneralError, "SCO did not queue the analysis of issue "_uid_$select($isobject(answer): ": "_answer.Message, 1: ""))
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Deletes an issue with the SCO data API. For the tests, which clean up after
/// themselves, and for the second issue SCO raised for one record of a KPI
/// (RemoveDuplicates): the desk deletes no other issue.
ClassMethod Delete(uid As %String) As %Status
{
    set sc = $$$OK
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        // SCO leaves the analyses of a deleted issue behind: they go first
        set id = ""
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT %ID AS ID FROM SC_Data.Issue WHERE uid = ?", uid)
        if (rs.%SQLCODE = 0) && rs.%Next() {
            set id = rs.%Get("ID")
            set gone = ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = ?", id)
            if gone.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(gone.%SQLCODE, gone.%Message)
        }
        do ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.API.Data.IssueApiImpl).%New(), "DeleteIssue", uid)
        if ..Exists(uid) {
            set sc = $$$ERROR($$$GeneralError, "SCO did not delete issue "_uid)
        } elseif id '= "" {
            // and once more: SCO queues an analysis for a new issue every minute, also in the moment between
            do ##class(%SQL.Statement).%ExecDirect(, "DELETE FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = ?", id)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Gives an issue a KPI raised its own title and its kind: SCO starts such an
/// issue with the description of the KPI, the same for every record. The analysis
/// process calls this. Only these columns are written, so an issue that was closed
/// in the meantime stays closed.
ClassMethod Name(uid As %String, title As %String, kind As %String) As %Status
{
    set sc = $$$OK
    try {
        if title = "" {
            set rs = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET issueCategory = ? WHERE uid = ?", kind, uid)
        } else {
            set data = $select($length(title) > ..#DESCRIPTIONLENGTH: $extract(title, 1, ..#DATALENGTH), 1: "")
            set rs = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.Issue SET issueCategory = ?, description = ?, issueData = ? WHERE uid = ?", kind, $extract(title, 1, ..#DESCRIPTIONLENGTH), data, uid)
        }
        if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

}
