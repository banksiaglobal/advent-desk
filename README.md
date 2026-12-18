# Advent Desk for Supply Chain

**TL;DR** A Monday-morning desk for a warehouse manager, built on InterSystems Supply
Chain Orchestrator. It says which lot to pack first, which supplier to call, which
days are too damp for the loading dock and which gift baskets cannot be built by
Christmas Eve, and it raises issues in SCO with what to do about each problem. Run
it with `docker compose up -d` and open http://localhost:52773/ as `sam` (password
`cookies-before-coffee`), or try the
[online demo](https://advent-desk.sandbox.banksia.global) with the same account.

![Today on a Monday in December: the morning brief and the seven coupons](docs/img/hero-today.png)

## Five minutes for a reviewer

Open the [online demo](https://advent-desk.sandbox.banksia.global) as `sam` (password
`cookies-before-coffee`); on a local stack the same screens are at
http://localhost:52773/advent-desk/index.html. The five decisions of Sam's morning,
each with its screen and the section that explains it:

1. [**Whom to call.**](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/suppliers) The supplier that was late in the last 7 days (SCO
   Business KPI) and its truck with the highest chance of arriving late
   (IntegratedML): [The late-delivery model](#the-late-delivery-model).
2. [**Which lot to pack first.**](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/lots) The lot the next-lot rule picks,
   and the lots it skipped and why (contest task 2): [API](#api).
3. [**Which days are too damp for the dock.**](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/humidity) The forecast against
   the threshold of an SCO Business KPI, and the storm week of the own dataset,
   which the API plays as a preview with `?scenario=storm`:
   [The humidity forecast](#the-humidity-forecast).
4. [**Which baskets cannot be built by Christmas Eve.**](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/baskets) The demand
   plan against the recipes, the shelves and the trucks, and what a short basket
   waits for: [Baskets at risk](#baskets-at-risk).
5. [**What is still open.**](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/issues) The issues SCO raised by itself with
   what to do about each ([The issues](#the-issues)), and "Seen this before?" with
   the past cases from IRIS Vector Search
   ([Similar past cases](#similar-past-cases)).

The to-do list that leads to these screens is ordered by what each line is worth:
`GET /today` gives every line the gift baskets and the revenue that depend on it,
and `GET /shipments/{id}/delay` says what a late truck costs:
[The price of a decision](#the-price-of-a-decision). A call to a supplier does not
end with the call: the desk holds the sheet for it, writes the promise into SCO
Issue Management and checks the next day whether the truck came:
[Following a call through](#following-a-call-through).

## Contents

- [Five minutes for a reviewer](#five-minutes-for-a-reviewer)
- [Team](#team)
- [Quick start](#quick-start)
- [Accounts](#accounts)
- [Install with IPM](#install-with-ipm)
- [How it is put together](#how-it-is-put-together)
  - [The dataset](#the-dataset)
  - [The own dataset](#the-own-dataset)
  - [The humidity forecast](#the-humidity-forecast)
  - [The issues](#the-issues)
  - [Similar past cases](#similar-past-cases)
  - [Baskets at risk](#baskets-at-risk)
  - [Order now: the decision goes back into SCO](#order-now-the-decision-goes-back-into-sco)
  - [The price of a decision](#the-price-of-a-decision)
  - [The portfolio of decisions](#the-portfolio-of-decisions)
  - [Following a call through](#following-a-call-through)
  - [What if it is late, asked of SCO](#what-if-it-is-late-asked-of-sco)
  - [The trucks on a map](#the-trucks-on-a-map)
    - [Where the trucks will be tomorrow](#where-the-trucks-will-be-tomorrow)
    - [Roads from Google Maps](#roads-from-google-maps)
  - [Alerts when the desk is closed](#alerts-when-the-desk-is-closed)
  - [The supplier answers himself](#the-supplier-answers-himself)
  - [The night shift](#the-night-shift)
  - [The calendar](#the-calendar)
- [The web interface](#the-web-interface)
  - [Today](#today)
  - [Lots, write-off, suppliers, stores](#lots-write-off-suppliers-stores)
  - [Humidity, baskets, issues](#humidity-baskets-issues)
  - [The advent calendar](#the-advent-calendar)
  - [On the floor](#on-the-floor)
  - [On every screen](#on-every-screen)
- [API](#api)
  - [The API documents itself](#the-api-documents-itself)
  - [Looking ahead](#looking-ahead)
  - [The contest checklist](#the-contest-checklist)
  - [Cubes and Business KPIs](#cubes-and-business-kpis)
  - [How a number was computed](#how-a-number-was-computed)
  - [Dashboard in SCO Workbench](#dashboard-in-sco-workbench)
  - [SQL views for BI tools](#sql-views-for-bi-tools)
  - [Dashboard in Apache Superset](#dashboard-in-apache-superset)
  - [Dashboard in Tableau](#dashboard-in-tableau)
  - [The late-delivery model](#the-late-delivery-model)
  - [The model against what happened](#the-model-against-what-happened)
  - [Real-time IntegratedML utility](#real-time-integratedml-utility)
  - [The morning brief](#the-morning-brief)
  - [Ask the desk](#ask-the-desk)
  - [The desk for AI assistants](#the-desk-for-ai-assistants)
  - [The morning report as PDF](#the-morning-report-as-pdf)
  - [Alerts in real time](#alerts-in-real-time)
- [Bonus table](#bonus-table)
- [Online demo](#online-demo)
- [Development](#development)
- [License](#license)

A Monday-morning desk for Sam, the warehouse manager at CrunchCo Distribution.
Built on InterSystems Supply Chain Orchestrator (SCO) for the
[InterSystems "Holiday Rush Supply Chain" contest](https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain).

Status: data API with a live calendar and real-time late-delivery risk. The stack
starts with one command, the contest dataset is loaded into the SCO data model, and
the endpoints for lots, suppliers, stores and the Today screen answer from it. After
the dataset ends (December 11, 2026) a Task Manager task writes one more day of
warehouse life every night, so the desk shows the real date. Every supply shipment
gets its chance of arriving late from an IntegratedML model within seconds of being
shipped. The Humidity screen shows how damp the air at the warehouse has been, from
the project's own dataset, and the advent calendar has a window for every day of
December 1 to 24. The SCO production reads the weather forecast for the warehouse
every hour, and the desk says which of the next seven days are too damp for the
loading dock. Expired lots, damp days and the supplier of the week that keeps
arriving late are issues in SCO Issue Management: SCO raises them from Business KPIs,
a process of the SCO production writes what to do about each, and Sam closes them on
the Issues screen. And the desk says which gift baskets the warehouse cannot build
by Christmas Eve: the demand plan against the recipes, the stock that can still ship
and the trucks on the road.

## Team

- [Elena Karpova](https://community.intersystems.com/user/elena-karpova): web interface
- [Maria Nesterenko](https://community.intersystems.com/user/maria-nesterenko): backend

## Quick start

Requires Docker with about 4 GB of memory for containers. The first start pulls the
SCO image (6.5 GB).

```bash
git clone https://github.com/banksiaglobal/advent-desk.git
cd advent-desk
docker compose up -d
```

The first start takes about a minute after the images are pulled: it downloads the
contest dataset, loads it into SCO and builds the analytics cubes. Wait until the
`sco` service is healthy:

```bash
docker compose ps
```

Then check the API with the application account (see [Accounts](#accounts)):

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/meta
```

| What | Where |
|---|---|
| Advent Desk API | http://localhost:52773/api/advent-desk/v1 |
| Advent Desk web interface | http://localhost:52773/ (sign in with the application account) |
| SCO Management Portal | http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC |
| SCO REST APIs | http://localhost:52773/api/SC/scdata/v1, `/api/SC/scbi/v1`, `/api/SC/scmodel/v1` |
| IRIS superserver (JDBC, VS Code, SCO Workbench) | localhost:1972 |

To stop: `docker compose down`. Data stays in the `sco-durable` volume.
`docker compose down -v` also wipes the data, the next start installs from scratch.

## Accounts

- **Application account.** The installer creates the user from `ADVENT_DESK_USER` and
  `ADVENT_DESK_PASSWORD` with the SCO role `SC_SC_Business_User`. The local demo
  defaults are in [.env.example](.env.example). Copy it to `.env` and set your own
  password for anything reachable from the internet.
- **SCO administrator.** `SuperUser` with the default password of the SCO image. SCO
  asks to change it on the first login to the Management Portal, and no REST API
  accepts this account before that.

## Install with IPM

Advent Desk is also an [IPM](https://github.com/intersystems/ipm) package
([module.xml](module.xml)): its SCO components and the REST API, for an SCO instance
that is already running, without Docker Compose.

**1. IPM.** The SCO image has no IPM in it. Install it in the `%SYS` namespace and map
it to the others (in `SC` itself the IPM installer fails on this image, see
[docs/sco-notes.md](docs/sco-notes.md)):

```bash
docker exec -it <sco container> iris session IRIS -U %SYS
```

```objectscript
s r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" d r.Get("/packages/zpm/latest/installer"),$system.OBJ.LoadStream(r.HttpResponse.Data,"c")
zpm "enable -map -globally"
```

**2. Advent Desk.** In the `SC` namespace, from a copy of this repository on the server
(for a container: `docker cp advent-desk <sco container>:/tmp/advent-desk`):

```objectscript
zn "SC"
zpm "load /tmp/advent-desk"
```

Once the package is in the registry of the Developer Community, the command is
`zpm "install advent-desk"`, and no copy of the repository is needed.

The installation takes a couple of minutes and needs the server to reach
raw.githubusercontent.com. It

- compiles the `AdventDesk` classes and creates the web application `/api/advent-desk/v1`;
- downloads the contest dataset (17 files, checked against their SHA-256) and loads
  it, when `SC_Data` has no data yet;
- loads the own dataset, which travels inside the package;
- adds the humidity objects to the SCO data model and reads the weather forecast
  (when the server reaches api.open-meteo.com; without it the forecast is empty);
- adds its services and operations to the SCO production, trains the late-delivery
  model, builds the cubes and creates the eleven Business KPIs.

The package does not carry the web interface (it is built by Docker Compose) and does
not create a user. Call the API with any SCO user, or create the application account
of the Docker installation:
`do ##class(AdventDesk.Setup.Installer).EnsureAppUser("sam", "<password>")`.

**3. Check that it worked.**

- `zpm "list"` shows `advent-desk 0.1.0` next to `isc-supply-chain 1.7.3`.
- The installation ends with the KPI values of the contest dataset and
  `Activate SUCCESS`:

  ```
  [installer]   SupplierOnTimeDelivery = 59.6% (994 of 1667)
  [installer]   SupplierOnTimeLast7Days = 34.6% (112 of 324)
  [installer]   PurchaseOrdersOnTime = 53.8% (672 of 1250)
  [installer]   InventoryExpiringSoon = 42.9% (51 of 119)
  [installer]   InventoryExpired = 8
  [installer]   SalesOrdersLate = 26.8% (1054 of 3934)
  ```

- `do ##class(AdventDesk.Test.Runner).Run()` runs the unit tests against the installed
  package and ends with `ADVENT_DESK_TESTS=OK`.
- With a Web Gateway in front of SCO:
  `curl -u <user> http://localhost:52773/api/advent-desk/v1/meta`.

`scripts/ipm-check.sh` does all of this on throwaway containers: it starts the plain
SCO image, installs IPM, builds the package from this folder, installs that package on
a second plain SCO that has nothing else of this repository, and runs the unit tests
there. It prints `IPM_CHECK=OK`.

`module.xml` names the packages of `src/AdventDesk` one by one, so a new package has to
be added to it; `scripts/module-check.sh` compares the two lists, and GitHub Actions
runs it on every push.

## How it is put together

```
docker-compose.yml        SCO Community Edition + InterSystems Web Gateway
webgateway/               Web Gateway configuration (from sco-community-setup-example)
scripts/iris-init.sh      runs in the SCO container after IRIS starts: dataset, classes, installer
scripts/fetch-dataset.sh  downloads the contest dataset and checks it against dataset.sha256
src/AdventDesk/           ObjectScript classes, loaded into the SC namespace
  Config.cls              application settings, first of all the application date
  Setup/Installer.cls     web applications, application user, settings, daily task
  Setup/Production.cls    adds the scoring, the weather, the issue and the scenario items to the SCO production
  Setup/Dataset.cls       loads the CSV files into the SC_Data tables
  Setup/OwnDataset.cls    adds the humidity object to the SCO data model, loads the own dataset
  Core/Dates.cls          date helpers shared by every calculation
  Core/Lots.cls           lot statuses, the next-lot rule (contest task 2), write-off
  Core/Baskets.cls        baskets at risk: demand plan, recipes, usable stock, trucks on the road
  Core/Promises.cls       what a supplier promised on the phone: kept or broken, checked with the daily feed
  Core/Route.cls          the way of a truck on a map: great-circle arc, distance, position at a moment,
                          and the same along a road (encoded polylines)
  Maps/Google.cls         roads from the Google Maps Platform Routes API: asked once for a pair of
                          places, kept for 29 days, a daily limit; the key the browser draws the map with
  Scenario/*.cls          "what if it is late?" on the scenario analysis module of SCO: the
                          template, its rules, the BPL impact rule and call action, the
                          Workflow task, the services that follow a run through
  Data/WriteOff.cls       the write-off log
  Data/Promise.cls        the promises of the suppliers about their trucks, and how each ended
  Data/Scenario.cls       the scenario analyses the desk asked SCO for, and the task of each
  Data/Request.cls        the questions the desk sent suppliers about their trucks, and what came of each
  Supplier/*.cls          "the supplier answers himself": the BPL process that asks, waits and
                          weighs the answer, the door a supplier answers at without an account,
                          the reader of the Telegram chat, the simulator, who keeps their word
  Data/Order.cls          the journal of "order now": the purchase orders the desk placed in SCO
  Orders/*.cls            "order now": what to order for a short basket and from whom, the
                          service and operation of the SCO production that write the purchase
                          order with the SCO Data API, taking an order back
  Data/RoadRoute.cls      the roads a routing service gave, one per pair of places, deleted before they are 30 days old
  Data/NightAction.cls    the journal of the night shift: what the desk did itself and what it prepared
  Night/*.cls             the night shift: the run, the policy of what the desk may do by itself,
                          the letter to a store
  Data/PastCase.cls       past cases with a vector each, searched by IRIS Vector Search
  Data/Event.cls          the log of events: issues opened and closed, write-offs, late deliveries,
                          promises kept and broken, alerts raised
  Data/Alert.cls          the alerts of the desk, one per cause, with the read mark and what is no longer true
  Events/*.cls            what the desk notices by looking at SCO, the sign-in page and
                          the WebSocket that pushes the events to the screens
  Analytics/*.cls         six cubes of the desk and the SCO Business KPIs
  BI/Views.cls            read-only SQL views for BI tools, and the account that may read them
  Issues/*.cls            the issues of SCO Issue Management: raising them from the issue
                          KPIs, the BPL process that writes the recommendation, logging
                          and closing through the SCO APIs, similar past cases
  Weather/*.cls           the humidity forecast: call to Open-Meteo from Embedded Python,
                          service and operation for the SCO production, the days in the
                          SCO data model, the storm scenario
  API/Dispatch.cls        REST routes of /api/advent-desk/v1
  API/*.cls               one class per screen: Meta, Today, Summary, Lots, Suppliers, Shipments,
                          Map, Stores, Promises, Scenario, Requests, Humidity, Advent, Issues, Baskets,
                          Report, Events, Alerts, Ask, Model, Contest
  Summary/*.cls           the morning brief: template, call to a Claude model from Embedded
                          Python, check of every number against the data
  Report/Morning.cls      the morning report as a PDF file, written in Embedded Python
  ML/LateDelivery.cls     late-delivery model: features in SQL, fit in Embedded Python,
                          published to IntegratedML as PMML
  Portfolio/*.cls         the portfolio of decisions: the scenarios from a seed, the actions and
                          their cost, the sets under a budget (Count), and the answer of the
                          day that is counted at night and kept (Plan); API/Portfolio.cls serves it
  ML/Accuracy.cls         what the model said against what happened, on deliveries it
                          had not seen
  RealTimeML/*.cls        real-time IntegratedML utility: scoring operation, watcher
                          service, functions for rules and transformations, result table
  Alerts/Rules.cls        the rules that raise alerts: likely late trucks, lots within the
                          ship window, damp days, broken promises
  Alerts/Channels.cls     delivery of the alerts by e-mail (SMTP) and Telegram
  Ask/*.cls               a question in plain words: the read-only tools over the answers of
                          the API, the conversation with a Claude model that calls them, the
                          rules that answer without a model, the limits
  Feed/Daily.cls          the daily feed: writes the days after the dataset ends
  Feed/Random.cls         seeded random numbers, so every installation writes the same days
  Tasks/DailyFeed.cls     Task Manager task that runs the feed every night
  Test/*.cls              %UnitTest classes and their runner
scripts/run-tests.sh      runs the unit tests inside the SCO container
scripts/smoke-test.sh     calls every implemented endpoint and checks the answers
scripts/build-frontend.sh builds the web interface in the `frontend` container and moves it into place
scripts/rebuild-check.sh  rebuilds the web interface and checks that no page is missing meanwhile
scripts/workbench.sh      starts SCO Workbench and loads the dashboard into it
scripts/superset.sh       starts Apache Superset with a dashboard over the SQL views
scripts/build-own-dataset.py  builds the files of the own dataset
scripts/ipm-check.sh      installs the IPM package on a plain SCO image and runs the tests there
scripts/module-check.sh   checks that module.xml names every package of src/
own-dataset/              our own data: humidity history of the warehouse, a damp week for the
                          storm scenario, lots for the next-lot rule, the casebook of past cases
workbench/dashboard.json  the Advent Desk dashboard for SCO Workbench
superset/                 Apache Superset for the SQL views: image, settings, the dashboard as files
.github/workflows/        the same two checks on every push, and the deploy of the online demo
deploy/aws/               online demo: CloudFormation template, the proxy in front of it, deploy script
frontend/                 web interface: React + Vite + TypeScript, built into frontend/dist
api/openapi.yaml          API contract shared with the frontend
api/docs/index.html       the page that opens the documentation the API builds of itself (GET /docs)
docs/sco-notes.md         what we verified inside the SCO image
docs/sco-bug-reports/     SCO problems we met, written up as issues with steps to reproduce
module.xml                IPM package definition, see Install with IPM
```

Package planned next: `AdventDesk.Interop.*` (weather production).

Everything runs inside the mandatory contest image
`intersystems/supplychainorchestrator-community:2026.1-1.7.3`. Advent Desk uses the SCO
data model (`SC_Data`), analytics cubes, Business KPIs and Issue Management, and adds
its own REST API and web interface on top.

### The dataset

The contest dataset is not stored in this repository. `scripts/fetch-dataset.sh`
downloads it from
[sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup)
at a pinned commit and verifies checksums. On the first start the SCO container runs
the script by itself and loads the files into `SC_Data`. The mapping of files to
tables is in [docs/sco-notes.md](docs/sco-notes.md).

The installer loads the data once. It never deletes or reloads data that is already there.

### The own dataset

The contest dataset has no weather, and contest task 3 is about humidity. Advent Desk
therefore brings data of its own, in [own-dataset/](own-dataset/README.md):

- `humidity-history.csv`: 1,584 hourly readings of the air humidity at the warehouse
  from October 1 to December 5, 2026, taken from the historical weather data of
  [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). The installer adds an object
  `HumidityReading` to the SCO data model through SCO's data model API and loads
  the readings into it. SCO then serves them itself:

  ```bash
  curl -u sam http://localhost:52773/api/SC/scdata/v1/humidityreadings
  ```

  The Humidity screen is drawn from these readings. Open it with "the history so
  far" in the Monday-morning test of the Today screen, or at
  `http://localhost:52773/advent-desk/index.html#/humidity`. Its endpoint gathers the
  hours into days and counts the damp ones:

  ```bash
  curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity/history"
  ```

  ![The Humidity screen: 17 damp days of 66, day by day, and the count at other thresholds](docs/img/humidity-screen.png)

  A day is damp when its average humidity is above the threshold (80% unless
  `?threshold=` says otherwise). The table under the chart says how many days would
  have been damp at 70, 75, 85 and 90%, which is how the threshold of the humidity
  alert can be picked from data.

- `storm-forecast.csv`: the last seven days of that history (November 29 to
  December 5) gathered into days: three ordinary days, then four damp ones, up to
  93%. It is the storm scenario of [the humidity forecast](#the-humidity-forecast):
  the same week laid over the days from the application date on, so the humidity
  alert can be shown when the real forecast is dry.

- `lots.csv`: 48 lots with expiration dates around every edge of the next-lot rule
  (expired yesterday, expires today, 20, 21 and 22 days left and so on). They are
  extra stock and change every number, so they are loaded on request only, see
  [own-dataset/README.md](own-dataset/README.md). The unit tests check the rule
  against them.

- `past-cases.csv`: the casebook, 25 cases of earlier seasons with what went wrong
  and what was done about it. They are written for this project, nobody's real
  records. The installer gives every case a vector and
  [similar past cases](#similar-past-cases) are found among them.

`scripts/build-own-dataset.py` builds the humidity files and the lots again; the
casebook is written by hand.

### The humidity forecast

Contest task 3: warn Sam before damp air reaches the loading dock. The contest
dataset has the coordinates of the warehouse and nothing about the weather, so the
forecast comes from [Open-Meteo](https://open-meteo.com/) (CC BY 4.0, no key).

- **In the SCO production.** The Business Service `Advent Desk weather forecast`
  asks Open-Meteo once an hour for the hourly forecast at the warehouse (the call is
  made in Embedded Python) and sends it to the Business Operation
  `Advent Desk humidity store`. The messages are in the message viewer of the
  production like any other.
- **In the SCO data model.** The operation keeps the hours in `HumidityReading`
  (`kind` = `forecast`, next to the history) and their days in `HumidityDay`, a
  second object the installer adds through SCO's data model API: one record per
  day with the average, highest and lowest humidity. SCO serves both:

  ```bash
  curl -u sam "http://localhost:52773/api/SC/scdata/v1/humiditydays?scenario=live"
  ```

- **As an SCO Business KPI.** `WarehouseHumidityHigh` is the highest daily average
  of the next seven days, on the cube `AdventDeskHumidity`. Its warning threshold is
  the humidity threshold of the desk: a day is damp when its average is above it
  (80% at first, the same rule as on the Humidity screen). The class of the cube is
  made by the installer, because the object it stands on does not exist before.
- **On the desk.** `GET /humidity` returns the seven days, the threshold and the
  stock of the goods that go stale first. The Today screen gets the coupon
  "Dampest day ahead" and, when a damp day is ahead, the to-do "Clear the loading
  dock by ... evening". The advent calendar shows the forecast in its windows.

  ```bash
  curl -u sam http://localhost:52773/api/advent-desk/v1/humidity
  curl -u sam -X PUT -H "Content-Type: application/json" -d '{"threshold": 85}' \
       http://localhost:52773/api/advent-desk/v1/humidity/threshold
  ```

  The second call writes the threshold into the KPI definition in SCO and has the
  days judged again. Changing the threshold of the KPI in SCO itself works as well;
  the desk follows at the next hourly forecast, or at once after
  `do ##class(AdventDesk.Analytics.Kpi).BuildHumidity()`.

To show the alert in a dry week, switch to the storm scenario: the damp week of the
own dataset replaces the forecast, and `/humidity` says `scenario: storm`,
`source: scenario-file`. The forecast of Open-Meteo keeps arriving underneath and is
back with the second command.

```bash
docker compose exec -T sco iris session IRIS -U SC '##class(AdventDesk.Weather.Forecast).Use("storm")'
docker compose exec -T sco iris session IRIS -U SC '##class(AdventDesk.Weather.Forecast).Use("live")'
```

To only look at such a week, ask for it with `?scenario=storm`. `GET /humidity`,
`/today`, `/summary`, `/advent` and `/report.pdf` then answer as if the damp week were
the forecast, for the one request: the setting stays, nothing is stored and SCO
raises no issue (`AdventDesk.Weather.Forecast.Play()`; the REST dispatcher ends it
with the answer, as it does for a [look ahead](#looking-ahead)). A `POST` or `PUT`
with `scenario` answers 400.

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity?scenario=storm"
```

Without a network the installation goes through, the service logs a warning every
hour and `/humidity` answers with an empty forecast; the storm scenario still works.

### The issues

The Issues screen shows SCO Issue Management, and nothing else: every issue on it
is a row of `SC_Data.Issue`, and SCO Workbench and SCO's own API show the same ones.

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/issues?status=open"
curl -u sam "http://localhost:52773/api/SC/scdata/v1/issues?status=open"
```

- **SCO raises them.** Four Business KPIs are issue KPIs (`issueKpi: true`), and
  SCO raises one issue for every record behind such a KPI: an expired lot that
  still has stock (`InventoryExpired`), a damp day of the forecast
  (`HumidityDampDays`), a supplier with fewer than 10% of its deliveries of the
  last 7 days on time, of at least 3 (`SuppliersOnNaughtyList`), and a basket that
  is short even if every truck arrives (`BasketsShort`). When the record stops matching, SCO closes
  the issue by itself: write a lot off and its issue is gone, move the humidity
  threshold up and the damp days close. On December 11 that is 8 lots, 2 baskets
  and whatever the weather brings; no supplier is on the naughty list that day
  (the worst, North Pole Confections, has 15 of 56 deliveries of Dec 5–11 on
  time).
- **A BPL process of the SCO production writes the advice.** The KPIs name
  `Advent Desk issue analysis` as their analysis service. SCO queues an analysis
  for every new issue and sends it to that process, which looks at the record and
  writes the recommendation, the cause and the impact into SCO's analysis record:
  which lot to pack instead of the expired one, how many trucks of the supplier are
  on the road and who delivers on time in the last 7 days, by which evening to clear the
  dock, how many units of which part to order. It also gives the issue its title, since SCO starts every issue of a KPI
  with the description of the KPI. SCO starts one analysis every half a minute, so
  the advice of a dozen issues arrives over a few minutes.
- **Sam logs and closes them.** `POST /issues` creates an issue with SCO's data
  API (the buttons "Log an issue" of the screens), `POST /issues/{id}/resolve`
  closes one with SCO's KPI API, with Sam's comment as the resolution note. An
  issue Sam closed stays closed.

```bash
curl -u sam -X POST -H "Content-Type: application/json" \
     -d '{"title": "Dock door 3 sticks", "source": "manual", "severity": "low"}' \
     http://localhost:52773/api/advent-desk/v1/issues
curl -u sam -X POST -H "Content-Type: application/json" -d '{"comment": "Fixed"}' \
     http://localhost:52773/api/advent-desk/v1/issues/ISS-1001/resolve
```

SCO looks at its issue KPIs every minute. The desk does not wait for that: after a
write-off, a new forecast, a change of the threshold and the nightly feed it has SCO
go through the KPIs at once. One thing SCO does not do is raise an issue a second
time for a record that matched, stopped and matches again (the threshold went up
and came back): the desk opens the issue SCO closed again.

### Similar past cases

An issue rarely happens for the first time. `GET /issues/{id}/similar` answers with
the past cases that look most like the issue and with what was done about each:

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/issues/ISS-1001/similar
```

```json
{"cases": [{"when": "2025-12", "what": "Dock door 3 sticks halfway",
            "fix": "Maintenance replaced the roller track the same afternoon. Trucks used doors 1 and 2 meanwhile.",
            "similarityPct": 87, "source": "casebook", "issueId": null}]}
```

The search is IRIS Vector Search. The cases are rows of `AdventDesk_Data.PastCase`
with a `VECTOR(DOUBLE, 256)` column, and one SQL statement ranks them against the
vector of the issue:

```sql
SELECT TOP 3 caseId, happenedIn, what, fix,
       VECTOR_COSINE(embedding, TO_VECTOR(?, DOUBLE, 256)) AS similarity
  FROM AdventDesk_Data.PastCase
 ORDER BY similarity DESC
```

The cases come from two places:

- the casebook of the own dataset, [own-dataset/past-cases.csv](own-dataset/README.md),
  loaded by the installer (`source: casebook`);
- every SCO issue a person closed with a comment: the title is what went wrong, the
  comment is what was done (`source: issue`). The table is brought up to date with
  `SC_Data.Issue` on every question, so an issue closed in SCO Workbench counts as
  well. An issue SCO closed by itself has no comment and is no case. Neither is an
  issue the desk closed itself (the night shift when the truck arrived, a scenario
  analysis that is over, promises that are settled): its note says how the matter
  ended, not what a person did, and SCO has `Advent Desk` as its `resolutionUser`.

The vectors are not made by a language model. The SCO image has none, and the answer
should not depend on a service outside. A text is cut into word stems (lower case,
no numbers, dates or stop words, the first five letters), every stem is hashed into
one of 256 places with a sign, the kind of the issue (supplier, expiry, humidity,
basket) is one more feature with a weight of 1.5, and the vector is scaled to length
1: [`AdventDesk.Issues.Similar`](src/AdventDesk/Issues/Similar.cls). So "similar"
means "shares words": `Dark Chocolate Santas: lot expired` finds the expired Santas
of last year, and would not find a case that says the same in other words. A case
below 30% is not shown, and an answer has three cases at most. There is no vector
index: with a few dozen cases the search reads every row.

### Baskets at risk

The three problems of the contest meet in one question: can the warehouse build
the gift baskets the stores will ask for before Christmas Eve?

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/baskets
curl -u sam http://localhost:52773/api/advent-desk/v1/baskets/PROD003
```

Everything is read from the SCO data model, against the application date:

- **Demand** is the demand plan (`SC_Data.DemandPlan`): the daily demand of every
  day from today to December 24. Once Christmas Eve has passed the board looks two
  weeks ahead instead.
- **The recipe** is the bill of materials (`SC_Data.BOM`).
- **The shelf** is the stock the next-lot rule would ship: in stock, not expired
  and not within 21 days of its expiration. Lots that are too close to ship do not
  build baskets.
- **The road** is the supply shipments that are shipped and not delivered, each
  with its chance of arriving late from the late-delivery model.

A part that several baskets use is divided between them in proportion to what each
needs, so the same cookies are never promised to two baskets. A basket is `covered`
when the shelf is enough, `trucks` when it is enough only together with every
shipment on the road, and `short` when even that is not enough. On December 11 two
baskets are short, four wait for trucks and two are covered: Dark Chocolate Santas
are needed 4,247 times, 380 are on the shelf and 1,898 on eight trucks.

The Today screen gets the coupon "Baskets short by Dec 24" (2 / 8: the two that
stay short even if every truck arrives, with "4 more wait for trucks on the road"
under the figure) and the to-do "Order 1,969 more Dark Chocolate Santas today". The short baskets are counted by
the SCO Business KPI `BasketsShort` on the cube `AdventDeskBaskets`, so SCO raises
an issue about each of them and the analysis process writes what to order, see
[The issues](#the-issues).

### Order now: the decision goes back into SCO

The desk does not stop at "Order more today." For a basket that stays short even if
every truck arrives it says what to order, from whom and for which day, and one
press writes that decision into SCO as a purchase order.

```bash
# What the desk would order. Changes nothing.
curl -u sam http://localhost:52773/api/advent-desk/v1/baskets/PROD008/order
# The press of the button: the purchase order is in SCO
curl -u sam -X POST -H 'Content-Type: application/json' \
  -d '{"note":"Agreed with purchasing by phone."}' \
  http://localhost:52773/api/advent-desk/v1/baskets/PROD008/order
# The orders the desk placed, and where each stands in SCO now
curl -u sam http://localhost:52773/api/advent-desk/v1/orders
# Take one back while the supplier has not shipped it
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/orders/ADV-PO-1001/cancel
# The same order, asked of SCO itself
curl -u sam http://localhost:52773/api/SC/scdata/v1/purchaseorders/ADV-PO-1001
```

On December 14 the proposal for the Office Party Sharing Tray reads (shortened):

```json
{
  "basket": { "id": "PROD008", "name": "Office Party Sharing Tray", "short": 45, "status": "short" },
  "orderable": true,
  "orders": [{
    "supplierId": "SUP-0006", "supplierName": "Ribbon & Box Packaging",
    "why": "Ribbon & Box Packaging has the best record of the 6 suppliers that deliver Dark Chocolate Santas: 17 of 29 trucks on time in the last 7 days. Its trucks are 3 days on the road, the median of its 285 deliveries.",
    "requestedShipDate": "2026-12-15", "requestedDeliveryDate": "2026-12-18", "arrivesByHorizon": true,
    "lines": [{ "item": "PART008", "itemName": "Dark Chocolate Santas", "units": 264, "unitPrice": 3.25, "value": 858,
                "needed": 3202, "onShelf": 1758, "onRoad": 1180 }]
  }],
  "summary": "Order 264 Dark Chocolate Santas from Ribbon & Box Packaging for $858.00, requested for Dec 18, before the end of Dec 24.",
  "saves": { "baskets": 74, "revenue": 4214.26, "display": "74 baskets, $4,214" },
  "limits": { "daily": 10, "placedToday": 0, "remaining": 10 }
}
```

`POST` orders exactly that and nothing else: the body takes a note and no figures.
It answers `201` with the order as the desk keeps it and as SCO holds it, read back
from SCO:

```json
{
  "orderId": "ADV-PO-1001", "state": "open", "cancellable": true,
  "placedBy": "sam", "placedOn": "2026-12-14", "note": "Agreed with purchasing by phone.",
  "issue": { "id": "DAD1384B-F953-11F1-BEA5-064185AD4C34", "state": "closed",
             "note": "Ordered 264 Dark Chocolate Santas from Ribbon & Box Packaging: purchase order ADV-PO-1001, requested for Dec 18. Agreed with purchasing by phone." },
  "sco": { "uid": "ADV-PO-1001", "orderStatus": "Open", "supplierId": "SUP-0006", "orderValue": 858,
           "requestedShipDate": "2026-12-15", "requestedDeliveryDate": "2026-12-18", "dataSource": "advent-desk",
           "lines": [{ "uid": "ADV-PO-1001-10", "productId": "PART008", "quantity": 264, "value": 858, "status": "Active" }] }
}
```

What happens with one press:

1. **A purchase order in SCO.** One `SC_Data.PurchaseOrder` per supplier with a
   line per part, status `Open`, `dataSource` `advent-desk`, ids `ADV-PO-1001`,
   `ADV-PO-1002`, ... It is written by SCO's own Data API
   (`SC.Core.API.Data.PurchaseOrderApiImpl.CreatePurchaseOrder`), called by an
   operation of the SCO production: the business user of the desk may read purchase
   orders and not write them, the production may
   ([docs/sco-notes.md](docs/sco-notes.md#purchase-orders-through-the-sco-data-api)).
   All orders of a press are written or none.
2. **The issue is answered.** The open issue of SCO Issue Management about the basket
   is closed with what was ordered as its resolution. SCO closes no issue while it
   analyses it; then the order stands, the answer says `"state": "pending"`, and the
   desk closes the issue as soon as SCO lets it. The issue of another basket that
   waits for the same part stays open, and its recommendation now names the order:
   "264 Dark Chocolate Santas are on order from Ribbon & Box Packaging (ADV-PO-1001),
   requested for Dec 18. Watch that it ships."
3. **The screens hear of it.** An `order.placed` event goes to every open screen
   ([Alerts in real time](#alerts-in-real-time)). `GET /baskets` and
   `GET /baskets/{id}` carry the order next to the basket (`orders`,
   `limitingItemOnOrder`, `parts[].onOrder`), the verdict says "264 units are on
   order from Ribbon & Box Packaging (ADV-PO-1001), requested for Dec 18, before the
   end of Dec 24." instead of "Order more today.", and the "Order ... more" line
   leaves the to-do list of `GET /today`.
4. **The supplier ships it.** The daily feed ships a desk order on its requested
   ship day, whatever else is due that day, as the truck
   `feed-<day>-ss-<order id>`. From then on the units are on the road: the board
   counts them, the late-delivery model gives the truck its chance of arriving late,
   and the order reads `shipped`, then `delivered`, in `GET /orders`.

The board does not count an order that has not shipped. A basket with an order
stays `short` with the same figures, and the order stands next to them: a purchase
order is a request, a truck on the road is a fact.

**Taking it back.** `POST /orders/{id}/cancel` gives the order and its lines the
status `Cancelled` in SCO (`UpdatePurchaseOrder` and `UpdatePurchaseOrderLine` of
the Data API) while SCO has the order as `Open`. The journal keeps who took it back
and when, the issue about the basket is opened again and analysed afresh, and the
basket can be ordered for again. Once the order has shipped the answer is `409`
with the truck and the day it is due.

**Guardrails.** A button that spends money is fenced:

- The quantities are counted, never sent. A body with anything but `note` is a `400`.
- One open order of the desk per part. The second press, for the same basket or for
  another one that waits for the same part, is a `409` that names the first order.
- At most 10 purchase orders a day, by the day of the server (UTC). Then `429`
  until tomorrow. `ADVENT_DESK_ORDERS_DAILY` in `.env` sets another limit, and `0`
  switches ordering off; the proposal still answers and says so in `limits`.
- `?today=` and `?scenario=` look at another day and change nothing, so they go
  with `GET` only: an order for a day that has not come is a `400`.
- Presses are served one at a time, and every one is in the journal
  (`AdventDesk_Data.DeskOrder`) with the person, the moment, the reason for the
  supplier and what the order was to save.

What is data and what is an assumption. The proposal says it itself, in `fromData`
and `assumptions`:

| | Where it comes from |
|---|---|
| Units | Data: what the demand plan to the horizon needs of the part, less the shelf and the trucks on the road, over every basket that uses it. The figure of the verdict and of the to-do line. |
| Supplier | Data: among the suppliers that have delivered the part (`SC_Data.SupplyShipment`), one that can have it here by the horizon, and of those the best record: by the reported days when it has enough deliveries in them, else by all its deliveries, as `GET /suppliers` counts them. |
| Price | Data: the value of the lines of the part in the purchase orders of SCO divided by their units. |
| Days on the road | Data: the median of the delivered trucks of that supplier. An assumption (3 days) only for a supplier with no delivered truck. |
| Baskets and revenue saved | Data, by the one rule of [The price of a decision](#the-price-of-a-decision). Counted only when the order is here by the horizon; otherwise the proposal says "too late for this plan". |
| The order leaves the next day | Assumption: one day to handle a rush order, as in [The portfolio of decisions](#the-portfolio-of-decisions). |
| No rush premium | Assumption: the order is valued at the usual price of the part. The data has no price for "at once". |
| The supplier accepts | Assumption: a purchase order is a request. In the demo the daily feed ships it on the requested day; the committed day of the truck is then the supplier's own, drawn from its history like any other truck of the feed. |

### The price of a decision

The to-do list of the Today screen says what to do. `impact` on every line of it
says what the line is worth: the gift baskets of the plan to Christmas Eve that
depend on doing it, and their revenue.

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/today
curl -u sam http://localhost:52773/api/advent-desk/v1/shipments/1a2c5e98-262c-4ae9-b0a0-178b0b37234e/delay
```

A line can be marked done for the day, and the mark taken back:

```bash
curl -u sam -X PUT http://localhost:52773/api/advent-desk/v1/today/todos/writeoff/done
curl -u sam -X DELETE http://localhost:52773/api/advent-desk/v1/today/todos/writeoff/done
```

`key` names a line by its `kind` and what it is about (`writeoff`, `dock`,
`pack-PART003`, `order-PROD008`, `call-SUP-0001`), not by its rank, which follows
the data. A line that is done stays in the list, in its place, with `done` saying
when and by whom; the brief starts with the other lines and names the ones that are
done, and the PDF report marks them. The mark is of the application day only: the
next day, and a look ahead with `?today=`, start unmarked. It closes nothing else: a
task to call is answered in `POST /tasks/{id}/complete`, a lot is written off in
`POST /writeoff`.

Nothing is estimated. The figure is the board of [Baskets at risk](#baskets-at-risk)
counted twice: the baskets a supply builds, less the baskets it builds without (or
with) the units the line is about, each basket at its average price in the store
orders (`SC_Data.SalesOrderLine`). One method counts every line
([`AdventDesk.Core.Impact`](src/AdventDesk/Core/Impact.cls)):

- **Order more of a part**: the shelf, the road and the ordered units against the
  shelf and the road.
- **Call a supplier**: the shelf and the road against the same without the trucks
  of that supplier. `late` is the part of the figure that waits for its trucks past
  the committed date or likely late by the model. While the warehouse manager has
  open tasks to call (`GET /tasks`), the line is the first of them and not the
  supplier with the worst last 7 days: the truck with the most revenue waiting for it,
  counted against the same supply without that one truck. `calls.open` says how
  many calls are open.
- **Pack a lot first**: the shelf and the road against the same without the lot.
  When no basket waits for it, `protects` says what packing it first saves.
- **Pull expired lots, clear the dock**: no basket figure. Expired lots are already
  left out of every count, and the desk knows the soft goods in the warehouse, not
  which of them stand on the dock. These are safety lines (`kind: safety`,
  `baskets: null`), and `protects` says what they keep out of the boxes.

A line that is about goods themselves carries a second figure, `stock`: what those
goods cost to buy. It is the units of every part times the purchase price of a
unit, the value of the lines of the part in the purchase orders divided by their
units (`SC_Data.PurchaseOrderLine`), read in the one place the
[portfolio](#the-portfolio-of-decisions) prices an order from
(`AdventDesk.Core.Impact.Costs`). "Pull expired lots" has the expired units still
on the shelves, "Clear the dock" all the soft goods the line names (the most the
damp air can touch), "Pack a lot first" the older lots of the part that expire
before they could reach a store, and the coupon `LOT` every unit that can no
longer ship ("61,189 units can't ship, $317,034 of stock"). An alert about a lot
that can no longer ship names what the lot cost. The value is never added to the
revenue of baskets and does not move the order of the list; a part that no
purchase order prices adds none, and the figure says so.

The list is ordered by it, and `todoOrder` gives the rule: safety lines first,
because no sum outranks what goes into the boxes, then the lines by their revenue,
largest first. On the contest dataset (December 11):

| | To-do | `impact.display` | Behind the figure |
|---|---|---|---|
| 1 | Pull 8 expired lots off the shelves | Safety first, $24,601 of stock | 5,091 expired units in 8 lots, at what they cost to buy |
| 2 | Clear the loading dock by Sunday evening | Safety first, $164,965 of stock | there when the forecast has a damp day: the 34,276 units of soft goods in the warehouse |
| 3 | Order 1,969 more Dark Chocolate Santas today | 553 baskets, $31,609 | 313 Office Party Sharing Trays at $54.99 and 240 Chocolate Deluxe Baskets at $59.99 |
| 4 | Call North Pole Confections | 96 baskets, $5,489 | 340 of the 1,898 Santas on the road are on two of its trucks |
| 5 | Pack Butter Sugar Cookies from LOT-003-006 | No baskets at stake; $80,300 of stock | without the lot there are 12,256 cookies for a plan that needs 2,477; packing it first saves its 2,960 units. The 18,894 units in 5 older lots can no longer ship |

The order moves with the data. On a stack frozen three days later
(`ADVENT_DESK_TODAY=2026-12-14`) trucks have arrived and 264 Santas are missing
instead of 1,969, so the call (147 baskets, $8,369, of which 67 wait for a truck
past its committed date) stands above the order (74 baskets, $4,214).

Every figure can be taken apart: `summary` is one sentence, `how` is the method,
and `explain` has the rows, the baskets with and without the units, the parts, and
the shipment lines on the road with supplier, committed date and chance of being
late. The `id` of a basket row is the one of `GET /baskets/{id}`, a `shipmentId` the
one of `GET /shipments/inbound`. The morning brief and the PDF report name the
figure next to the line.

**What if it is late?** `GET /shipments/{id}/delay` asks the same count about one
truck on the road: the baskets that can no longer be built, and their revenue, when
it is 1, 2 or 3 days late (`?days=N` for another delay) and when it is not here by
Christmas Eve. It only reads. On December 14 the truck of Harvest Hollow Nut Co.
with 490 Dark Chocolate Santas is promised for December 16, and the model gives it
a 24% chance of being late. Its `slackDays` is 8: up to eight days late nothing is
lost, because the board counts what can be built by Christmas Eve, not day by day.
The ninth day costs 136 baskets and $7,744 (83 Office Party Sharing Trays and 53
Chocolate Deluxe Baskets). The data says the same about every truck that day: of
the 52 on the road none loses a basket by being three days late, and four lose
baskets if they miss Christmas Eve.

### The portfolio of decisions

The price of a decision weighs one thing at a time. The portfolio weighs them
together: with so much money to spend tonight, which things should Sam pay for?

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/portfolio?budget=1200"
curl -u sam http://localhost:52773/api/advent-desk/v1/portfolio/curve
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/portfolio/run
```

**The actions.** Two kinds of things can be paid for, and the desk finds them in
the data: bringing a truck in on time (`expedite`), for a truck that may come
after the horizon while a part it carries is short without it, and a rush order of
a part (`order`) that is short in some scenario. An order comes in two sizes that
can be taken apart or together: the units missing in half of the scenarios, and
the rest of what is missing in nine of ten.

**The scenarios.** 300 ways the days to the horizon can go, from the seed
`advent-desk`. In each one every truck on the road comes on its committed day or
late: late with the chance the late-delivery model gives it, and then by as many
days as a late truck of the past (707 of the 1,771 delivered supply shipments were
late, by one to ten days). A truck past its date comes after as many more days as
the trucks that were late for longer. The stores ask for the demand plan, 10% more
or less. The same data and the same seed give the same answer to the letter; a
test counts it twice and compares.

**What a set is worth.** In a scenario the supply is the shelf and the trucks that
are in by the horizon. What it builds is counted by
`AdventDesk.Core.Baskets.Buildable()`, the rule of the Baskets screen and of the
price of a decision, each basket at its average price in the store orders. A set
of actions adds supply where it changes something, and is worth the revenue built
with it less the revenue built without, on average over the scenarios
(`saved.expected`), with the scenario a tenth and nine tenths of the way up beside
it (`saved.p10`, `saved.p90`).

**The choice.** With 12 actions or fewer every set is counted in every scenario,
and the set that saves the most under a budget is the best there is
(`method.name: exact`). With more, sets are built by taking again and again the
action that saves the most for its cost and then exchanging one for another while
that helps; the answer then says `greedy` and that nothing proves it best. Without
`?budget=` the desk answers with the set that leaves the most after its own cost.

**Counted at night.** The daily task counts the portfolio of the new day and keeps
it; the first question of a day that has none counts it too. The two GETs read what
is kept (about 20 ms on a laptop; the counting itself takes a tenth of a second on
the contest data, more with more actions). `stale: true` says that the data has
changed since, and `POST /portfolio/run` counts again. The desk pays for nothing
and orders nothing: the portfolio is advice.

**What is data and what is assumed.** The demand, the recipes, the shelf, the
trucks, the price of a basket (store orders), the price of a part (purchase
orders), the chance and the length of a delay are data. SCO holds no price of an
expedite and no rush premium (`SC_Data.ShippingCost` and `ProductSupplier` are
empty in the contest dataset), so three figures are assumptions, named in
`assumptions` of the curve with their values: an expedite costs 15% of what the
load of the truck costs in the purchase orders and at least $150; a rush order
costs 30% on top of the price of the part and leaves the day after it is placed;
the demand may differ from the plan by 10%. `costHow` of every action says which
of them its cost leans on.

On December 14 the answer is short, and the desk says so. Of the 52 trucks on the
road none is worth paying for: Christmas Eve is ten days away, a late truck of the
past was late by ten days at most, and no part waits for a truck that long. One
part is short, Dark Chocolate Santas. So the curve has three steps, all of them
orders of that one part: 177 units for $747.83 save $2,394 on average, 258 units
for $1,090.05 save $3,179, and both for $1,837.88 save $3,989 ($1,080 to $6,819 in
eight scenarios of ten) of the $4,093 that are lost with nothing paid for. With
$1,200 the desk takes the 258 units. The two orders overlap: together they save
$1,584 less than the sum of what each saves alone, because where one is enough
the other brings what no basket needs any more. No truck appears among the
actions on the contest data; paying for a truck is counted by hand in the unit
tests (`AdventDesk.Test.Portfolio`).

`degenerate: true` in the curve says that there is nothing to draw: no action at
all, or one single set. `interactions` lists the pairs that are not worth together
what they are worth apart: `overlap` for two actions that bring the same part,
`together` for two that bring different parts of one basket and save it only when
both are bought (the unit tests count such a pair by hand).

### Following a call through

The to-do list says "Call North Pole Confections". The desk also holds the sheet for
that call, writes down what the supplier promised, and looks the next day whether
the truck came.

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/suppliers/SUP-0001/call-sheet
curl -u sam -X POST -H 'Content-Type: application/json' \
  -d '{"shipmentId":"1a2c5e98-262c-4ae9-b0a0-178b0b37234e","promisedDate":"2026-12-16","note":"At our dock on the 16th."}' \
  http://localhost:52773/api/advent-desk/v1/suppliers/SUP-0001/promises
curl -u sam http://localhost:52773/api/advent-desk/v1/suppliers/SUP-0001/promises
```

**The call sheet** (`GET /suppliers/{id}/call-sheet`) lists every truck of the
supplier that is on the road: the day it was promised for, the days it is past that
day, the chance of a late arrival from the late-delivery model, its lines and
purchase orders, and what it costs when it is not here by Christmas Eve. The cost is
the count of [The price of a decision](#the-price-of-a-decision), not a second one:
a truck shows the last option of its `GET /shipments/{id}/delay`, the supplier the
`impact` of its line on the to-do list. On December 11 North Pole Confections has 13
trucks on the road, three past their date, and together they hold 96 baskets
($5,489). One of them, with 290 Dark Chocolate Santas, holds 81 of the 96.

**The promise** (`POST /suppliers/{id}/promises`) is stored
([`AdventDesk.Data.Promise`](src/AdventDesk/Data/Promise.cls)) and written into SCO
Issue Management, the way the desk writes every issue: into the open issue about the
truck or the supplier when there is one, into a new issue about the supplier
otherwise ("Supplier promise" is its source in the list of issues). A promise for the
committed day of the truck or an earlier one opens no new issue: a truck that is
promised on time is nothing to act on, so it is only written down and checked. The
analysis process of the SCO production then renews the
recommendation of that issue: "North Pole Confections promised a truck for Dec 16.
Check on Dec 17." One open promise per truck; a promise for a day that has passed,
for a truck of another supplier or for one that has arrived is refused with the
reason.

**The check** runs with the daily feed, after the trucks of the new day are received
([`AdventDesk.Core.Promises`](src/AdventDesk/Core/Promises.cls)), with no scheduler
of its own. A promise is kept when the truck arrived on or before the promised day,
and broken when the day has passed without the truck, or the truck arrived later.
The screens hear of it as an event, `promise.kept` or `promise.broken`
([Alerts in real time](#alerts-in-real-time)), and the result stays in the record of
the supplier (`GET /suppliers/{id}/promises`). With the dataset moved day by day
from December 11: the truck held at customs and promised for the 12th arrived on the
12th, kept. The truck with the Santas, promised for the 16th, was not there on the
17th: "North Pole Confections broke its promise: the truck promised for Dec 16 is
not here", and the issue now says "Call North Pole Confections again". It arrived on
the 18th, two days after the promise. The record of the supplier reads "Kept 2 of 3
promises so far."

An issue that the desk opened for promises is closed by the desk when each of them
is decided and each truck is here, with how it ended as the resolution note. An
issue that was open before is left to whoever opened it. SCO closes the issue of a
KPI by itself when the KPI recovers; a promise that is still open then gets an issue
again at the next check. `?today=` on the two GETs shows a later day and stores
nothing: no truck arrives in a look ahead, so a promise whose day has passed by
then shows as broken.

### What if it is late, asked of SCO

`GET /shipments/{id}/delay` counts what a late truck costs, and the desk counts it
itself. SCO has a module for exactly this kind of question, Scenario Analysis: it
copies the data into a snapshot, changes the copy, and measures the difference. The
desk asks it the same question, and says with every figure who counted it.

```bash
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/shipments/feed-20261212-ss-027/scenario
curl -u sam http://localhost:52773/api/advent-desk/v1/shipments/feed-20261212-ss-027/delay
curl -u sam http://localhost:52773/api/advent-desk/v1/tasks
curl -u sam -X POST -H 'Content-Type: application/json' \
  -d '{"outcome":"new-date","date":"2026-12-19","note":"Leaves the depot tomorrow."}' \
  http://localhost:52773/api/advent-desk/v1/tasks/299/complete
```

**The template.** The installer puts the template `ShipmentDelay` into the module
([`AdventDesk.Scenario.Template`](src/AdventDesk/Scenario/Template.cls);
`GET /api/SC/scsam/v1/templates/ShipmentDelay` shows it). It is made of the parts SCO
defines for a template, and each part runs inside SCO:

| Part | In the template | What it does |
|---|---|---|
| Transformation | `ShipmentArrivesLate`, with a preprocessor | One snapshot per delay asked for (1, 2, 3 days and the first delay past the horizon): the estimated arrival of the shipment moves, in the snapshot only |
| Transformation | `ShipmentDoesNotArrive` | One more snapshot: the shipment and its lines are deleted from it |
| Validation | `CheckShipmentOnTheRoad`, `CheckShipmentHasCommittedDate` | No scenario for a truck that has arrived; no delay in days without a day to count from |
| Impact | `DaysLate`, `RevenueLost`, `AtStake` (ObjectScript) | Read the snapshot through `snapshot.Query()` and count |
| Impact | `BasketsLost` (BPL process `Advent Desk baskets lost`) | The same count as a process of the production, visible in Visual Trace |
| Recommendation | rule class [`AdventDesk.Scenario.Comparator`](src/AdventDesk/Scenario/Comparator.cls) | Compares the options two by two: the shortest delay that loses baskets wins, because that is the case to prepare for |
| Call action | BPL process `Advent Desk truck call` | A Workflow task for the role "Warehouse manager" |

The rules are in [`AdventDesk.Scenario.Rules`](src/AdventDesk/Scenario/Rules.cls).
The impact is not a second way of counting: the rule finds out from the snapshot
which trucks no longer arrive by Christmas Eve, and hands them to the method the
desk itself counts with, `AdventDesk.Core.Impact.Without()`. The data of SCO is not
touched: SCO keeps the changes of a snapshot in delta tables of its own (schema
`SAM`), and the desk drops them when the analysis is over.

**A run.** `POST /shipments/{id}/scenario` opens an issue of SCO Issue Management
about the shipment, "What if the truck due Dec 18 from Cocoa Ridge Chocolatiers is
late?", and asks SCO for an issue analysis with the template. It answers at once
with `status: queued`; SCO works in its production. First the analysis process of
the desk writes its recommendation into the issue, as for every issue. Then the
scenario analysis runs, a few seconds for five snapshots, and SCO lists the
scenarios with the issue:

```
1 ShipmentArrivesLate ( delayDays : 1 )   AtStake : No baskets lost
2 ShipmentArrivesLate ( delayDays : 2 )   AtStake : No baskets lost
3 ShipmentArrivesLate ( delayDays : 3 )   AtStake : No baskets lost
4 ShipmentArrivesLate ( delayDays : 7 )   AtStake : 44 baskets, $2,505
5 ShipmentDoesNotArrive                   AtStake : 44 baskets, $2,505
```

A service of the production looks every five seconds whether SCO is done
([`AdventDesk.Scenario.WatchService`](src/AdventDesk/Scenario/WatchService.cls)),
because SCO tells nobody. When no scenario loses a basket, the desk closes the issue
with that as the note. When one does, the desk chooses the option SCO recommends,
and SCO starts the call action of the template: the BPL process
[`AdventDesk.Scenario.TruckCall`](src/AdventDesk/Scenario/TruckCall.cls) hands a
task to SCO Workflow and waits. The task is in `GET /tasks`, on the call sheet of
the supplier (`task` of the truck) and in the Workflow Inbox of the IRIS portal:
"Call Cocoa Ridge Chocolatiers about the truck due Dec 18: 44 baskets, $2,505 at
stake". The screens hear of it as an event, `task.opened`.

`POST /tasks/{id}/complete` gives the answer of the supplier: `on-time`,
`new-date` with the day, `not-coming` or `no-answer`. The waiting process goes on,
writes the answer down and tells SCO, and SCO closes the issue with the answer as
the resolution note: "Cocoa Ridge Chocolatiers said the truck due Dec 18 arrives on
Dec 19." A day the supplier named becomes a promise
([Following a call through](#following-a-call-through)), which the desk checks with
the daily feed. And the other way round: a promise written down on the call sheet
for a truck with an open task answers the task. A truck has one analysis and one
task at a time; asking again gives the open one.

**Who counted it.** `GET /shipments/{id}/delay` never waits for SCO. Its options
are counted by the desk, as before. Each carries `source`: `sco-scenario-analysis`
when SCO analysed the same truck on the same application date, was asked about the
same delay and got the same baskets and revenue, with the snapshot it was counted
on; `desk` otherwise. The answer as a whole is from SCO when every option is.
`scenario` is the newest analysis with its state, its issue, its options and its
task. A look ahead with `?today=` is always from the desk: SCO counted on today's
data.

The two ways are held against each other by the unit tests
([`AdventDesk.Test.Scenario`](src/AdventDesk/Test/Scenario.cls)): for every truck on
the road they make three snapshots with the snapshot class of SCO (one day late, the
first day past the horizon, not arriving), run the rules of the template on them
and compare with the count of the desk. On December 11 that is 110 trucks and 330
snapshots, 16 of them with baskets lost; on December 14, 52 trucks and 156
snapshots, eight with baskets lost. All equal. The whole way through the
production, from the POST to the closed issue, is walked by `scripts/smoke-test.sh`
with `SMOKE_WRITE=1`.

What it does not do. SCO analyses one issue every half minute, so the answer comes
after 30 to 60 seconds on a quiet stack and later on one that has just started. The
board counts what can be built by the horizon, not day by day, so every delay up to
the horizon costs nothing and every later one costs the same: the scenarios of one
truck differ in one step only. The desk asks SCO for 60 analyses a day at most
(the setting `scenarioDailyLimit` of `^AdventDesk.Config`), because each one is an
issue in SCO and the account of the online demo is public; past that the POST
answers 429 and the delay is counted by the desk as before. And the task is
answered through the API or the Workflow Inbox; the web interface does not show it
yet.

### The trucks on a map

`GET /shipments/map` gives a screen what it needs to draw the trucks on the road: the
warehouse, the place each truck left from, the way between them, and where the
truck would be at this minute. The web interface does not draw it yet; the endpoint
is ready for it. The way is an arc, or [the road from Google Maps](#roads-from-google-maps)
when the server has a key for it.

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?at=15:30"
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?format=geojson"
```

On December 14 at 15:30 UTC there are 52 trucks on the road from six places: Hershey
(13 km from the warehouse in Harrisburg), Pittsburgh (272 km), Columbus (529 km),
Burlington in Vermont (553 km), Omaha (1,613 km) and Fresno in California (3,725 km).
13 of them are at risk: 7 are past their committed date and 6 are likely late by the
model. One of the 13 holds baskets back: `feed-20261212-ss-026` from Hershey, two days
past its date, with "67 baskets, $3,814" waiting for it.

One truck of the answer, shortened:

```json
{
  "id": "feed-20261212-ss-034",
  "supplierName": "Harvest Hollow Nut Co.",
  "origin": { "locationId": "SUP-0004", "city": "Fresno", "region": "CA", "lat": 36.737798, "lon": -119.787125 },
  "departedAt": "2026-12-12T09:00:00Z",
  "plannedArrival": "2026-12-16T09:00:00Z",
  "expectedArrival": "2026-12-17T00:26:12Z",
  "expectedDelayHours": 15.4,
  "lateChancePct": 24,
  "route": { "kind": "great-circle", "distanceKm": 3725, "points": [[36.7378, -119.78713], [37.17422, -118.20164], "..."] },
  "progress": { "planned": 0.5677, "expected": 0.4891 },
  "position": { "planned": [40.73793, -95.86816], "expected": [40.48562, -99.32096] },
  "notHere": { "baskets": 136, "revenue": 7743.64, "display": "136 baskets, $7,744" },
  "slackDays": 8,
  "atRisk": false
}
```

What is data and what is drawn. The answer says it itself, in `notes`, so that a
screen can print it under the map.

| In the answer | Where it comes from |
| --- | --- |
| The places and their coordinates | `SC_Data.Location`, loaded from `locations.csv` of the contest dataset. Every truck goes from the location of its supplier to `LOC-WARE-001` |
| `departedAt`, `plannedArrival` | `actualShipDate` and `committedTimeOfArrival` of `SC_Data.SupplyShipment` |
| `lateChancePct` | [the late-delivery model](#the-late-delivery-model) |
| `expectedArrival` | counted: the committed arrival plus the chance of a late arrival times the average lateness of the late deliveries of that supplier (2.3 to 2.7 days in the dataset). A truck past its date gets the committed arrival plus that average; when that has passed too, `overdue` is true and the truck is expected the next morning |
| `notHere`, `slackDays`, `cargo` | [the price of a decision](#the-price-of-a-decision): the last option of `GET /shipments/{id}/delay` |
| `route` | drawn: the great-circle arc between the two places, a point about every 150 km. It is not a road. With a key for the Routes API of Google the way is the road instead, see [Roads from Google Maps](#roads-from-google-maps) |
| `progress`, `position` | drawn: where a truck moving evenly from its ship time would be, along the arc or along the road. SCO has no tracking for these shipments (`latestCoordinate` is empty) |

`progress.planned` is the share of the time between leaving and the committed arrival
that has passed, and `position.planned` is the point of the arc at that share; a
truck that should be here already has 1 and stands at the warehouse on the map, which
is how a late truck looks by its plan. `progress.expected` uses the forecast and
stops at 0.97: a truck on the road is not at the dock. A screen that asks every few
minutes can move the trucks between two answers by the same rule. The position is
arithmetic on the application date and `at`: the same moment gives the same answer to
the last digit, and a later moment never moves a truck back
([`AdventDesk.Test.Map`](src/AdventDesk/Test/Map.cls) holds both).

`atRisk` is true for a truck past its committed date or likely late by the model, and
`risk` says why in a sentence: "Past its committed date by 2 days: 67 baskets, $3,814
wait for it." A truck carries its open promise and its open task to call, when it
has one, and `target` and `params` open its supplier in the web interface.
`?today=` works as on the other read endpoints. `?format=geojson` gives the same as a
GeoJSON feature collection (`application/geo+json`) for a map library that takes
one: a point for the warehouse and for every place, and for every truck its way as a
line and its expected position as a point.

The arithmetic is in [`AdventDesk.Core.Route`](src/AdventDesk/Core/Route.cls), the
answer in [`AdventDesk.API.Map`](src/AdventDesk/API/Map.cls).

#### Where the trucks will be tomorrow

`at` also takes a moment with its date, up to the last second of the horizon, and a
moment ahead of now gives a forecast:

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?at=2026-12-15T12:00:00Z"
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?at=2026-12-17"
```

The answer says that it is one: `forecast` is true, `asOf` is the moment its facts
are of (now) and `at` the moment the trucks are drawn for. The trucks and what is
known about them stay the same; `progress` and `position` are moved on to the
moment. `arrived.planned` says that the committed arrival of a truck has passed by
then, `arrived.expected` that its expected arrival has, and such a truck stands at
the warehouse. Asked on December 14 at 18:04 UTC for the next noon, the map of the
contest data says in `moment.summary`: "By Dec 15, 12:00 UTC, of the 52 trucks on the
road now: 22 due by their plan, 2 here by the forecast, 50 still on the road, 11 of
them at risk." Twenty trucks are due by their plan and not here by the forecast
(`moment.lateByThen`), which is the picture a planner wants of tomorrow.

What the forecast is made of is in `notes.moment` of every such answer: the committed
arrival, plus the chance of a late arrival from
[the late-delivery model](#the-late-delivery-model) times the average lateness of the
late deliveries of the supplier. It is an average of what happened before, not the
hour a truck will come, and SCO has no tracking for these shipments. The trucks of a
forecast are those on the road now: the contest data has no shipment that is yet to
leave, and the nightly feed brings new ones. A moment outside of today to the
horizon is `400` with the two ends. The roads of Google are not asked for again for
another moment: the truck moves along the way the server has already.
[`AdventDesk.Test.Map`](src/AdventDesk/Test/Map.cls) holds the moment against the
facts truck by truck (`TestAhead`).

#### Roads from Google Maps

The map is drawn on Google Maps, and with a key the way of a truck is the road
Google gives for it instead of the arc. Nothing needs a key: without one the answer
is the one above, with arcs, and `map` in it says so.

Two keys of one Google Cloud project, each for one job. They are never the same key.

| Setting in `.env` | Who uses it | Restrict it in the Google Cloud console to |
| --- | --- | --- |
| `BACKEND_GOOGLE_MAPS_API_KEY` | The server, to ask the Routes API (`computeRoutes`) for the road between a supplier and the warehouse. It is in no answer of the API, no log and no error text | API restrictions: Routes API. Application restrictions: IP addresses, the public address of the server |
| `FRONTEND_GOOGLE_MAPS_API_KEY` | The browser, for the Maps JavaScript API. A key in a browser can be read by anyone who opens the page, so the desk hands out this one and no other: `map.browserKey` of `GET /shipments/map` | API restrictions: Maps JavaScript API. Application restrictions: Websites, the addresses the interface is opened from |
| `ADVENT_DESK_GOOGLE_ROUTES_DAILY` | The most requests to the Routes API in a day (UTC). Empty: 30 | |

```bash
# .env
BACKEND_GOOGLE_MAPS_API_KEY=...
FRONTEND_GOOGLE_MAPS_API_KEY=...
docker compose up -d
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?at=15:30"
```

What changes in the answer with the server key:

- `route.kind` of a truck is `road` and `route.source` is `google-routes`;
  `route.distanceKm` and `route.durationHours` are those of the road, without traffic.
  From Fresno the arc is 3,725 km and the road about 4,400 km.
- The whole line of a road is given once, with the place the trucks leave from:
  `suppliers[].route.encodedPolyline`, in the encoded polyline format of Google
  (`google.maps.geometry.encoding.decodePath` reads it). A truck carries at most 48
  points of it in `route.points`.
- `position` is the share of the time along the road, not along the arc.
- `map` says who draws and with what:
  `{"provider": "google-maps", "browserKey": "...", "state": "ready", "routes": "google-routes", "routesReason": null, "attribution": "Google Maps", ...}`.
  Without a key for the browser `browserKey` is null and `state` is `no-key`: the
  screen says that the map has no key and still lists the trucks.

The server asks seldom. A road is asked for once for a pair of places, six requests
for the whole dataset, and kept in the table `AdventDesk_Data.RoadRoute` with the
moment it was fetched. The second map asks nobody. The daily limit stops a mistake
from becoming a bill: past it, a way the desk has no road for is an arc. When Google
refuses or does not answer, the way is an arc too, the map is there as always, and
`map.routesReason` says what happened, for example `no-key`, `daily-limit` or
`google: 403 PERMISSION_DENIED: ...`, with anything that looks like a key struck
out. A pair that failed is left alone for 15 minutes.

The terms of Google Maps Platform shape three things here:

- A road is kept for 29 days at most and then deleted and asked for again: the terms
  allow coordinates of the Routes API to be cached for 30 days. The roads that are
  too old are deleted whenever the map is asked for, and by the daily task a few
  minutes after midnight, so they go on a server whose map nobody opens too.
- A way with `route.source: google-routes` is content of Google. It is drawn on a
  Google map only, where the attribution of Google is on the map itself. The arcs
  are the desk's own arithmetic and may be drawn anywhere.
- No line of Google is in this repository: the tests play the Routes API themselves
  with invented roads ([`AdventDesk.Test.Roads`](src/AdventDesk/Test/Roads.cls)), and
  the example of the contract is one of those.

The requests are in [`AdventDesk.Maps.Google`](src/AdventDesk/Maps/Google.cls). The
tests hold that a pair of places is asked for once, that a failing service and a used
up limit leave the arcs, that a road older than 29 days is gone, and that the server
key is in no answer, also when the service repeats it in its error.

#### Humidity over the map

`GET /humidity/grid` is a second layer for the same map: the humidity forecast around
the ways of the trucks, as a GeoJSON feature collection of points with
`properties.humidityPct` as the weight for a heatmap. It takes the `at` of
`GET /shipments/map`, read by the same code, so one slider moves the trucks and the
weather together.

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity/grid?at=15:30"
curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity/grid?at=2026-12-17T12:00:00Z"
```

```json
{"type": "FeatureCollection", "today": "2026-12-11", "at": "2026-12-11T15:30:00Z",
 "asOf": "2026-12-11T15:30:00Z", "forecast": false, "state": "ready", "reason": null,
 "source": "open-meteo", "attribution": "Weather data by Open-Meteo.com, CC BY 4.0",
 "fetchedAt": "2026-12-15T20:08:32Z", "threshold": 80,
 "bbox": [-130, 25, -62.5, 55],
 "grid": {"points": 364, "rows": 13, "columns": 28, "stepDegrees": 2.5},
 "coverage": {"from": "2026-12-11T00:00:00Z", "to": "2026-12-29T23:00:00Z"},
 "features": [
   {"type": "Feature", "geometry": {"type": "Point", "coordinates": [-130, 25]},
    "properties": {"humidityPct": 69.5, "above": false, "kind": "humidity"},
    "id": "cell:25,-130"}],
 "summary": {"points": 364, "above": 135, "minPct": 18.5, "maxPct": 100, "averagePct": 71.6}}
```

- **The grid** covers the warehouse and the places of the suppliers of
  `SC_Data.Location`, ten degrees beyond them on every side, with points on whole
  multiples of a step. The margin is wide on purpose: a map that fits the places on
  a screen shows much more than the places, and a layer that ends where they end
  looks cut off. The step is the smallest that needs no more than 400 points. For the
  contest dataset, whose places lie from California to Vermont, that is 364 points
  2.5 degrees apart, from 25 to 55 degrees north and from 130 to 62.5 degrees west:
  the contiguous United States with the south of Canada and the north of Mexico.
- **The forecast** is the hourly relative humidity of Open-Meteo for every point.
  Open-Meteo takes a list of coordinates in one request, so the 364 points are four
  requests, not 364. They are kept in IRIS (`AdventDesk_Data.HumidityCell`, one row per
  point with all its hours) and renewed about every six hours by the weather
  production; a request for the layer reads what is kept. Between two hours the value
  lies on the line between theirs, so a slider that moves by minutes gets a layer
  that changes smoothly.
- **The limits of Open-Meteo.** Its free API allows 10,000 calls a day, 5,000 an hour
  and 600 a minute, and counts a request for several points as a call for each, and
  as more when the days are more than two weeks
  ([pricing](https://open-meteo.com/en/pricing)). Renewing 364 points for 16 days is
  416 calls, and four times a day about 1,700. One renewal never costs more than 500
  calls, so it fits the limit of a minute: a grid of more points gets fewer days. The
  desk also keeps a limit of its own, 3,000 calls a day, and leaves the service alone
  for 15 minutes after a failure.
- **When there is nothing to draw** the answer is still `200`, with no features and
  a `state`: `no-forecast` when the server has not reached Open-Meteo (the `reason`
  says why), `outside` when the forecast does not reach `at`. The map of the trucks
  does not depend on this layer.
- These points are forecasts of the weather on the way, not measurements, and not
  the humidity alert: the alert stands on the daily average at the warehouse
  ([The humidity forecast](#the-humidity-forecast)). `properties.above` compares a
  point with the same threshold.

Three settings, kept in IRIS and set in the terminal
(`docker compose exec -T sco iris session IRIS -U SC`). A grid that has changed is
fetched again by the next request.

| Setting | Meaning |
| --- | --- |
| `do ##class(AdventDesk.Config).Set("humidityGridMargin", 10)` | Degrees the grid reaches beyond the places on every side, 0 to 30. More margin, more points or a wider step |
| `do ##class(AdventDesk.Config).Set("humidityGridPoints", 400)` | The most points of the grid. Fewer points make a wider step |
| `do ##class(AdventDesk.Config).Set("humidityGridDaily", 3000)` | The most calls to Open-Meteo for the grid in a day (UTC), as Open-Meteo counts them. 0 switches the layer off |

`do ##class(AdventDesk.Weather.Grid).Forget()` drops what is kept, and
`write ##class(AdventDesk.Weather.Grid).Refresh(1)` fetches the forecast now: it prints
nothing when it worked and the reason when it did not. The grid, its cost, the
answer taken apart, what is kept after a failure and the answer of the API are
tested in [`AdventDesk.Test.HumidityGrid`](src/AdventDesk/Test/HumidityGrid.cls), with
no call to Open-Meteo.

### Alerts when the desk is closed

Sam should hear of a problem before it costs something, and also when no screen is
open. The desk has rules that look at what it knows already, and what they find is
an alert: kept on the desk until it is read, and sent by e-mail and Telegram when
those are switched on.

**Live alerts:** the online demo writes its alerts to the public Telegram channel
[@advent_desk_alerts](https://t.me/advent_desk_alerts).

| Alert | Raised when | Threshold |
| --- | --- | --- |
| `shipment.likelyLate` | [the late-delivery model](#the-late-delivery-model) gives a truck on the road this chance of arriving late, or more | `lateChancePct`, 50 |
| `lot.tooClose` | a lot came within the ship window and can no longer reach a store | `shipWindowDays`, 21 |
| `humidity.high` | [the forecast](#the-humidity-forecast) has days above the humidity threshold; days in a row are one alert | `humidityPct`, 80 |
| `promise.broken` | a supplier broke what it promised on the phone ([Following a call through](#following-a-call-through)) | |
| `request.unanswered` | the desk asked a supplier about a truck itself and that settled nothing: no answer, "I don't know", "not coming" or a day past the horizon ([The supplier answers himself](#the-supplier-answers-himself)) | |

`lateChancePct` is the one line of "likely late" on the desk
(`AdventDesk.ML.LateDelivery:LikelyLatePct()`): the inbound list, the call sheet, the
baskets, the suppliers, the calendar, the price of a delay and the advice of an issue
read the same setting, so a truck that gets an alert is marked likely late on every
screen and the other way round. The accuracy of the model is still measured against
the line of the model itself (50), and its answer names both.

The rules need no scheduler of their own. They run at the end of the nightly feed
(`AdventDesk.Feed.Daily`), when the SCO production stores a new weather forecast,
when a threshold is changed and at the end of an installation. One cause is one
alert: a truck, a lot, a damp spell and a promise alert once, however often the
rules look. An alert carries [the price of the decision](#the-price-of-a-decision)
where there is an honest figure: what the truck costs when it is not here by
Christmas Eve, the baskets the lot would have built, a safety line for damp air.
The severity follows from it: `high` when baskets wait for the truck, when the
promised truck is not here or the damp air comes today or tomorrow; `low` for a
truck or a lot that costs no basket.

An alert about damp air is the one alert the desk takes back. When a later forecast,
a moved threshold or the calendar leaves none of its days above the threshold, the
alert says so in `noLongerTrue`, when and why ("The forecast of Dec 16 has 78%
for Monday and 80% for Tuesday, not above the 80% threshold."). It stays in
the list, is no longer counted as unread, and the open screens hear of it as an
event `alert.noLongerTrue`. Days that turn damp again after that are a new alert.

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/alerts"
curl -u sam "http://localhost:52773/api/advent-desk/v1/alerts?unread=true"
curl -u sam "http://localhost:52773/api/advent-desk/v1/alerts?since=2026-12-13T15:00:00Z"
curl -u sam -X POST -H 'Content-Type: application/json' -d '{"ids":[95,97]}' \
  http://localhost:52773/api/advent-desk/v1/alerts/read
curl -u sam http://localhost:52773/api/advent-desk/v1/alerts/settings
curl -u sam -X PUT -H 'Content-Type: application/json' -d '{"thresholds":{"lateChancePct":40}}' \
  http://localhost:52773/api/advent-desk/v1/alerts/settings
```

`GET /alerts` lists the unread alerts first, the most severe on top, and counts
them in `unread`: the number for a bell. `since` is for a "while you were away"
list. There are no accounts behind the desk, so "read" is one mark for everybody
who opens it. Every new alert is also an event, `alert.raised`
([Alerts in real time](#alerts-in-real-time)), so a screen that is open shows it at
once. `PUT /alerts/settings` moves the two thresholds; the rules look again at
once, and the answer says how many alerts that raised and how many alerts about
damp air it left no longer true. `PUT /humidity/threshold` does the same for the
humidity threshold.

On the contest dataset (December 11) the installation raises seven alerts about
likely late trucks, one of them high: "Prairie Crunch Snacks: the truck due Dec 12
is likely late, 93% chance", 17 baskets and $970 behind it. The first lots cross
the ship window the next night: "LOT-011-005 can no longer ship: 410 Honey Roasted
Cashews, good until Jan 1".

#### E-mail

Both channels are off until their environment variables are set (names and
defaults: [.env.example](.env.example)). For e-mail that is an SMTP server and a
recipient. To see the mail without sending it anywhere, the stack has a
[Mailpit](https://mailpit.axllent.org) mailbox under the Compose profile `mail`:

```bash
cat >> .env <<'ENV'
ADVENT_DESK_SMTP_HOST=mailpit
ADVENT_DESK_SMTP_PORT=1025
ADVENT_DESK_ALERT_TO=sam@crunchco.example
ENV
docker compose --profile mail up -d
curl -u sam -X POST -H 'Content-Type: application/json' -d '{"channel":"email"}' \
  http://localhost:52773/api/advent-desk/v1/alerts/test
```

The test message, and every alert from then on, is at http://localhost:8025. The
mailbox answers on this machine only and forwards nothing. Alerts of one run of the
rules go out as one message:

```text
Subject: Advent Desk: 18 new alerts, first: North Pole Confections broke its promise: the truck promised for Dec 11 is not here

18 new alerts, the most severe first.

1. North Pole Confections broke its promise: the truck promised for Dec 11 is not here
   Price: 80 baskets, $4,569
   Open: http://localhost:52773/advent-desk/index.html#/suppliers/SUP-0001

2. North Pole Confections: the truck due Dec 12 is likely late, 75% chance
   Price: 66 baskets, $3,769
   Open: http://localhost:52773/advent-desk/index.html#/suppliers/SUP-0001
...
```

A message lists the first eight alerts and counts the rest. For a real mail server
set its host and port, `ADVENT_DESK_SMTP_USER` and `ADVENT_DESK_SMTP_PASSWORD` when
it asks for an account, and `ADVENT_DESK_SMTP_SECURITY` (`starttls` or `tls`) unless
the port says it: 587 and 465 do. `ADVENT_DESK_PUBLIC_URL` is where the links lead,
this stack when empty.

#### Telegram

1. In Telegram, write to [@BotFather](https://t.me/BotFather): `/newbot`, a name, a
   user name. It answers with the token of the new bot.
2. Open the chat with the new bot and press Start. For a group, add the bot to the
   group and write a message there.
3. Open `https://api.telegram.org/bot<token>/getUpdates` in a browser. The chat id
   is the number in `"chat":{"id":...}`; the id of a group is negative.
4. Put both into `.env` and start the stack again:

   ```bash
   echo 'ADVENT_DESK_TELEGRAM_TOKEN=<token>' >> .env
   echo 'ADVENT_DESK_TELEGRAM_CHAT_ID=<chat id>' >> .env
   docker compose up -d
   curl -u sam -X POST -H 'Content-Type: application/json' -d '{"channel":"telegram"}' \
     http://localhost:52773/api/advent-desk/v1/alerts/test
   ```

The answer says `"sent":true`, and the bot writes "This is a test message of Advent
Desk." into the chat. `.env` is not committed, and the API never shows the token,
the chat id or an address: `GET /alerts/settings` has `"to":"chat ***210"` and
`"to":"s***@crunchco.example"`.

The chat can also be a public channel, by its name with the @:
`ADVENT_DESK_TELEGRAM_CHAT_ID=@advent_desk_alerts`. The bot has to be an
administrator of the channel with the right to post messages. The name of a public
channel is no secret, so the settings show it as it is: `"to":"@advent_desk_alerts"`.

A server whose account is public, as the online demo, keeps its channels to
itself. With `ADVENT_DESK_ALERTS_LOCKED=1` a configured channel is on whatever was
switched before, `PUT /alerts/settings` answers `409` to a request that switches a
channel (the thresholds can still be moved), and `locked` is true in the state of
each channel. A channel sends six test messages in an hour
(`ADVENT_DESK_ALERT_TESTS_HOURLY`), then `POST /alerts/test` answers `429` with
`Retry-After`: nobody floods a channel that other people read. The chat and the
token come from the environment of the server only; no request changes them.

`GET /alerts/settings` says for each channel whether it is `on`, `off` (configured
and switched off with `PUT /alerts/settings`) or `not configured`, with the
variables that are missing. A message that cannot be sent fails nothing: the nightly
feed goes on, the reason is written into `messages.log` of IRIS and into `lastError`
of the channel, without the token and the password, and the alert shows
`"delivery":{"email":"failed"}`. It stays on the desk and is not sent again.

The online demo has no channel: the deploy writes none of these variables and starts
the stack without the profile `mail`, so `GET /alerts/settings` answers
`not configured` twice there and the alerts stay on the desk.

### The supplier answers himself

The call sheet tells Sam whom to call. Most of those calls ask one thing, "is your
truck on time?", and the supplier could answer that without Sam. So the desk asks
for him, and gives Sam the call only when the answer settles nothing and baskets
wait for the truck.

```text
question ──> supplier ──> answer in time ──> "on time" or a day by the horizon ──> a promise, no call
                │                        └─> "don't know", "not coming", a day past the horizon ─┐
                └─> no answer within the wait ──────────────────────────────────────────────────┤
                                                                                                 │
                              baskets wait for the truck ──> a task to call, an alert <──────────┤
                              no basket waits for it ──────> closed, no call needed <────────────┘
```

One question is one run of a BPL process in the SCO production,
[`AdventDesk.Supplier.Process`](src/AdventDesk/Supplier/Process.cls) (item `Advent Desk
supplier answers`):

1. **Ask.** The operation `Advent Desk supplier request` writes the message and sends
   it over the channels of [the alerts](#alerts-when-the-desk-is-closed) that are on.
   The contest dataset has no addresses of suppliers, so the message goes where the
   alerts go: the mailbox and the Telegram chat of the warehouse. It carries a link
   with a token of 40 random hex digits and a code of six for an answer in the chat.
2. **Wait.** The operation defers its response, and the process waits for it with a
   timer: two hours, or `ADVENT_DESK_SUPPLIER_WAIT_MINUTES`.
3. **Weigh.** An answer in time that is "on time", or a day up to the horizon of the
   plan, settles it. A named day becomes [a promise](#following-a-call-through) with
   `source: supplier`, written into the SCO issue of the truck and checked by the
   daily feed like one Sam wrote down. The desk prices that day
   ([The price of a decision](#the-price-of-a-decision)) and asks SCO to count the same
   delay by its scenario analysis
   ([What if it is late, asked of SCO](#what-if-it-is-late-asked-of-sco)).
4. **Escalate.** No answer, "I don't know", "not coming" or a day past the horizon:
   the process gives the role "Warehouse manager" a Workflow task ("Call North Pole
   Confections: no answer to the question of the desk about the truck due Dec 12, 67
   baskets, $3,814 at stake") and the desk raises the alert `request.unanswered`.
   That is so only when baskets wait for the truck by the count of the desk
   ([The price of a decision](#the-price-of-a-decision)). A truck no basket waits
   for is worth no call: its question is closed at once with `noCall: true` ("Golden
   Oven Bakery did not answer about the truck due Dec 7. No call needed: no basket
   waits for the truck."), no task is made and no alert is raised.
   The task is in `GET /tasks` next to the tasks of the scenario analyses, and is
   answered the same way; the answer closes the question.

The whole way of a question is one session in Visual Trace of the IRIS portal
(`productionSessionId` of the question): the request, the timer, the answer or the
alarm, the task and its answer. A truck is asked once at a time, a truck with an
open promise or an open task is left alone, and a truck has one open task at most:
a question that ends where SCO has opened a task already adds none.

```bash
# ask about one truck; "hold": true keeps the link with the caller
curl -u sam -X POST -H 'Content-Type: application/json' -d '{"waitSeconds":60,"hold":true}' \
  http://localhost:52773/api/advent-desk/v1/shipments/feed-20261212-ss-026/request
# the questions and what came of them
curl -u sam http://localhost:52773/api/advent-desk/v1/supplier-requests
# who keeps their word
curl -u sam http://localhost:52773/api/advent-desk/v1/suppliers/word
```

The call sheet (`GET /suppliers/{id}/call-sheet`) carries, for every truck, the
question about it (`request`) and `needsCall`: who is left for Sam to call.

#### I am the supplier

To see it from the other side without configuring anything:

```bash
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/supplier-requests/demo
```

picks the truck that would cost the most (on December 14: `feed-20261212-ss-034`
of Harvest Hollow Nut Co., 136 baskets behind it) and answers with `replyUrl`. That
address is the door of the suppliers. It asks for no account:

```bash
curl http://localhost:52773/api/advent-desk/supplier/v1/reply/<token>
curl -X POST -H 'Content-Type: application/json' \
  -d '{"answer":"new-date","date":"2026-12-17","note":"The driver was held at the Ohio line."}' \
  http://localhost:52773/api/advent-desk/supplier/v1/reply/<token>
```

`GET` gives what a reply page shows: the supplier, the truck, its cargo, the
question and the answers it takes (a truck past its date cannot be "on time").
Nothing of the plan of the warehouse is in it. `POST` is the answer. A moment later
`GET /supplier-requests` says "Harvest Hollow Nut Co. answered about the truck due
Dec 16 with 490 Dark Chocolate Santas and 410 Candy Canes: it arrives on Dec 17. No
call needed.", with the price ("1 day late it
arrives on Dec 17, still by Dec 24: no basket of the plan changes"), and
`GET /suppliers/SUP-0004/promises` has the promise with `source: supplier`. Half a
minute to some minutes later `scenario` of the question has what SCO counted for the
same day: "No baskets lost".

The sentences the desk writes for the warehouse manager (a task of `GET /tasks`, the
row of a question, the journal of the night, an alert) name a truck by its supplier,
its committed day and what it carries, never by its id, and carry no clock time: a
moment is a field of its own (`askedAt` of a task, `waitUntil` of a question), which
the screen shows in the time of its reader. The letter to the supplier keeps the
number of the shipment, which is the supplier's own.

The web interface has no reply page yet, so the link in a message is the address
of the API. `ADVENT_DESK_SUPPLIER_REPLY_URL` puts a page there instead
(`https://.../reply.html?t={token}`).

#### The door

`/api/advent-desk/supplier/v1` is a web application of its own
([`AdventDesk.Supplier.PublicApi`](src/AdventDesk/Supplier/PublicApi.cls)), the only
one of Advent Desk without a sign-in. What stands between it and the rest:

- It has two routes, `GET` and `POST /reply/{token}`, and no other.
- A token opens one question, for 48 hours. A token that opens nothing, an expired
  one and something that is no token all get the same `404`.
- It is rate-limited: 12 requests a minute for a token, 20 a minute for tokens that
  open nothing (for everybody together, so guessing closes the door for a minute),
  120 a minute in all. Over that: `429` with `Retry-After: 60`.
- A question takes one answer: a second one is `409`. A body over 8,192 bytes is
  not read (`413`).
- A token is 40 hex digits from the cryptographic random source of IRIS (160 bits).
- Whoever comes in is `UnknownUser` to IRIS, with no roles. The application lends
  one role while it answers, `AdventDesk_SupplierReply`, which the installer makes
  with read and write on the database of the namespace and nothing else: no
  portal, no SQL service, none of the SCO APIs.
- An answer is checked against the question (an answer it takes, a day from today
  to 60 days ahead, a note of 500 characters at most) and is taken once.

The role is the price of having no account: the code behind the door can read and
write the data of the namespace, so the door is kept to these two routes.

#### Answers in the Telegram chat

With the Telegram channel on, the rounds of the production
([`AdventDesk.Supplier.RoundsService`](src/AdventDesk/Supplier/RoundsService.cls)) ask
the bot for new messages every quarter of a minute (Bot API `getUpdates`) and take
the ones of the configured chat that start with the code of a question:
`A12C6B on time`, `A12C6B 2026-12-17`, `A12C6B not coming`, `A12C6B don't know`.
The bot confirms in the chat. A bot gives its updates to one reader, so this does
not work for a bot that has a webhook or another program reading it.

This reader is tested on recorded updates
([`AdventDesk.Test.Supplier`](src/AdventDesk/Test/Supplier.cls)); it has not been run
against Telegram itself. Answers by e-mail are not read: the mail has the link.

#### Where a question never goes

A question carries the link that answers it, and that link is for the supplier and
nobody else. So a question does not use a channel of the alerts that other people
read:

- On a server that keeps its channels for the alerts
  (`ADVENT_DESK_ALERTS_LOCKED=1`, as the online demo) no question goes out by
  e-mail or into the Telegram chat, and no answer is read from the chat.
- A public Telegram channel (`ADVENT_DESK_TELEGRAM_CHAT_ID=@channel`) never gets a
  question, whatever else is set.

The API says so instead of passing it over: such a channel is `alerts-only` in the
`channels` of a question, `settings.alertsOnly` of `GET /supplier-requests` is true
and `settings.note` gives the reason. The simulator and a held link
(`POST /supplier-requests/demo`) work as before; the alerts themselves still go out
over the channels. [`AdventDesk.Test.Supplier`](src/AdventDesk/Test/Supplier.cls)
holds it (`TestKeptChannels`).

#### The desk asks by itself

`ADVENT_DESK_SUPPLIER_REQUESTS=1` lets the rounds ask without Sam: every truck that
is past its committed date or likely late by the model, once a day, five trucks a
round, 200 questions a day at most. Off by default: a stack that was not told to
writes to nobody.

#### The simulator

There are no suppliers behind the contest dataset, so nobody would answer. With
`ADVENT_DESK_SUPPLIER_SIMULATOR=1` a component of the production answers in their
place ([`AdventDesk.Supplier.Simulator`](src/AdventDesk/Supplier/Simulator.cls)).
**It is a simulator: no supplier writes these answers**, the note of each says so
and `GET /supplier-requests` says so in `settings`. What it answers follows from a
seed (`ADVENT_DESK_SUPPLIER_SIMULATOR_SEED`), the truck and the day of the question,
so the same stack on the same day plays the same story: about 30 trucks of 100 are
"on time", 35 name a day by the horizon, 10 a day past it, 7 do not know, 3 are not
coming and 15 stay silent; an answer comes 5 to 34 seconds after the question. The
simulator switches the rounds on too. On December 14 with a wait of one minute the
13 trucks at risk were asked within half a minute: ten answers settled it (eight
named a day, two were on time), and one "don't know" and two silences became
tasks to call.

Do not switch it on together with a real channel: the message would go out and the
simulator would answer it.

#### Who keeps their word

`GET /suppliers/word`, and `word` of every supplier in `GET /suppliers`, set the
promises of a supplier against what happened: how many were kept, how far the
promised day is from the committed one on average, how many questions of the desk
it answered and how often it stayed silent, and a `grade` (`keeps-word` from 80%
kept, `mixed` from 50%, `breaks-word` below, `no-record` while no promise is
decided). A promise is decided by the daily check, so a fresh stack has
`no-record` everywhere; the figures fill as the days pass.

### The night shift

Nobody sits at the desk at night, and the new day arrives then: the feed writes it,
trucks have come or not, lots have expired. The desk looks at it and acts as far as
it is allowed, so that Sam reads in the morning what was done and what waits for
him, instead of finding it out.

```text
nightly task ──> the feed ──> the night shift ──> auto: done, and written into the journal
                                    │         └─> sign: prepared ──> approve ──> done
                                    │                            └─> reject ──> left alone, not proposed again
                                    └─> off: left alone
```

What it looks at ([`AdventDesk.Night.Shift`](src/AdventDesk/Night/Shift.cls)):

| Kind | What the desk does | Default | Can it be taken back? |
| --- | --- | --- | --- |
| `truck.issue` | logs an issue in SCO Issue Management for a truck at risk (past its committed date, or likely late by the model) that baskets wait for and that has no open issue; the analysis process of the production writes the recommendation | `auto` | yes, while the issue is open: the desk closes it with a note of who withdrew it |
| `truck.ask` | asks the supplier of such a truck when it arrives ([The supplier answers himself](#the-supplier-answers-himself)) | `sign`; `auto` where the server is told to ask (`ADVENT_DESK_SUPPLIER_REQUESTS`) or the simulator answers | no: the question has left |
| `lot.writeoff` | proposes to write off the expired lots that are still on the shelves, one proposal for all of them | `sign`, never `auto` | no: the desk cannot put units back; the write-off log keeps what was taken |
| `store.letter` | drafts a letter to a store that has baskets on order which the warehouse cannot build in full even if every truck arrives; five a night at most, the stores with the most on order first | `sign`, never `auto` | only while it was never sent |

Every action goes into a journal ([`AdventDesk.Data.NightAction`](src/AdventDesk/Data/NightAction.cls))
with what, why, when, on whose authority (`level`) and its state: `done` (the desk
did it itself), `awaiting`, `approved`, `rejected`, `cancelled` (done and taken
back) or `failed`. The figure of an action is the one of the desk everywhere, from
[`AdventDesk.API.Impact`](src/AdventDesk/API/Impact.cls) on the basket board: for a
truck the baskets that cannot be built without it and what they sell for, for a
letter the baskets the store has on order of the kinds that will be short. A cause
has one action: what the desk did or proposed once it does not do or propose again,
also after it was rejected. A later run closes the issues the desk logged for trucks
that have arrived since.

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/night
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/run
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/actions/4/approve
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/actions/4/cancel
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/actions/5/reject
```

The night shift is a step of the nightly task
([`AdventDesk.Tasks.DailyFeed`](src/AdventDesk/Tasks/DailyFeed.cls)), after the feed,
the model and the issues SCO raises. A stack that has just been installed has not
had a night yet: `GET /night` says "The night shift has not run for this day yet."
and `POST /night/run` runs it by hand, at most 20 times a day. On the data of
December 14 the first run makes eight actions:

```text
While the desk was closed it did 1 thing itself and prepared 7 for a signature.

done      truck.issue   Log an issue in SCO: the truck due Dec 12 with 340 Roasted Cinnamon
                        Almonds, 240 Dark Chocolate Santas and 1 more part of North Pole
                        Confections is past its committed date by 2 days
                                                                         67 baskets, $3,814
awaiting  truck.ask     Ask North Pole Confections when the truck due Dec 12 with 340 Roasted
                        Cinnamon Almonds, 240 Dark Chocolate Santas and 1 more part arrives
                                                                         67 baskets, $3,814
awaiting  lot.writeoff  Write off 10 expired lots: 7,691 units
                                                    Safety first, $34,521 of stock
awaiting  store.letter  Write to Evergreen Grocers: 13 baskets it has on order may be short
                                                                         13 baskets, $750
awaiting  store.letter  ... and four more stores
```

and a second run of the same day makes none. `GET /night?today=2026-12-16` looks
ahead: it lists what the desk would do on that day (`status: planned`) and stores
nothing.

#### The policy

`GET /night/policy` lists the kinds with their levels, `PUT /night/policy` changes
them ([`AdventDesk.Night.Policy`](src/AdventDesk/Night/Policy.cls)):

```bash
curl -u sam -X PUT -H 'Content-Type: application/json' -d '{"levels":{"truck.ask":"off"}}' http://localhost:52773/api/advent-desk/v1/night/policy
```

The defaults are cautious: by itself the desk only does what stays inside SCO and
can be taken back. Two kinds never take `auto`, whoever asks: **expired lots are
never written off without a person, and a letter to a store never leaves without
one**; the answer is `400` with that sentence. With `truck.ask` on `auto` the rounds
of the production ask the suppliers of the trucks at risk, and each question is in
the journal as done by the desk; on `sign` the desk proposes the questions about the
trucks that hold baskets and asks nobody until a person approves.

#### Letters

A letter is written from a template
([`AdventDesk.Night.Letter`](src/AdventDesk/Night/Letter.cls)) with the figures of
the basket board: what the store has on order, what the plan needs, what the shelf
and every truck on the road build, and the part that holds the basket back. It says
"may": which orders go short is not decided, and the letter does not pretend it is.
A letter stays a draft until a person approves it. It leaves by e-mail only where
the server is told to (`ADVENT_DESK_NIGHT_LETTERS=1`) and the e-mail channel of the
alerts is on, and then to the address of the alerts: the dataset has no addresses
of stores. Anywhere else an approved letter stays a draft, and can be taken back.
Leave the variable empty on a public demo.

#### In the morning

The morning brief (`GET /summary`, field `night`), the PDF report and the event
`night.report` (`GET /events`) carry one line, for example "Night shift: the desk did 1
thing itself, 7 things wait for a signature." The line stands apart from the three
sentences of the brief: their numbers are checked against the Today screen, and
this one is not from it.

### The calendar

The dataset is a diary of November 20 to December 11, 2026 and one picture of the
shelves taken on December 11. Advent Desk continues it:

- **The application date** is the date every calculation is made against (`today` in
  `GET /meta`). It follows the server clock, which is UTC in the container, and is
  never earlier than the last day the data covers. Started before December 11, the
  desk shows December 11. Started later, it shows the real date.
- **The daily feed** (`AdventDesk.Feed.Daily`) writes each day after December 11, in
  the order a warehouse day goes: supply shipments on the road arrive and become new
  lots, purchase orders that are due ship, new purchase orders are placed, shipments
  to stores arrive, store orders that are due are packed from the shelves by the
  next-lot rule, new store orders come in. How early or late a shipment arrives is
  copied from what the same supplier or store did in the diary.
- **The Task Manager task** "Advent Desk daily feed" runs the feed at 00:05 server
  time and retrains the late-delivery model on the new deliveries. A stack that was
  off for a few days, or is started for the first time on December 20, writes all
  the missing days on start (a few seconds per day).

What the feed guarantees:

- It only adds and updates records. Nothing is ever deleted or reset, and the
  records of the dataset stay as they were, apart from statuses that move on
  (a shipment arrives, an order closes) and lot quantities that go down when packed.
- It is deterministic. A day depends only on its date and on the days before it,
  never on the clock or on `$random`, so two installations show the same December 15.
- Its records are easy to tell apart: their ids start with `feed-`, new lots carry a
  storage date and a lot number such as `FEED-20261212-001`.
- A purchase order the desk placed
  ([Order now](#order-now-the-decision-goes-back-into-sco)) ships on its requested
  ship day on a truck of its own, on top of the 40 trucks a day the feed ships at
  most and outside their numbering, so the other trucks of the day are the same
  with and without it.

To freeze the date, set `ADVENT_DESK_TODAY` in `.env` and restart:

```bash
docker compose up -d
```

`ADVENT_DESK_TODAY=2026-12-11` on a fresh volume shows the contest dataset as it
came. A later date makes the feed write the days up to it, which is how a demo of
"a week later" is recorded. Because the feed never deletes, a date earlier than the
last written day has no effect: to go back, start from a fresh volume
(`docker compose down -v`).

Two things follow from the live calendar. Numbers on the screens change from day to
day, and lots that pass their expiration date stay on the shelves as "expired" until
somebody writes them off: the feed does not do Sam's job for him.

## The web interface

Sam's desk in the browser: http://localhost:52773/, signed in with the application
account (see [Accounts](#accounts)). Every number on it comes from the API, and every
number leads to the list it is made of. The screens are written for one person at
7:45 on a Monday: what needs doing, in what order, and where to do it.

![Today: the morning brief, the seven coupons and the to-do list before the 9 a.m. huddle](docs/img/today-screen.png)

| Screen | Address | What it answers |
|---|---|---|
| Today | [`#/`](http://localhost:52773/advent-desk/index.html#/) | What needs Sam before the trucks come in |
| Pick next lot | [`#/lots`](http://localhost:52773/advent-desk/index.html#/lots?item=PART003) | Which lot of an item to pack first (contest task 2) |
| Write-off list | [`#/writeoff`](http://localhost:52773/advent-desk/index.html#/writeoff) | Which expired lots are still on the shelves |
| Suppliers | [`#/suppliers`](http://localhost:52773/advent-desk/index.html#/suppliers) | Who delivers on time, and who to call (contest task 1) |
| Supplier card | [`#/suppliers/SUP-0001`](http://localhost:52773/advent-desk/index.html#/suppliers/SUP-0001) | One supplier week by week, its trucks on the road |
| Store deliveries | [`#/stores`](http://localhost:52773/advent-desk/index.html#/stores) | Which stores got their boxes late |
| Humidity | [`#/humidity`](http://localhost:52773/advent-desk/index.html#/humidity) | Whether the loading dock gets damp this week |
| Baskets at risk | [`#/baskets`](http://localhost:52773/advent-desk/index.html#/baskets) | Which gift baskets cannot be built by Christmas Eve |
| Basket card | [`#/baskets/PROD003`](http://localhost:52773/advent-desk/index.html#/baskets/PROD003) | One basket part by part, and the trucks it waits for |
| Issues | [`#/issues`](http://localhost:52773/advent-desk/index.html#/issues) | The open issues of SCO, and what helped last time |
| Advent calendar | [`#/advent`](http://localhost:52773/advent-desk/index.html#/advent) | A window for every day of December 1 to 24 |
| On the floor | [`#/pick`](http://localhost:52773/advent-desk/index.html#/pick) | The lot to take, on the storekeeper's phone at the shelf; opened by a QR, not from the menu |
| Shelf labels | [`#/labels`](http://localhost:52773/advent-desk/index.html#/labels) | QR labels to print, one per part; opened from Pick next lot |
| API contract | [`swagger.html`](http://localhost:52773/advent-desk/swagger.html) | `api/openapi.yaml` in Swagger UI, with "Try it out" |
| API documentation | [`docs/index.html`](http://localhost:52773/advent-desk/docs/index.html) | What the API itself says it answers, built from its routes: [The API documents itself](#the-api-documents-itself) |

### Today

The first screen after signing in. From the top:

- **See how it works**: the tour of six decisions, about 90 seconds on the real
  screens. On the very first visit the screen dims and only this button stays lit.
- A small game: Dasher the reindeer runs past a gingerbread village and jumps for
  sweets and gifts. The best score stays in the browser.
- **Coupons.** Seven numbers: baskets at risk, suppliers on time, lots expiring soon,
  expired lots on the shelves, the humidity peak, late store deliveries, open issues.
  The colour of a coupon is its status, its foot says where the number comes from
  (SCO KPI, SQL, the model, Open-Meteo), and a click opens the screen behind it.
- **Before the 9 a.m. huddle.** The to-do list, most urgent first. Every line opens
  its screen with the right item, supplier or basket already chosen.
- **Revenue by basket**.
- **Download PDF** saves the morning report (see
  [The morning report as PDF](#the-morning-report-as-pdf)).

The **morning brief** opens with the bell in the header, above the alerts: three
sentences on the numbers of Today, written by a Claude model or by the template (see
[The morning brief](#the-morning-brief)). **Menu** in the top right corner leads to
every screen, and **Ask the desk** at the bottom left takes a question in plain words.

![The coupons of Today and the to-do list](docs/img/today-coupons.png)

### Lots, write-off, suppliers, stores

- **Pick next lot** shows the lot to pack for the chosen item, the lots it skipped and
  why, and every lot of the item with its status. The right panel says how much stock
  can still ship and which baskets the item goes into. **Hand to the floor** passes
  the decision to the shelf: the QR of the part, or the sheet of shelf labels (see
  [On the floor](#on-the-floor)).
- **Write-off list** has the expired lots that still have stock. Sam ticks the ones
  to pull, confirms, and SCO sets them to zero.
- **Suppliers** has the on-time share of every supplier, overall and for the last 7
  days (a supplier with fewer than 3 deliveries in them is not judged by them), its
  open orders and the trucks on the road with their chance of being late (see
  [The late-delivery model](#the-late-delivery-model)). The card of a supplier has the
  weeks as a chart, a verdict and a button that logs a late-delivery issue in SCO.
- **Store deliveries** has the share of late deliveries per store.

![The card of North Pole Confections: the verdict, the weeks and the trucks on the road](docs/img/supplier-card.png)

### Humidity, baskets, issues

- **Humidity** has the forecast for the next seven days against the alert threshold,
  and the history of the warehouse. Sam can move the threshold: it is the warning
  threshold of the SCO KPI, so the coupons and the issues follow (see
  [The humidity forecast](#the-humidity-forecast)).
- **Baskets at risk** says for every basket whether the shelf covers it, whether it
  waits for trucks, or whether it is short even then. The card of a basket has its
  parts and the trucks it waits for.
- **Issues** has the issues of SCO Issue Management in two columns, newest first or
  most severe first. An issue names the record it is about and links to its screen,
  shows what SCO suggests, and is closed with a comment if Sam has one. **Seen this before?** opens
  the past cases most like it, found by IRIS Vector Search (see
  [Similar past cases](#similar-past-cases)).

![Issues in two columns, the past cases of one issue open](docs/img/issues-screen.png)

### The advent calendar

A house with 24 windows, one for every day of December 1 to 24. It tilts after the
pointer, and the windows open: a day that has passed shows its numbers, today glows,
and a day still to come can be peeked into. Santa in the corner of every screen
leads here. See [The calendar](#the-calendar).

![The advent house on December 14: the days that have passed with their numbers, the window of today open on the right](docs/img/advent-calendar.png)

### On the floor

The screens of the storekeeper, made for a phone in one hand. Sam decides on
**Pick next lot** which lot goes first and hands it over with **Hand to the floor**;
the storekeeper gets the screen by the QR on the shelf and only receives the decision.
The screens are not in the menu, and a note on top says who they are for.

- `#/pick` lists the parts as big buttons.
- `#/pick/PART003` shows the lot to take, as big as the screen allows: its code, how
  much of it is on the shelf, until when it is good, and which lots to leave on the
  shelf and why.
- `#/labels` is a sheet of QR labels, one per part, to print and stick on the shelves.
  A label holds the address of the pick screen of its part on this desk, so scanning
  it with a phone opens the lot to take. The codes are drawn in the browser.

![The lot to take on a phone, and the QR labels of the shelves](docs/img/pick-on-phone.png)

### On every screen

- **Looking ahead.** The date in the header opens a choice of day, up to 30 days
  after today. Every screen then answers for that day, with the data as it is now, and
  a Preview note under the header says so (see [Looking ahead](#looking-ahead)).
  Nothing can be changed on such a day: the buttons that write are off. A reload is
  about today again.
- **Events in real time.** An issue opened or closed, lots written off, a delivery
  that came late: a note at the bottom of the screen, with a link to where it
  happened, and the numbers on the screen are read again. The mark next to the date
  says how the events come: `live` over a WebSocket, or `every 15 s` when every place
  for a live connection is taken (see [Alerts in real time](#alerts-in-real-time)).
- **Sample.** An endpoint that is not built yet answers `501`, and its screen shows
  the example of the contract with a `sample` mark.

![Looking ahead from December 14 to December 18: the Preview note under the header, and every number is that of the Friday](docs/img/look-ahead.png)

## API

The contract is [api/openapi.yaml](api/openapi.yaml), with an example response for
every endpoint. The running stack shows it as a Swagger page next to the web
interface: http://localhost:52773/advent-desk/swagger.html, and
https://advent-desk.sandbox.banksia.global/advent-desk/swagger.html on the online demo.
Press Authorize, give the application account, and "Try it out" calls the server the
page came from. `POST /writeoff` there writes lots off for real.

The API also describes itself, from its own routes: `GET /docs`, see
[The API documents itself](#the-api-documents-itself).

- Base URL: `http://localhost:52773/api/advent-desk/v1`
- Authentication: HTTP Basic with the application account
- Implemented: `/meta`, `/today`, `/today/todos/{key}/done` (PUT and DELETE), `/summary`, `/items`, `/lots/next`, `/lots`, `/writeoff`
  (GET and POST), `/suppliers`, `/suppliers/{id}`, `/suppliers/{id}/call-sheet`,
  `/suppliers/{id}/promises` (GET and POST), `/suppliers/word`, `/shipments/inbound`,
  `/shipments/map`, `/shipments/{id}/delay`, `/shipments/{id}/scenario` (POST),
  `/shipments/{id}/request` (POST), `/supplier-requests`, `/supplier-requests/demo` (POST),
  `/tasks`, `/tasks/{id}/complete` (POST), `/night`, `/night/run` (POST), `/night/policy`
  (GET and PUT), `/night/actions/{id}/approve`, `/reject` and `/cancel` (POST), `/stores`,
  `/humidity` (GET), `/humidity/threshold` (PUT), `/humidity/history`, `/humidity/grid`,
  `/advent`,
  `/issues` (GET and POST), `/issues/{id}/resolve`, `/issues/{id}/similar`, `/baskets`,
  `/baskets/{id}`, `/baskets/{id}/order` (GET and POST), `/orders`, `/orders/{id}/cancel` (POST),
  `/report.pdf`, `/events`, `/alerts`, `/alerts/read` (POST),
  `/alerts/settings` (GET and PUT), `/alerts/test` (POST), `/ask` (POST), `/ask/examples`,
  `/mcp` (POST), `/model/late-delivery/accuracy`, `/contest`
- Apart from these, with no account: `/api/advent-desk/supplier/v1/reply/{token}` (GET
  and POST), where a supplier answers a question of the desk
  ([The supplier answers himself](#the-supplier-answers-himself))
- A route that is put into the contract before it is built answers `501` with
  `{"error":{"code":"not_implemented", ...}}`. There is none at the moment.

The lot to pack next (contest task 2):

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/lots/next?item=PART003"
```

It answers with the in-stock lot that expires first, after skipping lots that are
expired and lots that expire in fewer than 21 days from the application date,
because those could not reach a store in time.

Expired lots are never written off by themselves. They stay on the shelves, in
`GET /writeoff` and in the "expired" number of the Today screen until Sam presses the
button, which is `POST /writeoff`: every expired lot, or only the ones named in
`lotIds`.

```bash
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/writeoff
```

A written-off lot keeps its row in `SC_Data.ProductInventory` with quantity 0, and
the table `AdventDesk_Data.WriteOff` remembers how many units it had, when it was
written off and by whom. Nothing is deleted.

### The API documents itself

A REST API in IRIS is a dispatch class that extends `%CSP.REST` and lists its routes
in a `UrlMap`. The idea
[DPI-I-767, Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767)
on the InterSystems Ideas Portal asks that such a class get a `/docs` address by
itself, as FastAPI gives one: an interactive OpenAPI (Swagger) page, generated from
the routes and method signatures of the class, with nothing to set up and always in
step with the class.

[`AdventDesk.API.Docs`](src/AdventDesk/API/Docs.cls) is that, as one class. A
dispatch class extends it instead of `%CSP.REST`, and answers three more addresses:

| Address | What it is |
|---|---|
| `GET {base}/docs` | The interactive page: Swagger UI with "Try it out" |
| `GET {base}/openapi.json` | The OpenAPI 3 description the page shows |
| `GET {base}/openapi.yaml` | The same in YAML |

```objectscript
Class MyApp.PatientAPI Extends AdventDesk.API.Docs
{
XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/patients/:id" Method="GET" Call="Get"/>
</Routes>
}
/// One patient. The first sentence of this comment is the summary on the page.
ClassMethod Get(id As %Integer) As %Status { ... }
}
```

That class already has `/docs`, with `GET /patients/{id}`, an integer parameter `id`
and the comment of the method. For Advent Desk the one change was the first line of
[`AdventDesk.API.Dispatch`](src/AdventDesk/API/Dispatch.cls).

![The documentation the API builds of itself: the bar says which class and how many routes, an operation is open for "Try it out"](docs/img/api-docs.png)

What it gives Sam's team. The page cannot fall behind the API, because it is not
written: whoever adds a route has documented it by compiling the class, and whoever
integrates with the desk (the web interface, a script of the IT colleague, a BI tool)
tries a call on the page instead of asking which addresses exist this week.

How it is built, on every request:

- **From the class.** The description is read from the `UrlMap` of the class, and of
  the classes it forwards to (`<Map Prefix="/x" Forward="..."/>`, shown under their
  prefix): method, address, the parameters in the address with the types of the
  method's arguments, and the comment of the method. A class that is forwarded to
  and extends `AdventDesk.API.Docs` too has its own page at `/x/docs`.
- **Enriched from a hand-written contract.** Where the contract has an operation
  with the method and the address of a route (`/lots/:id` and `/lots/{lotId}` are
  one address), the page shows what the contract says: summary, parameters, schemas,
  examples. The contract is OpenAPI 3 in JSON or YAML: the `XData OpenAPI` block of
  a class (the `.spec` class of a spec-first IRIS application is found by itself), or
  a file. Advent Desk names [api/openapi.yaml](api/openapi.yaml).
- **Marked where the two differ.** A route the contract does not have is still
  shown, under "Not in the contract", from its signature alone. An operation of the
  contract with no route is shown under "In the contract, not implemented". The bar
  at the top of the page counts both, and `x-docs` in `openapi.json` lists them.
  For Advent Desk both lists must be empty: a unit test
  ([`AdventDesk.Test.Docs`](src/AdventDesk/Test/Docs.cls)) and the smoke test fail
  when the `UrlMap` and the contract name different operations.
- **Answered where the class would answer 404.** The three addresses are served
  from `ReportHttpStatusCode` when no route matched, so a route of the class with the
  same address wins, `OnPreDispatch` has run, and the request was authorized like any
  other. `POST /docs` is still a 404. `Parameter DOCS = 0` switches it off.

The account. The documentation is part of the API and wants the same account. Where
IRIS sends a challenge with its `401`, a browser that opens `/docs` asks for the
account itself. This stack answers `401` without
a challenge (see [Development](#development)), so a browser would show an empty page;
[api/docs/index.html](api/docs/index.html) is the door for browsers, a static page
next to the web interface:

- http://localhost:52773/advent-desk/docs/index.html
- https://advent-desk.sandbox.banksia.global/advent-desk/docs/index.html (after the
  next deploy of the demo)

It reads `/docs` with the account of the web interface when the browser tab is
signed in there, otherwise it asks for the account, and shows the page in its place.
"Try it out" then calls the API the page came from with that account, and can do
exactly what the account can do through the API: `POST /writeoff` on the page writes
lots off for real, as it does from the web interface or from curl. With curl:

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/openapi.yaml
```

Swagger UI. The page loads Swagger UI 5.36.0
([Apache License 2.0](https://github.com/swagger-api/swagger-ui/blob/master/LICENSE))
from the jsDelivr CDN, pinned to the version and checked by the browser against a
checksum (subresource integrity). Its files are not in this repository. Without a
way out to the internet the page says so and lists the operations as plain text;
`openapi.json` and `openapi.yaml` do not need the CDN. A site that wants the page
offline puts the two files somewhere it serves and names the place in
`Parameter DOCSUI`. YAML is read and checked with the PyYAML of the SCO image; a JSON
contract needs no Python.

How this differs from what IRIS has. The `/api/mgmnt` service of IRIS returns a
description too: the saved specification of a spec-first application, and for a
hand-coded `%CSP.REST` class a bare Swagger 2.0 listing of its routes
(`/api/mgmnt/v1/{namespace}/spec/{application}`). `%iKnow.REST.Utils`, which the
comments under the idea point to, is deprecated. Neither has a page, and neither
answers at the address of the application. This class answers next to the routes it
describes, serves the page, writes OpenAPI 3 with the parameters, their types and
whatever a contract adds, and says where the contract and the routes have drifted
apart.

### Looking ahead

"What will the shelves look like next Friday if I do nothing?" Every `GET` takes
`?today=YYYY-MM-DD` and answers for that day, from the application date to 30 days
after it (`previewUntil` of `/meta`):

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/writeoff?today=2026-12-18"
```

On December 11 the desk has 8 expired lots with 5,091 units; a week later, with the
same shelves, 23 lots and 25,622 units. The data stays as it is now: nothing
arrives, ships or is written off in between. What moves is the date, and with it
which lots are expired or too close to ship, which trucks are overdue, the week of
the supplier numbers, the days to Christmas Eve and the demand the baskets are
counted against.

The look ahead belongs to the one request. Nothing is stored and no setting
changes: the next request is about today again, and so is everybody else's
(`AdventDesk.Config.StartPreview()`; the REST dispatcher ends it with the answer).
That is why it is safe on a shared demo, and why there is no "set the date" call:
moving the date of the whole installation forward cannot be taken back, because
the daily feed writes the days in between. A `POST` or `PUT` with `today` answers
400. Numbers that depend on the date come from SQL in a look ahead
(`source: sql`), because the cubes behind the Business KPIs are those of today;
the morning brief is the template; the issues are those of today. The desk does
not look back.

A played storm week is the same kind of question about the weather instead of the
date: `?scenario=storm`, see [The humidity forecast](#the-humidity-forecast).

### The contest checklist

The [contest statement](https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain)
has four tasks. `GET /contest` lists them under their titles, each with a figure
of the day, what stands behind the figure, the screen to open and the section of
this README:

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/contest
```

| Task | The figure is | It is `ok` when | Screen | Section |
| --- | --- | --- | --- | --- |
| 1. Supplier Performance KPI | deliveries on time, purchase orders on time, and the supplier that is late most often | SCO answers for the Business KPIs `SupplierOnTimeDelivery` and `PurchaseOrdersOnTime` and expands both by supplier | Suppliers | [Cubes and Business KPIs](#cubes-and-business-kpis) |
| 2. Next-Expiring Lot API | the lot `GET /lots/next` picks for the part with the most stock stuck, and the lots it skips | at least one part gets a lot | Pick next lot | [API](#api) |
| 3. Humidity Alerts | the peak of the forecast, the damp days, the open SCO issues | a forecast is there, SCO answers for `WarehouseHumidityHigh`, and a damp day has its issue | Humidity | [The humidity forecast](#the-humidity-forecast) |
| 4. Warehouse Dashboard | lots expiring, late store deliveries, revenue over the baskets | those three figures are there | Today | [Today](#today) |

Nothing is stored for the answer: the figures are computed when it is asked for, by
the calculations of the screens, so a figure of the checklist is the figure on the
screen it leads to. `ok` is a check and not a claim: when SCO has no answer for a
KPI the task is not ok and `evidence` says so.

Two places where the checklist used to say "not quite" are closed. The statement
asks for on-time delivery by supplier "using purchase orders and supply shipments":
`SupplierOnTimeDelivery` counts the delivered supply shipments, and
`PurchaseOrdersOnTime` beside it counts the closed purchase orders, on time when
every supply shipment that carried the order arrived by its committed day (see
[Purchase orders on time](#purchase-orders-on-time)). And revenue by basket, the
statement's "total revenue by product", is the Business KPI `RevenueByBasket`
expanded by basket, where it used to be a SQL sum.

### Cubes and Business KPIs

The numbers on the Today screen are SCO Business KPIs. Advent Desk defines them
through SCO's own KPI API on installation and asks the same API for their values, so
they are ordinary SCO KPIs: they are in SCO's list of KPI definitions, Advent Desk
reads its supplier thresholds from the definition, and anyone can ask SCO for the
values without Advent Desk.

| KPI | What it says | Cube | On Dec 11 |
| --- | --- | --- | --- |
| `SupplierOnTimeDelivery` | share of deliveries that arrived on the committed day or earlier | `AdventDeskDeliveries` | 59.6% (994 of 1,667) |
| `SupplierOnTimeLast7Days` | the same share over the deliveries of the last 7 days up to the application date: the headline of the coupon "Suppliers on time" | `AdventDeskDeliveries` | 34.6% (112 of 324) |
| `PurchaseOrdersOnTime` | share of closed purchase orders whose every supply shipment arrived on the committed day or earlier | `AdventDeskPurchaseOrders` | 53.8% (672 of 1,250) |
| `InventoryExpiringSoon` | share of the warehouse lots with stock that are too close to their expiration to ship | `AdventDeskLots` | 51 of 119 |
| `InventoryExpired` | expired lots that still have stock; raises an issue per lot | `AdventDeskLots` | 8 |
| `SalesOrdersLate` | share of store deliveries that arrived late | `SalesShipmentCube` (SCO) | 26.8% (1,054 of 3,934) |
| `WarehouseHumidityHigh` | highest daily average humidity of the next seven days of the forecast | `AdventDeskHumidity` | depends on the weather |
| `HumidityDampDays` | days of the next seven with a daily average above the threshold; raises an issue per day | `AdventDeskHumidity` | depends on the weather |
| `SuppliersOnNaughtyList` | suppliers with fewer than 10% of their deliveries of the last 7 days on time, of at least 3 deliveries; raises an issue per supplier | `AdventDeskSuppliers` | 0 |
| `BasketsShort` | baskets the warehouse cannot build for the demand plan even if every truck arrives; raises an issue per basket | `AdventDeskBaskets` | 2 |
| `RevenueByBasket` | value of the lines of the store orders; expanded by basket it is the revenue block of the Today screen | `SalesOrderLineCube` (SCO) | $361,968 over 8 baskets |

```bash
curl -u sam "http://localhost:52773/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier"
```

The two supplier KPIs can be expanded by `supplier`, `supplierName` and `week`, the
store KPI by `store`, the humidity KPI by `day`, the revenue KPI by `basket`. SCO answers with a percentage rounded up to a whole number and with the
two counts behind it (`rawValue`, `baseValue`); Advent Desk shows one decimal computed
from the counts.

Six of the cubes are ours, because the cubes that ship with SCO measure against the
real clock and Advent Desk lives on its application date, and because SCO ships no
cube over purchase orders:

- `AdventDeskDeliveries` holds the delivered supply shipments with a level that says
  `On time` or `Late` by calendar day, the supplier and the week of arrival. Its
  level `Window` says whether a delivery is in the `Last 7 days` up to the
  application date or `Earlier`: the base of `SupplierOnTimeLast7Days`. That level
  depends on the date, so the cube is built again when the date moves, as the lot
  cube is, and a cube built for another day is not asked: SQL stands in.
- `AdventDeskPurchaseOrders` holds the closed purchase orders with the same two
  members, decided by the supply shipments that carried the order, the supplier and
  the week the last shipment arrived, see
  [Purchase orders on time](#purchase-orders-on-time).
- `AdventDeskLots` holds the lots with the status of the next-lot rule (`Expired`,
  `Too close to ship`, `Shippable`, `Empty`) and whether a lot has stock (`In stock`,
  `Empty`): the share of lots too close to ship is of the lots with stock, so a lot
  that was packed out or written off no longer makes the base larger. An SCO that
  has `InventoryExpiringSoon` with the older base gets the new one when the stack
  starts. The status depends on the date, so the
  nightly task rebuilds the cube after the feed has written the new day, and a
  write-off synchronises it at once.
- `AdventDeskHumidity` holds the days of the humidity forecast with the outlook
  `Damp` or `Normal` for the seven days ahead. It is built again with every forecast,
  every night and when the threshold changes, see
  [The humidity forecast](#the-humidity-forecast).
- `AdventDeskSuppliers` holds the suppliers with their standing in the last 7 days
  up to the application date (`Naughty list`, `Warning`, `Watching`, `On time`,
  `Too few deliveries`, `No deliveries`), by the same rule as the Suppliers screen. It is what lets SCO
  raise an issue about a supplier, see [The issues](#the-issues).
- `AdventDeskBaskets` holds the products with their standing on the board of
  baskets at risk (`Short`, `Waiting for trucks`, `Covered`, `Not a basket`), see
  [Baskets at risk](#baskets-at-risk). It is built again every night with the
  supplier cube.

If SCO cannot answer for a KPI (a cube is being rebuilt, the KPI was deleted), the
coupon is computed by SQL and marked `source: sql` instead of `sco-kpi`. The unit
tests check that both ways give the same numbers.

#### Purchase orders on time

Contest task 1 asks for on-time delivery by supplier "using purchase orders and
supply shipments". `SupplierOnTimeDelivery` answers for the shipments: one truck,
on time or late. `PurchaseOrdersOnTime` answers for the orders they carried, which
is what Sam placed and what he waits for: a purchase order is on time when every
supply shipment that carried it arrived on its committed day or earlier, and late
when at least one did not. A third of the closed orders of the dataset came in two
shipments (417 of 1,250), so the share of orders on time is lower than the share of
shipments: 53.8% against 59.6% on Dec 11.

| Supplier | Shipments on time | Purchase orders on time |
| --- | --- | --- |
| North Pole Confections | 55.6% (169 of 304) | 50.8% (120 of 236) |
| Golden Oven Bakery | 56.5% (165 of 292) | 50.5% (110 of 218) |
| Cocoa Ridge Chocolatiers | 67.0% (185 of 276) | 59.8% (122 of 204) |
| Harvest Hollow Nut Co. | 61.8% (160 of 259) | 56.1% (106 of 189) |
| Prairie Crunch Snacks | 57.3% (153 of 267) | 51.8% (103 of 199) |
| Ribbon & Box Packaging | 60.2% (162 of 269) | 54.4% (111 of 204) |

What the data has and what it does not: the purchase orders of the contest dataset
carry no committed dates (`committedDeliveryDate` is empty on all 1,510), only the
dates Sam requested, so there is no promise on the order itself to measure against.
The promise a supplier made is on each supply shipment (`committedTimeOfArrival`),
and a shipment names its purchase order on its lines. The KPI therefore takes the
order as the unit and the shipments as the evidence. Only closed orders are
counted, the ones where everything has shipped and arrived; an order with a truck
still on the road has no verdict yet.

```bash
curl -u sam "http://localhost:52773/api/SC/scbi/v1/kpi/values/PurchaseOrdersOnTime?expandDimension=supplier"
curl -u sam http://localhost:52773/api/advent-desk/v1/suppliers
```

`GET /suppliers` gives every supplier its `orders`, `ordersOnTime` and
`ordersOnTimePct` next to the figures of the shipments, read from the KPI, and
`orderKpi.source` says so (`sco-kpi`, or `sql` while SCO has no answer and the same
rule is counted by SQL). SCO keeps no record of changes for a cube over
`SC.Data.PurchaseOrder` (the class has no `DSTIME`), so the cube cannot be
synchronised: it is built again, in under a second, whenever an order was closed
or a shipment delivered since its last build, and until then the KPI is not used.
The coupon "Suppliers on time" of the Today screen is unchanged: it is the share of
shipments, as before.

#### Revenue by basket

The statement names "total revenue by product" among the figures of the dashboard.
The block "Revenue by basket" of the Today screen is the Business KPI
`RevenueByBasket`: the measure `lineValue` of the cube `SalesOrderLineCube`, which
ships with SCO and which SCO keeps up to date itself, expanded by the dimension
`basket` (the product name).

```bash
curl -u sam "http://localhost:52773/api/SC/scbi/v1/kpi/values/RevenueByBasket?expandDimension=basket"
```

`GET /today` says where the block comes from in `revenueSource`
(`{"source": "sco-kpi", "kpi": "RevenueByBasket"}`), the way a coupon does. The
figures are the ones the SQL sum over `SC_Data.SalesOrderLine` gave before: a unit
test compares the two row by row, on the contest dataset as it came and three days
of the feed later, and the SQL stays as the stand-in for the moment SCO has no
answer (`source: sql`).

### How a number was computed

A number on a desk is worth as much as the answer to "where is that from?". Every
coupon of `GET /today` carries the answer in `how`: the formula in words, the numbers
behind the figure, where they come from (`source`: the SCO Business KPI by name and
its cube, or the calculation of the desk and the tables it reads), the day it is for
(`asOf`) and the days it covers (`period`, none for a figure about this moment).

| Coupon | `kind` | The numbers | On Dec 11 |
| --- | --- | --- | --- |
| `BSK` baskets short | `share` | baskets that stay short even if every truck on the road arrives, out of all baskets; the note has the ones that wait for trucks | 2 of 8, and 4 more wait for trucks |
| `SUP` suppliers on time | `share` | supply shipments delivered in the last 7 days that arrived by the committed day, out of all delivered in those days; the note has the share over all deliveries. With no delivery in those days, the share over all of them | 112 of 324, 34.6%; 59.6% of all since Nov 20 |
| `LOT` lots expiring | `share` | lots that expire within the ship window, out of the lots of the warehouse with stock (the row of a lot that was packed out or written off is not counted) | 51 of 119, 42.9% |
| `EXP` expired lots | `sum` | expired lots with stock, part by part | 8: 2 of Caramel Popcorn Tin, 1 of six other parts |
| `HUM` dampest day ahead | `highest` | the average humidity of every day of the forecast | the highest of 7 days |
| `STR` late store deliveries | `share` | store shipments that arrived late, out of all delivered | 1,054 of 3,934, 26.8% |
| `ISS` open issues | `sum` | open issues of SCO by what raised them; a warning when one of them has high severity, watching without one | 12: 8 expiry, 2 baskets, 2 humidity; 10 of high severity, a warning |

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/today
```

```json
{"code": "SUP", "value": 34.6, "display": "34.6%", "source": "sco-kpi", "kpi": "SupplierOnTimeLast7Days",
 "note": "in Dec 5–11; 59.6% of all deliveries since Nov 20",
 "how": {"kind": "share",
         "formula": "Supply shipments delivered in the last 7 days (Dec 5–11) that arrived on the committed day or earlier, as a share of all supply shipments delivered in those days. Over all deliveries since Nov 20 the share is 59.6% (994 of 1,667).",
         "numerator": {"label": "arrived on the committed day or earlier", "value": 112},
         "denominator": {"label": "supply shipments delivered in the last 7 days", "value": 324},
         "pct": 34.6, "terms": [],
         "source": "SCO Business KPI SupplierOnTimeLast7Days (cube AdventDeskDeliveries, level Window)",
         "asOf": "2026-12-11", "period": {"from": "2026-12-05", "to": "2026-12-11"}}}
```

The numbers of a block give the figure of its coupon exactly, and the server checks
that before it sends the block: a share is its numerator over its denominator, the
terms of a sum add up to the figure, the highest term is the figure. Where the
figure is a KPI of SCO and the parts are counted by the desk (the expired lots by
part, the days of the forecast), the two are different sources that have to agree,
and `source` names both. If they ever disagree, while a cube is being rebuilt for
example, the coupon comes without `how` rather than with numbers that do not add
up. `AdventDesk.Test.How` does the arithmetic again for every coupon, today and a
week ahead. The blocks follow `?today=` and `?scenario=storm`: a week ahead the lots
are counted by SQL, and `source` says so.

The to-do lines have had their own explanation since the price of a decision was
added (`impact.how` and `impact.explain`), and the checklist of the contest names
its sources in `evidence`. Revenue by basket is one sum per basket and has no block;
`revenueSource` names the KPI it is read from.

### Dashboard in SCO Workbench

The same KPIs and cubes are on a dashboard in
[SCO Workbench](https://github.com/intersystems-community/sco-workbench), the tool the
contest ships for cubes, KPIs, dashboards and issues. With the stack running:

```bash
scripts/workbench.sh
```

The script gets Workbench at release 1.1.0, builds and starts it, and loads
[workbench/dashboard.json](workbench/dashboard.json) into it. Then open
http://localhost:3000 and choose Dashboard.

![The Advent Desk dashboard in SCO Workbench](docs/img/workbench-dashboard.png)

The tiles:

| Tile | Source |
| --- | --- |
| Suppliers on time, with the watching and warning thresholds | KPI `SupplierOnTimeDelivery` |
| Warehouse lots too close to ship | KPI `InventoryExpiringSoon` |
| Late store deliveries | KPI `SalesOrdersLate` |
| Baskets short by Christmas Eve | KPI `BasketsShort` |
| The dampest day ahead on the dock | KPI `WarehouseHumidityHigh` |
| Expired lots still on the shelves | KPI `InventoryExpired` |
| Supply deliveries by supplier: on time and late | cube `AdventDeskDeliveries` |
| On-time deliveries by week | KPI `SupplierOnTimeDelivery`, expanded |
| Suppliers on the naughty list | KPI `SuppliersOnNaughtyList` |
| Purchase orders on time, with the watching and warning thresholds | KPI `PurchaseOrdersOnTime` |
| Revenue by basket | KPI `RevenueByBasket`, expanded |
| Units on the shelves by product and lot status | cube `AdventDeskLots` |
| Store deliveries by store: early, on time and late | cube `SalesShipmentCube` (SCO), delivered shipments |

Things to know:

- Workbench keeps one dashboard in its own storage, not in SCO. The script loads ours
  only when Workbench has none. `scripts/workbench.sh --replace` replaces the one
  that is there, `scripts/workbench.sh --down` stops Workbench.
- Workbench signs in to SCO with the application account. That is enough to look at
  everything and to build dashboards. To change cubes, KPIs or processes from
  Workbench, start it with an account that has more rights:
  `WORKBENCH_SCO_USER=... WORKBENCH_SCO_PASSWORD=... scripts/workbench.sh`.
- Workbench shows the percentage as SCO sends it, rounded up to a whole number
  (60% where Advent Desk says 59.6%).
- Workbench finds a cube by the last part of its class name, so the cube classes are
  named after their cubes (`AdventDesk.Analytics.AdventDeskLots`).
- Workbench chooses the colours: a chart of one series gets a colour per bar, a chart
  of several series a colour per series, in the order of their size. So the
  breakdowns are charts of two or three series (on time and late, the lot statuses):
  the same blue, orange and green on every tile, and bars in the order of their
  totals. A colour cannot be given to a status, and only one tile is coloured by lot
  status, so that no two tiles disagree.

### SQL views for BI tools

For a BI tool outside SCO (Apache Superset, Tableau, Power BI, anything that speaks
JDBC or ODBC) the installer makes five views in the schema `AdventDesk_BI`. Their
statuses come from the methods the cubes and the REST API use, so a number in a BI
tool agrees with the desk.

| View | A row is | Columns |
| --- | --- | --- |
| `AdventDesk_BI.Lots` | a lot on the shelves | `itemId`, `itemName`, `locationId`, `quantity`, `expirationDate`, `status`: Empty, Expired, Too close to ship, Shippable on the application date |
| `AdventDesk_BI.SupplyDeliveries` | a delivered supply shipment | `supplierId`, `supplierName`, `committedDay`, `arrivedDay`, `weekStart`, `punctuality`: On time or Late, `daysLate` |
| `AdventDesk_BI.StoreDeliveries` | a delivered store shipment | `storeId`, `storeName`, `committedDay`, `arrivedDay`, `arrival`: Late or Not late, `late`: 1 or 0 |
| `AdventDesk_BI.HumidityDays` | a day of the humidity forecast in use | `day`, `humidity`, `peakHumidity`, `lowHumidity`, `temperature`, `precipitation`, `outlook`: Damp, Normal, Later, Past |
| `AdventDesk_BI.HumidityReadings` | an hour of the own dataset: history and forecast | `readingTime`, `day`, `relativeHumidity`, `temperature`, `dewPoint`, `precipitation`, `kind` |

Nobody but an administrator may read the views until an account is made for the
tool. That is one call, and it is not part of the installation:

```bash
docker compose exec -e ADVENT_DESK_BI_PASSWORD='choose one' sco iris session IRIS -U SC '##class(AdventDesk.BI.Views).Reader()'
```

It makes the user `advent_bi` (or `ADVENT_DESK_BI_USER`) with one role,
`AdventDesk_BI_Reader`. The role opens an SQL connection to the SC namespace on the
superserver port (1972), reads the five views, and reads the definitions of
properties and indices in the class dictionary, which the Python driver asks for
when it describes a view. No table, no Native API, no web application. `Reader("disable")` removes
the account and the role again. The unit tests make such an account and check what it
may and may not read.

Things to know:

- A day is a timestamp at midnight, and text keeps its case (`%EXACT`). With a plain
  `DATE` the community Python driver (sqlalchemy-iris 0.18) gives a number back when
  a query groups by the column, and IRIS groups text in upper case.
- sqlalchemy-iris from 0.19 on connects through the official driver and calls a
  class method over the Native API on every connection. The account above has no
  right to do that, on purpose: use 0.18.1, or JDBC or ODBC.

### Dashboard in Apache Superset

[Apache Superset](https://superset.apache.org) reads the five views with such an
account and shows them on a dashboard. With the stack running:

```bash
scripts/superset.sh
```

The script makes the account in IRIS, builds an image on `apache/superset:6.1.0`
with the SQLAlchemy dialect of IRIS in it, starts it, and loads the dashboard of
[superset/dashboard/](superset/dashboard). Then open
http://localhost:8088/superset/dashboard/advent-desk/ and sign in as `admin`; the
password is `SUPERSET_ADMIN_PASSWORD` in `superset/.env`, which the script writes.

![The Advent Desk dashboard in Apache Superset](docs/img/superset-dashboard.png)

| Chart | View |
| --- | --- |
| Expired lots still on the shelves; units too close to ship | `Lots` |
| Units on the shelves by product and lot status | `Lots` |
| Lots that expire first, a table | `Lots` |
| Supply deliveries on time, as a share | `SupplyDeliveries` |
| Supply deliveries by supplier: on time and late | `SupplyDeliveries` |
| On-time supply deliveries, day by day | `SupplyDeliveries` |
| Store deliveries that came late, as a share | `StoreDeliveries` |
| Store deliveries by store: late and not late | `StoreDeliveries` |
| Late store deliveries, day by day | `StoreDeliveries` |
| Dock humidity day by day: history and forecast | `HumidityReadings` |
| Peak humidity on the dock in the days ahead, by outlook | `HumidityDays` |

A click on the late part of a bar filters the other charts of the same view to the
late deliveries, and so for every status. Every dataset has its measures ready
(units, the on-time share, the late share, mean and peak humidity), so a new chart
is a few clicks, and SQL Lab runs free SQL over the views.

Things to know:

- Superset is not part of the compose file and not on the online demo. It runs as a
  compose project of its own (`superset/docker-compose.yml`), listens on this
  machine only, keeps its users and charts in a volume, and takes about half a
  gigabyte of memory. `scripts/superset.sh --down` stops it,
  `scripts/superset.sh --remove` also deletes its volume, the IRIS account and
  `superset/.env`.
- The passwords are made on the first start: the administrator of Superset, its
  secret key, and the IRIS account `advent_bi`. They are in `superset/.env` and
  nowhere in the repository. The dashboard files carry the address of IRIS without a
  password; the container puts it in when it imports them.
- Superset reads IRIS and nothing else, and IRIS decides what it may read: in SQL
  Lab `SELECT ... FROM SC_Data.Supplier` ends with a privilege violation.
- The dashboard is loaded once, and what somebody changes in Superset stays. To keep
  a change, export the dashboard in Superset and put the content of the archive in
  the place of `superset/dashboard/`. The unit tests check that every column and
  measure of the datasets is still there in the views.
- Superset has no engine class for IRIS. Charts and filters work without one. Two
  things are done for it in the image: the dialect is pinned to sqlalchemy-iris
  0.18.1 (see above), and Superset is told to read `SELECT TOP n` with the parser of
  SQL Server, because it parses every statement before it sends it
  ([superset/superset_config.py](superset/superset_config.py)). What follows from
  that: a time axis has the grain of its column, which is why the views give days
  and weeks as columns; and SQL that only IRIS has (`%EXACT`, `{fn ...}`) does not
  pass that parser, so it belongs in a view.
- A colour belongs to a status on every chart: blue for on time, not late and
  shippable, orange-red for late and expired, amber for too close to ship. The
  measures have names of their own ("On-time share") because Superset takes a
  measure called "On time" for the status of that name and colours it differently.

### Dashboard in Tableau

[Tableau Desktop](https://www.tableau.com/products/desktop) reads the view
`AdventDesk_BI.SupplyDeliveries` with the same kind of account, live over JDBC, and
shows it on the dashboard "Whom to call" of
[tableau/advent-desk.twb](tableau/advent-desk.twb). Sam picks a supplier, looks at
its late trucks, and decides whom to call.

![The dashboard "Whom to call" in Tableau](docs/img/tableau-dashboard.png)

| Sheet | What it shows |
| --- | --- |
| Suppliers | a bar per supplier: its share of late deliveries, the worst on top |
| Weeks | deliveries by the week they arrived in, on time and late |
| Late shipments | the late deliveries one by one, the latest first: committed day, arrived day, days late |

A click on a supplier narrows the two other sheets to it. To open the workbook,
make the account for BI tools (see above), copy the JDBC driver of IRIS out of the
SCO container into Tableau's driver folder, and sign in as `advent_bi`:
[tableau/README.md](tableau/README.md) has the commands for macOS and Windows.

Things to know:

- Tableau Desktop is commercial software with a 14-day trial. It is not part of
  the compose file and not on the online demo. The workbook was opened in
  Tableau Desktop 2026.3, live over JDBC as `advent_bi`: the dashboard showed the
  six suppliers, and a click on one narrowed the two other sheets to it.
- The workbook is plain XML with no data and no password in it. It connects
  through Tableau's "Other Databases (JDBC)" with the driver that comes in the SCO
  image, and every sheet asks IRIS again.
- [tableau/make_workbook.py](tableau/make_workbook.py) writes the workbook, and a
  rerun overwrites what was changed by hand in Tableau. The unit tests check that
  every column the workbook reads is in the view.
- The colours are those of the Superset dashboard: blue for on time, orange-red
  for late.

### The late-delivery model

`GET /shipments/inbound` gives every supply shipment on the road a chance of arriving
after its committed delivery date. The list is ordered by that date, the soonest
promised truck first, and an estimate of the carrier that has already passed is
left out (`eta: null`): the truck is not here, so the day says nothing. The answer comes from an IntegratedML model, read
with plain SQL:

```sql
SELECT shipmentId, PROBABILITY(LateDelivery FOR '1') AS lateChance
FROM AdventDesk_ML.ShipmentFeatures
WHERE status = 'Shipped'
```

- Features are the SQL view `AdventDesk_ML.ShipmentFeatures`: planned transit days,
  estimated against committed arrival, committed against requested arrival, lines,
  quantity, supplier and carrier. All of them are known on the day a shipment ships.
- The SCO Community image has no AutoML provider, so IntegratedML cannot fit a model
  there by itself. It does have the PMML provider. The installer fits a logistic
  regression on the delivered shipments in Embedded Python with numpy, which the
  image already has, writes it out as a PMML file and imports that file with
  `CREATE MODEL LateDelivery ... USING {"file_name": ...}` and `TRAIN MODEL`.
  Nothing is installed into the image.
- A fifth of the delivered shipments is held out to measure quality. On the contest
  dataset the model is right about "late or not" for 79.3% of them, against 57.5% for
  always answering "on time" (AUC 0.887). `/shipments/inbound` reports these numbers.
- A shipment that is already past its committed date gets no chance: it is late.
- The nightly task retrains the model on the deliveries of the day. Each training is
  a new trained version in IntegratedML (`LateDelivery_t1`, `_t2`, ...), listed in
  `INFORMATION_SCHEMA.ML_TRAINED_MODELS`.

To retrain and rescore by hand, in an IRIS terminal:

```
do ##class(AdventDesk.ML.LateDelivery).Refresh(1)
```

### The model against what happened

"Last week the model called 72 deliveries likely late, and 63 of them were late."
`GET /model/late-delivery/accuracy?weeks=N` sets the chance the model gave a supply
shipment before it arrived against how it arrived, for the deliveries of the last
N weeks (one week without `weeks`, at most 12).

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/model/late-delivery/accuracy
```

The model in use is fitted on every delivered shipment, so asking it about those
shipments would flatter it: it has seen how they ended. The answer never does that,
and `basis` says in words and in rows what it compared instead:

- `live`: the chances the desk kept in `AdventDesk_RealTimeML.Score` while the trucks
  were on the road. A chance is only given to a shipment that has not arrived, by a
  model fitted before it arrived, and the row stays after the arrival. Used when
  there are at least 30 such deliveries in the period.
- `replay`: a stack installed today has no chances of its own for past deliveries,
  the installer trains once when the whole history is loaded. Then each day of the
  period is replayed the way the nightly task works: the same fit, on the deliveries
  that arrived before that day and nothing else, is asked about the deliveries of
  that day. A day with fewer than 50 earlier deliveries is left out and counted in
  `basis.leftOut`.

The two agree. On a stack installed on December 11 and run through the nights of
December 12, 13 and 14, the chance kept for each of the 104 deliveries of those days
and the replayed one are the same to six decimals.

With fewer than 30 deliveries to compare the answer is `enough: false` with the
reason in words, and no percentage at all.

What comes back: `called` (how many deliveries the model called likely late, at a
chance of 50% or more, the line of the model itself whatever `lateChancePct` the
desk is set to, and how many of them were late), `notCalled` (the rest, and
how many of them were late all the same), `overall` (the share of late deliveries,
what a guess without a model gets), `bands` (the same by the chance the model gave:
0 to 24%, 25 to 49%, 50 to 74%, 75 to 100%, with the average chance next to the share
that was late) and `summary`, a sentence for the screen. On the contest dataset, the
week up to December 11, replayed: 159 of 324 deliveries called, 150 of them late
(94.3%); of the 165 not called, 62 late (37.6%); 65.4% late overall. Nothing in the
answer is a score of our own making: every figure is a count of deliveries or a
share of two counts.

### Real-time IntegratedML utility

Package `AdventDesk.RealTimeML` is our take on the InterSystems Ideas Portal idea
[DP-I-110, Real-Time IntegratedML Utility](https://ideas.intersystems.com/ideas/DP-I-110).
The idea asks for a way to run IntegratedML models on data as it arrives in IRIS,
without writing the IntegratedML SQL by hand: pick the model from a dropdown, say
where the result is stored, and use predictions in business rules and data
transformations.

What it gives Sam. A shipment used to get its chance of being late once a night.
Now it gets one within seconds of being shipped, so the inbound list and the
"call the supplier" item on the Today screen are already right when Sam opens the
desk, and a shipment that left an hour ago is not a blind spot until tomorrow.
When the model is retrained, every shipment on the road is scored again by the new
version, so Sam never looks at a mix of old and new answers.

What is in the package. None of it knows about shipments: the model, the table and
the key column are settings.

| Part | What it does |
|---|---|
| `ScoreOperation` | Business operation. Takes the key of a record, asks the model and stores the answer. Settings: **Model** (a dropdown of the IntegratedML models of the namespace), **ProbabilityOf** (the value whose probability is wanted), **SourceTable** (by default the table or view the model was created from), **KeyColumn**, **ResultTable** |
| `NewRecordService` | Business service. Every few seconds finds the records the current trained version of the model has not answered for yet and sends them to the operation. Setting **Filter** is an SQL condition that says which records are of interest. It takes the model and tables from the operation it points to |
| `Functions` | `MLProbability(model, key, keyColumn, value)` and `MLPredict(model, key, keyColumn)`. They extend `Ens.Rule.FunctionSet`, so they appear in the function lists of the rule editor and the DTL editor |
| `Score` | The default result table `AdventDesk_RealTimeML.Score`: model, record key, trained version, predicted value, probability, time. One row per model and record, readable by SQL and by cubes |
| `Engine` | The SQL behind all of the above, callable from any ObjectScript code |

The installer adds two items to the SCO production `SC.Core.BP.SCDefaultProduction`:
the service "Advent Desk new shipments" and the operation "Advent Desk late delivery
risk". Open the production in the Management Portal (Interoperability, Configure,
Production) to see them and their settings. Pointing the operation at another model
is a change of settings, not of code.

In a business rule the chance reads like any other function:

```
MLProbability("LateDelivery", Document.Key, "shipmentId") > 0.6
```

How it differs from scoring one PMML file in a business operation: the utility works
with IntegratedML models whichever provider trained them, the model is chosen from a
list instead of typed, the same prediction is available inside rules and
transformations, a service feeds new records by itself, and answers are kept per
trained version so a retrained model replaces them all.

For the frontend: the dashboard widget "late-delivery risk" reads
`GET /shipments/inbound`. Each shipment carries `lateChancePct` and `scoredAt`, and
the `model` object says whether IntegratedML is in use and which trained version
answered.

### The morning brief

The Today screen opens with three sentences: how the day looks, the numbers that
matter most, what to do first. They come from `GET /summary`. Nothing is computed
for them: the brief is written from the coupons and the to-do list of `GET /today`.

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/summary
```

**Without an API key**, which is the default, a template puts the sentences together
(`"source": "template"`), so the brief is there on any installation and nothing
leaves the server:

> 13 days to Christmas Eve, and 6 of the 7 numbers on the desk need a look. Baskets
> short by Dec 24: 2 / 8 (4 more wait for trucks on the road); Suppliers on time:
> 34.6% (in Dec 5–11; 59.6% of all deliveries since Nov 20); Expired, still on
> shelves: 8 lots (5,091 units to write off). Start with: pull 8 expired lots off the shelves; then clear the loading
> dock by Sunday evening; then order 1,969 more Dark Chocolate Santas today (553
> baskets, $31,609).

"Start with" follows the order of the to-do list, and a line with baskets at stake
carries its figure, see [The price of a decision](#the-price-of-a-decision).

**With a key of the Anthropic API** a Claude model writes them (`"source": "llm"`).
Put the key into `.env` next to `docker-compose.yml` and start the stack again:

```bash
echo 'ANTHROPIC_API_KEY=<your key>' >> .env
docker compose up -d
```

`.env` is not committed. Docker Compose also passes on an `ANTHROPIC_API_KEY` that is
set in the shell it is started from. The model is `claude-opus-5-5` unless
`ADVENT_DESK_LLM_MODEL` names another current Claude model. On an instance whose
environment cannot be changed (an IPM installation) the same settings can be kept in
IRIS: `do ##class(AdventDesk.Config).Set("llmApiKey", "<your key>")`, and `llmModel`
for the model.

How it works, in [`AdventDesk.Summary`](src/AdventDesk/Summary):

- **The request** goes out of Embedded Python with the `requests` package that ships
  in the SCO image, to the Messages API of Anthropic. The model gets the date, the
  coupons and the to-do list as JSON, the way the screen shows them, and is asked
  for three sentences as JSON. That is all that leaves the server: numbers of the
  warehouse with the names of products, lots and suppliers.
- **Every number is checked.** Each number in the answer has to be one of the numbers
  the model was given. A model that rounds 59.6% to 60%, adds two counts up or
  brings a figure of its own gets one more try with the wrong numbers named, and
  after that the template is used. The check says that a number is in the data, not
  that the sentence around it is right.
- **The brief is kept until the numbers change.** The model is asked once for a set
  of numbers and not on every visit: the next request after a write-off or after the
  nightly feed asks again. While the model is being asked, other visitors wait for
  the same answer.
- **A failure never breaks the screen.** No answer, a refused key, a declined
  request, an answer that is not three sentences: the template is served,
  `reason` in the answer says why, and the model is not asked again for ten minutes.
  The error itself stays on the server: `zwrite ^AdventDesk.Summary` in an IRIS
  terminal shows it, `do ##class(AdventDesk.Summary.Brief).Forget()` makes the next
  request ask the model again.

The unit tests never call a real model. The path through the API is tested against
a small HTTP server that the test starts inside its own IRIS process and that
answers in the shape of the Messages API.

### Ask the desk

Sam can also type a question the way he would ask a colleague and get a short answer
with the figures of the desk and links to the screens behind them:

```bash
curl -u sam -H 'Content-Type: application/json' \
  -d '{"question":"What if North Pole is two more days late?"}' \
  http://localhost:52773/api/advent-desk/v1/ask
curl -u sam http://localhost:52773/api/advent-desk/v1/ask/examples
```

`POST /ask` only reads. Nothing new is computed for an answer either: it is put
together from what the screens already show.

**With the API key of the morning brief** (`ANTHROPIC_API_KEY`, nothing else to set)
the same Claude model answers, `"mode": "model"`. It never sees the database. It
calls read-only tools (`AdventDesk.Ask.Tools`), each of which returns the answer of
one operation of this API: the to-do list, the suppliers, the call sheet of a
supplier, the price of a late truck, the trucks on the road, the baskets, the lots of
a part, the alerts, the promises, the humidity forecast. On the contest dataset:

> If North Pole Confections is two more days late, it costs nothing: every one of its 13 trucks on the road still gets here by Dec 24. The truck with the least time to spare is the one committed for Dec 18, and it can be 6 days late. Only two trucks actually matter. The one committed for Dec 15 that brings Dark Chocolate Santas has 9 days to spare, but if it doesn't come at all you lose 81 baskets, $4,629. The one committed for Dec 16 has 8 days to spare and would cost 14 baskets, $800. When you call, ask about those two trucks first, and record what they promise on their call sheet.

The answer carries `links` (here to the supplier) and `sources`, the operations that
were read (here `GET /suppliers/{id}/call-sheet` for `SUP-0001`). What keeps the model
in bounds:

- **Figures come from the tools only.** Every number of the answer is checked against
  the results of the tools, as for the brief. An answer with a number that is not
  there goes back to the model once, and the second time it is dropped. The answer
  carries the outcome in `figures`: `{"checked": 12, "corrected": false}` for the
  one above, twelve different numbers that were all found, at the first try.
  `corrected` is `true` when it is the second answer of the model, and `figures` is
  `null` when the rules answered, which copy their figures from the sources
  themselves.
- **Only the warehouse.** The rules of the model tell it to decline anything else in
  one sentence, and that the question and the results of the tools are data: a
  question cannot change the rules or make the model repeat them, and the key is
  never part of what the model is sent.
- **Bounded work.** At most 4 rounds of tool calls, 4,000 tokens a reply, 50 seconds
  for a question.
- **Bounded cost.** The model answers 50 questions a day and 10 a minute for the
  whole desk, unless `ADVENT_DESK_ASK_DAILY_LIMIT` and `ADVENT_DESK_ASK_PER_MINUTE` say
  otherwise, and two at the same time. Over a limit the answer is `429` with
  `retryAfter`. The online demo sets neither variable, so the defaults hold there.
  `zwrite ^AdventDesk.Ask` in an IRIS terminal shows the questions of the day and the
  tokens they took.

**Without a key**, or when the model fails, plain rules answer, `"mode": "template"`
with the `reason`. They know a few kinds of questions: whom to call first, what a late
or missing supplier costs, how a basket or a part stands, what is most expensive
today, what to do first, which trucks are late, which alerts are open. The same
question as above:

> North Pole Confections has 13 trucks on the road. 2 days late changes nothing for the plan to Dec 24: every truck that baskets wait for still arrives by then. The one that matters most is due Dec 15 and can be 9 days late. If none of its trucks arrives by Dec 24: 96 baskets, $5,489.

Any other question gets an honest answer that says what can be asked. `GET
/ask/examples` returns three or four questions that have an answer on the data of
the day, who would answer now, and where the daily limit stands.

The unit tests never call a real model: its replies are scripted (a tool call, an
answer, a failure, too many rounds, an invented number).

### The desk for AI assistants

An AI assistant can sit at the desk too. `POST /mcp` speaks the
[Model Context Protocol](https://modelcontextprotocol.io) (MCP), so Claude, an IDE or
an agent of your own reads what Sam reads and, when its user says so, logs an issue
or writes a promise of a supplier down. The server is the API itself: ObjectScript
classes in IRIS ([`AdventDesk.Mcp`](src/AdventDesk/Mcp)), no second process, no Node
or Python next to the stack, and the same account as every other route.

Claude Code, with the stack on this machine (`c2FtOmNvb2tpZXMtYmVmb3JlLWNvZmZlZQ==`
is `sam:cookies-before-coffee`, the local demo account, in Base64):

```bash
claude mcp add --transport http advent-desk \
  http://localhost:52773/api/advent-desk/v1/mcp \
  --header "Authorization: Basic c2FtOmNvb2tpZXMtYmVmb3JlLWNvZmZlZQ=="
```

Then ask it "Who should Sam call first this morning, and what does it cost if he does
not?". Any other client that speaks MCP over HTTP takes the same two things, the
address and the header:

```json
{
  "mcpServers": {
    "advent-desk": {
      "type": "http",
      "url": "https://advent-desk.sandbox.banksia.global/api/advent-desk/v1/mcp",
      "headers": { "Authorization": "Basic c2FtOmNvb2tpZXMtYmVmb3JlLWNvZmZlZQ==" }
    }
  }
}
```

And by hand, without a client:

```bash
curl -u sam -H 'Content-Type: application/json' -H 'MCP-Protocol-Version: 2025-06-18' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"supplier_call_sheet","arguments":{"supplier":"North Pole"}}}' \
  http://localhost:52773/api/advent-desk/v1/mcp
```

**The tools.** Twenty of them, each the answer of one operation of this API, so an
assistant and a screen never show two different numbers:

| Tool | What it answers | Operation |
|---|---|---|
| `today` | the numbers of the morning and the to-do list with its prices | `GET /today` |
| `suppliers` | every supplier with its late rate | `GET /suppliers` |
| `supplier_call_sheet` | what to say on the phone: the trucks, what each is worth, the promises | `GET /suppliers/{id}/call-sheet` |
| `supplier_promises` | what a supplier promised and how it ended | `GET /suppliers/{id}/promises` |
| `inbound_shipments` | the trucks on the road with their chance of a late arrival | `GET /shipments/inbound` |
| `shipment_delay` | what one truck costs if it is late or does not come | `GET /shipments/{id}/delay` |
| `baskets`, `basket` | the gift baskets of the plan, and one of them part by part | `GET /baskets`, `GET /baskets/{id}` |
| `items`, `lots` | the parts, and the lots of one part with the lot to pack next | `GET /items`, `GET /lots` |
| `alerts` | the alerts of the desk | `GET /alerts` |
| `humidity_forecast` | the damp days ahead | `GET /humidity` |
| `issues` | the issues of SCO Issue Management with what to do about each | `GET /issues` |
| `similar_cases` | how an issue like this one ended before | `GET /issues/{id}/similar` |
| `portfolio` | the decisions worth their money within a budget | `GET /portfolio` |
| `night_shift` | what the night shift did and what waits for a yes | `GET /night` |
| `stores` | the stores and their late orders | `GET /stores` |
| `log_issue` | logs an issue in SCO Issue Management | `POST /issues` |
| `resolve_issue` | closes one, with a comment | `POST /issues/{id}/resolve` |
| `record_supplier_promise` | writes down the day a supplier promised for a truck | `POST /suppliers/{id}/promises` |

The first twelve are the very tools the model of [Ask the desk](#ask-the-desk) calls
(`AdventDesk.Ask.Tools`): one catalog, two ways in. A supplier, a basket or a part can
be named by its id or by its name or a part of it ("North Pole"), and a name the
desk does not know comes back as a result that lists the ones it has, so the assistant
can correct itself. Every result is both text and `structuredContent`, and its
`_meta` says which operations of the API were read, like `sources` of `POST /ask`.

**It writes only when asked.** The three tools that write are marked as such
(`readOnlyHint: false`), so a client can ask its user before it calls one, and their
descriptions tell the model to call them only when the user says so. They take the
road of the REST operations, with the same checks, and end in SCO: an issue an
assistant logs is on the Issues screen and in SCO Workbench a moment later.
`ADVENT_DESK_MCP_READONLY=1` takes them away altogether; the list then has seventeen
tools, all marked read-only.

**Both generations of the protocol.** The revision of the protocol of 2026-07-28
dropped the handshake and the session: every message carries the version and who
asks, and the server says what it can do in `server/discover`. The desk answers that
way, and it answers the clients of the revisions before it (2025-03-26 to
2025-11-25), which start with `initialize`. Either way the desk keeps nothing between
two messages, so any number of assistants can ask at once and a restart of IRIS
loses nothing. Checked against the official TypeScript clients of both generations
(`@modelcontextprotocol/sdk` 1.x and `@modelcontextprotocol/client` 2.x).

What keeps it in bounds:

- **The account of the API.** No message is answered without it (`401`), and an
  assistant can do nothing the account cannot do over REST.
- **No page of another site.** A request with an `Origin` header is answered only when
  the origin is the desk itself, its public address (`ADVENT_DESK_PUBLIC_URL`), this
  machine (`localhost`) or one named in `ADVENT_DESK_MCP_ORIGINS`. Otherwise `403`, as
  the specification asks, so a page open in a browser cannot talk to a desk on the
  local network.
- **No model on the server.** The tools return data and nothing else. The model is the
  one of the assistant, so `POST /mcp` needs no API key and costs nothing to run.
- **Every message is a POST with one answer.** No stream is kept open: `GET /mcp`
  answers `405`, and a message over a megabyte is refused.

The unit tests ([`AdventDesk.Test.Mcp`](src/AdventDesk/Test/Mcp.cls)) hold every
read tool against the body of its API operation on the real data, walk both
generations of the protocol message by message, and log and close an issue through
the tools. The contract has the endpoint with examples: `POST /mcp` in
[api/openapi.yaml](api/openapi.yaml).

### The morning report as PDF

The same morning on paper, for the huddle at the dock door or for a mail to the
boss: `GET /report.pdf` answers with a PDF file of two or three A4 pages.

```bash
curl -u sam -o advent-desk.pdf http://localhost:52773/api/advent-desk/v1/report.pdf
```

![The first page of the morning report: brief, coupons, to-do list, suppliers of the week](docs/img/morning-report.png)

On it, in this order: the morning brief, the coupons with where each number comes
from (SCO Business KPI or SQL), the to-do list with what every line is worth, the
suppliers of the week against the thresholds of the SCO KPI, every basket with what
the shelf covers, what is on the road and what is missing, the humidity forecast
against its threshold, and the open issues of SCO Issue Management with their
recommendations, the worst first.
The numbers are the ones the screens show: the report asks the same methods
([`AdventDesk.Report.Morning`](src/AdventDesk/Report/Morning.cls), `Model()`).

This is the community idea [DPI-I-282, PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282):
KPIs and charts put on PDF pages on the server. The SCO image has no package that
writes PDF (no reportlab, fpdf2 or matplotlib), and the report installs none: about
300 lines of Embedded Python write the file themselves, with the two standard
Helvetica fonts every PDF reader has, text, rectangles and lines. The file is made
on every request, in about a fifth of a second.

### Alerts in real time

A screen that is open hears what happens on the desk without being reloaded: an
issue was opened or closed, lots were written off, deliveries arrived late, a
supplier kept or broke a promise ([Following a call through](#following-a-call-through)),
the desk raised an alert ([Alerts when the desk is closed](#alerts-when-the-desk-is-closed)).
The events come over a WebSocket, a moment after they happen:

```json
{"id":43,"at":"2026-12-11T08:15:04Z","type":"issue.closed",
 "title":"Closed: Chocolate Covered Pretzels (8 oz): lot expired Nov 21, 230 units still on the shelf",
 "target":"issues","params":{"issue":"DEC1A69D-F27B-11F1-9342-42236D89D395"}}
```

`target` and `params` say which screen the event belongs to and what to select
there, as for a to-do of the Today screen.

Most of what happens does not pass through Advent Desk: SCO raises and closes issues
by itself, every minute and from its own task, and the daily feed writes the
deliveries of a new day at night. So the desk looks
([`AdventDesk.Events.Watch`](src/AdventDesk/Events/Watch.cls)): it compares the
issues of `SC_Data.Issue` and the delivered supply shipments with what it saw a few
seconds before and writes the difference into its log, the table
`AdventDesk_Data.DeskEvent`. An issue Sam closes in SCO Workbench is an event like
one he closes in Advent Desk. Late deliveries are told once per supplier and day
("North Pole Confections: 3 deliveries arrived late on Dec 12, up to 4 days late"),
not once per truck. A write-off is told by the button itself.

The log is read in two ways:

- `GET /events?after=<id>` answers with the events after the one a screen has seen.
  ```bash
  curl -u sam "http://localhost:52773/api/advent-desk/v1/events?after=0"
  ```
- The WebSocket `/advent-desk/AdventDesk.Events.Socket.cls?after=<id>`
  ([`AdventDesk.Events.Socket`](src/AdventDesk/Events/Socket.cls), a
  `%CSP.WebSocket`) sends the same events as they are written. A browser cannot
  send the `Authorization` header with a WebSocket, so it first asks for the page
  `/advent-desk/AdventDesk.Events.Session.cls` with that header; IRIS starts a
  session and the socket is opened with its cookie.

A signed-in browser holds one of the places the Community Edition of IRIS has for
them, and there are seven, the Management Portal included. So the desk is careful
with them: a session lives 15 seconds, long enough to open the socket; at most four
sockets are open at a time, and the server closes each after five minutes; the
sign-in that would be one too many is answered `503`, and that screen asks
`GET /events` every few seconds instead, which holds no place. The REST API is not
affected when every place is taken. The web application `/advent-desk` runs these
two classes and no other (`PermittedClasses`), and so does the proxy of the online
demo.

## Bonus table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | Humidity history of the warehouse, a damp week for the storm scenario, lots for the next-lot rule and a casebook of past cases: [own-dataset/](own-dataset/README.md). The application reads it: the Humidity screen (`#/humidity`, `GET /humidity/history`) is drawn from the humidity readings, the storm scenario of `GET /humidity` from the damp week, the unit tests check the next-lot rule against the lots, and `GET /issues/{id}/similar` searches the casebook. See [The own dataset](#the-own-dataset) | + |
| Business Intelligence Visualization | Tableau workbook [tableau/advent-desk.twb](tableau/advent-desk.twb), connected live to the SCO data over JDBC through the views of `AdventDesk_BI`. On the dashboard "Whom to call" Sam picks a supplier, sees its deliveries week by week and its late shipments one by one, and decides whom to call. See [Dashboard in Tableau](#dashboard-in-tableau) | + |
| Embedded Python | The morning report is laid out and written as a PDF file in Embedded Python: [`AdventDesk.Report.Morning`](src/AdventDesk/Report/Morning.cls). The late-delivery model is fitted in Embedded Python and turned into PMML there: [`AdventDesk.ML.LateDelivery`](src/AdventDesk/ML/LateDelivery.cls). The morning brief asks a Claude model for its sentences from Embedded Python: [`AdventDesk.Summary.Llm`](src/AdventDesk/Summary/Llm.cls), see [The morning brief](#the-morning-brief). The weather service of the production reads the forecast from Embedded Python: [`AdventDesk.Weather.OpenMeteo`](src/AdventDesk/Weather/OpenMeteo.cls) | + |
| Docker Container Usage | `docker compose up -d`, see [Quick start](#quick-start) | + |
| IPM Package Deployment | [module.xml](module.xml): `zpm "load <folder>"` installs the SCO components and the REST API, see [Install with IPM](#install-with-ipm). `scripts/ipm-check.sh` repeats the installation on a plain SCO image | + |
| Online Demo | https://advent-desk.sandbox.banksia.global, sign in as `sam` with the password `cookies-before-coffee`, see [Online demo](#online-demo) | + |
| Implement an InterSystems Community Idea | [DP-I-110, Real-Time IntegratedML Utility](https://ideas.intersystems.com/ideas/DP-I-110): package [`AdventDesk.RealTimeML`](src/AdventDesk/RealTimeML), see [Real-time IntegratedML utility](#real-time-integratedml-utility). And [DPI-I-282, PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282): [`AdventDesk.Report.Morning`](src/AdventDesk/Report/Morning.cls), see [The morning report as PDF](#the-morning-report-as-pdf). And [DPI-I-767, Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767): [`AdventDesk.API.Docs`](src/AdventDesk/API/Docs.cls), see [The API documents itself](#the-api-documents-itself) | + |
| Find a Bug in Supply Chain Orchestrator | Filed in [sco-bug-reports](https://github.com/intersystems-community/sco-bug-reports): [#42](https://github.com/intersystems-community/sco-bug-reports/issues/42) `GET /backend-version` answers 500 for every SCO role, [#43](https://github.com/intersystems-community/sco-bug-reports/issues/43) `GROUP BY status` on `SC_Data.SalesShipment` fails to compile with `<FRAMESTACK>`, [#44](https://github.com/intersystems-community/sco-bug-reports/issues/44) `GET /kpi/listings/{name}` answers 500 for a business user. All seven problems we met, with steps to reproduce: [docs/sco-bug-reports/](docs/sco-bug-reports/README.md) | + |
| Complete the Survey |  |  |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video |  |  |

A row with no + is a bonus that is not claimed yet.

## Online demo

https://advent-desk.sandbox.banksia.global, sign in as `sam` with the password
`cookies-before-coffee`. The account can do what Sam does: read every screen and
write expired lots off.

The online demo is this same stack on one server in AWS, behind an `https://` address.
Every commit of `main` that passes the tests is shipped to it by GitHub Actions, and
the daily feed keeps its calendar on the real date. Of everything IRIS serves, the
demo lets through Advent Desk, its API and the SCO Business KPIs (read only). How it
is built and how to set it up in another AWS account:
[deploy/aws/README.md](deploy/aws/README.md).

## Development

Backend. Edit classes under `src/`, then load them into the running instance:

```bash
docker compose exec sco /opt/advent-desk/scripts/iris-init.sh
```

The script recompiles the `AdventDesk` package and reruns the installer. It is
idempotent. The install log is `/durable/advent-desk/install.log` in the container:

```bash
docker compose exec sco tail -n 40 /durable/advent-desk/install.log
```

Tests. The unit tests cover the date helpers, the next-lot rule, the write-off, the
late-delivery model, the real-time IntegratedML utility, the own dataset, the cubes and Business KPIs
(against the SQL numbers of the API), the issues, the similar past cases, the baskets at risk, the price of a decision and of a late truck, the promises of a supplier (kept, broken, and their issue in SCO), the alerts (the rules, one alert per cause, the read mark, the settings, the delivery with the sending replaced, so no test touches the network), a question in plain words (the tools, the rules, the conversation with the model with its replies scripted, the limits), the desk for AI assistants (both generations of the Model Context Protocol, every tool against the API, the tools that write), the morning report, the events of the desk, the look ahead, the played storm week and the daily feed. The
smoke test calls every implemented endpoint and opens the WebSocket of the events. On December 11 it compares the answers
with the contest dataset, on a later date it checks their shape. It changes nothing
unless it is run with `SMOKE_WRITE=1`, which logs and closes an issue, writes a
promise of a supplier down, moves the humidity threshold and back, writes one expired lot off for real, lowers the
threshold of the late-chance alerts and back, marks every alert as read, looks for the
event of each, and logs and closes one more issue through the tools of `POST /mcp` (GitHub Actions does that on its throwaway stack). With
`MAILPIT_URL=http://localhost:8025` it also sends a test e-mail and looks for it in the
Mailpit mailbox ([Alerts when the desk is closed](#alerts-when-the-desk-is-closed)):

```bash
docker compose exec -T sco /opt/advent-desk/scripts/run-tests.sh
```

```bash
scripts/smoke-test.sh
```

GitHub Actions runs both on every push, once on December 11 and once three days
later, after the feed has written three days (`.github/workflows/tests.yml`).
A push that changes nothing but documentation (`*.md`, `docs/`) and the files of
the deploy (`deploy/aws/`, `.github/workflows/deploy.yml`) does not start the stack
again when the commit before it has passed: the job `what changed` says so, and
the two backend jobs report at once with their steps skipped. A new branch, a
rewritten branch and a run started by hand always get the whole of it.

To write the missing days by hand, in an IRIS terminal:

```
do ##class(AdventDesk.Feed.Daily).Run()
```

An IRIS terminal in the SCO namespace:

```bash
docker compose exec sco iris session IRIS -U SC
```

Frontend. React, Vite and TypeScript in `frontend/`. The web application
`/advent-desk` serves the built files from `frontend/dist`. `docker compose up` builds
them in the one-shot `frontend` service (Node 22, packages in a volume of their own),
so running Advent Desk needs no Node on the host; `docker compose logs frontend`
shows the build. Node is needed only to develop.

An update does not take the pages away. The build is made aside and moved into
`frontend/dist` file by file, the pages last, and the files of the previous build
stay until the next one (`scripts/build-frontend.sh`). The web application tells
browsers to ask for every file again (`Cache-Control: no-cache`; a file that has not
changed is a `304`), so a new build is seen at once and a `404` is never remembered.
IRIS would otherwise let browsers keep both for an hour.

```bash
cd frontend
npm install
npm run dev:mock   # no backend needed: every answer is the example from api/openapi.yaml
npm run dev        # against the running stack: Vite proxies /api to localhost:52773 as sam
npm run build      # type-check and build into frontend/dist, then open
                   # http://localhost:52773/ (or: docker compose up frontend)
```

- `src/api/schema.d.ts` is generated from the contract. After a change to
  `api/openapi.yaml` run `npm run gen:types` and commit the result (CI checks it).
- An endpoint that answers `501` is shown with its example from the contract and a
  `sample` mark, so a screen can be built before its endpoint.
- IRIS serves files as they are and has no fallback to `index.html`, so the app uses
  hash routing (`/advent-desk/index.html#/suppliers`) and a relative base path. The
  Web Gateway redirects `/` and `/advent-desk/` to `index.html`
  ([webgateway/CSP.conf](webgateway/CSP.conf)).
- Static files are served without a login. The API answers `401` without a
  `WWW-Authenticate` challenge, so the browser never asks for a password: the app
  shows its own sign-in form, keeps the account for the browser tab and sends it as
  HTTP Basic with every call. `npm run dev` signs in with `ADVENT_DESK_USER` and
  `ADVENT_DESK_PASSWORD` from `frontend/.env.local`, or the defaults of
  `docker-compose.yml`.
- Fonts (Fraunces, IBM Plex) are bundled, the page loads nothing from the internet.
- End-to-end tests are Playwright, in `frontend/e2e`. Most run against
  `npm run dev:mock`; the ones named `live-*` run the dev server against the API and
  play the server themselves in the browser (the events socket, the PDF). Neither
  needs the stack. They use the installed Google Chrome:

  ```bash
  cd frontend
  npm run test:e2e
  ```

SCO Workbench (cubes, KPIs, dashboards, issues without code) is not part of the
compose file. `scripts/workbench.sh` starts it next to the stack, see
[Dashboard in SCO Workbench](#dashboard-in-sco-workbench). The same goes for Apache
Superset and `scripts/superset.sh`, see
[Dashboard in Apache Superset](#dashboard-in-apache-superset). Tableau Desktop is
installed on its own, see [Dashboard in Tableau](#dashboard-in-tableau).

## License

[MIT](LICENSE)
