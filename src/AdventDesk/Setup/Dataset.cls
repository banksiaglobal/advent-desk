/// Loads the Holiday Rush contest dataset (CSV files) into the SCO data model,
/// the SC_Data tables. The files are downloaded by scripts/fetch-dataset.sh and
/// are never stored in the repository.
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
