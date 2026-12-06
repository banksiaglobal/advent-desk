GROUP BY status on SC_Data.SalesShipment (and GROUP BY orderStatus on SC_Data.SalesOrder) fails to compile with <FRAMESTACK>

## Summary

The simplest count by status over two tables of the SCO data model does not compile:

```sql
select status, count(*) from SC_Data.SalesShipment group by status
select orderStatus, count(*) from SC_Data.SalesOrder group by orderStatus
```

Both fail with SQLCODE -400 and `<FRAMESTACK>lvtree^%qaqpnl` in the SQL compiler. The
same statement over `SC_Data.SupplyShipment` works, and so does
`group by %EXACT(status)` over `SC_Data.SalesShipment`.

## Environment

SCO Community Edition 1.7.3, image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(`IRIS for UNIX (Ubuntu Server LTS for ARM64 Containers) 2026.1 (Build 234U)`, Docker
Desktop on macOS). Plain image, no other code installed. Dataset: `dataset/` of
https://github.com/isc-chlangle/sc-developer-contest-setup, loaded with
`SC.Core.Util.DataLoader.LoadData`.

## Steps to reproduce

```bash
docker run -d --name sco-bugs -v "$PWD/dataset:/dataset:ro" containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
docker exec -it sco-bugs iris session IRIS -U SC
```

```objectscript
do ##class(SC.Core.Util.DataLoader).LoadData("/dataset/")
set rs=##class(%SQL.Statement).%ExecDirect(,"select status, count(*) from SC_Data.SalesShipment group by status") write rs.%SQLCODE," ",rs.%Message
set rs=##class(%SQL.Statement).%ExecDirect(,"select orderStatus, count(*) from SC_Data.SalesOrder group by orderStatus") write rs.%SQLCODE," ",rs.%Message
set rs=##class(%SQL.Statement).%ExecDirect(,"select status, count(*) from SC_Data.SupplyShipment group by status") write rs.%SQLCODE do rs.%Display()
set rs=##class(%SQL.Statement).%ExecDirect(,"select %EXACT(status), count(*) from SC_Data.SalesShipment group by %EXACT(status)") write rs.%SQLCODE do rs.%Display()
```

## Actual result

The first two statements:

```
-400 Exception caught during dSQL statement %Execute: %sqlcq.SC.cls107 %sqlcq.SC.cls107.cls
ERROR: %sqlcq.SC.cls107.1(9) : <FRAMESTACK>lvtree^%qaqpnl :
ERROR:%sqlcq.SC.cls107.1(20) : SQLCODE=-52 : 'OPEN QRS' failed to compile because 'DECLARE QRS CURSOR ...' failed with error SQLCODE=, %msg=
```

The third answers `DELIVERED 1667`, `SHIPPED 110`, the fourth `Delivered 3934`,
`Shipped 270`.

`status` is declared the same way in both shipment classes (`%Library.String`,
MAXLEN 128, no explicit collation), and neither table has an index on it.

## Expected result

The statements compile and return the counts by status
(`DELIVERED 3934`, `SHIPPED 270` for sales shipments).

## Workaround

`group by %EXACT(status)`, or count in ObjectScript.
