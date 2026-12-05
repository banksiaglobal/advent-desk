/// Task Manager task "Advent Desk daily feed": every night it writes the day that
/// has just started (see AdventDesk.Feed.Daily) and refreshes the late-delivery model.
/// When the server was off for a few days, the next run writes all of them.
Class AdventDesk.Tasks.DailyFeed Extends %SYS.Task.Definition
{

Parameter TaskName = "Advent Desk daily feed";

Method OnTask() As %Status
{
    quit ##class(AdventDesk.Feed.Daily).Run()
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
