/// One "what if it is late?" the desk asked SCO about a truck on the road: the
/// issue of SCO Issue Management it was asked for, the run of the SCO scenario
/// analysis module, what SCO answered, and the Workflow task that followed when
/// baskets are at stake (AdventDesk.Scenario.Desk). One row per run. A truck has
/// at most one active row: the run SCO has not answered yet, or the one whose
/// task waits for the warehouse manager.
///
/// All SQL here is embedded, so the caller needs no SQL privilege on the table.
Class AdventDesk.Data.Scenario Extends %Persistent [ SqlTableName = Scenario ]
{

/// uid of the shipment in SC_Data.SupplyShipment
Property shipmentId As %String(MAXLEN = 256) [ Required ];

/// uid of its supplier in SC_Data.Supplier
Property supplierId As %String(MAXLEN = 64);

/// uid of the issue in SC_Data.Issue
Property issueId As %String(MAXLEN = 256);

/// 1 when that issue was opened for this run, 0 when it was open already
Property issueOpened As %Boolean [ InitialExpression = 0 ];

/// uid of the run in the scenario analysis module of SCO
Property analysisId As %String(MAXLEN = 64);

/// The delays asked about, in days: "1,2,3"
Property days As %String(MAXLEN = 64);

/// queued until SCO has answered, then complete or failed
Property status As %String(MAXLEN = 10) [ InitialExpression = "queued", Required ];

/// Why a run failed
Property message As %String(MAXLEN = 500);

/// Application date of the run, YYYY-MM-DD: the figures hold for that day
Property askedOn As %String(MAXLEN = 10);

/// The horizon of the board on that day, YYYY-MM-DD
Property horizon As %String(MAXLEN = 10);

/// Server time, UTC
Property askedAt As %TimeStamp;

Property askedBy As %String(MAXLEN = 160);

Property completedAt As %TimeStamp;

/// What SCO answered, as JSON: [{"option", "snapshotId", "rule", "days" (null when
/// the truck does not arrive), "baskets", "revenue"}, ...]
Property options As %String(MAXLEN = 8000);

/// The option SCO recommends to plan for, "" when no option loses a basket
Property recommended As %String(MAXLEN = 8);

/// The baskets and the revenue of that option
Property baskets As %Numeric [ InitialExpression = 0 ];

Property revenue As %Numeric [ InitialExpression = 0 ];

/// What followed: "" while SCO works, none when no basket is at stake (the issue
/// is closed), task when the warehouse manager is asked to call
Property followUp As %String(MAXLEN = 10);

/// The Workflow task (EnsLib.Workflow.TaskResponse), "" until the production has made it
Property taskId As %String(MAXLEN = 32);

/// open while the task waits, done once it is answered
Property taskStatus As %String(MAXLEN = 10);

Property taskSubject As %String(MAXLEN = 255);

Property taskMessage As %String(MAXLEN = 2000);

Property taskCreatedAt As %TimeStamp;

/// What the supplier said: on-time, new-date, not-coming or no-answer
Property outcome As %String(MAXLEN = 16);

/// The day the supplier named, YYYY-MM-DD
Property promisedDate As %String(MAXLEN = 10);

Property note As %String(MAXLEN = 500);

Property answeredBy As %String(MAXLEN = 160);

Property answeredAt As %TimeStamp;

/// The promise the answer was written down as (AdventDesk.Data.Promise), 0 when none
Property promiseId As %Integer [ InitialExpression = 0 ];

/// 1 while SCO has not answered or the task waits: no second run for the truck
Property active As %Boolean [ InitialExpression = 1 ];

/// What the row is: scenario for an analysis the desk asked SCO for, and
/// supplier-request for the task to call a supplier who did not settle a question
/// of the desk (AdventDesk.Supplier.Desk): such a row has no analysis of SCO, its
/// figures are the count of the desk, and analysisId is the command of its task
Property kind As %String(MAXLEN = 20) [ InitialExpression = "scenario" ];

/// 1 for an analysis that is asked for its figures only: it never leads to a
/// task and does not hold its truck (active is 0 from the start)
Property quiet As %Boolean [ InitialExpression = 0 ];

Index ShipmentIndex On shipmentId;

Index AnalysisIndex On analysisId;

Index ActiveIndex On active;

/// The active analysis of a truck, 0 when it has none
ClassMethod ActiveFor(shipmentId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Scenario WHERE shipmentId = :shipmentId AND active = 1 AND (kind = 'scenario' OR kind IS NULL))
    quit +id
}

/// The row of the open task to call about a truck, whatever it came of; 0 when
/// there is none
ClassMethod OpenTaskFor(shipmentId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Scenario WHERE shipmentId = :shipmentId AND active = 1 AND followUp = 'task' AND taskStatus = 'open')
    quit +id
}

/// How many runs were asked for since a time (YYYY-MM-DD HH:MM:SS, UTC)
ClassMethod AskedSince(stamp As %String) As %Integer
{
    set count = 0
    &sql(SELECT COUNT(*) INTO :count FROM AdventDesk_Data.Scenario WHERE askedAt >= :stamp AND (kind = 'scenario' OR kind IS NULL))
    quit +count
}

/// Did a run, active or over, ask SCO about this issue?
ClassMethod HasIssue(issueId As %String) As %Boolean
{
    if issueId = "" quit 0
    set found = 0
    &sql(SELECT COUNT(*) INTO :found FROM AdventDesk_Data.Scenario WHERE issueId = :issueId)
    quit (SQLCODE = 0) && (found > 0)
}

/// The active run whose issue this is, 0 when there is none
ClassMethod ActiveIssue(issueId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Scenario WHERE issueId = :issueId AND (active = 1 OR status = 'queued'))
    quit +id
}

/// The newest analysis of a truck, 0 when it has none
ClassMethod LatestFor(shipmentId As %String) As %Integer
{
    set id = 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Scenario WHERE shipmentId = :shipmentId AND (kind = 'scenario' OR kind IS NULL))
    quit +id
}

/// The run SCO knows under an id of its scenario analysis module, 0 when none
ClassMethod ByAnalysis(analysisId As %String) As %Integer
{
    set id = 0
    if analysisId = "" quit 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Scenario WHERE analysisId = :analysisId)
    quit +id
}

/// The run a Workflow task belongs to, 0 when none
ClassMethod ByTask(taskId As %String) As %Integer
{
    set id = 0
    if taskId = "" quit 0
    &sql(SELECT MAX(%ID) INTO :id FROM AdventDesk_Data.Scenario WHERE taskId = :taskId)
    quit +id
}

/// The runs that still need a look: ids(n) = id, oldest first. SCO has not
/// answered them, or their task has no id yet.
ClassMethod Pending(Output ids)
{
    kill ids
    &sql(DECLARE pending CURSOR FOR SELECT %ID FROM AdventDesk_Data.Scenario WHERE status = 'queued' OR (active = 1 AND followUp = 'task' AND (taskId IS NULL OR taskId = '')) ORDER BY %ID)
    &sql(OPEN pending)
    for {
        &sql(FETCH pending INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE pending)
}

/// The runs that led to a task, newest first: ids(n) = id
ClassMethod WithTask(Output ids)
{
    kill ids
    &sql(DECLARE tasks CURSOR FOR SELECT %ID FROM AdventDesk_Data.Scenario WHERE followUp = 'task' AND taskId IS NOT NULL AND taskId <> '' ORDER BY %ID DESC)
    &sql(OPEN tasks)
    for {
        &sql(FETCH tasks INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE tasks)
}

/// Every run, for the tests that clean up after themselves: ids(n) = id
ClassMethod Of(shipmentId As %String, Output ids)
{
    kill ids
    &sql(DECLARE runs CURSOR FOR SELECT %ID FROM AdventDesk_Data.Scenario WHERE shipmentId = :shipmentId ORDER BY %ID)
    &sql(OPEN runs)
    for {
        &sql(FETCH runs INTO :id)
        quit:SQLCODE'=0
        set ids($increment(ids)) = id
    }
    &sql(CLOSE runs)
}

}
