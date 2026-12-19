/// Runs the %UnitTest classes of the AdventDesk.Test package that are already
/// compiled in the namespace and reports the result in a form a script can check.
/// Used by scripts/run-tests.sh.
Class AdventDesk.Test.Runner
{

/// Runs every test case. %UnitTest.Manager ends the output of each class with a
/// line of its own, "All PASSED" or "Some FAILED", which speaks of that class
/// only. So the run ends with what is true of all of it: the classes, methods and
/// assertions that failed, when any did, and as the last line
/// "ADVENT_DESK_TESTS=OK" or "ADVENT_DESK_TESTS=FAILED".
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

    set failures = 0, classes = 0
    for i = 1:1:$listlength(specs) {
        set class = $list(specs, i), had = failures
        set before = $order(^UnitTest.Result(""), -1)
        set sc = ##class(%UnitTest.Manager).RunTest(":"_class, "/noload/nodelete/norecursive")
        if $$$ISERR(sc) {
            do $system.Status.DisplayError(sc)
            set failures($increment(failures)) = class_": did not run. "_$system.Status.GetOneErrorText(sc)
        } else {
            set instance = $order(^UnitTest.Result(""), -1)
            if instance = before {
                set failures($increment(failures)) = class_": the run left no result"
            } else {
                do ..Failures(instance, class, .failures)
            }
        }
        if failures > had set classes = classes + 1
    }

    write !, $translate($justify("", 79), " ", "="), !
    if failures {
        write "FAILED: ", classes, " of the ", $listlength(specs), " test classes. The lines ""All PASSED"" above are each of one class.", !
        for n = 1:1:failures {
            write "  ", failures(n), !
        }
    } else {
        write "Passed: all ", $listlength(specs), " test classes.", !
    }
    write !, "ADVENT_DESK_TESTS="_$select(failures: "FAILED", 1: "OK"), !
    quit $select(failures: $$$ERROR($$$GeneralError, "Unit tests failed"), 1: $$$OK)
}

/// Adds what failed in a run of the manager (instance, an id of ^UnitTest.Result)
/// to failures, a line each: a method with the assertions that failed in it, a
/// class or a suite that failed outside its methods. class is the class that was
/// asked for: it names the run when its results cannot be read, which counts as
/// a failure. Returns the number of lines added.
ClassMethod Failures(instance As %Integer, class As %String, ByRef failures) As %Integer
{
    set had = +$get(failures)
    // Status: 0 failed, 1 passed, 2 skipped
    set methods = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, Name, TestCase->Name AS TestClass, ErrorAction, ErrorDescription FROM %UnitTest_Result.TestMethod WHERE TestCase->TestSuite->TestInstance = ? AND Status = 0 ORDER BY ID", instance)
    if methods.%SQLCODE < 0 set failures($increment(failures)) = class_": the results could not be read. "_methods.%Message quit failures - had
    while methods.%Next() {
        set failures($increment(failures)) = methods.%Get("TestClass")_":"_methods.%Get("Name")_..Reason(methods.%Get("ErrorAction"), methods.%Get("ErrorDescription"))
        set named(methods.%Get("TestClass")) = 1
        set asserts = ##class(%SQL.Statement).%ExecDirect(, "SELECT Action, Description, Location FROM %UnitTest_Result.TestAssert WHERE TestMethod = ? AND Status = 0 ORDER BY Counter", methods.%Get("ID"))
        while (asserts.%SQLCODE = 0) && asserts.%Next() {
            set failures($increment(failures)) = "    "_asserts.%Get("Action")_": "_$extract(asserts.%Get("Description"), 1, 300)_$select(asserts.%Get("Location") = "": "", 1: " ("_asserts.%Get("Location")_")")
        }
    }
    // A class that failed outside its methods (OnBeforeAllTests), a suite that failed outside its classes
    set cases = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, ErrorAction, ErrorDescription FROM %UnitTest_Result.TestCase WHERE TestSuite->TestInstance = ? AND Status = 0 ORDER BY ID", instance)
    if cases.%SQLCODE < 0 set failures($increment(failures)) = class_": the results could not be read. "_cases.%Message quit failures - had
    while cases.%Next() {
        if $data(named(cases.%Get("Name"))) continue
        set failures($increment(failures)) = cases.%Get("Name")_": the class itself"_..Reason(cases.%Get("ErrorAction"), cases.%Get("ErrorDescription"))
        set named = 1
    }
    set suites = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name, ErrorAction, ErrorDescription FROM %UnitTest_Result.TestSuite WHERE TestInstance = ? AND Status = 0 ORDER BY ID", instance)
    if suites.%SQLCODE < 0 set failures($increment(failures)) = class_": the results could not be read. "_suites.%Message quit failures - had
    while suites.%Next() {
        if $data(named) continue
        set failures($increment(failures)) = class_": the suite "_suites.%Get("Name")_..Reason(suites.%Get("ErrorAction"), suites.%Get("ErrorDescription"))
    }
    quit failures - had
}

/// ": action, description" of an error the manager wrote down, "" when it wrote none
ClassMethod Reason(action As %String, description As %String) As %String [ Private ]
{
    set text = action_$select((action '= "") && (description '= ""): ", ", 1: "")_$extract(description, 1, 300)
    quit $select(text = "": "", 1: ": "_text)
}

}
