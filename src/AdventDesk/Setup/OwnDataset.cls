/// Loads the Advent Desk own dataset (the files in own-dataset/) into SCO.
/// 
/// humidity-history.csv goes into HumidityReading, an object this class adds to the
/// SCO data model through SCO's own data model API. SCO generates the class
/// SC.Data.HumidityReading, the table SC_Data.HumidityReading and the REST API
/// /api/SC/scdata/v1/humidityreadings for it. The readings are loaded on every
/// installation; a reading that is already there is left alone.
/// 
/// past-cases.csv is the casebook of earlier seasons: what went wrong and what was
/// done about it. It goes into AdventDesk_Data.PastCase with a vector for every
/// case (AdventDesk.Issues.Similar), on every installation.
/// 
/// lots.csv holds lots with expiration dates around every edge of the next-lot rule.
/// They are extra stock, so they are loaded only when asked for: LoadLotsNow().
/// 
/// Nothing here deletes or changes a record of SCO that exists.
Class AdventDesk.Setup.OwnDataset
{

/// Name of our object in the SCO data model
Parameter OBJECT = "HumidityReading";

/// The class SCO generates for the object
Parameter OBJECTCLASS = "SC.Data.HumidityReading";

/// Folder of the dataset below the application folder
Parameter FOLDER = "own-dataset";

/// The humidity object and its readings. appDir is where the repository is on the
/// server. Without the folder nothing is done: the package can be installed alone.
ClassMethod Load(appDir As %String = "", Output loaded As %Integer) As %Status
{
    set loaded = 0
    set dir = ..Dir(appDir)
    if dir = "" {
        write !, "[own dataset] no ", ..#FOLDER, " folder, skipped"
        quit $$$OK
    }
    // Remembered for the tests and for LoadLotsNow()
    do ##class(AdventDesk.Config).Set("ownDatasetDir", dir)
    set sc = ..EnsureObject(.created)
    if $$$ISERR(sc) quit sc
    if created write !, "[own dataset] object ", ..#OBJECT, " added to the SCO data model"
    set sc = ..LoadHumidity(dir_"humidity-history.csv", .loaded)
    if $$$ISERR(sc) quit sc
    write !, "[own dataset] ", loaded, " humidity reading(s) loaded, ", ..Count(), " in SC_Data.", ..#OBJECT
    set sc = ##class(AdventDesk.Issues.Similar).LoadCasebook(dir_"past-cases.csv", .cases)
    if $$$ISERR(sc) quit sc
    write !, "[own dataset] ", cases, " past case(s) loaded for the search of similar cases"
    quit $$$OK
}

/// The dataset folder with a trailing slash, "" when it is not there
ClassMethod Dir(appDir As %String = "") As %String
{
    if appDir = "" quit ""
    set dir = ##class(%File).NormalizeDirectory(..#FOLDER, appDir)
    quit $select(##class(%File).DirectoryExists(dir): dir, 1: "")
}

/// The dataset folder the last installation loaded from, "" when there was none
ClassMethod KnownDir() As %String
{
    set dir = ##class(AdventDesk.Config).Get("ownDatasetDir")
    quit $select((dir '= "") && ##class(%File).DirectoryExists(dir): dir, 1: "")
}

/// True when the humidity object is in the SCO data model
ClassMethod HasObject() As %Boolean
{
    quit ##class(%Dictionary.CompiledClass).%ExistsId(..#OBJECTCLASS)
}

/// Number of humidity readings in SCO
ClassMethod Count() As %Integer
{
    if '..HasObject() quit 0
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data."_..#OBJECT)
    if (rs.%SQLCODE < 0) || 'rs.%Next() quit 0
    quit +rs.%Get("n")
}

/// The definition of the object, as the SCO data model API takes it.
/// SCO adds uid, recordCreatedTime and lastUpdatedTime by itself.
/// SCO refuses a description with a colon, an underscore or a hyphen in it
/// ("Invalid description"), so the texts do without them.
ClassMethod Definition() As %DynamicObject
{
    set definition = {"objectName": (..#OBJECT), "attributes": []}
    set definition.description = "Air humidity at a location, one record per hour and source. Added by Advent Desk. The history comes from its own dataset, the forecast from the weather production."
    do definition.attributes.%Push({"name": "locationId", "dataType": "String", "maxLength": 128, "required": 1, "description": "Location the reading belongs to, a uid of the Location object"})
    do definition.attributes.%Push({"name": "readingTime", "dataType": "DateTime", "required": 1, "description": "Start of the hour the reading is for, UTC"})
    do definition.attributes.%Push({"name": "relativeHumidity", "dataType": "Numeric", "required": 1, "description": "Relative humidity of the air, percent"})
    do definition.attributes.%Push({"name": "temperature", "dataType": "Numeric", "required": 0, "description": "Air temperature, degrees Celsius"})
    do definition.attributes.%Push({"name": "dewPoint", "dataType": "Numeric", "required": 0, "description": "Dew point, degrees Celsius"})
    do definition.attributes.%Push({"name": "precipitation", "dataType": "Numeric", "required": 0, "description": "Rain and snow in the hour, millimetres"})
    do definition.attributes.%Push({"name": "kind", "dataType": "String", "maxLength": 32, "required": 1, "description": "history for what the weather was, forecast for what it is expected to be"})
    do definition.attributes.%Push({"name": "source", "dataType": "String", "maxLength": 64, "required": 0, "description": "Where the reading comes from, for example the archive of Open Meteo"})
    quit definition
}

/// Adds the humidity object to the SCO data model when it is not there yet
ClassMethod EnsureObject(Output created As %Boolean) As %Status
{
    quit ..Ensure(..Definition(), ..#OBJECTCLASS, .created)
}

/// Adds an object to the SCO data model through SCO's own data model API, unless
/// the class SCO generates for it is there already
ClassMethod Ensure(definition As %DynamicObject, class As %String, Output created As %Boolean) As %Status
{
    set created = 0
    if ##class(%Dictionary.CompiledClass).%ExistsId(class) quit $$$OK
    set sc = $$$OK, name = definition.objectName
    // The SCO API implementation expects a web request around it and prints to the
    // current device, so it gets stand-ins for both
    new %request, %response
    set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
    set device = $io, null = ##class(%Device).GetNullDevice()
    open null
    use null
    try {
        set answer = ##class(scmodelAPI.impl).CreateCustomObject(definition)
    } catch ex {
        set sc = ex.AsStatus()
    }
    use device
    close null
    if $$$ISERR(sc) quit sc
    if '##class(%Dictionary.CompiledClass).%ExistsId(class) {
        quit $$$ERROR($$$GeneralError, "SCO did not create the object "_name_": "_$select($isobject(answer): answer.%ToJSON(), 1: answer))
    }
    set created = 1
    quit $$$OK
}

/// Loads humidity-history.csv. Header:
/// ReadingTime,LocationId,RelativeHumidity,Temperature,DewPoint,Precipitation
/// The uid of a reading is made of its kind, location and hour, so loading the
/// file again adds nothing.
ClassMethod LoadHumidity(file As %String, Output loaded As %Integer, kind As %String = "history", source As %String = "open-meteo-archive") As %Status
{
    set loaded = 0
    set sc = $$$OK
    try {
        $$$ThrowOnError(..OpenCsv(file, .stream, .col))
        for name = "readingtime", "locationid", "relativehumidity" {
            if '$data(col(name)) $$$ThrowStatus($$$ERROR($$$GeneralError, file_" has no '"_name_"' column"))
        }

        // What is there already
        set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data."_..#OBJECT)
        if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message))
        while rs.%Next() { set known(rs.%Get("uid")) = "" }

        set stmt = ##class(%SQL.Statement).%New()
        $$$ThrowOnError(stmt.%Prepare("INSERT INTO SC_Data."_..#OBJECT_" (uid, locationId, readingTime, relativeHumidity, temperature, dewPoint, precipitation, kind, source) VALUES (?,?,?,?,?,?,?,?,?)"))
        while 'stream.AtEnd {
            set line = $zstrip(stream.ReadLine(), "*C")
            continue:line=""
            set row = ##class(AdventDesk.Setup.Dataset).SplitCsvLine(line)
            set time = ..Cell(row, .col, "readingtime"), location = ..Cell(row, .col, "locationid")
            continue:(time="")||(location="")
            set uid = ..ReadingUid(kind, location, time)
            continue:$data(known(uid))
            set rs = stmt.%Execute(uid, location, time, ..Cell(row, .col, "relativehumidity"), ..Cell(row, .col, "temperature"), ..Cell(row, .col, "dewpoint"), ..Cell(row, .col, "precipitation"), kind, source)
            if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$GeneralError, "Humidity reading "_uid_": SQLCODE "_rs.%SQLCODE_" "_rs.%Message))
            set known(uid) = "", loaded = loaded + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The uid of a reading: hum-history-LOC-WARE-001-20261001T0000Z
ClassMethod ReadingUid(kind As %String, location As %String, time As %String) As %String
{
    quit "hum-"_kind_"-"_location_"-"_$translate($extract(time, 1, 10), "-")_"T"_$translate($extract(time, 12, 16), ":")_"Z"
}

/// Loads lots.csv into SC_Data.ProductInventory, in the format of the contest file:
/// id,LocationId,ProductId,Quantity,UoM,ExpirationDate
/// A lot that is already there is left as it is, whatever happened to it since.
/// The lots are extra stock: every number of the application changes with them, and
/// they cannot be taken out again. Hence only on request.
ClassMethod LoadLots(file As %String = "", Output loaded As %Integer) As %Status
{
    set loaded = 0
    set sc = $$$OK
    try {
        $$$ThrowOnError(..OpenCsv(file, .stream, .col))
        for name = "id", "locationid", "productid", "quantity", "expirationdate" {
            if '$data(col(name)) $$$ThrowStatus($$$ERROR($$$GeneralError, file_" has no '"_name_"' column"))
        }
        set stmt = ##class(%SQL.Statement).%New()
        $$$ThrowOnError(stmt.%Prepare("INSERT INTO SC_Data.ProductInventory (uid, siteLocationId, productId, quantity, quantityUom, expirationDate) SELECT ?,?,?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM SC_Data.ProductInventory WHERE uid = ?)"))
        while 'stream.AtEnd {
            set line = $zstrip(stream.ReadLine(), "*C")
            continue:line=""
            set row = ##class(AdventDesk.Setup.Dataset).SplitCsvLine(line)
            set uid = ..Cell(row, .col, "id")
            continue:uid=""
            set rs = stmt.%Execute(uid, ..Cell(row, .col, "locationid"), ..Cell(row, .col, "productid"), ..Cell(row, .col, "quantity"), ..Cell(row, .col, "uom"), ..Cell(row, .col, "expirationdate"), uid)
            if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$GeneralError, "Lot "_uid_": SQLCODE "_rs.%SQLCODE_" "_rs.%Message))
            set loaded = loaded + rs.%ROWCOUNT
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Loads the lots of the own dataset now and tells the lot cube about them.
/// For the terminal:
///   docker compose exec -T sco iris session IRIS -U SC '##class(AdventDesk.Setup.OwnDataset).LoadLotsNow()'
ClassMethod LoadLotsNow()
{
    set dir = ..KnownDir()
    if dir = "" {
        write !, "[own dataset] the ", ..#FOLDER, " folder is not known, run the installation first", !
        quit
    }
    set sc = ..LoadLots(dir_"lots.csv", .loaded)
    if $$$ISERR(sc) {
        write !, "[own dataset] ", $system.Status.GetOneErrorText(sc), !
        quit
    }
    do ##class(AdventDesk.Analytics.Kpi).SynchronizeLots()
    write !, "[own dataset] ", loaded, " lot(s) added to SC_Data.ProductInventory", !
}

/// Opens a CSV file and reads its header: col(lower-case name without spaces) = position
ClassMethod OpenCsv(file As %String, Output stream As %Stream.FileCharacter, Output col) As %Status
{
    kill col
    if '##class(%File).Exists(file) quit $$$ERROR($$$GeneralError, "No file "_file)
    set stream = ##class(%Stream.FileCharacter).%New()
    set stream.TranslateTable = "UTF8"
    set sc = stream.LinkToFile(file)
    if $$$ISERR(sc) quit sc
    // Drop control characters and a UTF-8 byte order mark, if any
    set header = ##class(AdventDesk.Setup.Dataset).SplitCsvLine($translate($zstrip(stream.ReadLine(), "*C"), $char(65279)))
    for i = 1:1:$listlength(header) {
        set col($zconvert($zstrip($list(header, i), "*W"), "L")) = i
    }
    quit $$$OK
}

/// Value of a named column in a parsed CSV row, "" when the file has no such column
ClassMethod Cell(row As %List, ByRef col, name As %String) As %String
{
    if '$data(col(name)) quit ""
    quit $zstrip($listget(row, col(name)), "<>W")
}

}
