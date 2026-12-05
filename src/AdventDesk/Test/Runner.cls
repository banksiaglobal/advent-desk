/// Runs the %UnitTest classes of the AdventDesk.Test package that are already
/// compiled in the namespace and reports the result in a form a script can check.
/// Used by scripts/run-tests.sh.
Class AdventDesk.Test.Runner
{

/// Runs every test case and prints "ADVENT_DESK_TESTS=OK" or "ADVENT_DESK_TESTS=FAILED"
ClassMethod Run() As %Status
{
    // The manager wants a root directory even when nothing is loaded from it
    if $get(^UnitTestRoot) = "" set ^UnitTestRoot = ##class(%File).NormalizeDirectory($system.Util.ManagerDirectory()_"Temp")

    set specs = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM %Dictionary.CompiledClass WHERE Name %STARTSWITH 'AdventDesk.Test.' AND PrimarySuper [ '~%UnitTest.TestCase~' ORDER BY Name")
    while rs.%Next() {
        set specs = specs_$listbuild(rs.%Get("Name"))
    }
    if specs = "" {
        write !, "No test classes found", !, "ADVENT_DESK_TESTS=FAILED", !
        quit $$$ERROR($$$GeneralError, "No test classes found")
    }

    set failed = 0
    for i = 1:1:$listlength(specs) {
        set sc = ##class(%UnitTest.Manager).RunTest(":"_$list(specs, i), "/noload/nodelete/norecursive")
        if $$$ISERR(sc) {
            do $system.Status.DisplayError(sc)
            set failed = 1
            continue
        }
        if ..LastRunFailed() set failed = 1
    }

    write !, "ADVENT_DESK_TESTS="_$select(failed: "FAILED", 1: "OK"), !
    quit $select(failed: $$$ERROR($$$GeneralError, "Unit tests failed"), 1: $$$OK)
}

/// True when the latest test run has a failed or errored suite, case, method or assertion
ClassMethod LastRunFailed() As %Boolean
{
    set instance = $order(^UnitTest.Result(""), -1)
    if instance = "" quit 1
    // Status: 0 failed, 1 passed, 2 skipped
    for table = "%UnitTest_Result.TestSuite", "%UnitTest_Result.TestCase", "%UnitTest_Result.TestMethod", "%UnitTest_Result.TestAssert" {
        set path = $case(table, "%UnitTest_Result.TestSuite": "TestInstance", "%UnitTest_Result.TestCase": "TestSuite->TestInstance", "%UnitTest_Result.TestMethod": "TestCase->TestSuite->TestInstance", : "TestMethod->TestCase->TestSuite->TestInstance")
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS failed FROM "_table_" WHERE "_path_" = ? AND Status = 0", instance)
        if rs.%SQLCODE < 0 return 1
        if rs.%Next() && (rs.%Get("failed") > 0) return 1
    }
    quit 0
}

}
