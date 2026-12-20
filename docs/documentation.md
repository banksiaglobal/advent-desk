# Advent Desk documentation

More about [Advent Desk](../README.md) than its README holds: the screens, the API,
what happens inside SCO and where each number comes from. To install and run it, see
[How to Run](../README.md#how-to-run). The local addresses below are those
of that installation, and `sam` is its account (password `cookies-before-coffee`).

## Contents

- [Five minutes for a reviewer](#five-minutes-for-a-reviewer)
- [Starting and stopping](#starting-and-stopping)
- [Accounts](#accounts)
  - [The account on the sign-in screen](#the-account-on-the-sign-in-screen)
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
- [Online demo](#online-demo)
- [Development](#development)

## Five minutes for a reviewer

Open the [online demo](https://advent-desk.sandbox.banksia.global) as `sam` (password
`cookies-before-coffee`); on a local stack the same screens are at
http://localhost:52773/advent-desk/index.html. The five decisions of Sam's morning,
each with its screen and the section that explains it:

![The tour, decision 2 of 6: whom to call, and which SCO Business KPI is behind the answer](img/tour-step.png)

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

## Starting and stopping

The steps to install and run are in the README: [How to Run](../README.md#how-to-run).

- **`sco` does not become healthy.** The install log says why:

  ```bash
  docker compose exec sco tail -n 40 /durable/advent-desk/install.log
  ```

- **The screens are empty.** The download of the contest dataset failed on the first
  start: see [The dataset](#the-dataset).
- **Port 52773 or 1972 is taken.** Copy [.env.example](../.env.example) to `.env` and set
  `WEB_PORT` or `SCO_SUPERSERVER_PORT`.
- **To stop:** `docker compose down`. The data stays in the `sco-durable` volume.
  `docker compose down -v` also wipes the data, and the next start installs from
  scratch.

## Accounts

- **Application account.** The installer creates the user from `ADVENT_DESK_USER` and
  `ADVENT_DESK_PASSWORD` with the SCO role `SC_SC_Business_User`. The local demo
  defaults are in [.env.example](../.env.example). Copy it to `.env` and set your own
  password for anything reachable from the internet.
- **SCO administrator.** `SuperUser` with the default password of the SCO image. SCO
  asks to change it on the first login to the Management Portal, and no REST API
  accepts this account before that.

![The sign-in screen of the web interface](img/signin-screen.png)

### The account on the sign-in screen

A first visitor should not have to look the password up here. So the sign-in screen
asks the server, before anybody has signed in, whether its account is a public one:

```bash
curl http://localhost:52773/api/advent-desk/public/v1/welcome
```

```json
{"app":"advent-desk","demo":{"user":"sam","password":"cookies-before-coffee"}}
```

and the screen can offer to sign in as Sam with one press. When the server shows no
account the answer is `{"app":"advent-desk","demo":null}`, and the screen asks for a
name and a password. The server decides, by `ADVENT_DESK_SHOW_ACCOUNT` in `.env`:

| `ADVENT_DESK_SHOW_ACCOUNT` | The account is shown |
|---|---|
| empty (the default) | only while `ADVENT_DESK_USER` and `ADVENT_DESK_PASSWORD` are the defaults of [.env.example](../.env.example), which everybody can read anyway |
| `1` | always: a public demo whose password was changed and is still meant for everybody |
| `0` | never |

## Install with IPM

Advent Desk is also an [IPM](https://github.com/intersystems/ipm) package
([module.xml](../module.xml)): its SCO components and the REST API, for an SCO instance
that is already running, without Docker Compose.

**1. IPM.** The SCO image has no IPM in it. Install it in the `%SYS` namespace and map
it to the others (in `SC` itself the IPM installer fails on this image, see
[docs/sco-notes.md](sco-notes.md)):

```bash
docker exec -it <sco container> iris session IRIS -U %SYS
```

```objectscript
s r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" d r.Get("/packages/zpm/latest/installer"),$system.OBJ.LoadStream(r.HttpResponse.Data,"c")
zpm "enable -map -globally"
```

**2. Advent Desk.** In the `SC` namespace, from the registry of the Developer
Community, where the package is
[advent-desk](https://openexchange.intersystems.com/package/advent-desk):

```objectscript
zn "SC"
zpm "repo -reset-defaults"
zpm "install advent-desk"
```

`zpm "repo -reset-defaults"` tells IPM where the registry is
(`https://pm.community.intersystems.com`). A fresh IPM on the SCO image has no
repository in the `SC` namespace, and without that line the installation stops with
`ERROR! No repositories are configured and enabled in this namespace.`

For development the same package loads from a copy of this repository on the server,
with no registry (for a container:
`docker cp advent-desk <sco container>:/tmp/advent-desk`):

```objectscript
zn "SC"
zpm "load /tmp/advent-desk"
```

**3. Check that it worked.**

- `zpm "list"` shows `advent-desk 0.1.2` next to `isc-supply-chain 1.7.3`.
- The installation ends with the KPI values of the contest dataset and
  `Activate SUCCESS`:

- `do ##class(AdventDesk.Test.Runner).Run()` runs the unit tests against the installed
  package and ends with `ADVENT_DESK_TESTS=OK`.
- With a Web Gateway in front of SCO:
  `curl -u <user> http://localhost:52773/api/advent-desk/v1/meta`.

## How it is put together

```
docker-compose.yml     SCO Community Edition + InterSystems Web Gateway
scripts/               iris-init.sh (dataset, classes, installer), the tests, the BI dashboards
src/AdventDesk/        ObjectScript classes, loaded into the SC namespace
  Setup/               installer, dataset loaders, the items added to the SCO production
  Core/                dates, lots and the next-lot rule, baskets at risk, promises, routes
  Analytics/, BI/      six cubes, the SCO Business KPIs, SQL views for BI tools
  Issues/, Scenario/   SCO Issue Management with similar past cases, "what if it is late?"
  Orders/, Supplier/   "order now", "the supplier answers himself"
  Night/, Alerts/      the night shift, the rules of the alerts, e-mail and Telegram
  Weather/, Maps/      the humidity forecast (Open-Meteo, Embedded Python), roads from Google Maps
  ML/, RealTimeML/     the late-delivery model (IntegratedML) and the real-time scoring
  Summary/, Ask/       the morning brief and the questions in plain words
  Report/, Portfolio/  the morning report as PDF, the portfolio of decisions
  Feed/, Tasks/        the daily feed that writes the days after the dataset ends
  Data/                the journals of the desk: write-offs, promises, orders, alerts, events
  API/                 REST routes of /api/advent-desk/v1, one class per screen
  Test/                %UnitTest classes and their runner
own-dataset/           our own data: humidity history, a damp week, lots, past cases
frontend/              web interface: React + Vite + TypeScript
api/openapi.yaml       API contract shared with the frontend
deploy/aws/            the online demo: CloudFormation template, proxy, deploy script
module.xml             IPM package definition, see Install with IPM
```

Everything runs inside the mandatory contest image
`intersystems/supplychainorchestrator-community:2026.1-1.7.3`. Advent Desk uses the SCO
data model (`SC_Data`), analytics cubes, Business KPIs and Issue Management, and adds
its own REST API and web interface on top.

![The SCO production with the Advent Desk services, processes and operations](img/sco-production.png)

### The dataset

The contest dataset is not stored in this repository. `scripts/fetch-dataset.sh`
downloads it from
[sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup)
at a pinned commit and verifies checksums. On the first start the SCO container runs
the script by itself and loads the files into `SC_Data`. The mapping of files to
tables is in [docs/sco-notes.md](sco-notes.md).

The installer loads the data once. It never deletes or reloads data that is already there.

If the download fails on the first start (the server did not reach
raw.githubusercontent.com at that moment), the stack still comes up, with no data
and empty screens. Run the installation again, it is safe to repeat:

```bash
docker compose exec sco /opt/advent-desk/scripts/iris-init.sh
```

### The own dataset

The contest dataset has no weather, and contest task 3 is about humidity. Advent Desk
therefore brings data of its own, in [own-dataset/](../own-dataset/README.md):

- `humidity-history.csv`: 1,584 hourly readings of the air humidity at the warehouse
  from October 1 to December 5, 2026, taken from the historical weather data of
  [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). The installer adds an object
  `HumidityReading` to the SCO data model through SCO's data model API and loads
  the readings into it. SCO then serves them itself:

  ```bash
  curl -u sam http://localhost:52773/api/SC/scdata/v1/humidityreadings
  ```

  The Humidity screen is drawn from these readings. Open it from **Menu**, or at
  `http://localhost:52773/advent-desk/index.html#/humidity`. Its endpoint gathers the
  hours into days and counts the damp ones:

  ```bash
  curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity/history"
  ```

  ![The Humidity screen: the week ahead with its damp days, then the history: 17 damp days of 66, day by day, and the count at other thresholds](img/humidity-screen.png)

- `storm-forecast.csv`: the last seven days of that history (November 29 to
  December 5) gathered into days: three ordinary days, then four damp ones, up to
  93%. It is the storm scenario of [the humidity forecast](#the-humidity-forecast):
  the same week laid over the days from the application date on, so the humidity
  alert can be shown when the real forecast is dry.

- `lots.csv`: 48 lots with expiration dates around every edge of the next-lot rule
  (expired yesterday, expires today, 20, 21 and 22 days left and so on). They are
  extra stock and change every number, so they are loaded on request only, see
  [own-dataset/README.md](../own-dataset/README.md). The unit tests check the rule
  against them.

- `past-cases.csv`: the casebook, 25 cases of earlier seasons with what went wrong
  and what was done about it. They are written for this project, nobody's real
  records. The installer gives every case a vector and
  [similar past cases](#similar-past-cases) are found among them.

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

### The issues

The Issues screen shows SCO Issue Management, and nothing else: every issue on it
is a row of `SC_Data.Issue`, and SCO Workbench and SCO's own API show the same ones.

![The BPL process "Advent Desk issue analysis" that writes the recommendation of an issue](img/sco-bpl-issue-analysis.png)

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
  time). SCO itself keeps no rule of one issue per KPI and record: when its
  own task and the installer look at a KPI in the same moment, a record gets two.
  The desk deletes the second one the next time it has SCO look
  (`AdventDesk.Issues.Sco.RemoveDuplicates`).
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

![The same issues in the SCO table `SC_Data.Issue`, each with the recommendation the BPL process wrote](img/sco-issues.png)

### Similar past cases

An issue rarely happens for the first time. `GET /issues/{id}/similar` answers with
the past cases that look most like the issue and with what was done about each:

![An issue with "Seen this before?" open: two past cases and what worked](img/issues-seen-before.png)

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

- the casebook of the own dataset, [own-dataset/past-cases.csv](../own-dataset/README.md),
  loaded by the installer (`source: casebook`);
- every SCO issue a person closed with a comment: the title is what went wrong, the
  comment is what was done (`source: issue`). The table is brought up to date with
  `SC_Data.Issue` on every question, so an issue closed in SCO Workbench counts as
  well. An issue SCO closed by itself has no comment and is no case. Neither is an
  issue the desk closed itself (the night shift when the truck arrived, a scenario
  analysis that is over, promises that are settled): its note says how the matter
  ended, not what a person did, and SCO has `Advent Desk` as its `resolutionUser`.

The vectors are not made by a language model: a text is cut into word stems that are
hashed into 256 places ([`AdventDesk.Issues.Similar`](../src/AdventDesk/Issues/Similar.cls)),
so "similar" means "shares words". A case below 30% is not shown, and an answer has
three cases at most.

![IRIS Vector Search at work: `VECTOR_COSINE` over the casebook, the nearest cases to one of them](img/sco-vector-search.png)

### Baskets at risk

The three problems of the contest meet in one question: can the warehouse build
the gift baskets the stores will ask for before Christmas Eve?

![Baskets at risk on December 14: two baskets are short of Dark Chocolate Santas even with every truck](img/baskets-screen.png)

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

![The card of a basket that is short, with the order the desk proposes](img/basket-order-now.png)

![After "Order now": the purchase order ADV-PO-1001 is in SCO, and can be taken back](img/order-placed.png)

![The purchase orders the desk placed, on the Baskets screen](img/desk-orders.png)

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

What happens with one press:

1. **A purchase order in SCO.** One `SC_Data.PurchaseOrder` per supplier with a
   line per part, status `Open`, `dataSource` `advent-desk`, ids `ADV-PO-1001`,
   `ADV-PO-1002`, ... It is written by SCO's own Data API
   (`SC.Core.API.Data.PurchaseOrderApiImpl.CreatePurchaseOrder`), called by an
   operation of the SCO production: the business user of the desk may read purchase
   orders and not write them, the production may
   ([docs/sco-notes.md](sco-notes.md#purchase-orders-through-the-sco-data-api)).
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

**Taking it back.** `POST /orders/{id}/cancel` gives the order and its lines the
status `Cancelled` in SCO (`UpdatePurchaseOrder` and `UpdatePurchaseOrderLine` of
the Data API) while SCO has the order as `Open`. The journal keeps who took it back
and when, the issue about the basket is opened again and analysed afresh, and the
basket can be ordered for again. Once the order has shipped the answer is `409`
with the truck and the day it is due.

![The same purchase order in the SCO tables `SC_Data.PurchaseOrder` and `SC_Data.PurchaseOrderLine`](img/sco-purchase-order.png)

### The price of a decision

The to-do list of the Today screen says what to do. `impact` on every line of it
says what the line is worth: the gift baskets of the plan to Christmas Eve that
depend on doing it, and their revenue.

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/today
curl -u sam http://localhost:52773/api/advent-desk/v1/shipments/1a2c5e98-262c-4ae9-b0a0-178b0b37234e/delay
```

Nothing is estimated. The figure is the board of [Baskets at risk](#baskets-at-risk)
counted twice: the baskets a supply builds, less the baskets it builds without (or
with) the units the line is about, each basket at its average price in the store
orders (`SC_Data.SalesOrderLine`). One method counts every line
([`AdventDesk.Core.Impact`](../src/AdventDesk/Core/Impact.cls)).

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

![What to pay for tonight: two rush orders, what they cost and what they save, and what every budget saves](img/portfolio-screen.png)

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

**The choice.** With 12 actions or fewer every set is counted in every scenario,
and the set that saves the most under a budget is the best there is
(`method.name: exact`). With more, sets are built by taking again and again the
action that saves the most for its cost and then exchanging one for another while
that helps; the answer then says `greedy` and that nothing proves it best. Without
`?budget=` the desk answers with the set that leaves the most after its own cost.

### Following a call through

The to-do list says "Call North Pole Confections". The desk also holds the sheet for
that call, writes down what the supplier promised, and looks the next day whether
the truck came.

![The call sheet of North Pole Confections: the trucks to ask about, the dearest first, and the promises kept and broken](img/call-sheet.png)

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
([`AdventDesk.Data.Promise`](../src/AdventDesk/Data/Promise.cls)) and written into SCO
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

### What if it is late, asked of SCO

`GET /shipments/{id}/delay` counts what a late truck costs, and the desk counts it
itself. SCO has a module for exactly this kind of question, Scenario Analysis: it
copies the data into a snapshot, changes the copy, and measures the difference. The
desk asks it the same question, and says with every figure who counted it.

![A truck of Cocoa Ridge Chocolatiers, counted by SCO Scenario Analysis: nothing is lost up to three days late, 44 baskets and $2,505 at seven days or if it does not arrive](img/what-if-late.png)

```bash
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/shipments/feed-20261212-ss-027/scenario
curl -u sam http://localhost:52773/api/advent-desk/v1/shipments/feed-20261212-ss-027/delay
curl -u sam http://localhost:52773/api/advent-desk/v1/tasks
curl -u sam -X POST -H 'Content-Type: application/json' \
  -d '{"outcome":"new-date","date":"2026-12-19","note":"Leaves the depot tomorrow."}' \
  http://localhost:52773/api/advent-desk/v1/tasks/299/complete
```

**The template.** The installer puts the template `ShipmentDelay` into the module
([`AdventDesk.Scenario.Template`](../src/AdventDesk/Scenario/Template.cls);
`GET /api/SC/scsam/v1/templates/ShipmentDelay` shows it). It is made of the parts SCO
defines for a template, and each part runs inside SCO:

| Part | In the template | What it does |
|---|---|---|
| Transformation | `ShipmentArrivesLate`, with a preprocessor | One snapshot per delay asked for (1, 2, 3 days and the first delay past the horizon): the estimated arrival of the shipment moves, in the snapshot only |
| Transformation | `ShipmentDoesNotArrive` | One more snapshot: the shipment and its lines are deleted from it |
| Validation | `CheckShipmentOnTheRoad`, `CheckShipmentHasCommittedDate` | No scenario for a truck that has arrived; no delay in days without a day to count from |
| Impact | `DaysLate`, `RevenueLost`, `AtStake` (ObjectScript) | Read the snapshot through `snapshot.Query()` and count |
| Impact | `BasketsLost` (BPL process `Advent Desk baskets lost`) | The same count as a process of the production, visible in Visual Trace |
| Recommendation | rule class [`AdventDesk.Scenario.Comparator`](../src/AdventDesk/Scenario/Comparator.cls) | Compares the options two by two: the shortest delay that loses baskets wins, because that is the case to prepare for |
| Call action | BPL process `Advent Desk truck call` | A Workflow task for the role "Warehouse manager" |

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

![Visual trace of a scenario analysis: SCO asks "Advent Desk baskets lost" about each of the five delays](img/sco-visual-trace.png)

### The trucks on a map

`GET /shipments/map` gives a screen what it needs to draw the trucks on the road: the
warehouse, the place each truck left from, the way between them, and where the
truck would be at this minute. The screen **Trucks on the road** (`#/map`) draws it.
The way is an arc, or [the road from Google Maps](#roads-from-google-maps)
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

#### Where the trucks will be tomorrow

`at` also takes a moment with its date, up to the last second of the horizon, and a
moment ahead of now gives a forecast:

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?at=2026-12-15T12:00:00Z"
curl -u sam "http://localhost:52773/api/advent-desk/v1/shipments/map?at=2026-12-17"
```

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

#### Humidity over the map

`GET /humidity/grid` is a second layer for the same map: the humidity forecast around
the ways of the trucks, as a GeoJSON feature collection of points with
`properties.humidityPct` as the weight for a heatmap. It takes the `at` of
`GET /shipments/map`, read by the same code, so one slider moves the trucks and the
weather together.

![The same map with the Humidity layer on: the forecast around the ways of the trucks](img/truck-map-humidity.png)

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity/grid?at=15:30"
curl -u sam "http://localhost:52773/api/advent-desk/v1/humidity/grid?at=2026-12-17T12:00:00Z"
```

### Alerts when the desk is closed

Sam should hear of a problem before it costs something, and also when no screen is
open. The desk has rules that look at what it knows already, and what they find is
an alert: kept on the desk until it is read, and sent by e-mail and Telegram when
those are switched on.

**Live alerts:** the online demo writes its alerts to the public Telegram channel
[@advent_desk_alerts](https://t.me/advent_desk_alerts), and sends them by e-mail to
[a mailbox of its own](#the-mailbox-of-the-online-demo).

<img src="img/telegram-alert.png" alt="The Telegram channel of the demo on a phone: the alerts of one night, and the pinned message about the desk" width="720">

| Alert | Raised when | Threshold |
| --- | --- | --- |
| `shipment.likelyLate` | [the late-delivery model](#the-late-delivery-model) gives a truck on the road this chance of arriving late, or more | `lateChancePct`, 50 |
| `lot.tooClose` | a lot came within the ship window and can no longer reach a store | `shipWindowDays`, 21 |
| `humidity.high` | [the forecast](#the-humidity-forecast) has days above the humidity threshold; days in a row are one alert | `humidityPct`, 80 |
| `promise.broken` | a supplier broke what it promised on the phone ([Following a call through](#following-a-call-through)) | |
| `request.unanswered` | the desk asked a supplier about a truck itself and that settled nothing: no answer, "I don't know", "not coming" or a day past the horizon ([The supplier answers himself](#the-supplier-answers-himself)) | |

![The Alerts screen: the alerts of the night, when they are raised and where they go](img/alerts-screen.png)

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

#### E-mail

Both channels are off until their environment variables are set (names and
defaults: [.env.example](../.env.example)). For e-mail that is an SMTP server and a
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
rules go out as one message.

A message lists the first eight alerts and counts the rest. For a real mail server
set its host and port, `ADVENT_DESK_SMTP_USER` and `ADVENT_DESK_SMTP_PASSWORD` when
it asks for an account, and `ADVENT_DESK_SMTP_SECURITY` (`starttls` or `tls`) unless
the port says it: 587 and 465 do. `ADVENT_DESK_PUBLIC_URL` is where the links lead,
this stack when empty.

#### The mailbox of the online demo

The online demo sends its alerts by e-mail too, to a mailbox of its own: the same
Mailpit, started next to the stack by the deploy. It takes every message and
delivers none, so nothing leaves the server, and the recipient,
`sam@crunchco.example`, is an address that does not exist. The mailbox is at
https://advent-desk.sandbox.banksia.global/mailbox/. The browser asks for an
account there: it is the account of the demo, `sam` with the password
`cookies-before-coffee`.

![The mailbox of the demo: a test message and three runs of the rules, one message each](img/alerts-mailbox.png)

A run of the rules is one message, with the most severe alert in its subject. To
see one arrive, sign in to the demo, open Alerts and press "Send a test" on the
e-mail card: the test message is in the mailbox a moment later. A channel sends six
test messages in an hour, so the seventh has to wait.

![A message open: the four alerts of one night, each with the link to its screen on the desk](img/alerts-mailbox-message.png)

A message is plain text: what happened, what it costs in baskets and revenue when
the desk has a figure, and the link that opens the desk at the right screen. The
alerts on the pictures are those of December 17 and 18, the same ones the Telegram
channel of the demo has.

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

`GET /alerts/settings` says for each channel whether it is `on`, `off` (configured
and switched off with `PUT /alerts/settings`) or `not configured`, with the
variables that are missing. A message that cannot be sent fails nothing: the nightly
feed goes on, the reason is written into `messages.log` of IRIS and into `lastError`
of the channel, without the token and the password, and the alert shows
`"delivery":{"email":"failed"}`. It stays on the desk and is not sent again.

The online demo has both channels, and both are locked
(`ADVENT_DESK_ALERTS_LOCKED=1`): the Telegram channel above and
[the mailbox of the demo](#the-mailbox-of-the-online-demo). `GET /alerts/settings`
answers `on` twice there.

### The supplier answers himself

The call sheet tells Sam whom to call. Most of those calls ask one thing, "is your
truck on time?", and the supplier could answer that without Sam. So the desk asks
for him, and gives Sam the call only when the answer settles nothing and baskets
wait for the truck.

![Questions to suppliers on the online demo, where a simulator answers for the suppliers: what was asked, what was answered and what the SCO scenario analysis says about it](img/requests-screen.png)

```text
question ──> supplier ──> answer in time ──> "on time" or a day by the horizon ──> a promise, no call
                │                        └─> "don't know", "not coming", a day past the horizon ─┐
                └─> no answer within the wait ──────────────────────────────────────────────────┤
                                                                                                 │
                              baskets wait for the truck ──> a task to call, an alert <──────────┤
                              no basket waits for it ──────> closed, no call needed <────────────┘
```

One question is one run of a BPL process in the SCO production,
[`AdventDesk.Supplier.Process`](../src/AdventDesk/Supplier/Process.cls) (item `Advent Desk
supplier answers`).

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

![Calls to make: the tasks SCO Workflow holds for the warehouse manager when an answer needs a person](img/tasks-screen.png)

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

#### The door

`/api/advent-desk/supplier/v1` is a web application of its own
([`AdventDesk.Supplier.PublicApi`](../src/AdventDesk/Supplier/PublicApi.cls)), the only
one of Advent Desk without a sign-in that takes anything in (the other one tells
the sign-in screen whether the account is public, and only reads:
[The account on the sign-in screen](#the-account-on-the-sign-in-screen)). What
stands between it and the rest:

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

#### Answers in the Telegram chat

With the Telegram channel on, the rounds of the production
([`AdventDesk.Supplier.RoundsService`](../src/AdventDesk/Supplier/RoundsService.cls)) ask
the bot for new messages every quarter of a minute (Bot API `getUpdates`) and take
the ones of the configured chat that start with the code of a question:
`A12C6B on time`, `A12C6B 2026-12-17`, `A12C6B not coming`, `A12C6B don't know`.
The bot confirms in the chat. A bot gives its updates to one reader, so this does
not work for a bot that has a webhook or another program reading it.

#### The desk asks by itself

`ADVENT_DESK_SUPPLIER_REQUESTS=1` lets the rounds ask without Sam: every truck that
is past its committed date or likely late by the model, once a day, five trucks a
round, 200 questions a day at most. Off by default: a stack that was not told to
writes to nobody.

#### The simulator

There are no suppliers behind the contest dataset, so nobody would answer. With
`ADVENT_DESK_SUPPLIER_SIMULATOR=1` a component of the production answers in their
place ([`AdventDesk.Supplier.Simulator`](../src/AdventDesk/Supplier/Simulator.cls)).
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

![Night shift: what the desk did by itself, and what waits for a signature](img/night-shift.png)

```text
nightly task ──> the feed ──> the night shift ──> auto: done, and written into the journal
                                    │         └─> sign: prepared ──> approve ──> done
                                    │                            └─> reject ──> left alone, not proposed again
                                    └─> off: left alone
```

What it looks at ([`AdventDesk.Night.Shift`](../src/AdventDesk/Night/Shift.cls)):

| Kind | What the desk does | Default | Can it be taken back? |
| --- | --- | --- | --- |
| `truck.issue` | logs an issue in SCO Issue Management for a truck at risk (past its committed date, or likely late by the model) that baskets wait for and that has no open issue; the analysis process of the production writes the recommendation | `auto` | yes, while the issue is open: the desk closes it with a note of who withdrew it |
| `truck.ask` | asks the supplier of such a truck when it arrives ([The supplier answers himself](#the-supplier-answers-himself)) | `sign`; `auto` where the server is told to ask (`ADVENT_DESK_SUPPLIER_REQUESTS`) or the simulator answers | no: the question has left |
| `lot.writeoff` | proposes to write off the expired lots that are still on the shelves, one proposal for all of them | `sign`, never `auto` | no: the desk cannot put units back; the write-off log keeps what was taken |
| `store.letter` | drafts a letter to a store that has baskets on order which the warehouse cannot build in full even if every truck arrives; five a night at most, the stores with the most on order first | `sign`, never `auto` | only while it was never sent |

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/night
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/run
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/actions/4/approve
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/actions/4/cancel
curl -u sam -X POST http://localhost:52773/api/advent-desk/v1/night/actions/5/reject
```

#### The policy

`GET /night/policy` lists the kinds with their levels, `PUT /night/policy` changes
them ([`AdventDesk.Night.Policy`](../src/AdventDesk/Night/Policy.cls)):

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
([`AdventDesk.Night.Letter`](../src/AdventDesk/Night/Letter.cls)) with the figures of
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
  desk shows December 11. Started later, it shows the real date, up to Christmas
  Eve: the season of the dataset ends on December 24, 2026, and after it the desk
  stays on that day, also when `ADVENT_DESK_TODAY` names a later one.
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

To freeze the date, set `ADVENT_DESK_TODAY` in `.env` and restart:

```bash
docker compose up -d
```

`ADVENT_DESK_TODAY=2026-12-11` on a fresh volume shows the contest dataset as it
came. A later date makes the feed write the days up to it, which is how a demo of
"a week later" is recorded. Because the feed never deletes, a date earlier than the
last written day has no effect: to go back, start from a fresh volume
(`docker compose down -v`).

![The Task Manager of IRIS: the task "Advent Desk daily feed" next to the tasks of SCO](img/sco-tasks.png)

## The web interface

Sam's desk in the browser: http://localhost:52773/, signed in with the application
account (see [Accounts](#accounts)). Every number on it comes from the API, and every
number leads to the list it is made of. The screens are written for one person at
7:45 on a Monday: what needs doing, in what order, and where to do it.

![Today: the seven coupons, the to-do list before the 9 a.m. huddle, the revenue by basket and the game](img/today-screen.png)

| Screen | Address | What it answers |
|---|---|---|
| Today | [`#/`](http://localhost:52773/advent-desk/index.html#/) | What needs Sam before the trucks come in |
| Pick next lot | [`#/lots`](http://localhost:52773/advent-desk/index.html#/lots?item=PART003) | Which lot of an item to pack first (contest task 2) |
| Write-off list | [`#/writeoff`](http://localhost:52773/advent-desk/index.html#/writeoff) | Which expired lots are still on the shelves |
| Suppliers | [`#/suppliers`](http://localhost:52773/advent-desk/index.html#/suppliers) | Who delivers on time, and who to call (contest task 1) |
| Supplier card | [`#/suppliers/SUP-0001`](http://localhost:52773/advent-desk/index.html#/suppliers/SUP-0001) | One supplier week by week, its trucks on the road |
| Trucks on the road | [`#/map`](http://localhost:52773/advent-desk/index.html#/map) | Where every truck is now, and which ones the plan waits for |
| Store deliveries | [`#/stores`](http://localhost:52773/advent-desk/index.html#/stores) | Which stores got their boxes late |
| Humidity | [`#/humidity`](http://localhost:52773/advent-desk/index.html#/humidity) | Whether the loading dock gets damp this week |
| Baskets at risk | [`#/baskets`](http://localhost:52773/advent-desk/index.html#/baskets) | Which gift baskets cannot be built by Christmas Eve |
| Basket card | [`#/baskets/PROD003`](http://localhost:52773/advent-desk/index.html#/baskets/PROD003) | One basket part by part, and the trucks it waits for |
| Issues | [`#/issues`](http://localhost:52773/advent-desk/index.html#/issues) | The open issues of SCO, and what helped last time |
| Night shift | [`#/night`](http://localhost:52773/advent-desk/index.html#/night) | What the desk did by itself while it was closed, and what waits for a signature |
| Alerts | [`#/alerts`](http://localhost:52773/advent-desk/index.html#/alerts) | What was raised, when alerts are raised and where they go |
| Calls to make | [`#/tasks`](http://localhost:52773/advent-desk/index.html#/tasks) | The tasks SCO Workflow holds for the warehouse manager |
| Questions to suppliers | [`#/requests`](http://localhost:52773/advent-desk/index.html#/requests) | What the desk asked the suppliers and what came back |
| Call sheet | [`#/suppliers/SUP-0001/call`](http://localhost:52773/advent-desk/index.html#/suppliers/SUP-0001/call) | The trucks to ask a supplier about, and the promises it kept and broke |
| What to pay for tonight | [`#/portfolio`](http://localhost:52773/advent-desk/index.html#/portfolio) | Which trucks to bring in and which parts to rush-order under a budget |
| Contest checklist | [`#/contest`](http://localhost:52773/advent-desk/index.html#/contest) | The four contest tasks, each checked when the page opens |
| See how it works | [`#/tour`](http://localhost:52773/advent-desk/index.html#/tour) | The tour of six decisions, about 90 seconds |
| Advent calendar | [`#/advent`](http://localhost:52773/advent-desk/index.html#/advent) | A window for every day of December 1 to 24 |
| On the floor | [`#/pick`](http://localhost:52773/advent-desk/index.html#/pick) | The lot to take, on the storekeeper's phone at the shelf; opened by a QR, not from the menu |
| Shelf labels | [`#/labels`](http://localhost:52773/advent-desk/index.html#/labels) | QR labels to print, one per part; opened from Pick next lot |
| API contract | [`swagger.html`](http://localhost:52773/advent-desk/swagger.html) | `api/openapi.yaml` in Swagger UI, with "Try it out" |
| API documentation | [`docs/index.html`](http://localhost:52773/advent-desk/docs/index.html) | What the API itself says it answers, built from its routes: [The API documents itself](#the-api-documents-itself) |

![The Menu: every screen of the desk in five groups](img/menu-open.png)

### Today

The first screen after signing in. From the top:

- **See how it works**: the tour of six decisions, about 90 seconds on the real
  screens. On the very first visit the screen dims and only this button stays lit.
- **Coupons.** Seven numbers: baskets at risk, suppliers on time, lots expiring soon,
  expired lots on the shelves, the humidity peak, late store deliveries, open issues.
  The colour of a coupon is its status, its foot says where the number comes from
  (SCO KPI, SQL, the model, Open-Meteo), and a click opens the screen behind it.
- **Before the 9 a.m. huddle.** The to-do list, most urgent first. Every line opens
  its screen with the right item, supplier or basket already chosen.
- **Revenue by basket**.
- A small game at the bottom: Dasher the reindeer runs past a gingerbread village and
  jumps for sweets and gifts. The best score stays in the browser.
- **Download PDF** saves the morning report (see
  [The morning report as PDF](#the-morning-report-as-pdf)).

The **morning brief** opens with the bell in the header, above the alerts: three
sentences on the numbers of Today, written by a Claude model or by the template (see
[The morning brief](#the-morning-brief)). **Menu** in the top right corner leads to
every screen, and **Ask the desk** at the bottom left takes a question in plain words.

![The to-do list of Today, ordered by what is at stake, and the revenue by basket](img/today-coupons.png)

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
- **Trucks on the road** is the map: the warehouse, the six places the trucks leave
  from, and every truck where it would be now. Trucks past their date are red, the
  likely late ones yellow, the rest green, and each kind is a layer that can be
  switched off. **Watch first** beside the map lists the trucks, the late ones on top.
  A click on a truck opens its card: when it left, when it was planned and when it is
  expected, how many days it has to spare before Christmas Eve, what it carries, and
  what is lost if it is not here in time. The slider moves the map from now to
  December 24 in steps of six hours, and the **Humidity** layer puts the forecast of
  that moment over the ways of the trucks. The screen is in **Menu** under Suppliers
  and stores, and behind **Open the map** on the Suppliers screen (see
  [The trucks on a map](#the-trucks-on-a-map)).
- **Store deliveries** has the share of late deliveries per store.

![Pick next lot: the lot to pack, the lots that were skipped and why, and every lot of the item](img/lots-screen.png)

![The write-off list: every expired lot, ticked, with the units to write off](img/writeoff-screen.png)

![Suppliers: the on-time shares, who delivers and the trucks on the map](img/suppliers-screen.png)

![The card of North Pole Confections: the verdict, the weeks and the trucks on the road](img/supplier-card.png)

![Trucks on the road: the map, the layers and the card of a truck that is likely late](img/truck-map.png)

![Store deliveries: the late deliveries by store](img/stores-screen.png)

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

![Issues in two columns, the past cases of one issue open](img/issues-screen.png)

### The advent calendar

A house with 24 windows, one for every day of December 1 to 24. It tilts after the
pointer, and the windows open: a day that has passed shows its numbers, today glows,
and a day still to come can be peeked into. Santa in the corner of every screen
leads here. See [The calendar](#the-calendar).

![The advent house on December 18: the days that have passed with their numbers, the window of today open on the right](img/advent-calendar.png)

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

![The lot to take on a phone, and the QR labels of the shelves](img/pick-on-phone.png)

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

![Looking ahead from December 18 to December 22: the Preview note under the header, and every number is that of the Tuesday](img/look-ahead.png)

## API

The contract is [api/openapi.yaml](../api/openapi.yaml), with an example response for
every endpoint. The running stack shows it as a Swagger page next to the web
interface: http://localhost:52773/advent-desk/swagger.html, and
https://advent-desk.sandbox.banksia.global/advent-desk/swagger.html on the online demo.
Press Authorize, give the application account, and "Try it out" calls the server the
page came from. `POST /writeoff` there writes lots off for real.

![The contract in Swagger UI, with the operation of the next lot open](img/swagger-ui.png)

The API also describes itself, from its own routes: `GET /docs`, see
[The API documents itself](#the-api-documents-itself).

- Base URL: `http://localhost:52773/api/advent-desk/v1`
- Authentication: HTTP Basic with the application account. A request without it gets
  `401` and no sign-in window, so a browser shows an error at these addresses. On a
  local stack, with the demo account:
  `curl -u sam:cookies-before-coffee http://localhost:52773/api/advent-desk/v1/meta`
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
  ([The supplier answers himself](#the-supplier-answers-himself)), and
  `/api/advent-desk/public/v1/welcome` (GET), where the sign-in screen asks whether
  the account of the server is a public one
  ([The account on the sign-in screen](#the-account-on-the-sign-in-screen))
- Every operation of the contract has a route, so nothing answers `501` with
  `{"error":{"code":"not_implemented", ...}}` at the moment. The contract keeps that
  answer for an operation that is described before it is built: `GET /openapi.json`
  lists such operations under `notImplemented` (none today), and the web interface
  shows the example of the contract for a `GET` that answers `501`.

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

![The web applications of Advent Desk in the Management Portal](img/sco-webapps.png)

### The API documents itself

A REST API in IRIS is a dispatch class that extends `%CSP.REST` and lists its routes
in a `UrlMap`. The idea
[DPI-I-767, Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767)
on the InterSystems Ideas Portal asks that such a class get a `/docs` address by
itself, as FastAPI gives one: an interactive OpenAPI (Swagger) page, generated from
the routes and method signatures of the class, with nothing to set up and always in
step with the class.

[`AdventDesk.API.Docs`](../src/AdventDesk/API/Docs.cls) is that, as one class. A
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
[`AdventDesk.API.Dispatch`](../src/AdventDesk/API/Dispatch.cls).

![The documentation the API builds of itself: the bar says which class and how many routes, an operation is open for "Try it out"](img/api-docs.png)

What it gives Sam's team. The page cannot fall behind the API, because it is not
written: whoever adds a route has documented it by compiling the class, and whoever
integrates with the desk (the web interface, a script of the IT colleague, a BI tool)
tries a call on the page instead of asking which addresses exist this week.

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

### The contest checklist

The [contest statement](https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain)
has four tasks. `GET /contest` lists them under their titles, each with a figure
of the day, what stands behind the figure, the screen to open and the section of
the [README](../README.md) about it:

![The contest checklist: the four tasks, each with the figure that answers it today](img/contest-screen.png)

```bash
curl -u sam http://localhost:52773/api/advent-desk/v1/contest
```

| Task | The figure is | It is `ok` when | Screen | Section |
| --- | --- | --- | --- | --- |
| 1. Supplier Performance KPI | deliveries on time, purchase orders on time, and the supplier that is late most often | SCO answers for the Business KPIs `SupplierOnTimeDelivery` and `PurchaseOrdersOnTime` and expands both by supplier | Suppliers | [Cubes and Business KPIs](#cubes-and-business-kpis) |
| 2. Next-Expiring Lot API | the lot `GET /lots/next` picks for the part with the most stock stuck, and the lots it skips | at least one part gets a lot | Pick next lot | [API](#api) |
| 3. Humidity Alerts | the peak of the forecast, the damp days, the open SCO issues | a forecast is there, SCO answers for `WarehouseHumidityHigh`, and a damp day has its issue | Humidity | [The humidity forecast](#the-humidity-forecast) |
| 4. Warehouse Dashboard | lots expiring, late store deliveries, revenue over the baskets | those three figures are there | Today | [Today](#today) |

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

![The eleven Business KPIs as SCO keeps them: the base object, the thresholds and which of them raise issues](img/sco-kpi.png)

```bash
curl -u sam "http://localhost:52773/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier"
```

![The answer of SCO for the KPI SupplierOnTimeDelivery, by supplier](img/sco-kpi-values.png)

The two supplier KPIs can be expanded by `supplier`, `supplierName` and `week`, the
store KPI by `store`, the humidity KPI by `day`, the revenue KPI by `basket`. SCO answers with a percentage rounded up to a whole number and with the
two counts behind it (`rawValue`, `baseValue`); Advent Desk shows one decimal computed
from the counts.

Six of the cubes are ours, because the cubes that ship with SCO measure against the
real clock and Advent Desk lives on its application date, and because SCO ships no
cube over purchase orders.

![The cube "Advent Desk supply deliveries" in IRIS BI Analyzer: late and on-time deliveries by supplier. The pivot was built for this picture, and Analyzer is switched off for the SCO web application until an administrator turns it on](img/sco-cube.png)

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

```bash
curl -u sam "http://localhost:52773/api/SC/scbi/v1/kpi/values/PurchaseOrdersOnTime?expandDimension=supplier"
curl -u sam http://localhost:52773/api/advent-desk/v1/suppliers
```

#### Revenue by basket

The statement names "total revenue by product" among the figures of the dashboard.
The block "Revenue by basket" of the Today screen is the Business KPI
`RevenueByBasket`: the measure `lineValue` of the cube `SalesOrderLineCube`, which
ships with SCO and which SCO keeps up to date itself, expanded by the dimension
`basket` (the product name).

```bash
curl -u sam "http://localhost:52773/api/SC/scbi/v1/kpi/values/RevenueByBasket?expandDimension=basket"
```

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

### Dashboard in SCO Workbench

The same KPIs and cubes are on a dashboard in
[SCO Workbench](https://github.com/intersystems-community/sco-workbench), the tool the
contest ships for cubes, KPIs, dashboards and issues. With the stack running:

```bash
scripts/workbench.sh
```

The script gets Workbench at release 1.1.0, builds and starts it, and loads
[workbench/dashboard.json](../workbench/dashboard.json) into it. Then open
http://localhost:3000 and choose Dashboard.

![The Advent Desk dashboard in SCO Workbench](img/workbench-dashboard.png)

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

### Dashboard in Apache Superset

[Apache Superset](https://superset.apache.org) reads the five views with such an
account and shows them on a dashboard. With the stack running:

```bash
scripts/superset.sh
```

The script makes the account in IRIS, builds an image on `apache/superset:6.1.0`
with the SQLAlchemy dialect of IRIS in it, starts it, and loads the dashboard of
[superset/dashboard/](../superset/dashboard). Then open
http://localhost:8088/superset/dashboard/advent-desk/ and sign in as `admin`; the
password is `SUPERSET_ADMIN_PASSWORD` in `superset/.env`, which the script writes.

![The Advent Desk dashboard in Apache Superset](img/superset-dashboard.png)

### Dashboard in Tableau

[Tableau Desktop](https://www.tableau.com/products/desktop) reads the view
`AdventDesk_BI.SupplyDeliveries` with the same kind of account, live over JDBC, and
shows it on the dashboard "Whom to call" of
[tableau/advent-desk.twb](../tableau/advent-desk.twb). Sam picks a supplier, looks at
its late trucks, and decides whom to call.

![The dashboard "Whom to call" in Tableau](img/tableau-dashboard.png)

| Sheet | What it shows |
| --- | --- |
| Suppliers | a bar per supplier: its share of late deliveries, the worst on top |
| Weeks | deliveries by the week they arrived in, on time and late |
| Late shipments | the late deliveries one by one, the latest first: committed day, arrived day, days late |

A click on a supplier narrows the two other sheets to it. To open the workbook,
make the account for BI tools (see above), copy the JDBC driver of IRIS out of the
SCO container into Tableau's driver folder, and sign in as `advent_bi`:
[tableau/README.md](../tableau/README.md) has the commands for macOS and Windows.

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

![`PREDICT` and `PROBABILITY` of the model in the SQL page of the Management Portal: the eight trucks on the road most likely to be late](img/sco-ml-predict.png)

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

![The trained model in `INFORMATION_SCHEMA.ML_TRAINED_MODELS`](img/sco-ml-model.png)

### The model against what happened

"Last week the model called 72 deliveries likely late, and 63 of them were late."
`GET /model/late-delivery/accuracy?weeks=N` sets the chance the model gave a supply
shipment before it arrived against how it arrived, for the deliveries of the last
N weeks (one week without `weeks`, at most 12).

![Was the model right? The deliveries it called likely late against those that were](img/model-accuracy.png)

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

### The morning brief

The Today screen opens with three sentences: how the day looks, the numbers that
matter most, what to do first. They come from `GET /summary`. Nothing is computed
for them: the brief is written from the coupons and the to-do list of `GET /today`.

![The morning brief under the bell, above the alerts](img/morning-brief.png)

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

### Ask the desk

Sam can also type a question the way he would ask a colleague and get a short answer
with the figures of the desk and links to the screens behind them:

![Ask the desk: a question, the answer and the mark of the checked figures](img/ask-the-desk.png)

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

**Without a key**, or when the model fails, plain rules answer, `"mode": "template"`
with the `reason`. They know a few kinds of questions: whom to call first, what a late
or missing supplier costs, how a basket or a part stands, what is most expensive
today, what to do first, which trucks are late, which alerts are open. The same
question as above:

> North Pole Confections has 13 trucks on the road. 2 days late changes nothing for the plan to Dec 24: every truck that baskets wait for still arrives by then. The one that matters most is due Dec 15 and can be 9 days late. If none of its trucks arrives by Dec 24: 96 baskets, $5,489.

### The desk for AI assistants

An AI assistant can sit at the desk too. `POST /mcp` speaks the
[Model Context Protocol](https://modelcontextprotocol.io) (MCP), so Claude, an IDE or
an agent of your own reads what Sam reads and, when its user says so, logs an issue
or writes a promise of a supplier down. The server is the API itself: ObjectScript
classes in IRIS ([`AdventDesk.Mcp`](../src/AdventDesk/Mcp)), no second process, no Node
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

**It writes only when asked.** The three tools that write are marked as such
(`readOnlyHint: false`), so a client can ask its user before it calls one, and their
descriptions tell the model to call them only when the user says so. They take the
road of the REST operations, with the same checks, and end in SCO: an issue an
assistant logs is on the Issues screen and in SCO Workbench a moment later.
`ADVENT_DESK_MCP_READONLY=1` takes them away altogether; the list then has seventeen
tools, all marked read-only.

**A page in a browser may call it only from where the desk is.** A request with an
`Origin` header is answered when the origin is `localhost`, the address in
`ADVENT_DESK_PUBLIC_URL` or one named in `ADVENT_DESK_MCP_ORIGINS`, and gets `403`
otherwise. The `Host` header of the request does not count: a page whose name leads
to the server (DNS rebinding) has the same `Origin` and `Host`, and is refused as
any other. A client that is no browser sends no `Origin` and is not asked.

### The morning report as PDF

The same morning on paper, for the huddle at the dock door or for a mail to the
boss: `GET /report.pdf` answers with a PDF file of two or three A4 pages.

```bash
curl -u sam -o advent-desk.pdf http://localhost:52773/api/advent-desk/v1/report.pdf
```

![The first page of the morning report: brief, coupons, to-do list, suppliers of the week](img/morning-report.png)

On it, in this order: the morning brief, the coupons with where each number comes
from (SCO Business KPI or SQL), the to-do list with what every line is worth, the
suppliers of the week against the thresholds of the SCO KPI, every basket with what
the shelf covers, what is on the road and what is missing, the humidity forecast
against its threshold, and the open issues of SCO Issue Management with their
recommendations, the worst first.
The numbers are the ones the screens show: the report asks the same methods
([`AdventDesk.Report.Morning`](../src/AdventDesk/Report/Morning.cls), `Model()`).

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

The log is read in two ways:

- `GET /events?after=<id>` answers with the events after the one a screen has seen.
  ```bash
  curl -u sam "http://localhost:52773/api/advent-desk/v1/events?after=0"
  ```
- The WebSocket `/advent-desk/AdventDesk.Events.Socket.cls?after=<id>`
  ([`AdventDesk.Events.Socket`](../src/AdventDesk/Events/Socket.cls), a
  `%CSP.WebSocket`) sends the same events as they are written. A browser cannot
  send the `Authorization` header with a WebSocket, so it first asks for the page
  `/advent-desk/AdventDesk.Events.Session.cls` with that header; IRIS starts a
  session and the socket is opened with its cookie.

## Online demo

https://advent-desk.sandbox.banksia.global, sign in as `sam` with the password
`cookies-before-coffee`. The account can do what Sam does: read every screen and
write expired lots off.

The online demo is this same stack on one server in AWS, behind an `https://` address.
Every commit of `main` that passes the tests is shipped to it by GitHub Actions, and
the daily feed keeps its calendar on the real date. Of everything IRIS serves, the
demo lets through Advent Desk, its API and the SCO Business KPIs (read only). Next
to them it shows the mailbox its alerts are e-mailed to, at `/mailbox/`, to the
same account and read only
([The mailbox of the online demo](#the-mailbox-of-the-online-demo)). How it
is built and how to set it up in another AWS account:
[deploy/aws/README.md](../deploy/aws/README.md).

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

Tests. The unit tests run inside the SCO container. The output of every test class
ends with a line of its own, `All PASSED` or `Some FAILED`; the end of the whole
output is the run: the list of what failed, when anything did, and as the last line
`ADVENT_DESK_TESTS=OK` or `ADVENT_DESK_TESTS=FAILED` (the exit code is 0 or 1). The
smoke test calls every implemented endpoint and opens the WebSocket of the events;
it changes nothing unless it is run with `SMOKE_WRITE=1`:

```bash
docker compose exec -T sco /opt/advent-desk/scripts/run-tests.sh
```

```bash
scripts/smoke-test.sh
```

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

```bash
cd frontend
npm install
npm run dev:mock   # no backend needed: every answer is the example from api/openapi.yaml
npm run dev        # against the running stack: Vite proxies /api to localhost:52773 as sam
npm run build      # type-check and build into frontend/dist, then open
                   # http://localhost:52773/ (or: docker compose up frontend)
```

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
