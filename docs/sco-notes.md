# What we verified in the SCO image

Checked on 2026-12-05 against
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`
(IRIS 2026.1 build 234, SCO 1.7.3, namespace `SC`). Everything below was run on the
live image, not read from documentation.

## Platform

| Question | Answer |
|---|---|
| Namespace and production | `SC`, production `SC.Core.BP.SCDefaultProduction` starts by itself |
| REST APIs | `/api/SC/scdata/v1` (data), `/api/SC/scbi/v1` (KPI and issues), `/api/SC/scmodel/v1` (custom objects), `/api/deepsee/v1/SC` (cubes, MDX) |
| Source code of SCO | `SC.Core.*` is deployed without source. `SC.Data.*` and `SC.Tasks.*` are readable |
| Default accounts | `SuperUser` / `_SYSTEM` must change their password in the Management Portal before any REST call works (401 until then) |
| Roles | SCO ships roles such as `SC_SC_Business_User` (read SC_Data, use KPI and issue APIs). Our `sam` user has only this role |
| IPM (zpm) | Not installed in the image |
| Vector Search | Works: `VECTOR(DOUBLE, n)` columns, `TO_VECTOR`, `VECTOR_COSINE`. See "Vector Search for similar cases" below |
| IntegratedML, AutoML provider | `CREATE MODEL` is accepted, `TRAIN MODEL` fails: "ML Provider 'AutoML' is not available on this instance" |
| IntegratedML, PMML provider | Works: `SET ML CONFIGURATION %PMML`, `CREATE MODEL ... USING {"file_name": ...}`, `TRAIN MODEL` reads the file, then `PREDICT()` and `PROBABILITY()` answer. See "IntegratedML through PMML" below |
| SCO late-arrival prediction | `SC.Core.Tasks.PredictSupplyShipmentLateArrival` answers "SupplyShipTimeModel not yet supported" |
| Embedded Python | Python 3.12 with pandas, numpy, requests. No scikit-learn, it has to be installed with pip |

Consequence for the late-delivery model: it is fitted in Embedded Python. numpy is
enough for a logistic regression, so nothing has to be installed into the image
(`AdventDesk.ML.LateDelivery`). The fitted model is written out as PMML and imported
into IntegratedML, so the chance is read with `PROBABILITY()` in SQL. The answers are
kept in the table `AdventDesk_RealTimeML.Score`.

What predicts a late supply delivery in the dataset: the planned transit time (committed
arrival minus ship date: under 2 days is late 3 times out of 4, over 5 days almost never),
the estimated arrival against the committed one, and how far the committed date is from
the requested one. Supplier, carrier and day of the week add little.

## Dataset to SC_Data

`SC.Core.Util.DataLoader.LoadData(dir)` ships with SCO and loads the contest CSV files
as they are. It does not load the bill of materials: `LoadBOM` looks for `bom.csv`
(the contest file is `BOM.csv`) and for header names without spaces (the file has
`Parent Item Id`, `Unit of Measure`, `Is Alternate`), and it still returns success.
`AdventDesk.Setup.Dataset` loads `BOM.csv` itself.

| CSV | Table | Rows | Columns worth knowing |
|---|---|---|---|
| locations.csv | SC_Data.Location | 17 | `coordinates` is filled ("40.264070, -76.795410"), `latitude` and `longitude` stay empty |
| carriers.csv | SC_Data.Carrier | 3 | |
| products.csv | SC_Data.Product | 24 | `type` is `Product` (8 baskets) or `Part` (16 items), `productCategory`, `productFamily` |
| customers.csv | SC_Data.Customer | 10 | |
| suppliers.csv | SC_Data.Supplier | 6 | |
| inventoryThresholds.csv | SC_Data.InventoryThreshold | 24 | `quantityLowerThreshold`, `quantityUpperThreshold` |
| productInventory.csv | SC_Data.ProductInventory | 120 | One row is one lot: `uid`, `productId`, `quantity`, `expirationDate`. `lotNumber` is empty |
| salesOrders.csv | SC_Data.SalesOrder | 3620 | `orderStatus`, `committedShipDate`, `committedDeliveryDate` |
| salesOrderLines.csv | SC_Data.SalesOrderLine | 7161 | `salesOrderId`, `value` |
| salesShipments.csv | SC_Data.SalesShipment | 4204 | same date columns as supply shipments |
| salesShipmentLines.csv | SC_Data.SalesShipmentLine | 6625 | `quantityShipped` |
| purchaseOrders.csv | SC_Data.PurchaseOrder | 1510 | No committed dates in the file, only requested ones |
| purchaseOrderLines.csv | SC_Data.PurchaseOrderLine | 2974 | `purchaseOrderId` |
| supplyShipments.csv | SC_Data.SupplyShipment | 1777 | `DeliveryDate` lands in `actualTimeOfArrival`, `CommittedDeliveryDate` in `committedTimeOfArrival`, `ETA` in `estimatedTimeOfArrival`, `ShipDate` in `actualShipDate`. `transportMode` and `latestCoordinate` are not loaded |
| supplyShipmentLines.csv | SC_Data.SupplyShipmentLine | 2786 | `supplyShipmentId`, `purchaseOrderId`, `quantityShipped` |
| demandPlan.csv | SC_Data.DemandPlan | 38 | `startDate`, `timeFrameDays`, `quantity` |
| BOM.csv | SC_Data.BOM | 39 | `productId` (basket), `itemId` (part), `quantity` |

Numbers from the plan, recomputed from the loaded data: 994 of 1667 delivered supply
shipments on time (59.6%), 28 of 138 in Dec 7 to 11, 8 expired lots with 5,091 units,
51 lots expiring within 21 days of Dec 11, 1,054 of 3,934 store deliveries late.

## Cubes that already exist

`SupplyShipmentCube`, `SalesShipmentCube`, `SalesOrderCube`, `SalesOrderLineCube`,
`ProductInventoryCube`, `ConsolidatedInventoryCube`, `PredictedInventoryCube`, `IssueCube`.
`SC.Core.Tasks.BuildCubes` rebuilds all of them in a few seconds.

- `SupplyShipmentCube` has `[actualVsCommittedDelivery].[H1].[status]` with members
  `Early`, `OnTime`, `Late`, plus `[supplier].[H1].[name]` and `[status].[H1].[status]`
  (`Delivered`, `Shipped`). Shipments that have not arrived yet are also classified,
  so a supplier KPI needs `[status].[H1].[status].&[Delivered]` as a condition.
- `ProductInventoryCube` has `[expirationStatus].[H1].[status]` (`Expired`, `Expiring`,
  `Good`). It is computed against the real clock, not the snapshot date, and its
  "Expiring" window is not our 21 days. For stable numbers we need our own cube whose
  status is computed against the Advent Desk application date.

## Business KPI and issues

Verified end to end with a throwaway KPI (deleted afterwards):

1. `POST /api/SC/scbi/v1/kpi/definitions` with `type: DeepSee`, a cube, `kpiMeasure`,
   `valueType`, `kpiConditions`, thresholds and `issueKpi: true` creates the KPI.
2. `GET /api/SC/scbi/v1/kpi/values/{name}` returns
   `{"kpiName":"...","values":[{"label":"kpi","value":6}]}`. A breakdown by one of the
   KPI dimensions is `?expandDimension={dimensionName}`.
3. `POST /api/SC/scbi/v1/kpiissues` with `{"kpi":"{name}"}` creates one issue per record
   that matches the KPI conditions and answers
   `{"totalImpactedRecords":6,"newIssue":6,"existIssue":0,"closedIssue":0}`.
   The scheduled task `SC_MasterTask` does the same for every issue KPI
   (`SynchCube`, `UpdateKPIIssue`, `SynchIssueCube`, `AnalyzeAllNewIssues`).
4. `GET /api/SC/scdata/v1/issues` lists them: `uid`, `description` (the KPI description),
   `triggerType: "KPI"`, `triggerObjectId` (KPI name), `impactedObjectType`,
   `impactedObjectId`, `severity`, `status`.
5. `POST /api/SC/scbi/v1/closeissue/{uid}` with `{"comment":"..."}` closes an issue
   (`status: closed`, `resolutionType: manual`, `resolutionNote`). A closed issue is not
   raised again for the same record on the next run.

Things that differ from what we assumed:

- An issue is raised per matching record, not when the KPI value crosses a threshold.
  `watchingThreshold` and `warningThreshold` only colour the KPI. For the humidity
  alert the threshold therefore has to decide which readings match the KPI condition
  (a status on the reading or a cube level), not just sit in the KPI definition.
- In SCO 1.7.3 a KPI condition is a single member key or the null key. No OR, no
  EXCEPT. "On time" is two members (`Early`, `OnTime`), so the supplier KPI is defined
  as the share of late deliveries, or we add our own cube level with `OnTime` and `Late` only.
- `GET /api/SC/scbi/v1/kpi/listings/{name}` answered 500
  (`<INVALID OREF> GetOrderByClause+2^SC.Core.API.ApiBaseImpl.1`) for a KPI that has values.

What we learned while building our own KPIs (`AdventDesk.Analytics.Kpi`):

- A `valueType: percentage` KPI is "records that match `kpiConditions`" out of "records
  that match `baseConditions`". The answer is
  `{"label":"kpi","value":60,"details":{"rawValue":994,"baseValue":1667}}`: the
  percentage is rounded up to a whole number (59.6 gives 60, 20.3 gives 21), so we
  compute our own figure from `rawValue` and `baseValue`.
- A base condition is needed even when the base is "everything in the cube". Our
  delivery cube has a level with one member (`Delivered`) for that.
- The API class behind the REST API is `SC.Core.API.KPI.KpiApiImpl`
  (`CreateKpiDefinition`, `GetKpiValue`, `GetKpiIdByName`, `GetKpiDefinitionByName`).
  Called in-process, outside a web request, it needs `%request` and `%response`
  objects to exist, and it writes a dump of the request to the current device.
  We give it stub objects and the null device.
- `CreateKpiDefinition(body)` takes the body object apart: after the call `body.name`
  is empty. Keep the name aside and check with `GetKpiIdByName`.
- We found no query parameter of `/kpi/values/{name}` that filters by a dimension
  member. `expandDimension` is the only way to get a number per supplier or per week.
- SCO's own cubes are synchronised every minute by `SC_MasterTask`. Ours are
  synchronised by our nightly task and after a write-off. A cube whose level depends
  on the date (`AdventDeskLots`) has to be rebuilt when the date changes; until then
  we do not use its KPIs and fall back to SQL.

What the KPIs of the purchase orders and of the revenue added (`PurchaseOrdersOnTime`,
`RevenueByBasket`):

- SCO ships no cube over purchase orders, and `SC.Data.PurchaseOrder` has no `DSTIME`
  parameter (the shipments, the sales orders and their lines have `AUTO`): a cube over
  it cannot be synchronised, only built. `AdventDeskPurchaseOrders` is built again
  when the number of closed orders or of delivered shipments has changed since its
  build (0.8 s for 1,250 orders); until then its KPI is treated as having no answer.
- The purchase orders of the contest dataset have no committed dates: of 1,510 orders
  `committedDeliveryDate` and `committedShipDate` are empty on every one. They have
  `requestedShipDate` and `requestedDeliveryDate`, and every supply shipment repeats
  the requested day of its order in `requestedTimeOfArrival`. The promise of the
  supplier (`committedTimeOfArrival`) is on the shipment only. A shipment belongs to
  exactly one purchase order (through `SupplyShipmentLine.purchaseOrderId`); an order
  has one or two shipments. `orderStatus`: `Closed` 1,250 (every shipment delivered),
  `FullShip` 60 and `PartialShip` 50 (one shipment on the road), `Open` 150 (none).
- Measured against the requested day of the order instead, 1,021 of the 1,250 closed
  orders (81.7%) were complete in time; against the committed day of each shipment
  672 (53.8%). The desk uses the committed day everywhere, so the KPI does too.
- A raw KPI on a measure with decimals is not rounded: `RevenueByBasket` answers
  `361968.39`. (A percentage KPI is rounded up to a whole number, see above.)
- The SCO cube `SalesOrderLineCube` has the measure `lineValue` and the product name
  as the second level of four hierarchies (`[productBrand].[H1].[productName]` and
  the like); it has no level with the product id, so a breakdown by product names
  its members by product name.
- `GET /kpi/listings/{name}` answers 500 for a business user for these two KPIs as
  for every other (see below). Nothing of ours reads listings.

What the humidity KPI added (`WarehouseHumidityHigh`, `AdventDesk.Weather`):

- A `valueType: raw` KPI needs no condition at all, and `kpiMeasure` can name a
  measure of the cube instead of `%COUNT`. With a measure whose aggregate is `MAX`
  the KPI is "the highest value", and `expandDimension` gives the value per member.
- `UpdateKpiDefinition(name, body)` (`PUT /api/SC/scbi/v1/kpi/definitions/{name}`)
  wants the whole definition: a body with only the thresholds answers
  `{"Status":"Error","Message":"Invalid JSON input"}`. So read the definition, change
  the thresholds, send it back. The business user role may do it.
- SCO makes no cube for a custom object, and the class it generates has no `DSTIME`,
  so a cube of ours over it cannot be synchronised, only built. Ours is a few dozen
  records, so it is built again every time.
- A cube class whose source class is a custom object cannot sit in the source tree:
  the source class appears only when the object is created, and the cube would not
  compile before. `AdventDesk.Analytics.HumidityCube` holds the cube definition and
  makes the cube class with `%Dictionary.ClassDefinition` once the object is there.
- `GET /api/SC/scdata/v1/{objects}` returns 100 records, ordered by uid. An attribute
  works as a filter: `/humidityreadings?kind=history`, `/humiditydays?scenario=storm`.

## SQL over SC_Data

- Status columns keep the case of the file (`Delivered`, `Shipped`, `Open`, `Closed`)
  and compare without case, so `WHERE status = 'Delivered'` works. `GROUP BY` returns
  them in upper case.
- `SELECT status, COUNT(*) FROM SC_Data.SalesShipment GROUP BY status` and the same
  over `SC_Data.SalesOrder.orderStatus` do not compile: `<FRAMESTACK>lvtree^%qaqpnl`,
  SQLCODE -400. `GROUP BY %EXACT(status)` works, and so does the same query over
  `SC_Data.SupplyShipment`.
- Timestamps are `%TimeStamp` strings (`2026-12-11 09:00:00`). Every shipment time in
  the dataset is 09:00, so comparing days is enough.
- The latest thing that actually happened in the dataset is dated 2026-12-11 (last
  orders placed, last shipments sent and received). That is the snapshot date, the
  earliest application date.
- The tables have foreign keys from lines to headers (`purchaseOrderIdFK` and the
  like): inserting an order line before its order fails with SQLCODE -121.
- `recordCreatedTime` and `lastUpdatedTime` are set by SCO on insert and update.

## What the dataset covers, for the daily feed

- The diary runs from 2026-11-20 to 2026-12-11. Statuses are as of Dec 11: 110 supply
  shipments on the road (22 past their committed date), 150 open purchase orders
  with requested ship dates up to Jan 14, open store orders with committed ship
  dates up to Jan 18.
- Inventory is one picture of Dec 11: 120 lots, no history per day, `storageDate` empty.
- Supply in the diary is far larger than demand: about 70 purchase orders a day of
  550 units each against 165 store orders a day that take about 9 parts each. The
  feed therefore places fewer and smaller purchase orders (6 to 10 a day, 30 to 200
  units a line), or the shelves would only grow.
- Deliveries thin out at the end of the diary (150 a day at the end of November, 10 on
  Dec 11). The feed settles at around 10 supply deliveries and 90 store orders a day.
- SCO's own `SC_MasterTask` runs every minute and synchronises the cubes, so records
  written by the feed reach the cubes without a rebuild.
- The server clock in the container is UTC. Task Manager times are server time.
- The same `SC_MasterTask` holds the lock of a cube while it synchronises it. A cube
  build that starts at that moment fails with "ERROR #20005: Unable to obtain the lock
  on cube". It happened once in GitHub Actions during the first installation, so the
  installer tries the build again (`AdventDesk.Setup.Dataset.BuildCubes`).

## IntegratedML through PMML

- `%ML.PMML.Provider` is in the image. A hand-written PMML 4.4 `RegressionModel`
  (`functionName="classification"`, `normalizationMethod="softmax"`, one
  `RegressionTable` per class) is accepted, with `NumericPredictor`,
  `CategoricalPredictor` and `missingValueReplacement` in the mining schema.
- `PROBABILITY(model FOR '1')` equals the same formula computed in ObjectScript to
  14 decimal places (110 shipments compared).
- The order of the `<Value>` elements of the target `DataField` decides what `PREDICT()`
  answers. With `1` listed before `0` it answered 1 for every row. List `0` first.
- `USING {"file_name": "..."}` lower-cases the file name. A file with capital letters
  in its name is then not found, and the error says "does not contain a valid PMML
  definition". Keep the name lower-case.
- `TRAIN MODEL` on a PMML model only reads the file again. Each call adds a trained
  version (`LateDelivery_t1`, `_t2`, ...) and makes it the default one.
  `INFORMATION_SCHEMA.ML_MODELS` has `DEFAULT_TRAINED_MODEL_NAME` and
  `DEFAULT_TRAINING_QUERY`, which is how the utility finds the table of a model.
- `PREDICT()` and `PROBABILITY()` run under the SQL privileges of the caller. The
  application user (`SC_SC_Business_User`) has none on our tables, so the API reads
  stored answers through the class, not through SQL.

What the issues added (`AdventDesk.Issues`, `GET /issues`):

- An issue of a KPI starts with the description of the KPI as its own description,
  the same text for every record, `triggerType: KPI`, `triggerObjectId` the name of
  the KPI and `processName` its `analysisService`. `Issue.description` holds 128
  characters, so a KPI description longer than that makes `UpdateKpiIssues` fail.
- When a record stops matching the KPI, the next run closes its issue with
  `resolutionType: noLongerValid` and `resolutionUser: SYSTEM`, and leaves `closeTime`
  empty. When the record matches again SCO counts the closed issue as existing and
  raises nothing. We set such an issue open again ourselves (`Sco.Reopen`); an issue
  with `resolutionType: manual` is left closed.
- SCO checks "is there an issue for this record" through the issue cube, which is
  synchronised once a minute. A record whose issue was deleted a moment ago is not
  raised again until then.
- SCO keeps no rule of one issue per KPI and record: `SC.Data.Issue` has an index on
  `uid` and no other. When two callers have SCO look at a KPI in the same moment, each
  raises an issue for every record behind it and SCO keeps both. It happened in 2 of
  147 installations in GitHub Actions between Dec 14 and 20: the install log said
  `SCO issues: 10 raised, 4 already there` on an empty database, and every expired
  lot had two issues. The other caller was most likely `SC_MasterTask` (both
  installations ended on a full minute); we did not catch it in the act. So
  `AdventDesk.Issues.Sco.Raise` ends with `RemoveDuplicates` for each KPI, and the
  installer runs it once more as its last step: of the open issues of one KPI about
  one record it keeps the one a row of the desk points to, else the one with a
  recommendation, else the oldest, and deletes the others with the SCO data API. A
  duplicate that appears later is gone at the next `Raise`.
- The records behind a KPI are a drill-through of its cube with one `%FILTER` per
  condition: `DRILLTHROUGH SELECT FROM [cube] %FILTER ... RETURN uid`.
- The analysis: `SC_MasterTask` creates a row in `SC_Core_Data_Internal.IssueAnalysis`
  (`status: created`) for every new issue of a KPI with an analysis service. The
  production item "Queue Issue Analysis" takes one of them every 30 seconds, and
  "Run Issue Analysis" sends `SC.Core.BP.Message.IssueAnalysisRequest`
  (`issueAnalysisId`, `issueId` = uid of the issue) to the production item named in
  `processName`. The process is a BPL whose context class extends
  `SC.Core.BP.IssueContext`; it writes `recommendation` (128 characters),
  `rootCauseAnalysis`, `impactAnalysis` (512 each) and `status: completed` into the
  analysis row. `GET /api/SC/scdata/v1/issues/{uid}` shows it as `latestAnalysis`.
- `POST /api/SC/scbi/v1/runissueanalysis/{uid}` with `{"processName": "..."}`
  (`SC.Core.API.KPI.IssueApiImpl.RunIssueAnalysis`) queues an analysis for any issue.
  `SC.Core.Util.IssueUtil.runIssueAnalysis` fails with `<INVALID OREF>`.
- `SC.Core.API.Data.IssueApiImpl.CreateIssue(body)` wants a `uid` in the body and an
  `impactedObjectType` with the `impactedObjectId` of a record that exists. On
  success it returns the issue as JSON text, on failure an object
  `{"Status":"Error","Message":"..."}`.
- `CloseIssue` sets `status`, `resolutionType: manual` and `resolutionNote`, and
  leaves `closeTime` and `resolutionUser` empty. We fill them in. `resolutionUser`
  is the person who closed the issue, or `Advent Desk` when the desk closed it
  itself (the night shift, a scenario analysis that is over, settled promises):
  `resolutionType` is `manual` for both, so this is how the similar past cases
  tell a note a person wrote from a note of the desk.
- `CloseIssue` refuses an issue whose analysis is still waiting: "Issue Analysis for
  [ISS-1004] is in progress. Wait for the analysis to be completed. The current
  status is [created]". With one analysis every 30 seconds an issue that was just
  opened or asked for a new analysis cannot be closed for a while. Once, 42 seconds
  after an issue was opened and after 14 such answers, `CloseIssue` answered "Error
  getting status of Custom Business Process run" instead; the desk takes both texts
  for "wait" (`AdventDesk.Issues.Sco.Analysing`). The daily check
  of the promises (`AdventDesk.Core.Promises.Check`) therefore looks at its own open
  issues on every run, and closes the next day what it could not close today.
- `RunIssueAnalysis` for an issue whose analysis is still waiting adds no second
  row: the one that waits is run, and it sees the data of the moment it runs. An
  analysis that comes up after its issue was closed fails with "Issue is already
  closed" and an error in the log of the production; nothing else happens.
- An issue has no thread of comments: one `description` (128 characters),
  `issueData` (512), and the analyses with a `recommendation` each. What a supplier
  promised on the phone is kept in `AdventDesk_Data.Promise` with the uid of its
  issue, and reaches the issue through the recommendation and the impact of its
  next analysis (`AdventDesk.Issues.Advice.Supplier`).
- The business user role (`SC_SC_Business_User`) may create and close issues in
  process, but `POST /api/SC/scdata/v1/issues` answers 403 for it, and
  `UpdateKpiIssues` fails for it in the drill-through. So a web request of `sam`
  that must move the issues (the humidity threshold, a write-off) asks the
  production, which runs with the rights of the instance: an adapterless Business
  Service called through `Ens.Director.CreateBusinessService`.
- On a stack whose IRIS was killed and started again, the Task Manager did not come
  back by itself, and with it `SC_MasterTask`: no new issue was analysed until
  `do ##class(%SYS.TaskSuper).StartTASKMGR(0)` in `%SYS`.

## Our items in the SCO production

- A namespace runs one production, and SCO needs `SC.Core.BP.SCDefaultProduction`, so
  our service and operation are added to it (`AdventDesk.Setup.Production`). The class
  has source and can be changed through `Ens.Config.Production`; after saving,
  `Ens.Director.UpdateProduction()` starts the new items without a restart.
- After a class of a running item is recompiled the item keeps running the old code
  (the event log says so). The installer restarts our two items when they are
  already there.
- A full rescoring of about 110 shipments takes the production 6 to 7 seconds and
  leaves two messages per shipment in the message store. SCO does not schedule a
  purge of messages by itself.

## Python packages for a PDF report

Nothing for PDF is in the image (no reportlab, fpdf2, matplotlib or weasyprint).
`pip install --dry-run fpdf2 matplotlib` resolves from inside the container, and
`/durable/iris/mgr/python` is first in `sys.path` of Embedded Python and writable,
so `pip install --target /durable/iris/mgr/python` from `scripts/iris-init.sh` is
the way to add them. Not installed: the morning report (`AdventDesk.Report.Morning`)
writes its PDF without a package. A PDF with the standard fonts (Helvetica,
`/WinAnsiEncoding`), uncompressed page contents and text escaped as octal codes is
plain ASCII, so an Embedded Python method can return it as a string and a REST
handler can `write` it with `ContentType = "application/pdf"`. The character widths
of Helvetica are in the class, for wrapping and right alignment.

## Calling an outside API from a REST handler

Tried with the morning brief (`AdventDesk.Summary.Llm`), as the application user
(`SC_SC_Business_User`) over HTTP.

- The environment of the container reaches the processes that serve REST calls:
  `$system.Util.GetEnviron("ANTHROPIC_API_KEY")` in a handler returns what
  `docker-compose.yml` passed to the `sco` service. Recreating the container
  (`docker compose up -d`) is enough for a change, the data stays in the volume.
- Docker Compose fills `${NAME:-}` from the shell it is started in as well as from
  `.env`. A developer shell often has `ANTHROPIC_BASE_URL` set for other tools, so the
  address of the API has a name of our own, `ADVENT_DESK_LLM_URL`.
- Embedded Python runs in those processes for the application user without any
  extra privilege, and `requests` reaches `https://api.anthropic.com` with the
  certificates that ship with it. No SSL configuration in IRIS is needed.
- A Python thread started from Embedded Python keeps running inside the IRIS process
  while the process is in a Python call. The unit test of the brief uses that for a
  local HTTP server that stands in for the API.
- The application user can write globals of the `SC` database, so the brief is kept
  in `^AdventDesk.Summary` and not in a table.

## Custom objects in the SCO data model

Tried with our `HumidityReading` object (`AdventDesk.Setup.OwnDataset`).

- `POST /api/SC/scmodel/v1/objects` (`scmodelAPI.impl.CreateCustomObject` in-process)
  with `{"objectName":..., "description":..., "attributes":[{"name","dataType","required","maxLength","description"}]}`
  generates the class `SC.Data.<Name>` (extends `SC.Core.Data.CustomObjectBase`), the
  table `SC_Data.<Name>` and the REST API `/api/SC/scdata/v1/<name in lower case>s`.
  SCO adds `uid`, `recordCreatedTime` and `lastUpdatedTime`. Data types: `String`,
  `Integer`, `Boolean`, `Numeric`, `DateTime`, `Date`.
- `required` (0 or 1) must be given for every attribute, although the API
  description marks only `name` and `dataType` as required.
- A description, of the object or of an attribute, is refused with "Invalid
  description" when it has a colon, an underscore or a hyphen in it.
- The generated `GET` answered with 100 of our 1,584 records. The SCO business user can
  read it (`SC_Data_API:R`); creating objects needs `SC_Data_Model_API:Write`.
- Like the KPI API, the implementation needs `%request` and `%response` to exist
  when it is called outside a web request.

Humidity numbers, from the 1,584 readings (`AdventDesk.API.Humidity`):

- The daily maximum is no signal: it is above 80% on 57 of the 66 days, because the
  air is close to saturated on most nights. The daily average is above 80% on 17
  days, above 85% on 3 and above 90% on 1. `GET /humidity/history` therefore calls
  a day damp by its average. The forecast of `GET /humidity` (not built yet) is
  described in the contract as the daily maximum; with that the alert would fire
  almost every day, so the forecast should use the daily average too.
- The readings are gathered into days in ObjectScript, not with `GROUP BY`, and
  read with `%SQL.Statement`: the API user may read `SC_Data.HumidityReading` like
  any other `SC_Data` table (checked over HTTP as that user).

## SCO Workbench

Release 1.1.0 of https://github.com/intersystems-community/sco-workbench, read from its source and tried against our stack.

- Workbench keeps its dashboard in its own SQLite file (one dashboard, id `default`),
  not in SCO. `GET` and `PUT /api/dashboard/layout` read and replace it. The body is
  `{"config":{"schemaVersion":1,"tiles":[...]}}`; a tile is a chart over a KPI
  (`{"source":"kpi","kpi":...,"expandDimension":...}`) or over a cube
  (`{"source":"cube","cube":...,"measures":[...],"dimensions":[{"name":...,"role":"category"|"series"|"filter"}]}`),
  with `layout` `w` 1 to 3 and `h` 1 to 2.
- Every `/api` call of Workbench needs `Authorization: Bearer <token>`. Without
  `WORKBENCH_API_TOKEN` a token is made at every start; `GET /config.json` hands it out.
- Workbench reads SCO over REST only for a dashboard: `/api/deepsee/v3/SC` (cube
  structure and MDX), `/api/SC/scbi/v1/kpi` and `/api/atelier`. The SCO business user
  role is enough for all three.
- Before it shows anything Workbench calls `GET /api/SC/scdata/v1/backend-version`.
  For a user with the role `SC_SC_Business_User` SCO answers 500, `SQLCODE -99`: the
  role may call the API but not read `SC_Core.Version`. The installer grants the
  application user that one read privilege.
- Workbench takes the last part of a cube's class name for the cube's name. A cube
  whose class is named differently shows up under the class name with 0 measures and
  cannot be picked for a chart. Hence `AdventDesk.Analytics.AdventDeskLots`.
- At its first start Workbench adds four example business processes to its own storage.
- Building the image (Ubuntu, Node 22, npm install, Angular build) on a Docker machine
  with 3 GB of memory: IRIS processes were terminated, the write daemon froze the
  system and the SCO container had to be restarted. IRIS recovered from its journal and
  the numbers of the smoke test were the same afterwards.

## IPM on the SCO image

- The image has no IPM, but SCO itself was installed with it: `zpm "list"` in `SC`
  shows `isc-supply-chain 1.7.3` and `isc-supply-chain-ai-assistant 1.0.1` once IPM is back.
- `iris.cpf` of the image still maps the routines `%IPM.*` of `SC` and `USER` to
  IRISSYS, without the package mapping. The usual IPM installer run in `SC` therefore
  puts the classes into the SC database and their routines into IRISSYS, the embedded
  SQL of IPM is compiled for `%SYS`, where the tables are not visible (SQLCODE -30),
  and the installer stops with "Object open failed because 'Name' key value of 'zpm'
  was not found". Nothing can be loaded after that.
- What works: run the installer in `%SYS`, then `zpm "enable -map -globally"` there.
  IPM 0.10.11 is then available in `SC`.
- IPM runs the module's installer inside a transaction. Adding our items to the
  production (`AdventDesk.Setup.Production.Install`: saving `Ens.Config.Production`
  and the `Ens.Director` calls) commits that transaction, and IPM then fails at its
  own commit with `<COMMAND> LoadNewModule+170^%IPM.Utils.Module.1 *NoTransaction`.
  `AdventDesk.Setup.Installer.RunPackage` closes the transaction on purpose and opens
  one again before it returns.
- `zpm "<module> package"` puts into the package only what `module.xml` names: the
  classes, `module.xml`, README and LICENSE. Other files need `<FileCopy>`; that is
  how `own-dataset/` gets to `<mgr>/advent-desk/own-dataset/`.
- A resource `X.PKG` takes every class of the package that is on the server when the
  package is built, also one the installer made there. Two kinds of ours got into the
  package that way and did not compile on the next server, where the installer had
  not run yet: `Class 'SC.Data.HumidityDay', used by
  'AdventDesk.Analytics.AdventDeskHumidity:dependson', does not exist`, and the same
  for `AdventDesk.BI.HumidityDays:compileafter`.
  - The cube class of the humidity forecast. IPM leaves out a class with `GeneratedBy`
    set (it lists the classes with `%RoutineMgr:StudioOpenDialog` and
    `ShowGenerated=0`), as it leaves out the fact classes of every cube. So
    `AdventDesk.Analytics.HumidityCube` marks the cube class as generated by itself.
    Compiling `HumidityCube` again leaves the marked cube class and its cube in place
    (tried on 2026.1), and if it ever did not, the installer and every build of the
    cube make the class again.
  - The five SQL views of `AdventDesk_BI`: a view is a class of the package
    `AdventDesk.BI`, and it is IRIS SQL that makes it, not a class of ours. So
    `module.xml` names the packages one by one, and of `AdventDesk.BI` only the class
    `Views`. `scripts/module-check.sh` compares that list with `src/`.
- `scripts/ipm-check.sh` repeats the whole installation on throwaway containers. It
  takes about a quarter of an hour and is not part of the GitHub checks, so run it
  after a change to what the installer makes.

## Static files of a web application

How IRIS serves `frontend/dist` (`%CSP.StreamServer`), found when a browser kept
showing a 404 for a page that had been deployed since.

- Every answer goes out with `Expires` set `ServeFilesTimeout` seconds ahead, 3600 by
  default, and that includes the `404` for a file that is not there. A browser that
  asked for a page during an update shows the 404 for an hour without asking again.
- `ServeFilesTimeout` is handed to `%CSP.Response.Expires` as it is. A number of
  seconds becomes `Expires`; `0` becomes `Cache-Control: no-cache,no-store`; `-1`
  becomes `Cache-Control: no-cache` with an `Expires` in the past, so browsers keep
  the file but ask on every visit. The installer sets `-1` for `/advent-desk`.
- A file that has not changed is answered with `304` only when its modification time
  has no fraction of a second. The time of the file is compared with its fraction,
  the `If-Modified-Since` of the browser has whole seconds, so a file written at
  19:26:35.3 counts as newer than the 19:26:35 the browser was told. The files of
  the IRIS installation have whole seconds; what a build writes does not, so
  `scripts/build-frontend.sh` sets them.
- `Last-Modified` ends with `UTC` and not with `GMT` as HTTP asks; browsers send it
  back as it came and IRIS reads it.

## Vector Search for similar cases

`GET /issues/{id}/similar` (`AdventDesk.Issues.Similar`, `AdventDesk.Data.PastCase`).

- A property `%Library.Vector(DATATYPE = "DOUBLE", LEN = 256)` of a persistent class
  is a `VECTOR(DOUBLE, 256)` column.
- `TO_VECTOR(:list, DOUBLE, 256)` takes a host variable with the numbers as text,
  `0,0.333333,0,...`, in `INSERT`, `UPDATE` and inside `VECTOR_COSINE(...)`.
- `SELECT TOP :n ..., VECTOR_COSINE(embedding, TO_VECTOR(:list, DOUBLE, 256)) AS similarity
  ... ORDER BY similarity DESC` works in an embedded SQL cursor. Embedded SQL matters
  here: the application user has no SQL privilege on `AdventDesk_Data` tables and
  needs none this way.
- There is nothing in the image to make a text embedding with: Embedded Python has
  no sentence-transformers, torch, transformers, onnxruntime or scikit-learn, and
  installing a model means downloading it at installation. So the vectors are made in
  ObjectScript: hashed word stems plus the kind of the issue, scaled to length 1.
  That finds texts that share words, which is what issue titles about the same
  supplier, part or dock do.
- With 25 cases the search reads every row. An HNSW index on the column was not
  tried.

## WebSocket and sessions on the Community Edition

The events of the desk (`AdventDesk.Events.Session`, `AdventDesk.Events.Socket`).

- A `%CSP.WebSocket` class in a web application with password authentication is
  served through the Web Gateway of the compose file as it is: `101`, frames both
  ways. In `Server()` a `Read()` with a timeout is the wait between two looks for
  news and the way to notice that the browser has gone
  (`$$$CSPWebSocketTimeout` against any other error).
- A browser sends no `Authorization` header with a WebSocket. A `GET` with HTTP
  Basic to a `%CSP.Page` class of the same application starts a session, and its
  cookie (`HttpOnly`, `SameSite=Strict`, path of the application) opens the socket
  as the same user. Without credentials such a page answers `200` with the HTML
  login page of IRIS, not `401`.
- `%session.Unlock()` at the start of `Server()`: otherwise every other request of
  the session (a second tab) waits until the socket closes.
- A session holds a licence connection until it times out, 15 minutes by default,
  and SCO Community 1.7.3 (8 licence units) gave seven of them to one user in our
  test. The eighth sign-in gets `503 Service Unavailable` as HTML, and so does a
  sign-in to the Management Portal. Requests of the REST API
  (`UseSession = 0`) and static files are not counted and keep working. An open
  socket holds its connection for as long as it is open, also after its session
  has timed out; the socket itself keeps working then.
- `%session.AppTimeout` set in `OnPreHTTP()` shortens the session of that page, and
  `%session.EndSession = 1` ends it with the request: the connection is free at once.
- Any page class of the namespace can be asked for under the path of a web
  application that serves files (`/advent-desk/Some.Class.cls`), and each such
  request with credentials starts a 15-minute session. `PermittedClasses` of the
  application, an ObjectScript pattern, limits that: a class that does not match
  is a `404` and starts nothing. Static files are not affected.
- In `deploy/aws/nginx.conf` a location that sets `Upgrade` and `Connection`
  for the socket has to repeat the `proxy_set_header` lines of the server block:
  one `proxy_set_header` in a location replaces all inherited ones.

## A REST dispatch class that documents itself

Verified while building `AdventDesk.API.Docs` (GET `/docs`, `/openapi.json`,
`/openapi.yaml` of any `%CSP.REST` class):

- `%CSP.REST.DispatchRequest` is `Final`, and `DispatchMap` is generated per class from
  its `UrlMap`, so neither can add an address. `ReportHttpStatusCode` can be
  overridden and is where `DispatchRequest` goes when no route matched: after
  `OnPreDispatch`, with the request authorized. A `<Map Prefix Forward>` is resolved
  inside `DispatchMap` of the top class, so the 404 of a forwarded address is reported
  by the top class too.
- The Embedded Python of the SCO image has PyYAML 6.0.3 (`/usr/irissys/mgr/python`,
  with many more packages than numpy, pandas and requests). Its default loader is
  YAML 1.1: an unquoted `2026-12-11` becomes a date, `no` a boolean, `07:30` a
  number. The contract is read with the resolvers of the YAML 1.2 core schema instead,
  which is how the `yaml` package of the frontend reads it.
- IRIS answers 401 without `WWW-Authenticate` for both our API and the SCO APIs,
  although `%CSP.REST.Login` sets the header. So a browser cannot open an address of
  the API by itself, and the documentation has a static page as its door
  (`api/docs/index.html`, web application `/advent-desk/docs`).
- `GET /api/mgmnt/v1/SC/spec/api/advent-desk/v1` answers the application user with a
  Swagger 2.0 listing IRIS generates from the `UrlMap` (no page, no parameters).
- `%DynamicObject.%Set(key, value, type)` refuses an object or array as value when a
  type is given (`<ILLEGAL VALUE>`), and there is no `%SetNull`: a null is
  `%Set(key, "", "null")`.

## Purchase orders through the SCO Data API

What we learned about `SC.Core.API.Data.PurchaseOrderApiImpl` of SCO 1.7.3 while
building [Order now](documentation.md#order-now-the-decision-goes-back-into-sco). Every
point was tried on the SCO image.

- `CreatePurchaseOrder(body)` with `lineItems` in the body creates the order and its
  lines (`SC_Data.PurchaseOrderLine`) in one call. `GetPurchaseOrderById(uid)` gives
  the order back with its `lineItems`. `UpdatePurchaseOrder(uid, body)` changes only
  the properties the body names. `DeletePurchaseOrder(uid)` deletes the lines too.
  A line has its own `UpdatePurchaseOrderLine(uid, body)`
  (`SC.Core.API.Data.PurchaseOrderLineApiImpl`): cancelling an order does not touch
  the status of its lines.
- SCO checks one thing on creation: that the `uid` is new. A supplier or a product
  that SCO does not have is accepted. `AdventDesk.Orders.Sco.Check()` therefore looks
  for the supplier, the products and the quantities itself before it calls SCO, and
  counts the lines afterwards.
- A timestamp has to be `YYYY-MM-DDTHH:MM:SSZ`. A day alone (`2026-12-15`) or a space
  instead of the `T` is answered with "bad JSON body in request", as is a value with
  three decimals. The desk sends days as `2026-12-15T00:00:00Z` and money with two
  decimals.
- SCO has no status of its own for "cancelled by the buyer": `orderStatus` is free
  text. The dataset uses `Open`, `FullShip` and `Closed`; the desk adds `Cancelled`,
  and sets `changeOrderDate`.
- **The business user cannot write a purchase order.** `POST
  /api/SC/scdata/v1/purchaseorders` as a user with `SC_SC_Business_User` is a 403: it
  needs `SC_Data_API:W`, the role holds `:R`. In process, inside our own web
  application, the same user cannot even read through the API class
  (`GetPurchaseOrderById` answers "Failed to get object PurchaseOrder."): the SCO web
  application gives the role `SC_SC_Dictionary_Select` to its requests (matching
  roles), ours does not. The user can read `SC_Data.PurchaseOrder` by SQL.
- So the write goes through the SCO production, which runs with the rights of the
  instance: the adapterless service `Advent Desk order desk`
  (`AdventDesk.Orders.Service`, called with `Ens.Director.CreateBusinessService` from
  the REST handler) sends the request synchronously to the operation `Advent Desk
  purchase order` (`AdventDesk.Orders.Operation`), which calls the Data API. The
  business user may do that, and the press answers in under half a second. Every
  press leaves its messages in the message store of the production, which is a
  second journal of who ordered what.
- An API class called outside a web request needs `%request` and `%response`
  (`AdventDesk.Analytics.Kpi.Quietly()` provides both), as the KPI and issue APIs do.
- `CloseIssue` of the issue API is refused while an analysis of the issue is in
  progress, and one issue analysis runs every 30 seconds. An order that answers an
  issue which is just being analysed leaves it open; `AdventDesk.Orders.Desk.Settle()`
  closes it at the next look (the next press, `GET /orders`, the watch of the events,
  the daily feed).

## SCO bug reports

The problems below are written up with steps to reproduce in
[sco-bug-reports/](sco-bug-reports/README.md), one file per issue. Most were
reproduced on the plain SCO image, with no Advent Desk code in it.

- `SC.Core.Util.DataLoader`: `LoadData` never calls `LoadBOM`; `LoadBOM` opens `bom.csv`,
  expects header names without spaces and cannot take `NO` in `Is Alternate`; every
  loader prints "... Loaded." and returns `$$$OK` even when the file does not exist.
- `GET /kpi/values/{name}?expandDimension=...` on a percentage KPI fails with
  `<DIVIDE> ConstructKpiValueResponse+20` when one member of the dimension has no
  record in the base (base value 0). We met it with a week level that had a member
  for shipments not delivered yet.
- A percentage KPI value is rounded up, not to the nearest whole number
  (448 of 648 is 69.1% and comes back as 70).
- `GET /api/SC/scdata/v1/backend-version` is documented as "requires SC_Data_API:READ",
  but no SCO role has SELECT on `SC_Core.Version`, so anyone but a superuser gets 500
  with `SQLCODE -99`. SCO Workbench cannot be opened with such a user.
- `GET /kpi/listings/{name}` answers 500 "Server error" for a user with the role
  `SC_SC_Business_User` (`<INVALID OREF>GetOrderByClause+2^SC.Core.API.ApiBaseImpl.1`
  inside); for a superuser it works.
- `GROUP BY status` over `SC_Data.SalesShipment` (and `orderStatus` over `SC_Data.SalesOrder`)
  fails to compile with `<FRAMESTACK>`.
- IPM cannot be installed into the `SC` namespace of the image, because of routine
  mappings left from the IPM the image was built with (see "IPM on the SCO image").

Smaller things, most of them listed at the end of that README: `GetKpiValue` writes a dump of
`%request` to the current device and `DeleteKpiDefinition` fails with
`<UNDEFINED> %response` outside a web request;
`SC.Core.Tasks.PredictSupplyShipmentLateArrival` fails with "SupplyShipTimeModel not
yet supported"; the limits on a custom object's description.

## The scenario analysis module

What we learned about `SC.Core.Analytics.SAM` of SCO 1.7.3 (Community Edition) while
building [What if it is late, asked of SCO](documentation.md#what-if-it-is-late-asked-of-sco).
The module is there and works; its API is `/api/SC/scsam/v1`.

How it runs:

- A template is created with `POST /scsam/v1/templates` (resource
  `SC_SAM_Template_API:Write`, which the business user role does not hold; the
  installer calls `SC.Core.Analytics.SAM.API.TemplateApiImpl.CreateTemplate` in
  process). A run is `POST /scsam/v1/scenarioanalysis`, or
  `POST /scbi/v1/runissueanalysis/{issue}` with `templateName` for an issue.
- The production starts a run within 30 seconds; one issue analysis every 30 seconds.
  Five snapshots with four impact rules each take about five seconds.
- A preprocessor returns a `%ListOfDataTypes`; every element becomes one option, and
  its value is put into the parameters of the transformation at
  `transformationParameterIdx`. Every rule gets the template parameters, then
  `samRunContext`, then the snapshot. A BPL impact rule gets
  `SC.Core.BP.Message.ImpactRequest` with `snapshotId` and answers in `impactResult`.
- A snapshot is read and changed through `snapshot.Query(sql, args)`. SCO rewrites the
  table names to delta views in the schema `SAM`; the tables of `SC_Data` stay as they are.
- The recommendation is a rule class (`Ens.Rule.Definition`) over
  `SC.Core.BP.Message.ComparatorContext`: `optionA` and `optionB` are objects keyed by
  the names of the impact rules, and the rule returns `A`, `B` or `equal`.
- For an issue, the options are stored as its `scenarios`, the issue goes to the status
  `workflow`, and `POST /scbi/v1/completeissueworkflow/{issue}` with `selectedOption`
  starts the call action of the chosen transformation rule (a BPL process that gets
  `SC.Core.BP.Message.CallActionRequest`). The process reports back with
  `ScenarioAnalysisApiImpl.CallActionStatus()`, and SCO closes the issue.

What went wrong on the way, each seen on SCO 1.7.3 with the template of this repository
(`AdventDesk.Scenario.Template`):

1. **Strings of a changed table come back in upper case.** In a snapshot whose
   transformation updated `SC_Data.SupplyShipment`,
   `snapshot.Query("SELECT uid, status FROM SC_Data.SupplyShipment WHERE status = 'Shipped'")`
   returns `FEED-20261213-SS-002` and `SHIPPED` for the rows of that table, while a
   table the snapshot did not change keeps its case. The delta view seems to lose the
   collation. `AdventDesk.Scenario.Rules.Road()` compares in upper case because of it.
2. **The issue shows one impact per scenario, and no recommendation.** With several
   impact rules, `supportingData` of a scenario of the issue holds only the last one
   ("RevenueLost : 3814.33"); the others are in the report of the scenario analysis
   only. The recommended option is not marked among the scenarios either: it is the
   `recommendation` (a snapshot id) of `GET /scsam/v1/scenarioanalysis/{id}`. The
   template ends with an impact in words, `AtStake`, for this reason.
3. **An impact result longer than 50 characters fails the whole run** with "Error
   while saving the impact result item" and no word about the length. Reproduce: an
   ObjectScript impact rule that returns a sentence of 60 characters.
4. **A template without a validation mapping is refused** ("missing or invalid:
   transformationValidationRulesMapping"), although a transformation does not need a
   validation. Reproduce: `POST /scsam/v1/templates` with `"transformationValidationRulesMapping": []`.
5. **`%`-functions do not parse in a snapshot query.**
   `snapshot.Query("SELECT %EXACT(uid) FROM SC_Data.SupplyShipment")` fails with a parse
   error of sqlglot, the library SCO rewrites the query with. `%EXACT` would have been
   the way around problem 1.
6. **Snapshots are left behind.** After a run, and after the issue is resolved, the
   schema `SAM` keeps three tables per changed table and option (for our template 30
   tables per run) until the task `SC.Core.Tasks.DeleteOldSnapshots` runs.
   `AdventDesk.Scenario.Desk.CleanUp()` drops them when a run is over.
7. **A rule class that does not compile shows as `<UNDEFINED>`.** With a
   recommendation rule that fails to compile, the run ends with
   `<UNDEFINED>EvaluateRules+25^Ens.Rule.Definition.1 *tRuleSet` and the issue analysis
   with `failed`; nothing names the class. A condition may not call a class method
   (`##class(X).Y(optionA)` does not parse); plain expressions over the options do.
8. **A template cannot be changed, and deleting it leaves its parts.**
   `SyncTemplate`/`UpdateTemplate` answer "transformation cannot be updated during
   template update", and after `DeleteTemplate` a new `CreateTemplate` of the same
   definition fails with "Transformation ShipmentDelayTransformation already exists":
   the transformation, the validation, the impact and their rules have to be deleted
   one by one (`TemplateComponentApiImpl.DeleteTemplateComponent`, `RuleApiImpl.DeleteRule`),
   which `AdventDesk.Scenario.Template.Remove()` does. Every version stays in the tables,
   marked inactive.
9. **The closed issue has no close time.** After `completeissueworkflow` and the call
   action, the issue is `closed` with `resolutionType` `bpl`, and `closeTime` and
   `resolutionUser` are empty, as with every issue SCO 1.7.3 closes (see the notes on the issues above).
10. **A query on a snapshot fails now and then on a small machine.** `snapshot.Query()`
   ends with `SQL error: Unexpected error occurred: <INVALID OREF>%OnNew+41^%sqlcq.SC.clsNNN.1`
   (SQLCODE -400) from inside the cached query of the delta view, SCO logs "Query
   execution failed", and the whole scenario analysis ends as `failed` ("Something
   went wrong while running impact"). The query is fine: the same one a moment later is
   answered. It never showed on a machine with ten cores and showed in about one
   analysis in eight on the runners of GitHub. Reproduce: hold the SCO container to one
   core (`docker update --cpus 1 <container>`), ask for the analysis of eight trucks one
   after the other (`POST /shipments/{id}/scenario`) and read the status of each. It was
   the plain `SELECT uid, estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE
   status = 'Shipped'` of an impact rule. `AdventDesk.Scenario.Rules.Ask()` asks a query
   that ends this way again, up to three times, and logs every failed try; with it, 21
   analyses on one core completed, one of them after such a failure.

These are notes, not yet bug reports in the form of
[sco-bug-reports/](sco-bug-reports/README.md): they were seen with Advent Desk
installed and are not reproduced on the plain image.
