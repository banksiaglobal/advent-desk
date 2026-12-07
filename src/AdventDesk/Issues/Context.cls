/// What the analysis process knows about the issue it is working on: the BPL
/// context of AdventDesk.Issues.Analysis. SC.Core.BP.IssueContext brings the SCO
/// issue and its analysis record.
Class AdventDesk.Issues.Context Extends SC.Core.BP.IssueContext
{

/// supplier, expiry, humidity, basket or manual
Property kind As %String(MAXLEN = 32);

/// A title for this very issue: an issue raised by a KPI starts with the
/// description of the KPI
Property title As %String(MAXLEN = 512);

Property recommendation As %String(MAXLEN = 128);

Property cause As %String(MAXLEN = 512);

Property impact As %String(MAXLEN = 512);

/// Opens the analysis record SCO made for this run and the issue, and decides
/// what kind of issue it is
Method Load(request As SC.Core.BP.Message.IssueAnalysisRequest)
{
    set ..analysis = ##class(SC.Core.Data.Internal.IssueAnalysis).%OpenId(request.issueAnalysisId)
    if '$isobject(..analysis) throw ..Error("SCO has no issue analysis "_request.issueAnalysisId)
    set ..issue = ##class(SC.Core.Util.ScObjectUtil).getObjectByUid("Issue", request.issueId)
    if '$isobject(..issue) throw ..Error("SCO has no issue "_request.issueId)
    set ..analysis.processName = request.targetProcess
    set kpi = $select(..issue.triggerType = ..issue.#TRIGGERKPI: ..issue.triggerObjectId, 1: "")
    set ..kind = ##class(AdventDesk.Issues.Advice).Kind(..issue.issueCategory, kpi, ..issue.impactedObjectType)
}

/// The lot the issue is about, or every expired lot when it names none
Method AdviseLot()
{
    do ..Take("expiry")
}

Method AdviseSupplier()
{
    do ..Take("supplier")
}

/// The day of the forecast the issue is about, or the first damp day when it names none
Method AdviseHumidity()
{
    do ..Take("humidity")
}

/// The basket the issue is about, or the one that misses the most when it names none
Method AdviseBasket()
{
    do ..Take("basket")
}

Method Take(kind As %String) [ Private ]
{
    if '##class(AdventDesk.Issues.Advice).For(kind, ..issue.impactedObjectId, .advice) quit
    set ..title = $get(advice("title")), ..recommendation = $get(advice("recommendation"))
    set ..cause = $get(advice("cause")), ..impact = $get(advice("impact"))
}

/// Writes the recommendation into the SCO issue analysis and completes it.
/// An issue a KPI raised also gets its own title and its kind.
Method Save()
{
    set ..analysis.recommendation = ..recommendation
    set ..analysis.rootCauseAnalysis = ..cause
    set ..analysis.impactAnalysis = ..impact
    set ..analysis.statusMessage = $select(..recommendation = "": "No advice for this issue", 1: "Completed")_" ("_..kind_")"
    set ..analysis.status = ..analysis.#STATUSCOMPLETED
    $$$ThrowOnError(..analysis.%Save())
    if ..issue.triggerType = ..issue.#TRIGGERKPI {
        $$$ThrowOnError(##class(AdventDesk.Issues.Sco).Name(..issue.uid, ..title, ..kind))
    }
}

/// The fault handler of the process: the analysis is marked failed with the error
Method Fail()
{
    set text = $system.Status.GetErrorText(..%LastError)
    do ##class(Ens.Util.Log).LogError($classname(), "Fail", "Analysis of issue "_$select($isobject(..issue): ..issue.uid, 1: "")_" failed: "_text)
    quit:'$isobject(..analysis)
    set ..analysis.status = ..analysis.#STATUSFAILED
    set ..analysis.statusMessage = $extract(text, 1, 1024)
    do ..analysis.%Save()
}

Method Error(text As %String) As %Exception.AbstractException [ Private ]
{
    quit ##class(%Exception.General).%New("IssueAnalysis", 5001, , text)
}

}
