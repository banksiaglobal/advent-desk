/// GET /issues, POST /issues, POST /issues/{id}/resolve and GET /issues/{id}/similar:
/// the issues of SCO Issue Management as the Issues screen shows them. Every issue here is a row of
/// SC_Data.Issue: SCO raises it from an issue KPI (expired lots, damp days,
/// suppliers on the naughty list) or one of the screens logs it, the analysis
/// process of the SCO production writes its recommendation, and SCO Workbench and
/// the SCO APIs show the same issue.
Class AdventDesk.API.Issues Extends AdventDesk.API.Base
{

/// The longest title POST /issues takes: what SCO keeps of an issue's data
Parameter TITLELENGTH = 512;

ClassMethod List() As %Status
{
    set status = $zconvert($get(%request.Data("status", 1), "all"), "L")
    if '$listfind($listbuild("open", "closed", "all"), status) quit ..BadRequest("status is open, closed or all.")
    quit ..Send(..ListBody(status))
}

/// POST /issues with {"title", "source", "severity", "impactedObjectType", "impactedObjectId"}
ClassMethod Create() As %Status
{
    set request = ..Body(.given)
    if '$isobject(request) quit ..BadRequest("The body must be a JSON object with title, source and severity.")
    set issue = ..Log(request, .refusal)
    if '$isobject(issue) quit ..Refused(refusal)
    quit ..Send(issue, "201 Created")
}

/// Logs an issue in SCO Issue Management from {"title", "source", "severity",
/// "impactedObjectType", "impactedObjectId"}: what POST /issues does, for whoever
/// asks, over HTTP or not (the tool log_issue of AdventDesk.Mcp.Tools). Returns
/// the Issue of the contract, or "" and refusal = $listbuild(code, message), as
/// Refused() of AdventDesk.API.Base answers it.
ClassMethod Log(request As %DynamicObject, Output refusal As %List) As %DynamicObject
{
    set refusal = ""
    set title = $select(request.%GetTypeOf("title") = "string": $zstrip(request.title, "<>W"), 1: "")
    if title = "" set refusal = $listbuild("bad_request", "'title' says what the issue is about: it cannot be empty.")  quit ""
    if $length(title) > ..#TITLELENGTH set refusal = $listbuild("bad_request", "'title' is longer than "_..#TITLELENGTH_" characters.")  quit ""
    set kind = $select(request.%GetTypeOf("source") = "string": request.source, 1: "")
    if '$listfind($listfromstring(##class(AdventDesk.Issues.Advice).#KINDS), kind) set refusal = $listbuild("bad_request", "'source' is one of: "_$replace(##class(AdventDesk.Issues.Advice).#KINDS, ",", ", ")_".")  quit ""
    set severity = ..SeverityNumber($select(request.%GetTypeOf("severity") = "string": request.severity, 1: ""))
    if severity = "" set refusal = $listbuild("bad_request", "'severity' is high, medium or low.")  quit ""
    for key = "impactedObjectType", "impactedObjectId" {
        set type = request.%GetTypeOf(key)
        if (refusal = "") && (type '= "string") && (type '= "null") && (type '= "unassigned") set refusal = $listbuild("bad_request", "'"_key_"' is a string or null.")
    }
    if refusal '= "" quit ""
    set objectType = $select(request.%GetTypeOf("impactedObjectType") = "string": request.impactedObjectType, 1: "")
    set objectId = $select(request.%GetTypeOf("impactedObjectId") = "string": request.impactedObjectId, 1: "")
    if (objectId '= "") && (objectType = "") set refusal = $listbuild("bad_request", "'impactedObjectId' needs 'impactedObjectType': the SCO object the record belongs to.")  quit ""
    // A type without a record is the screen saying what the issue is about in general
    if objectId = "" set objectType = ""

    set sc = ##class(AdventDesk.Issues.Sco).Create(title, kind, severity, objectType, objectId, .uid)
    // SCO refuses an issue about a record it does not have
    if $$$ISERR(sc) set refusal = $listbuild("bad_request", "SCO did not take the issue: "_..Reason(sc))  quit ""
    // The recommendation comes a moment later, from the analysis process of the SCO production
    if kind '= "manual" do ##class(AdventDesk.Issues.Sco).Analyse(uid)
    // The other screens hear of it now (GET /events)
    do ##class(AdventDesk.Events.Watch).Collect(1)
    quit ..IssueBody(uid)
}

/// POST /issues/{id}/resolve with an optional {"comment": "..."}
ClassMethod Resolve(id As %String) As %Status
{
    set request = ..Body(.given)
    if given && '$isobject(request) quit ..BadRequest("The body must be a JSON object, or empty.")
    set comment = ""
    if $isobject(request) {
        set type = request.%GetTypeOf("comment")
        if (type '= "string") && (type '= "null") && (type '= "unassigned") quit ..BadRequest("'comment' is a string.")
        if type = "string" set comment = $zstrip(request.comment, "<>W")
    }
    set issue = ..Close(id, comment, .refusal)
    if '$isobject(issue) quit ..Refused(refusal)
    quit ..Send(issue)
}

/// Closes an issue in SCO Issue Management with a comment: what POST
/// /issues/{id}/resolve does, for whoever asks (the tool resolve_issue of
/// AdventDesk.Mcp.Tools). Returns the Issue of the contract as it stands, or ""
/// and refusal = $listbuild(code, message).
ClassMethod Close(id As %String, comment As %String = "", Output refusal As %List) As %DynamicObject
{
    set refusal = ""
    set status = ##class(AdventDesk.Issues.Sco).Status(id)
    if status = "" set refusal = $listbuild("not_found", "SCO has no issue "_id_".")  quit ""
    // Closing a closed issue changes nothing
    if status '= "closed" {
        set sc = ##class(AdventDesk.Issues.Sco).Close(id, comment)
        if $$$ISERR(sc) set refusal = $listbuild("internal", ..Reason(sc))  quit ""
        do ##class(AdventDesk.Events.Watch).Collect(1)
    }
    quit ..IssueBody(id)
}

/// GET /issues/{id}/similar: the past cases that look most like the issue, found
/// by IRIS Vector Search (AdventDesk.Issues.Similar). No case is similar enough:
/// an empty list.
ClassMethod Similar(id As %String) As %Status
{
    if '##class(AdventDesk.Issues.Similar).For(id, .cases) quit ..NotFound("SCO has no issue "_id_".")
    quit ..Send({"cases": (cases)})
}

/// What SCO said, without the number of the error
ClassMethod Reason(sc As %Status) As %String [ Private ]
{
    set text = $system.Status.GetOneErrorText(sc)
    quit $select(text [ ": ": $piece(text, ": ", 2, *), 1: text)
}

/// The JSON object of the request body. given is 1 when there is a body at all.
ClassMethod Body(Output given As %Boolean) As %DynamicObject [ Private ]
{
    set given = 0, request = ""
    set content = %request.Content
    if $isobject(content) set content = content.Read(1000000)
    if $zstrip(content, "<>W") = "" quit ""
    set given = 1
    try {
        // The body arrives as the bytes of UTF-8: "Dec 7–11" has a dash outside ASCII
        if '$locate(content, "[^\x00-\xFF]") set content = $zconvert(content, "I", "UTF8")
        set request = {}.%FromJSON(content)
    } catch ex {
        set request = ""
    }
    quit $select($isobject(request) && request.%IsA("%DynamicObject"): request, 1: "")
}

/// The IssueList of the contract: the issues of a status, newest first, and the
/// number of open ones whatever was asked for
ClassMethod ListBody(status As %String = "all") As %DynamicObject
{
    do ..Recommendations(.advice)
    set issues = [], open = 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, ..#SELECT_" ORDER BY recordCreatedTime DESC, %ID DESC")
    if rs.%SQLCODE < 0 throw ##class(%Exception.SQL).CreateFromSQLCODE(rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        set issue = ..Issue(rs, .advice)
        if issue.status = "open" set open = open + 1
        if (status = "all") || (issue.status = status) do issues.%Push(issue)
    }
    set body = {}
    do body.%Set("openCount", open, "number")
    set body.issues = issues
    quit body
}

/// One issue in the shape of the contract, "" when SCO has no such issue
ClassMethod IssueBody(uid As %String) As %DynamicObject
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, ..#SELECT_" WHERE uid = ?", uid)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit ""
    do ..Recommendations(.advice, rs.%Get("ID"))
    quit ..Issue(rs, .advice)
}

Parameter SELECT = "SELECT %ID AS ID, uid, description, issueData, issueCategory, severity, status, recordCreatedTime, lastUpdatedTime, closeTime, impactedObjectType, impactedObjectId, triggerType, triggerObjectId FROM SC_Data.Issue";

/// The Issue of the contract from a row of SC_Data.Issue
ClassMethod Issue(rs As %SQL.StatementResult, ByRef advice) As %DynamicObject [ Private ]
{
    set kpi = $select($zconvert(rs.%Get("triggerType"), "U") = "KPI": rs.%Get("triggerObjectId"), 1: "")
    set objectType = rs.%Get("impactedObjectType"), objectId = rs.%Get("impactedObjectId")
    set kind = ##class(AdventDesk.Issues.Advice).Kind(rs.%Get("issueCategory"), kpi, objectType)

    // The title is the description, or the issue data when the title did not fit
    // there. An issue a KPI raised carries the description of the KPI until the
    // analysis process has given it its own title: until then it is made here.
    set title = $select(rs.%Get("issueData") '= "": rs.%Get("issueData"), 1: rs.%Get("description"))
    if (kpi '= "") && (rs.%Get("issueCategory") = "") {
        try {
            if ##class(AdventDesk.Issues.Advice).For(kind, objectId, .fresh) && ($get(fresh("title")) '= "") set title = fresh("title")
        } catch ex {
        }
    }

    set issue = {"id": (rs.%Get("uid")), "title": (title), "source": (kind), "sourceLabel": (..SourceLabel(kind, kpi, rs.%Get("uid"))), "severity": (..Severity(rs.%Get("severity")))}
    set closed = ($zconvert(rs.%Get("status"), "L") = "closed")
    set issue.status = $select(closed: "closed", 1: "open")
    set issue.createdAt = ..Moment(rs.%Get("recordCreatedTime"))
    // SCO leaves the close time empty when it closes an issue by itself
    set closedAt = $select('closed: "", rs.%Get("closeTime") '= "": rs.%Get("closeTime"), 1: rs.%Get("lastUpdatedTime"))
    do ..SetOrNull(issue, "closedAt", ..Moment(closedAt))
    // An issue that names no record is kept in SCO as an issue about the warehouse
    if (kpi = "") && (objectType = "Location") && (objectId = ##class(AdventDesk.Config).WarehouseId()) set (objectType, objectId) = ""
    do ..SetOrNull(issue, "impactedObjectType", objectType)
    do ..SetOrNull(issue, "impactedObjectId", objectId)
    do ..SetOrNull(issue, "kpi", kpi)
    do ..SetOrNull(issue, "recommendation", $get(advice(+rs.%Get("ID"))))
    quit issue
}

/// The recommendation of the latest completed analysis of every issue (or of one):
/// advice(<row id of the issue>). SCO keeps the analyses of an issue in
/// SC_Core_Data_Internal.IssueAnalysis, one per run.
ClassMethod Recommendations(Output advice, issueId As %String = "") [ Private ]
{
    kill advice
    set sql = "SELECT issueId, recommendation FROM SC_Core_Data_Internal.IssueAnalysis WHERE status = 'completed' AND recommendation IS NOT NULL"
    if issueId = "" {
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql_" ORDER BY issueId, runSequence, %ID")
    } else {
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql_" AND issueId = ? ORDER BY runSequence, %ID", issueId)
    }
    quit:rs.%SQLCODE<0
    while rs.%Next() {
        set advice(+rs.%Get("issueId")) = rs.%Get("recommendation")
    }
}

/// SCO counts severity from 1, the worst, to 5
ClassMethod Severity(severity As %Integer) As %String
{
    if (severity = "") || (+severity = 3) quit "medium"
    quit $select(+severity < 3: "high", 1: "low")
}

/// "" for anything but high, medium and low
ClassMethod SeverityNumber(severity As %String) As %String
{
    quit $case(severity, "high": 1, "medium": 3, "low": 5, : "")
}

/// What raised an issue, for people. An issue about a supplier that no KPI raised
/// and that was opened for a promise (AdventDesk.Core.Promises) says so: it is no
/// figure of a KPI.
ClassMethod SourceLabel(kind As %String, kpi As %String = "", uid As %String = "") As %String
{
    if (kind = "supplier") && (kpi = "") && ##class(AdventDesk.Data.Promise).Opened(uid) quit "Supplier promise"
    quit $case(kind, "supplier": "Supplier KPI", "expiry": "Expiry rule", "humidity": "Humidity", "basket": "Basket at risk", : "Logged by Sam")
}

/// "2026-12-11 07:00:00.123" of SCO (UTC) as "2026-12-11T07:00:00Z"
ClassMethod Moment(stamp As %String) As %String
{
    if stamp = "" quit ""
    quit $translate($piece(stamp, ".", 1), " ", "T")_"Z"
}

ClassMethod SetOrNull(object As %DynamicObject, key As %String, value As %String) [ Private ]
{
    if value = "" { do object.%Set(key, "", "null") } else { do object.%Set(key, value) }
}

}
