GET /kpi/listings/{name} answers 500 "Server error" for a user with the role SC_SC_Business_User

## Summary

`GET /api/SC/scbi/v1/kpi/listings/{kpiName}` (requires `SC_BI_API:READ`) should return
the records behind a KPI. For a user whose only role is `SC_SC_Business_User`, which
has `SC_BI_API:RWU`, it answers 500 with a body that says nothing:

```json
{"Status":"Error","Message":"Server error "}
```

The KPI value endpoint works for the same user and the same KPI, and the listing
works when the same method is called by a superuser. The error that is swallowed is

```
<INVALID OREF>GetOrderByClause+2^SC.Core.API.ApiBaseImpl.1
```

## Environment

SCO Community Edition 1.7.3, image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(IRIS 2026.1 Build 234U, ARM64 container, Docker Desktop on macOS), InterSystems Web
Gateway in front of it. Dataset: `dataset/` of
https://github.com/isc-chlangle/sc-developer-contest-setup. The KPI is on SCO's own
`SalesShipmentCube`.

The answers below were taken on an instance that also has our application installed
(it creates the user and the KPI). The cube, the KPI API and the role are SCO's own.

## Steps to reproduce

1. Load the contest dataset (`do ##class(SC.Core.Util.DataLoader).LoadData("/dataset/")`).
2. Create a user `sam` with a password and the single role `SC_SC_Business_User`.
3. Create a KPI on `SalesShipmentCube`. We did it in a terminal, as below; the same
   body can be sent to `POST /api/SC/scbi/v1/kpi/definitions`.

   ```objectscript
   set %request=##class(%CSP.Request).%New(), %response=##class(%CSP.Response).%New()
   set api=##class(SC.Core.API.KPI.KpiApiImpl).%New()
   set body={"name":"SalesOrdersLate","label":"Late store deliveries","description":"Share of the deliveries to stores that arrived after the committed time","type":"DeepSee","baseObject":"SalesShipment","status":"Active","watchingThreshold":33.3,"warningThreshold":50,"issueKpi":false,"deepseeKpiSpec":{"namespace":"SC","cube":"SalesShipmentCube","kpiMeasure":"%COUNT","valueType":"percentage","baseConditions":["[status].[H1].[status].&[Delivered]"],"kpiConditions":["[actualVsCommittedDelivery].[H1].[status].&[Late]"],"kpiDimensions":[{"name":"store","label":"Store","cubeDimension":"[customer].[H1].[name]"}]}}
   do api.CreateKpiDefinition(body)
   ```

4. Ask for the value and for the listing as `sam`:

   ```bash
   curl -i -u sam:<password> http://localhost:52773/api/SC/scbi/v1/kpi/values/SalesOrdersLate
   curl -i -u sam:<password> http://localhost:52773/api/SC/scbi/v1/kpi/listings/SalesOrdersLate
   ```

5. To see the error behind it, call the same method in a terminal
   (`iris session IRIS -U SC`), first as the superuser of the session, then as `sam`:

   ```objectscript
   set %request=##class(%CSP.Request).%New(), %response=##class(%CSP.Response).%New()
   set api=##class(SC.Core.API.KPI.KpiApiImpl).%New()
   write $extract(api.GetKpiListing("SalesOrdersLate").%ToJSON(),1,200)
   write $SYSTEM.Security.Login("sam","<password>")
   set $zerror=""
   write api.GetKpiListing("SalesOrdersLate").%ToJSON()
   write $zerror
   ```

## Actual result

Step 4: the value answers 200,

```json
{"kpiName":"SalesOrdersLate","values":[{"label":"kpi","value":27,"details":{"rawValue":1054,"baseValue":3934}}]}
```

and the listing answers 500 with `{"Status":"Error","Message":"Server error "}`. The
parameters `?top=5` and `?orderBy=uid` do not change it. Nothing about it is written
to `messages.log`.

Step 5: as the superuser the listing comes back
(`[{"recordCreatedTime":"...","status":"Delivered","uid":"..." ...`). As `sam`:

```
{"Status":"Error","Message":"Server error "}
<INVALID OREF>GetOrderByClause+2^SC.Core.API.ApiBaseImpl.1
```

As `sam`, the drill-through itself works: `DRILLTHROUGH SELECT FROM [SALESSHIPMENTCUBE] WHERE [actualVsCommittedDelivery].[H1].[status].&[Late]`
prepares and executes through `%DeepSee.ResultSet`, and the listing SQL it produces
runs with SQLCODE 0. The failure is in what `GetKpiListing` does after that.

## Expected result

The listing answers 200 for a user with `SC_BI_API:READ`, as documented. If a
privilege is missing, the answer is 403 and names it, instead of 500 "Server error".

## Workaround

None found for the business user. We read the records with our own SQL.
