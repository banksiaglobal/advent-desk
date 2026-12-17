/// Tests of what the sign-in screen is told before anybody has signed in
/// (AdventDesk.API.Public): when the account of the server is shown and when it
/// is not, what the answer holds, and how the installer set the application up.
/// The decision takes the account and the flag as arguments, so no test changes
/// the environment of the server.
Class AdventDesk.Test.Welcome Extends %UnitTest.TestCase
{

Parameter API = "AdventDesk.API.Public";

/// The answer for an account and a flag, as the text that goes out
ClassMethod Text(user As %String, password As %String, flag As %String = "") As %String [ CodeMode = expression ]
{
$classmethod(..#API, "Answer", user, password, flag).%ToJSON()
}

Method TestPublished()
{
    set user = $parameter(..#API, "DEMOUSER"), password = $parameter(..#API, "DEMOPASSWORD")
    do $$$AssertEquals(user_"|"_password, "sam|cookies-before-coffee", "the published account is the one of .env.example")
    do $$$AssertEquals(..Text(user, password), "{""app"":""advent-desk"",""demo"":{""user"":""sam"",""password"":""cookies-before-coffee""}}", "with no flag the published account is shown")
    do $$$AssertEquals(..Text("", password), ..Text(user, password), "without a name the account is the one the installer makes")
    do $$$AssertEquals(..Text(user, password, "  "), ..Text(user, password), "a flag of blanks is no flag")
}

Method TestChanged()
{
    set user = $parameter(..#API, "DEMOUSER"), password = $parameter(..#API, "DEMOPASSWORD")
    set hidden = "{""app"":""advent-desk"",""demo"":null}"
    do $$$AssertEquals(..Text(user, "a-password-of-my-own"), hidden, "a changed password is not given away")
    do $$$AssertEquals(..Text(user, password_" "), hidden, "nor one that differs by a blank")
    do $$$AssertEquals(..Text(user, $zconvert(password, "U")), hidden, "or by the case")
    do $$$AssertEquals(..Text("mary", password), hidden, "another name with the published password is not the published account")
    do $$$AssertEquals(..Text("Sam", password), hidden, "the name is compared to the letter as well")
}

Method TestFlag()
{
    set user = $parameter(..#API, "DEMOUSER"), password = $parameter(..#API, "DEMOPASSWORD")
    set hidden = "{""app"":""advent-desk"",""demo"":null}"
    do $$$AssertEquals(..Text(user, "a-password-of-my-own", "1"), "{""app"":""advent-desk"",""demo"":{""user"":""sam"",""password"":""a-password-of-my-own""}}", "1 shows a changed password: a public demo with a password of its own")
    do $$$AssertEquals(..Text("guest", "open-house", " 1 "), "{""app"":""advent-desk"",""demo"":{""user"":""guest"",""password"":""open-house""}}", "and another name")
    do $$$AssertEquals(..Text(user, password, "0"), hidden, "0 hides the published account")
    do $$$AssertEquals(..Text(user, "a-password-of-my-own", "0"), hidden, "and a changed one")
    set shown = ""
    for flag = "true", "YES", "on", "false", "no", "off", "maybe", "2", "-1" {
        set shown = shown_$classmethod(..#API, "Shown", user, password, flag)
    }
    do $$$AssertEquals(shown, "111000000", "true, yes and on are a yes; anything that is not a plain yes is a no")
}

Method TestNoPassword()
{
    set user = $parameter(..#API, "DEMOUSER")
    set hidden = "{""app"":""advent-desk"",""demo"":null}"
    do $$$AssertEquals(..Text(user, ""), hidden, "without a password there is no account to show")
    do $$$AssertEquals(..Text(user, "", "1"), hidden, "whatever the flag says")
    do $$$AssertEquals(..Text("", "", "1"), hidden, "and without a name too")
}

/// Nothing else about the server is in the answer, and a password is a text
Method TestShape()
{
    set user = $parameter(..#API, "DEMOUSER"), password = $parameter(..#API, "DEMOPASSWORD")
    for flag = "", "0" {
        set answer = $classmethod(..#API, "Answer", user, password, flag), keys = ""
        set iterator = answer.%GetIterator()
        while iterator.%GetNext(.key) { set keys = keys_key_"," }
        do $$$AssertEquals(keys, "app,demo,", "the answer holds app and demo, and nothing else"_$select(flag = "": "", 1: ", also when the account is hidden"))
    }
    set demo = $classmethod(..#API, "Answer", user, password).demo, keys = ""
    set iterator = demo.%GetIterator()
    while iterator.%GetNext(.key) { set keys = keys_key_"," }
    do $$$AssertEquals(keys, "user,password,", "the account is a name and a password")
    do $$$AssertEquals(..Text("42", "20261224", "1"), "{""app"":""advent-desk"",""demo"":{""user"":""42"",""password"":""20261224""}}", "a name and a password of digits stay texts")
    // Quotes, a backslash, a new line and a letter outside ASCII come back as they went in
    set odd = "snow ""and"" \ice/ "_$char(10, 233, 10052)
    do $$$AssertEquals({}.%FromJSON(..Text(user, odd, "1")).demo.password, odd, "a password with quotes and a backslash is still JSON")
}

/// One route, a GET, and nothing else is served there
Method TestOneRoute()
{
    set map = ##class(%Dictionary.CompiledXData).%OpenId(..#API_"||UrlMap")
    do $$$AssertTrue($isobject(map), "the class has a UrlMap")
    if '$isobject(map) quit
    set text = map.Data.Read(10000)
    do $$$AssertEquals($length(text, "<Route ") - 1, 1, "with one route")
    do $$$AssertTrue(text [ "<Route Url=""/welcome"" Method=""GET"" Call=""Welcome""/>", "GET /welcome")
    do $$$AssertEquals(($length(text, "<Map ") - 1), 0, "and nothing is forwarded elsewhere")
    do $$$AssertEquals($parameter(..#API, "UseSession"), 0, "a request starts no session")
}

/// What the installer made: an application without an account whose one role
/// reads the database of the namespace and can write nothing
Method TestApplication()
{
    set installer = "AdventDesk.Setup.Installer"
    set url = $parameter(..#API, "URL"), role = $parameter(installer, "WELCOMEROLE"), ns = $namespace
    do $$$AssertEquals(url, "/api/advent-desk/public/v1", "the application is next to the API")
    set database = $piece(##class(%SYS.Namespace).GetGlobalDest(ns, "^AdventDesk.Supplier"), "^", 2)
    new $namespace
    set $namespace = "%SYS"
    if '##class(Security.Applications).Exists(url) {
        set $namespace = ns
        do $$$AssertTrue(1, "the installer has not made the application on this server")
        quit
    }
    set sc = ##class(Security.Applications).Get(url, .app)
    set sc2 = ##class(Security.Roles).Get(role, .made)
    set resource = ##class(SYS.Database).%OpenId(database).ResourceName
    set $namespace = ns
    do $$$AssertStatusOK(sc, "the application is there")
    do $$$AssertEquals(app("DispatchClass")_"|"_app("NameSpace"), ..#API_"|"_ns, "it answers with the class, in this namespace")
    do $$$AssertEquals(app("AutheEnabled"), 64, "it asks for no account, and takes none")
    do $$$AssertEquals(app("MatchRoles"), ":"_role, "it lends one role")
    do $$$AssertStatusOK(sc2, "the role is there")
    do $$$AssertEquals($get(made("Resources")), resource_":R", "the role reads the database of the namespace and writes nothing")
    do $$$AssertEquals($get(made("GrantedRoles")), "", "and holds no other role")
    do $$$AssertNotEquals(role, $parameter(installer, "REPLYROLE"), "it is not the role of the supplier door, which writes")
}

}
