/// What the sign-in screen may know before anybody has signed in: the web
/// application /api/advent-desk/public/v1. It asks for no account and has one
/// route:
///
///   GET /welcome   {"app":"advent-desk","demo":{"user":"sam","password":"..."}}
///                  or {"app":"advent-desk","demo":null}
///
/// "demo" is the account of this server when that account is a public one, so
/// that the screen can offer "Sign in as Sam" and a first visitor does not have
/// to look the password up in the README. The server decides, from its
/// environment (.env):
///
///   ADVENT_DESK_SHOW_ACCOUNT empty   shown only while ADVENT_DESK_USER and
///                                    ADVENT_DESK_PASSWORD are the published
///                                    defaults of .env.example
///   ADVENT_DESK_SHOW_ACCOUNT=1       always shown: a public demo with a
///                                    password of its own
///   ADVENT_DESK_SHOW_ACCOUNT=0       never shown
///
/// So a server whose password was changed never gives it away unless it is told
/// to, and a plain `docker compose up -d` shows the account with no setting.
/// Nothing else is served here and nothing else about the server is in the
/// answer. No body is read, no parameter changes the answer, and nothing is
/// written: the role the application lends (see AdventDesk.Setup.Installer) can
/// only read.
Class AdventDesk.API.Public Extends %CSP.REST
{

/// Where the application is
Parameter URL = "/api/advent-desk/public/v1";

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter UseSession = 0;

/// The account of a local stack as the repository publishes it: the defaults of
/// .env.example, docker-compose.yml and the README. They are no secret, and they
/// are the only account that is shown without being told to.
/// scripts/module-check.sh compares the two with .env.example and docker-compose.yml.
Parameter DEMOUSER = "sam";

Parameter DEMOPASSWORD = "cookies-before-coffee";

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/welcome" Method="GET" Call="Welcome"/>
</Routes>
}

/// The account comes from where the installer takes it to make the user: the
/// environment of the server, and nowhere else
ClassMethod Welcome() As %Status
{
    set answer = ..Answer($system.Util.GetEnviron("ADVENT_DESK_USER"), $system.Util.GetEnviron("ADVENT_DESK_PASSWORD"), $system.Util.GetEnviron("ADVENT_DESK_SHOW_ACCOUNT"))
    quit ..Send(answer)
}

/// The answer for an account and a value of ADVENT_DESK_SHOW_ACCOUNT. Without a
/// name the account is the one the installer makes then.
ClassMethod Answer(user As %String, password As %String, flag As %String = "") As %DynamicObject
{
    if user = "" set user = ##class(AdventDesk.Setup.Installer).#APPUSER
    set answer = {"app": "advent-desk"}
    if ..Shown(user, password, flag) {
        set demo = {}
        // As texts, also a password of digits only
        do demo.%Set("user", user, "string"), demo.%Set("password", password, "string")
        set answer.demo = demo
    } else {
        do answer.%Set("demo", "", "null")
    }
    quit answer
}

/// May this account be shown to somebody who has not signed in? Without a
/// password there is no account, whatever the flag says. With the flag empty:
/// only the published account, to the letter. Otherwise the flag decides, and a
/// value that is not a plain yes is a no.
ClassMethod Shown(user As %String, password As %String, flag As %String = "") As %Boolean
{
    if password = "" quit 0
    set flag = $zconvert($zstrip(flag, "<>W"), "L")
    if flag = "" quit (user = ..#DEMOUSER) && (password = ..#DEMOPASSWORD)
    quit ''$listfind($listbuild("1", "true", "yes", "on"), flag)
}

ClassMethod Send(body As %DynamicObject, status As %String = "200 OK") As %Status
{
    set %response.Status = status, %response.ContentType = "application/json", %response.CharSet = "utf-8"
    // The answer is the one of this moment: no browser and no proxy keeps a password
    do %response.SetHeader("Cache-Control", "no-store")
    do body.%ToJSON()
    quit $$$OK
}

/// Unhandled errors answer in the JSON shape of the API, and say nothing of the inside
ClassMethod Http500(ex As %Exception.AbstractException) As %Status
{
    quit ..Send({"error": {"code": "internal", "message": "The request could not be answered."}}, "500 Internal Server Error")
}

}
