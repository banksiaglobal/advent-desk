# Bug reports for Supply Chain Orchestrator

Problems we met in SCO while building Advent Desk, written up so each file can be
pasted as one issue into https://github.com/intersystems-community/sco-bug-reports
(the repository the contest names for the "Find a Bug in Supply Chain Orchestrator"
bonus). The first line of each file is the issue title, the rest is the issue body.

| # | Report | Where it hurts |
|---|---|---|
| 1 | [DataLoader cannot load the contest BOM.csv and reports success](01-dataloader-bom.md) | The bill of materials of the contest dataset never reaches `SC_Data.BOM`, and nothing says so |
| 2 | [KPI value with expandDimension fails with `<DIVIDE>`](02-kpi-expand-dimension-divide.md) | A percentage KPI cannot be broken down by a dimension when one member has an empty base |
| 3 | [Percentage KPI value is rounded up](03-kpi-percentage-rounded-up.md) | 25.4% is shown as 26, 33.05% as 34 |
| 4 | [`GET /backend-version` answers 500 for every SCO role](04-backend-version-roles.md) | SCO Workbench cannot be opened with a business user |
| 5 | [`GET /kpi/listings/{name}` answers 500 for a business user](05-kpi-listing-business-user.md) | The records behind a KPI cannot be listed by the user the KPI is for |
| 6 | [`GROUP BY status` on SC_Data.SalesShipment fails with `<FRAMESTACK>`](06-group-by-status-framestack.md) | A plain SQL count by status does not compile |
| 7 | [IPM cannot be installed into the SC namespace of the SCO image](07-ipm-install-sc-namespace.md) | The usual IPM installer fails, and no package can be loaded |

Reports 1 to 3, 6 and 7 were reproduced on SCO as it comes out of the image, with no
Advent Desk code in it. Reports 4 and 5 need a user who is not a superuser: the
privileges were checked on the plain image, the HTTP answers were taken from the
Advent Desk stack, where the application user holds the role `SC_SC_Business_User`.

## Environment

- InterSystems Supply Chain Orchestrator Community Edition 1.7.3
  (`isc-supply-chain` 1.7.3 in `SC_Core.Version`), image
  `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
- `IRIS for UNIX (Ubuntu Server LTS for ARM64 Containers) 2026.1 (Build 234U) Fri Mar 27 2026 14:08:22 EDT`
- Docker Desktop on macOS (Apple silicon)
- Data: the contest dataset, https://github.com/isc-chlangle/sc-developer-contest-setup (`dataset/`)

## A plain SCO to reproduce on

From a folder that holds the contest `dataset/`:

```bash
docker run -d --name sco-bugs -v "$PWD/dataset:/dataset:ro" containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
docker exec -it sco-bugs iris session IRIS -U SC
```

The reports that need data load it with SCO's own loader:

```objectscript
do ##class(SC.Core.Util.DataLoader).LoadData("/dataset/")
```

SCO's master task fills the cubes within a minute or two after that.

The KPI reports call `SC.Core.API.KPI.KpiApiImpl`, the class behind
`/api/SC/scbi/v1/kpi/...`, from the terminal. It reads its parameters from the web
request, so the terminal session gives it one:

```objectscript
set %request=##class(%CSP.Request).%New(), %response=##class(%CSP.Response).%New()
set api=##class(SC.Core.API.KPI.KpiApiImpl).%New()
```

`GetKpiValue` prints a dump of `%request` before it answers; the reports leave
that dump out.

## Smaller things, not written up as reports

- `SC.Core.API.KPI.KpiApiImpl.GetKpiValue` and `GetKpiListing` write a dump of
  `%request` (`zwrite` style) to the current device on every call.
- `SC.Core.Tasks.PredictSupplyShipmentLateArrival`: `OnTask()` returns
  `ERROR #SupplyShipTimeModel not yet supported: Unknown status code: <UserErrors>SupplyShipTimeModel not yet supported`.
  The cubes have `predictedVsCommittedDelivery` levels that therefore stay empty.
- `POST /api/SC/scmodel/v1/objects` (custom object): an attribute description with a
  colon, an underscore or a hyphen is refused with "Invalid description", and an
  attribute without `required` is refused with "property [required] must be defined".
- `GET /kpi/listings/{name}` for a KPI on a cube without a listing answers 500 with
  `<INVALID OREF>ExtractDrillThroughSelect+2^SC.Core.API.KPI.KpiApiImpl.1` instead of
  an error that says the cube has no listing.
