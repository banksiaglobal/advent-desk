/// The answer to a Workflow task of the desk, on its way into the production
Class AdventDesk.Scenario.TaskRequest Extends Ens.Request
{

/// The id of the task (EnsLib.Workflow.TaskResponse)
Property TaskId As %String(MAXLEN = 32);

/// The button: one of AdventDesk.Scenario.Desk.#ACTIONS
Property Action As %String(MAXLEN = 64);

/// The day the supplier named, YYYY-MM-DD
Property NewDate As %String(MAXLEN = 10);

Property Note As %String(MAXLEN = 500);

/// Who answered
Property By As %String(MAXLEN = 160);

}
