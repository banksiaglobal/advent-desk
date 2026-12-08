/// GET /report.pdf: the morning report as a PDF file. See AdventDesk.Report.Morning.
Class AdventDesk.API.Report Extends AdventDesk.API.Base
{

ClassMethod Pdf() As %Status
{
    set pdf = ##class(AdventDesk.Report.Morning).Pdf()
    set %response.Status = "200 OK"
    set %response.ContentType = "application/pdf"
    // The file is ASCII and goes out as it is
    set %response.CharSet = ""
    do %response.SetHeader("Content-Disposition", "attachment; filename="""_##class(AdventDesk.Report.Morning).FileName()_"""")
    write pdf
    quit $$$OK
}

}
