/// Task Manager task "Advent Desk daily feed": every night it writes the day that
/// has just started (see AdventDesk.Feed.Daily), refreshes the late-delivery model
/// and brings the cubes behind the Business KPIs up to the new date. Then the
/// night shift of the desk looks at the new day (AdventDesk.Night.Shift) and the
/// portfolio of decisions of the new day is counted (AdventDesk.Portfolio.Plan).
/// When the server was off for a few days, the next run writes all of them.
Class AdventDesk.Tasks.DailyFeed Extends %SYS.Task.Definition
{

Parameter TaskName = "Advent Desk daily feed";

Method OnTask() As %Status
{
    set sc = ##class(AdventDesk.Feed.Daily).Run()
    // Also when the feed failed: the date has changed, and with it the status of the lots
    set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Analytics.Kpi).Synchronize())
    // The cubes are those of the new day: SCO raises and closes the issues that follow
    set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Issues.Sco).Raise())
    // The night shift: what the desk does about the new day by itself, and what
    // it prepares for a signature (AdventDesk.Night.Shift)
    set sc = $system.Status.AppendStatus(sc, ##class(AdventDesk.Night.Shift).Run("desk"))
    // and the desk tells its screens: new issues, the late deliveries of the day
    do ##class(AdventDesk.Events.Watch).Collect(1)
    // The roads a routing service gave are deleted before they are 30 days old,
    // also on a server whose map nobody opens
    try { do ##class(AdventDesk.Maps.Google).Purge() } catch ex { }
    // The portfolio of decisions of the new day is counted at night and kept, so
    // that a question about a budget is answered at once. When the count fails
    // the first question of the day counts it, and the feed is not held up
    try { do ##class(AdventDesk.Portfolio.Plan).Run() } catch ex { }
    quit sc
}

/// Schedules the task to run every day a few minutes after midnight, server time.
/// Does nothing when it is scheduled already.
ClassMethod Schedule() As %Status
{
    if ##class(%SYS.Task).FindId(..#TaskName) '= "" quit $$$OK
    set task = ##class(%SYS.Task).%New()
    set task.Name = ..#TaskName
    set task.Description = "Adds one day of orders, shipments and lots after the contest dataset ends"
    set task.NameSpace = $namespace
    set task.TaskClass = ..%ClassName(1)
    set task.RunAsUser = "_SYSTEM"
    // Daily, once, at 00:05
    set task.TimePeriod = 0
    set task.TimePeriodEvery = 1
    set task.DailyFrequency = 0
    set task.DailyStartTime = 5 * 60
    quit task.%Save()
}

}
