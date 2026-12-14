/// The class AdventDesk.Test.DocsSample forwards /sub to. It has no contract, so
/// its documentation is what its routes and methods say.
Class AdventDesk.Test.DocsSampleSub Extends AdventDesk.API.Docs
{

Parameter DOCSVERSION = "0.3.0";

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/ping/:word" Method="GET" Call="Ping"/>
  <Route Url="/" Method="PUT" Call="AdventDesk.Test.DocsSample:List"/>
</Routes>
}

/// Answers with the word it was sent. Nothing is kept.
ClassMethod Ping(word As %String) As %Status
{
    quit $$$OK
}

}
