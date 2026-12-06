Percentage KPI value is rounded up to the next whole number

## Summary

`GET /api/SC/scbi/v1/kpi/values/{kpiName}` for a KPI with `valueType: percentage`
returns `value` as a whole number that is always rounded up, not to the nearest
number: 25.38% comes back as 26, 27.02% as 28, 33.05% as 34. The exact figure can
only be computed by the caller from `details.rawValue` and `details.baseValue`.

Two consequences: the number on a dashboard is up to one point too high, and a KPI
with `watchingThreshold: 33.3` whose real value is 33.05 is shown as 34, on the wrong
side of its threshold.

## Environment

SCO Community Edition 1.7.3, image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(IRIS 2026.1 Build 234U, ARM64 container, Docker Desktop on macOS). Plain image, no
other code installed. Dataset: `dataset/` of
https://github.com/isc-chlangle/sc-developer-contest-setup, loaded with
`SC.Core.Util.DataLoader.LoadData`. The cube is SCO's own `SalesShipmentCube`.

## Steps to reproduce

```bash
docker run -d --name sco-bugs -v "$PWD/dataset:/dataset:ro" containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
docker exec -it sco-bugs iris session IRIS -U SC
```

Load the data and wait a minute or two until `SalesShipmentCube` has its 4,204 facts:

```objectscript
do ##class(SC.Core.Util.DataLoader).LoadData("/dataset/")
write ##class(%DeepSee.Utils).%GetCubeFactCount("SALESSHIPMENTCUBE")
```

Create a KPI "late out of delivered sales shipments" (the same body can be sent to
`POST /api/SC/scbi/v1/kpi/definitions`) and ask for it by store and by month
(`GET /api/SC/scbi/v1/kpi/values/BugLateDeliveries?expandDimension=store`):

```objectscript
set %request=##class(%CSP.Request).%New(), %response=##class(%CSP.Response).%New()
set api=##class(SC.Core.API.KPI.KpiApiImpl).%New()
set body={"name":"BugLateDeliveries","label":"Late deliveries","description":"Share of delivered sales shipments that arrived late","type":"DeepSee","baseObject":"SalesShipment","status":"Active","watchingThreshold":30,"warningThreshold":50,"issueKpi":false,"deepseeKpiSpec":{"namespace":"SC","cube":"SalesShipmentCube","kpiMeasure":"%COUNT","valueType":"percentage","baseConditions":["[status].[H1].[status].&[Delivered]"],"kpiConditions":["[actualVsCommittedDelivery].[H1].[status].&[Late]"],"kpiDimensions":[{"name":"store","label":"Store","cubeDimension":"[customer].[H1].[name]"},{"name":"month","label":"Ship month","cubeDimension":"[actualShipDate].[H1].[month]"}]}}
do api.CreateKpiDefinition(body)
set %request.Data("expandDimension",1)="store"
write api.GetKpiValue("BugLateDeliveries").%ToJSON()
set %request.Data("expandDimension",1)="month"
write api.GetKpiValue("BugLateDeliveries").%ToJSON()
```

## Actual result

```
{"kpiName":"BugLateDeliveries","expandDimension":"store","values":[{"label":"Corner Pantry","value":26,"details":{"rawValue":107,"baseValue":419}},{"label":"Evergreen Grocers","value":26,"details":{"rawValue":99,"baseValue":390}},{"label":"Giftly Online","value":28,"details":{"rawValue":97,"baseValue":359}},{"label":"Hearthside Gifts","value":25,"details":{"rawValue":116,"baseValue":470}},{"label":"Hilltop General Store","value":31,"details":{"rawValue":118,"baseValue":390}},{"label":"Lakeview Supermarket","value":29,"details":{"rawValue":110,"baseValue":381}},{"label":"Main Street Market","value":28,"details":{"rawValue":105,"baseValue":378}},{"label":"Northpoint Foods","value":23,"details":{"rawValue":81,"baseValue":353}},{"label":"Riverbend Pharmacy","value":27,"details":{"rawValue":103,"baseValue":384}},{"label":"Snowcap Outfitters","value":29,"details":{"rawValue":118,"baseValue":410}}]}
{"kpiName":"BugLateDeliveries","expandDimension":"month","values":[{"label":"Nov-2026","value":25,"details":{"rawValue":746,"baseValue":3002}},{"label":"Dec-2026","value":34,"details":{"rawValue":308,"baseValue":932}}]}
```

| Member | rawValue / baseValue | Exact | Returned | Nearest |
|---|---|---|---|---|
| Evergreen Grocers | 99 / 390 | 25.38% | 26 | 25 |
| Giftly Online | 97 / 359 | 27.02% | 28 | 27 |
| Hilltop General Store | 118 / 390 | 30.26% | 31 | 30 |
| Dec-2026 | 308 / 932 | 33.05% | 34 | 33 |
| Corner Pantry | 107 / 419 | 25.54% | 26 | 26 |

Every member whose exact value has a fraction is one whole number above its integer part.

## Expected result

`value` is rounded to the nearest whole number, or better, carries one or two decimal
places, so that it can be compared with `watchingThreshold` and `warningThreshold`,
which accept decimals.

## Workaround

Ignore `value` and compute `rawValue / baseValue` in the client.
