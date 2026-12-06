GET /kpi/values/{name}?expandDimension=... fails with <DIVIDE> when a member of the dimension has an empty base

## Summary

For a KPI with `valueType: percentage`, `GET /api/SC/scbi/v1/kpi/values/{kpiName}?expandDimension={dimension}`
fails when at least one member of the dimension has no record that matches the
KPI's `baseConditions`. `SC.Core.API.KPI.KpiApiImpl.ConstructKpiValueResponse` divides
by that member's base value, which is 0:

```
<DIVIDE> ConstructKpiValueResponse+20^SC.Core.API.KPI.KpiApiImpl.1
```

One empty member takes the whole breakdown down, including the members that have data.
It happens with ordinary data: a week or a carrier that so far has only shipments in
transit has no delivered shipment to be the base of "late out of delivered".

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

Create a KPI "late out of delivered sales shipments" with two dimensions. The same
body can be sent to `POST /api/SC/scbi/v1/kpi/definitions`.

```objectscript
set %request=##class(%CSP.Request).%New(), %response=##class(%CSP.Response).%New()
set api=##class(SC.Core.API.KPI.KpiApiImpl).%New()
set body={"name":"BugLateByStatus","label":"Late deliveries","description":"Share of delivered sales shipments that arrived late","type":"DeepSee","baseObject":"SalesShipment","status":"Active","watchingThreshold":30,"warningThreshold":50,"issueKpi":false,"deepseeKpiSpec":{"namespace":"SC","cube":"SalesShipmentCube","kpiMeasure":"%COUNT","valueType":"percentage","baseConditions":["[status].[H1].[status].&[Delivered]"],"kpiConditions":["[actualVsCommittedDelivery].[H1].[status].&[Late]"],"kpiDimensions":[{"name":"shipmentStatus","label":"Shipment status","cubeDimension":"[status].[H1].[status]"},{"name":"estimate","label":"Estimate against commitment","cubeDimension":"[estimatedVsCommittedDelivery].[H1].[status]"}]}}
do api.CreateKpiDefinition(body)
```

Ask for the value, then for the two breakdowns
(`GET /api/SC/scbi/v1/kpi/values/BugLateByStatus`, `...?expandDimension=estimate`,
`...?expandDimension=shipmentStatus`):

```objectscript
write api.GetKpiValue("BugLateByStatus").%ToJSON()
set %request.Data("expandDimension",1)="estimate"
write api.GetKpiValue("BugLateByStatus").%ToJSON()
set %request.Data("expandDimension",1)="shipmentStatus"
write api.GetKpiValue("BugLateByStatus").%ToJSON()
```

## Actual result

The value and the breakdown by `estimate` come back:

```
{"kpiName":"BugLateByStatus","values":[{"label":"kpi","value":27,"details":{"rawValue":1054,"baseValue":3934}}]}
{"kpiName":"BugLateByStatus","expandDimension":"estimate","values":[{"label":"Early","value":10,"details":{"rawValue":152,"baseValue":1611}},{"label":"OnTime","value":25,"details":{"rawValue":199,"baseValue":818}},{"label":"Late","value":47,"details":{"rawValue":703,"baseValue":1505}}]}
```

The breakdown by `shipmentStatus` fails:

```
<DIVIDE> 18 ConstructKpiValueResponse+20^SC.Core.API.KPI.KpiApiImpl.1
```

The dimension has two members, `Delivered` (3,934 shipments) and `Shipped` (270). No
`Shipped` shipment is `Delivered`, so the base of that member is 0.

We first met the error in our application with a KPI on our own cube broken down by
delivery week, where the current week had only shipments still on the road. The steps
above call the class behind the REST endpoint from the terminal, so that they run on
a plain image without setting up a user.

## Expected result

The breakdown answers 200. A member with an empty base is left out, or comes back
with `"value": null` (or 0) and `"baseValue": 0`, and the other members keep their values.

## Workaround

Build the cube level so that no member can have an empty base (we keep undelivered
shipments out of the level), or compute the breakdown with our own MDX.
