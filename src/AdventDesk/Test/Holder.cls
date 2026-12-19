/// Holds a lock from another process, for the tests of what the desk does when
/// a lock it waits for is not free. No test case itself.
Class AdventDesk.Test.Holder
{

/// Starts a process that takes the lock on name, a global reference as text
/// ($name(^AdventDesk.Events("signin"))), and keeps it until Release(), or for
/// seconds at most. Returns the number of that process, 0 when the lock was
/// not to be had.
ClassMethod Hold(name As %String, seconds As %Integer = 30) As %Integer
{
    job ##class(AdventDesk.Test.Holder).Keep(name, seconds)::5
    if '$test quit 0
    set holder = $zchild
    for i = 1:1:100 {
        quit:$data(^IRIS.Temp.AdventDesk.Test("holder", holder))
        hang 0.05
    }
    if '$get(^IRIS.Temp.AdventDesk.Test("holder", holder)) {
        do ..Release(holder)
        quit 0
    }
    quit holder
}

/// Tells the process to let its lock go, and waits until it has
ClassMethod Release(holder As %Integer)
{
    if 'holder quit
    set ^IRIS.Temp.AdventDesk.Test("holder", holder, "release") = 1
    for i = 1:1:100 {
        quit:'$data(^$JOB(holder))
        hang 0.05
    }
    kill ^IRIS.Temp.AdventDesk.Test("holder", holder)
}

/// The process itself: ^IRIS.Temp.AdventDesk.Test("holder", <process>) says
/// whether it has the lock
ClassMethod Keep(name As %String, seconds As %Integer)
{
    lock +@name:2
    set ^IRIS.Temp.AdventDesk.Test("holder", $job) = $test
    if $test {
        for i = 1:1:seconds * 20 {
            quit:$data(^IRIS.Temp.AdventDesk.Test("holder", $job, "release"))
            hang 0.05
        }
        lock -@name
    }
}

}
