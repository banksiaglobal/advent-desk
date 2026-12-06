SC.Core.Util.DataLoader cannot load the contest BOM.csv and reports success

## Summary

`SC.Core.Util.DataLoader` is the loader that ships with SCO for the CSV files of the
sample dataset. With the dataset of the Holiday Rush contest:

1. `LoadData(dir)` loads 16 files and never calls `LoadBOM`, so `SC_Data.BOM` stays empty.
2. `LoadBOM(dir)` called directly cannot read the contest file, for three reasons:
   it opens `bom.csv` (the file is `BOM.csv`), it expects the header names
   `ParentItemId`, `UnitofMeasure`, `IsAlternate` (the file has `Parent Item Id`,
   `Unit of Measure`, `Is Alternate`), and it puts the `Is Alternate` values `NO` /
   `YES` into a BIT column.
3. In every one of these cases the method prints `BOM Loaded.` and returns `$$$OK`.
   The same holds for the other loaders: `LoadData` on a folder that does not exist
   prints `Locations Loaded.`, `Carriers Loaded.` and so on, and returns `$$$OK`.

A caller that checks the returned status, as an installer does, cannot find out that
nothing was loaded.

## Environment

SCO Community Edition 1.7.3, image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(IRIS 2026.1 Build 234U, ARM64 container, Docker Desktop on macOS). Plain image, no
other code installed. Dataset: `dataset/` of
https://github.com/isc-chlangle/sc-developer-contest-setup.

## Steps to reproduce

```bash
docker run -d --name sco-bugs -v "$PWD/dataset:/dataset:ro" containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
docker exec sco-bugs sh -c 'mkdir -p /tmp/ds && cp /dataset/BOM.csv /tmp/ds/'
docker exec -it sco-bugs iris session IRIS -U SC
```

```objectscript
set sc=##class(SC.Core.Util.DataLoader).LoadData("/dataset/") write !,"status: ",sc
set sc=##class(SC.Core.Util.DataLoader).LoadBOM("/tmp/ds/") write !,"status: ",sc
set sc=##class(SC.Core.Util.DataLoader).LoadBOM("/dataset/") write !,"status: ",sc
set sc=##class(SC.Core.Util.DataLoader).LoadData("/nowhere/") write !,"status: ",sc
```

and then in SQL: `select count(*) from SC_Data.BOM`.

## Actual result

`LoadData("/dataset/")` prints sixteen blocks from `Locations Loaded.` to
`Demand Plan Loaded.`, none for the bill of materials, and returns 1.

`LoadBOM("/tmp/ds/")` (a Linux folder, file names are case-sensitive):

```
[SQLCODE: <-400>:<Fatal error occurred>]
[%msg: <FileNotFoundException: /tmp/ds/bom.csv (No such file or directory)>]
[LOAD DATA's %SQL_Diag.Result.ID: <n>]
0 Rows Affected
BOM Loaded.
status: 1
```

`LoadBOM("/dataset/")` (a folder mounted from macOS, where `bom.csv` finds `BOM.csv`):

```
[SQLCODE: <-400>:<Fatal error occurred>]
[%msg: <LoaderException: Invalid VALUE column, 'parentitemid' is not defined in header>]
[LOAD DATA's %SQL_Diag.Result.ID: <n>]
0 Rows Affected
BOM Loaded.
status: 1
```

The `LOAD DATA` command recorded in `%SQL_Diag.Message` selects
`["bomid","ProductId","ItemId","ParentItemId","Quantity","UnitofMeasure","IsAlternate","SubstituteFor"]`
from `bom.csv`.

With the file renamed to `bom.csv` and the header changed to those names, the fatal
error goes away, and all 39 rows are rejected instead:

```
BATCH ROW: 0 [SQLCODE: <-104>:<Field validation failed in INSERT, or value failed to convert in DisplayToLogical or OdbcToLogical> <Field 'SC_Data.BOM.isAlternate' (value 'NO') failed validation>]
0 Rows Affected
BOM Loaded.
status: 1
```

Only after `NO` is also replaced with `0` does the method load `39 Rows Affected`.

`LoadData("/nowhere/")` prints for each of the 16 files

```
[SQLCODE: <-400>:<Fatal error occurred>]
[%msg: <FileNotFoundException: /nowhere/locations.csv (No such file or directory)>]
0 Rows Affected
Locations Loaded.
```

and returns 1.

`select count(*) from SC_Data.BOM` answers 0 after the first three calls.

## Expected result

- `LoadData` loads the bill of materials together with the other files, or its
  description says that it does not.
- `LoadBOM` reads `BOM.csv` as it is in the SCO sample dataset (file name, header
  names, `YES` / `NO`).
- A loader that hits a fatal `LOAD DATA` error, or rejects every row, returns an
  error status and does not print `... Loaded.`.

## Workaround

We load `BOM.csv` with our own code (`AdventDesk.Setup.Dataset.LoadBOM`) and count
the rows of every table after `LoadData` instead of trusting its status.
