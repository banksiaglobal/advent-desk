/// Loads the Holiday Rush contest dataset (CSV files) into the SCO data model,
/// the SC_Data tables. The files are downloaded by scripts/fetch-dataset.sh, or by
/// Fetch() when Advent Desk is installed as an IPM package, and are never stored in
/// the repository.
/// 
/// Sixteen of the seventeen files are loaded by the loader that ships with SCO,
/// SC.Core.Util.DataLoader. BOM.csv is loaded here, because the SCO loader looks
/// for "bom.csv" and for header names the contest file does not have.
/// 
/// CSV file                 SC_Data table        rows
/// locations.csv            Location             17
/// carriers.csv             Carrier              3
/// products.csv             Product              24
/// customers.csv            Customer             10
/// suppliers.csv            Supplier             6
/// inventoryThresholds.csv  InventoryThreshold   24
/// productInventory.csv     ProductInventory     120
/// salesOrders.csv          SalesOrder           3620
/// salesOrderLines.csv      SalesOrderLine       7161
/// salesShipments.csv       SalesShipment        4204
/// salesShipmentLines.csv   SalesShipmentLine    6625
/// purchaseOrders.csv       PurchaseOrder        1510
/// purchaseOrderLines.csv   PurchaseOrderLine    2974
/// supplyShipments.csv      SupplyShipment       1777
/// supplyShipmentLines.csv  SupplyShipmentLine   2786
/// demandPlan.csv           DemandPlan           38
/// BOM.csv                  BOM                  39
Class AdventDesk.Setup.Dataset
{

/// Tables the dataset fills, used to check the load
Parameter TABLES = "Location,Carrier,Product,Customer,Supplier,InventoryThreshold,ProductInventory,SalesOrder,SalesOrderLine,SalesShipment,SalesShipmentLine,PurchaseOrder,PurchaseOrderLine,SupplyShipment,SupplyShipmentLine,DemandPlan,BOM";

/// Commit of https://github.com/isc-chlangle/sc-developer-contest-setup the dataset is
/// downloaded from by Fetch(). scripts/fetch-dataset.sh has the same one.
Parameter REF = "90f15b90705043aab2cd79092db925acc3604a62";

/// SHA-256 of every file of the dataset at that commit, as in scripts/dataset.sha256
XData Checksums [ MimeType = text/plain ]
{
840d398e22e3787031881cc6ba788cf7108c64499f54f41ca6bff1e911a77c16  BOM.csv
d695064972435872dfd46cdd3e29888eba22b99d1dc3c247952b970f65859d34  carriers.csv
b81852662e326fd924b3231fe566041f185a6e4264d051e755691530128526f3  customers.csv
a2dba63922291d3984ebfdd737bc74f3830248ce4d3fb9bd367d3c8c4fcd95d3  demandPlan.csv
43ce0abefbb8a17e045eb98ae79722fa1f2767dc8fde9300d0399d1c90497047  inventoryThresholds.csv
d11d1ab784af399a3680ebda2fd6a6583256a9888f6579a7f300c7bbad6e6b45  locations.csv
18791bc28acfb60d9817953a66834a31b1417be0d794702c0a09ca5274315104  productInventory.csv
f94d761d56e7a3d0efee4edc5bdb36565413592c5e1f941d370077978b98de52  products.csv
7a3a2ff748127ff2f2e4744740a2c31e927806a5fd913aa55aa6a8753246de08  purchaseOrderLines.csv
86835e24850b17af4c3d89dbeb044234d479276cff82198ef716b465b89788a3  purchaseOrders.csv
3f3366b587f2eb19a53517fe208662f3e0b62023d812f618ec6ce438ece23496  salesOrderLines.csv
c69f348703a51cf5eddb7a8397734d513f77bf786a12e9806473c65badaad0f1  salesOrders.csv
77244e2237fb9b971f25c6221fa4e8ae69796a2efd84e772ec76907fd8731c53  salesShipmentLines.csv
36029ccddf1173d4a2b91f51c79fbbd0cdad23180e7912ed8c4f27e4f24dc705  salesShipments.csv
dcda6dc4e0ec31760853ec4651e1a1b28d5cb7ed8fd6bd1bbfe87755a12d7db9  suppliers.csv
74df38c647adc75e397775025e56079981e613de021ce441bb2d8fe25ae28967  supplyShipmentLines.csv
e36b47be75ba9384c4f289753d9b31daa949ffcf823e5a4809be90283b7cdf88  supplyShipments.csv
}

/// Downloads the contest dataset into a folder on the IRIS server. For an
/// installation with no shell script around it (IPM); the Docker installation uses
/// scripts/fetch-dataset.sh, which does the same. A file that is already there with
/// the right checksum is kept, a file with a wrong checksum is an error.
ClassMethod Fetch(dir As %String, Output downloaded As %Integer) As %Status
{
    set sc = $$$OK, downloaded = 0
    try {
        set dir = ##class(%File).NormalizeDirectory(dir)
        if '##class(%File).DirectoryExists(dir) && '##class(%File).CreateDirectoryChain(dir) {
            $$$ThrowStatus($$$ERROR($$$GeneralError, "cannot create the folder "_dir))
        }
        set ssl = ..SSLConfig()
        set sums = ##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Checksums").Data
        do sums.Rewind()
        while 'sums.AtEnd {
            set line = $zstrip(sums.ReadLine(), "<>W")
            continue:line=""
            set sum = $piece(line, " ", 1), name = $piece(line, " ", *)
            continue:..Sha256(dir_name)=sum

            set request = ##class(%Net.HttpRequest).%New()
            set request.Server = "raw.githubusercontent.com", request.Https = 1
            set request.SSLConfiguration = ssl, request.Timeout = 60
            // The bytes as they are on the server: the checksum is taken over them
            set request.ReadRawMode = 1
            set part = ##class(%Stream.FileBinary).%New()
            $$$ThrowOnError(part.LinkToFile(dir_name_".part"))
            set request.ResponseStream = part
            $$$ThrowOnError(request.Get("/isc-chlangle/sc-developer-contest-setup/"_..#REF_"/dataset/"_name))
            if request.HttpResponse.StatusCode '= 200 {
                $$$ThrowStatus($$$ERROR($$$GeneralError, name_": HTTP "_request.HttpResponse.StatusCode_" from raw.githubusercontent.com"))
            }
            $$$ThrowOnError(part.%Save())
            kill part, request
            if ..Sha256(dir_name_".part") '= sum {
                do ##class(%File).Delete(dir_name_".part")
                $$$ThrowStatus($$$ERROR($$$GeneralError, name_": the downloaded file does not match its checksum"))
            }
            if '##class(%File).Rename(dir_name_".part", dir_name) {
                $$$ThrowStatus($$$ERROR($$$GeneralError, "cannot write "_dir_name))
            }
            set downloaded = downloaded + 1
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// SHA-256 of a file in lower-case hexadecimal, "" when the file is not there
ClassMethod Sha256(file As %String) As %String
{
    if '##class(%File).Exists(file) quit ""
    set stream = ##class(%Stream.FileBinary).%New()
    if $$$ISERR(stream.LinkToFile(file)) quit ""
    set hash = $system.Encryption.SHAHashStream(256, stream, .sc)
    if $$$ISERR(sc) quit ""
    set hex = ""
    for i = 1:1:$length(hash) set hex = hex_$translate($justify($zhex($ascii(hash, i)), 2), " ", "0")
    quit $zconvert(hex, "L")
}

/// Name of a TLS configuration for outgoing HTTPS, created when it is missing
ClassMethod SSLConfig() As %String [ Private ]
{
    new $namespace
    set $namespace = "%SYS"
    set name = "AdventDesk"
    if '##class(Security.SSLConfigs).Exists(name) $$$ThrowOnError(##class(Security.SSLConfigs).Create(name))
    quit name
}

/// True when the contest data is already in SC_Data
ClassMethod IsLoaded() As %Boolean
{
    quit (..Count("Product") > 0) && (..Count("ProductInventory") > 0)
}

/// Number of rows in an SC_Data table, -1 when the table cannot be read
ClassMethod Count(table As %String) As %Integer
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM SC_Data."_table)
    if rs.%SQLCODE < 0 quit -1
    do rs.%Next()
    quit +rs.%GetData(1)
}

/// Loads the dataset once. Does nothing when data is already there,
/// and only warns when the files are missing.
ClassMethod LoadIfEmpty(dir As %String = "") As %Status
{
    if ..IsLoaded() {
        write !, "[dataset] already loaded, ", ..Count("ProductInventory"), " lots in SC_Data.ProductInventory"
        // An installation that stopped at the cube build finishes it on the next start
        if ##class(AdventDesk.Config).Get("cubesBuilt") = "" quit ..BuildCubes()
        quit $$$OK
    }
    if dir = "" {
        write !, "[dataset] no dataset folder given, skipping the data load"
        quit $$$OK
    }
    set dir = ##class(%File).NormalizeDirectory(dir)
    if '##class(%File).Exists(dir_"products.csv") {
        write !, "[dataset] WARNING: no CSV files in ", dir, ", skipping the data load"
        quit $$$OK
    }
    quit ..Load(dir)
}

/// Loads every CSV file of the dataset from dir into SC_Data
ClassMethod Load(dir As %String) As %Status
{
    set sc = $$$OK
    try {
        set dir = ##class(%File).NormalizeDirectory(dir)
        write !, "[dataset] loading from ", dir, !
        $$$ThrowOnError(##class(SC.Core.Util.DataLoader).LoadData(dir))
        $$$ThrowOnError(..LoadBOM(dir_"BOM.csv"))

        // The SCO loader reports success even when a file fails, so check every table
        set empty = ""
        for i = 1:1:$length(..#TABLES, ",") {
            set table = $piece(..#TABLES, ",", i)
            set n = ..Count(table)
            write !, "[dataset] ", table, ": ", n
            if n < 1 set empty = empty_$select(empty = "":"", 1:", ")_table
        }
        if empty '= "" {
            $$$ThrowStatus($$$ERROR($$$GeneralError, "No rows were loaded into: "_empty))
        }

        $$$ThrowOnError(..BuildCubes())
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Builds the SCO analytics cubes with SCO's own task. SCO synchronises the cubes
/// every minute (SC_MasterTask) and holds their lock while it does, so a build that
/// meets it fails with "Unable to obtain the lock on cube". The build is therefore
/// tried again a few times before giving up.
ClassMethod BuildCubes(attempts As %Integer = 6, pause As %Integer = 10) As %Status
{
    set sc = $$$OK
    for attempt = 1:1:attempts {
        write !, "[dataset] building SCO analytics cubes", $select(attempt > 1: ", attempt "_attempt, 1: "")
        try {
            set sc = ##class(SC.Core.Tasks.BuildCubes).%New().OnTask()
        } catch ex {
            set sc = ex.AsStatus()
        }
        quit:$$$ISOK(sc)
        write !, "[dataset] cube build failed: ", $system.Status.GetOneErrorText(sc)
        if attempt < attempts hang pause
    }
    if $$$ISOK(sc) do ##class(AdventDesk.Config).Set("cubesBuilt", $zdatetime($ztimestamp, 3, 1))
    quit sc
}

/// Loads BOM.csv into SC_Data.BOM.
/// Header: bomid,ProductId,ItemId,Parent Item Id,Quantity,Unit of Measure,Is Alternate,SubstituteFor
ClassMethod LoadBOM(file As %String) As %Status
{
    set sc = $$$OK
    try {
        set stream = ##class(%Stream.FileCharacter).%New()
        set stream.TranslateTable = "UTF8"
        $$$ThrowOnError(stream.LinkToFile(file))

        // Drop control characters and a UTF-8 byte order mark, if any
        set header = ..SplitCsvLine($translate($zstrip(stream.ReadLine(), "*C"), $char(65279)))
        for i = 1:1:$listlength(header) {
            set col($zconvert($zstrip($list(header, i), "*W"), "L")) = i
        }
        for name = "bomid", "productid", "itemid", "quantity" {
            if '$data(col(name)) $$$ThrowStatus($$$ERROR($$$GeneralError, "BOM.csv has no '"_name_"' column"))
        }

        set stmt = ##class(%SQL.Statement).%New()
        $$$ThrowOnError(stmt.%Prepare("INSERT INTO SC_Data.BOM (uid, productId, itemId, parentItemId, quantity, unitOfMeasure, isAlternate, substituteFor) VALUES (?,?,?,?,?,?,?,?)"))

        set loaded = 0
        while 'stream.AtEnd {
            set line = $zstrip(stream.ReadLine(), "*C")
            continue:line=""
            set row = ..SplitCsvLine(line)
            set uid = ..Cell(row, .col, "bomid")
            continue:uid=""
            set isAlternate = $case($zconvert(..Cell(row, .col, "isalternate"), "U"), "YES":1, "Y":1, "TRUE":1, "1":1, :0)
            set rs = stmt.%Execute(uid, ..Cell(row, .col, "productid"), ..Cell(row, .col, "itemid"), ..Cell(row, .col, "parentitemid"), ..Cell(row, .col, "quantity"), ..Cell(row, .col, "unitofmeasure"), isAlternate, ..Cell(row, .col, "substitutefor"))
            // -119: the uid is already there, fine on a second run
            if (rs.%SQLCODE < 0) && (rs.%SQLCODE '= -119) {
                $$$ThrowStatus($$$ERROR($$$GeneralError, "BOM row "_uid_": SQLCODE "_rs.%SQLCODE_" "_rs.%Message))
            }
            if rs.%SQLCODE = 0 set loaded = loaded + 1
        }
        write !, loaded, " Rows Affected", !, "BOM Loaded."
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Value of a named column in a parsed CSV row, "" when the file has no such column
ClassMethod Cell(row As %List, ByRef col, name As %String) As %String [ Private ]
{
    if '$data(col(name)) quit ""
    quit $zstrip($listget(row, col(name)), "<>W")
}

/// Splits one CSV line into a $LIST, honouring double quotes
ClassMethod SplitCsvLine(line As %String) As %List
{
    set result = "", value = "", quoted = 0
    for i = 1:1:$length(line) {
        set ch = $extract(line, i)
        if quoted {
            if ch = """" {
                if $extract(line, i + 1) = """" { set value = value_"""", i = i + 1 }
                else { set quoted = 0 }
            } else {
                set value = value_ch
            }
        } elseif ch = """" {
            set quoted = 1
        } elseif ch = "," {
            set result = result_$listbuild(value), value = ""
        } else {
            set value = value_ch
        }
    }
    quit result_$listbuild(value)
}

}
