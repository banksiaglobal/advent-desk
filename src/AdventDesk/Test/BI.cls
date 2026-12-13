/// Tests of the views for BI tools (AdventDesk.BI.Views): they count what the desk
/// counts, and the account made for a BI tool may read them and no table.
/// The account of the test is its own, with a password nobody knows, and is
/// removed again. An account somebody made for a real BI tool is not touched.
Class AdventDesk.Test.BI Extends %UnitTest.TestCase
{

Parameter USER = "advent_bi_unit_test";

Parameter OTHER = "advent_bi_unit_other";

Method TestViews()
{
    do $$$AssertStatusOK(##class(AdventDesk.BI.Views).Create(), "the views can be made again")
    for n = 1:1:$length(##class(AdventDesk.BI.Views).#VIEWS, ",") {
        set view = $piece(##class(AdventDesk.BI.Views).#VIEWS, ",", n)
        do $$$AssertTrue(##class(AdventDesk.BI.Views).Definition(view) '= "", view_" has a definition")
        do $$$AssertTrue(..Count("AdventDesk_BI."_view) >= 0, view_" answers")
    }
    do $$$AssertEquals(##class(AdventDesk.BI.Views).Definition("NoSuchView"), "", "no definition for a view that is not ours")
}

/// A view and the desk count the same thing
Method TestViewsAgreeWithTheDesk()
{
    do $$$AssertStatusOK(##class(AdventDesk.Analytics.Kpi).Synchronize(), "cubes are up to date")

    do $$$AssertEquals(..Count("AdventDesk_BI.Lots"), ..Count("SC_Data.ProductInventory"), "every lot is in the view")
    if ##class(AdventDesk.Analytics.Kpi).Value("InventoryExpired", .expired) {
        do $$$AssertEquals(..Count("AdventDesk_BI.Lots", "status = 'Expired'"), expired, "expired lots, as the KPI InventoryExpired")
    }
    if ##class(AdventDesk.Analytics.Kpi).Value("InventoryExpiringSoon", .value, .tooClose, .lots) {
        do $$$AssertEquals(..Count("AdventDesk_BI.Lots", "status = 'Too close to ship'"), tooClose, "lots too close to ship, as the KPI InventoryExpiringSoon")
    }

    set suppliers = ##class(AdventDesk.API.Suppliers).ListBody()
    do $$$AssertEquals(..Count("AdventDesk_BI.SupplyDeliveries"), suppliers.totals.deliveries, "supply deliveries, as GET /suppliers")
    do $$$AssertEquals(..Count("AdventDesk_BI.SupplyDeliveries", "punctuality = 'On time'"), suppliers.totals.onTime, "on time, as GET /suppliers")
    do $$$AssertEquals(..Count("AdventDesk_BI.SupplyDeliveries", "punctuality = 'Late' AND daysLate < 1"), 0, "a late delivery is at least a day late")
    do $$$AssertEquals(..Count("AdventDesk_BI.SupplyDeliveries", "weekStart IS NULL"), 0, "every delivery has its week")

    set stores = ##class(AdventDesk.API.Stores).ListBody()
    do $$$AssertEquals(..Count("AdventDesk_BI.StoreDeliveries"), stores.totals.delivered, "store deliveries, as GET /stores")
    do $$$AssertEquals(..Count("AdventDesk_BI.StoreDeliveries", "late = 1"), stores.totals.late, "late ones, as GET /stores")
    do $$$AssertEquals(..Count("AdventDesk_BI.StoreDeliveries", "arrival = 'Late'"), stores.totals.late, "the word and the number say the same")

    do $$$AssertEquals(..Count("AdventDesk_BI.HumidityDays", "outlook = 'Not in use'"), 0, "only the days of the forecast in use")
    if ##class(AdventDesk.Analytics.Kpi).Value("HumidityDampDays", .damp) {
        do $$$AssertEquals(..Count("AdventDesk_BI.HumidityDays", "outlook = 'Damp'"), damp, "damp days, as the KPI HumidityDampDays")
    }
    do $$$AssertEquals(..Count("AdventDesk_BI.HumidityReadings"), ..Count("SC_Data.HumidityReading"), "every reading of the own dataset is in the view")
}

/// The account of a BI tool: the views, and nothing of the data behind them
Method TestReader()
{
    set views = ##class(AdventDesk.BI.Views).#VIEWS, role = ##class(AdventDesk.BI.Views).#ROLE
    do $$$AssertStatusNotOK(##class(AdventDesk.BI.Views).EnableReader("no such; name", ..Password()), "a name that is not a plain name is refused")

    do $$$AssertStatusOK(##class(AdventDesk.BI.Views).EnableReader(..#USER, ..Password()), "the account is made")
    do $$$AssertTrue(##class(AdventDesk.BI.Views).HasReader(..#USER), "and it is there")
    do $$$AssertStatusOK(##class(AdventDesk.BI.Views).EnableReader(..#USER, ..Password()), "a second time gives it a new password")
    for n = 1:1:$length(views, ",") {
        do $$$AssertEquals($system.SQL.Security.CheckPrivilege(..#USER, 3, "AdventDesk_BI."_$piece(views, ",", n), "s"), 1, "it may read AdventDesk_BI."_$piece(views, ",", n))
        do $$$AssertEquals($system.SQL.Security.CheckPrivilege(..#USER, 3, "AdventDesk_BI."_$piece(views, ",", n), "d"), 0, "and not delete from it")
    }
    for table = "SC_Data.ProductInventory", "SC_Data.SupplyShipment", "SC_Data.SalesShipment", "SC_Data.Supplier", "SC_Data.HumidityReading", "AdventDesk_Data.WriteOff", "AdventDesk_Data.DeskEvent" {
        do $$$AssertEquals($system.SQL.Security.CheckPrivilege(..#USER, 1, table, "s"), 0, "it may not read the table "_table)
    }
    do ..Account(..#USER, .roles, .resources)
    do $$$AssertEquals(roles, role, "its only role is "_role)
    do $$$AssertEquals(resources, ##class(AdventDesk.BI.Views).DatabaseResource()_":R,%Service_SQL:U", "the role opens an SQL connection and reads the database: no Native API, no web application")

    // An account that was not made for BI tools is left as it is
    do ..MakeOther()
    do $$$AssertStatusNotOK(##class(AdventDesk.BI.Views).EnableReader(..#OTHER, ..Password()), "an account somebody else made is not taken over")
    do $$$AssertStatusNotOK(##class(AdventDesk.BI.Views).DisableReader(..#OTHER), "and not removed")
    do ..Account(..#OTHER, .roles)
    do $$$AssertEquals(roles, "", "it has the roles it had")
    do $$$AssertEquals(##class(AdventDesk.BI.Views).HasReader(..#OTHER), 0, "and is not counted as a reader")
    do ..DeleteOther()

    do $$$AssertStatusOK(##class(AdventDesk.BI.Views).DisableReader(..#USER), "the account is removed")
    do $$$AssertEquals(##class(AdventDesk.BI.Views).HasReader(..#USER), 0, "and it is gone")
    do $$$AssertStatusOK(##class(AdventDesk.BI.Views).DisableReader(..#USER), "removing it twice is no error")
}

/// The dashboard for Apache Superset (superset/dashboard): its datasets name views
/// and columns that are there, and every metric of theirs is SQL that IRIS takes.
/// Superset itself is not started here.
Method TestSupersetDatasets()
{
    set dir = ..SupersetDir()
    if dir = "" {
        do $$$AssertSkipped("this instance was installed without the superset folder")
        quit
    }
    do ..Files(dir, .files)
    set file = "", datasets = 0
    for {
        set file = $order(files(file))
        quit:file=""
        do ..ReadDataset(file, .view, .schema, .columns, .metrics)
        set datasets = datasets + 1
        do $$$AssertEquals(schema, "AdventDesk_BI", ##class(%File).GetFilename(file)_" reads the schema of the views")
        do $$$AssertTrue((","_##class(AdventDesk.BI.Views).#VIEWS_",") [ (","_view_","), view_" is one of the views")
        set missing = ""
        for n = 1:1:$listlength(columns) {
            if ..Count("INFORMATION_SCHEMA.COLUMNS", "TABLE_SCHEMA = 'AdventDesk_BI' AND TABLE_NAME = '"_view_"' AND COLUMN_NAME = '"_$list(columns, n)_"'") '= 1 set missing = missing_" "_$list(columns, n)
        }
        do $$$AssertEquals(missing, "", view_" has the "_$listlength(columns)_" columns of the dataset")
        set metric = ""
        for {
            set metric = $order(metrics(metric), 1, expression)
            quit:metric=""
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT "_expression_" AS answer FROM AdventDesk_BI."_view)
            do $$$AssertTrue(rs.%SQLCODE >= 0, view_"."_metric_" runs: "_expression_$select(rs.%SQLCODE < 0: " ("_rs.%Message_")", 1: ""))
        }
    }
    do $$$AssertEquals(datasets, $length(##class(AdventDesk.BI.Views).#VIEWS, ","), "a dataset for every view")
}

/// The workbook for Tableau (tableau/advent-desk.twb): it reads one of the views,
/// and every column it expects is there, with the type it expects.
/// Tableau itself is not started here.
Method TestTableauWorkbook()
{
    set file = ..TableauWorkbook()
    if file = "" {
        do $$$AssertSkipped("this instance was installed without the tableau folder")
        quit
    }
    do ..ReadWorkbook(file, .schema, .view, .columns)
    do $$$AssertEquals(schema, "AdventDesk_BI", "the workbook reads the schema of the views")
    do $$$AssertTrue((","_##class(AdventDesk.BI.Views).#VIEWS_",") [ (","_view_","), view_" is one of the views")
    set (column, wrong) = "", count = 0
    for {
        set column = $order(columns(column), 1, type)
        quit:column=""
        set count = count + 1
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DATA_TYPE FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ? AND COLUMN_NAME = ?", schema, view, column)
        set found = $select((rs.%SQLCODE = 0) && rs.%Next(): rs.%Get("DATA_TYPE"), 1: "missing")
        if found '= $case(type, "string": "varchar", "datetime": "timestamp", "integer": "integer", "real": "numeric", : type) set wrong = wrong_" "_column_" ("_found_")"
    }
    do $$$AssertTrue(count > 0, "the workbook names the columns it reads")
    do $$$AssertEquals(wrong, "", view_" has the "_count_" columns of the workbook, with their types")
}

/// Where the workbook for Tableau is: next to the own-dataset folder
Method TableauWorkbook() As %String
{
    set own = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    if own = "" quit ""
    set file = ##class(%File).NormalizeFilename("tableau/advent-desk.twb", ##class(%File).ParentDirectoryName(own))
    quit $select(##class(%File).Exists(file): file, 1: "")
}

/// What the workbook says about its data, as far as the test needs it: the view
/// of its one table, and the columns it remembers of it with their Tableau types.
/// The file is XML as tableau/make_workbook.py writes it, an element on a line.
Method ReadWorkbook(file As %String, Output schema As %String, Output view As %String, Output columns)
{
    kill columns
    set (schema, view, name) = ""
    set stream = ##class(%Stream.FileCharacter).%New()
    do stream.LinkToFile(file)
    while 'stream.AtEnd {
        set line = stream.ReadLine()
        if (line [ "<relation ") && (line [ " table='") {
            set table = $piece($piece(line, " table='", 2), "'")
            set schema = $piece($piece(table, "[", 2), "]"), view = $piece($piece(table, "[", 3), "]")
        }
        if line [ "<remote-name>" set name = $piece($piece(line, "<remote-name>", 2), "<")
        if (line [ "<local-type>") && (name '= "") set columns(name) = $piece($piece(line, "<local-type>", 2), "<")
    }
}

/// Where the datasets of the Superset dashboard are: next to the own-dataset folder
Method SupersetDir() As %String
{
    set own = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    if own = "" quit ""
    set dir = ##class(%File).NormalizeDirectory("superset/dashboard/datasets", ##class(%File).ParentDirectoryName(own))
    quit $select(##class(%File).DirectoryExists(dir): dir, 1: "")
}

/// Every .yaml file under a folder
Method Files(dir As %String, ByRef files)
{
    set rs = ##class(%File).FileSetFunc(dir, "*")
    while rs.%Next() {
        if rs.Type = "D" {
            do ..Files(rs.Name, .files)
        } elseif $zconvert($piece(rs.Name, ".", *), "L") = "yaml" {
            set files(rs.Name) = ""
        }
    }
}

/// What a dataset file of a Superset export says, as far as the test needs it.
/// The file is YAML as Superset writes it: a key at the start of a line, and the
/// entries of "columns:" and "metrics:" as lists under it.
Method ReadDataset(file As %String, Output view As %String, Output schema As %String, Output columns As %List, Output metrics)
{
    kill metrics
    set (view, schema, section, metric) = "", columns = ""
    set stream = ##class(%Stream.FileCharacter).%New()
    do stream.LinkToFile(file)
    while 'stream.AtEnd {
        set line = stream.ReadLine()
        if (" -" '[ $extract(line)) && (line [ ":") {
            set section = $piece(line, ":"), value = $zstrip($piece(line, ":", 2, *), "<>W")
            if section = "table_name" set view = value
            if section = "schema" set schema = value
            continue
        }
        set key = $zstrip($piece($translate($extract(line, 1, 2), "-", " ")_$extract(line, 3, *), ":"), "<>W")
        set value = $zstrip($piece(line, ":", 2, *), "<>W")
        if (section = "columns") && (key = "column_name") set columns = columns_$listbuild(value)
        if (section = "metrics") && (key = "metric_name") set metric = value
        if (section = "metrics") && (key = "expression") && (metric '= "") set metrics(metric) = value
    }
}

/// Whatever a test left behind when it failed half way
Method OnAfterAllTests() As %Status
{
    do ##class(AdventDesk.BI.Views).DisableReader(..#USER)
    do ..DeleteOther()
    quit $$$OK
}

Method Count(from As %String, where As %String = "") As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM "_from_$select(where = "": "", 1: " WHERE "_where))
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit -1
    quit +rs.%Get("n")
}

/// A password nobody knows
Method Password() As %String
{
    quit "Aa1"_$translate($system.Encryption.Base64Encode($system.Encryption.GenCryptRand(18)), "+/=", "xyz")
}

Method Account(username As %String, Output roles As %String, Output resources As %String)
{
    set (roles, resources) = "", name = ##class(AdventDesk.BI.Views).#ROLE
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Users).Get(username, .user) set roles = $get(user("Roles"))
    if ##class(Security.Roles).Get(name, .role) set resources = $get(role("Resources"))
}

Method MakeOther()
{
    set password = ..Password()
    new $namespace
    set $namespace = "%SYS"
    if '##class(Security.Users).Exists(..#OTHER) do ##class(Security.Users).Create(..#OTHER, "", password, "Unit test of AdventDesk.Test.BI", "SC", , , 0, 0, "made by somebody else")
}

Method DeleteOther()
{
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Users).Exists(..#OTHER) do ##class(Security.Users).Delete(..#OTHER)
}

}
