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
