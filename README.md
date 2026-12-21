# Advent Desk for Supply Chain

![Advent Desk: a Monday-morning control desk for holiday gift-basket warehouses](docs/img/header.png)

## TL;DR

On the morning of December 11, the last day of the contest dataset, Advent Desk
tells Sam, the warehouse manager at CrunchCo, three things:

- **Pull 5,091 expired units off the shelves.** They are in 8 lots, $24,601 of
  stock.
- **Order 1,969 more Dark Chocolate Santas today.** The demand plan needs 4,247 of
  them from December 11 to Christmas Eve, and the shelf plus every truck on the road
  gives 2,278. Without them 553 gift baskets cannot be built, $31,609 of revenue.
- **Call North Pole Confections.** Of its 56 deliveries of December 5–11 only 15
  came on time, and two of its trucks on the road carry 340 of the Santas.

**The desk lives by the real calendar and works while Sam sleeps.** The contest data
ends on December 11, so a nightly task writes each new day of orders, shipments and
lots, and the desk shows the real date up to Christmas Eve. At night it goes through
the new day by itself: it logs an SCO issue for a truck at risk, asks the supplier
when the truck arrives and prepares the write-off of expired lots for Sam's
signature. In the morning Sam reads what was done and what waits for him.

Advent Desk is built on
[InterSystems Supply Chain Orchestrator](https://www.intersystems.com/products/supply-chain-orchestrator/)
(SCO). Besides the three lines above it tells Sam which lot to pack first, which
days are too damp for the loading dock and which gift baskets will not be ready by
Christmas Eve, and SCO raises an issue for each problem with what to do about it.

It is our entry for the
[InterSystems "Holiday Rush Supply Chain" contest](https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain),
and everything runs inside the contest image
`intersystems/supplychainorchestrator-community:2026.1-1.7.3`.

- **Online demo**: [advent-desk.sandbox.banksia.global](https://advent-desk.sandbox.banksia.global),
  user `sam`, password `cookies-before-coffee`.
- **Video**: [the demo of Sam's Monday morning](https://youtu.be/dwimqH_CbnE), 3:36, and the
  [promotion video](https://youtu.be/DHtgN3C44ew), 3:23.
- **Contest checklist**: [the four contest tasks on one screen of the demo](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/contest),
  each checked when the page opens.
- **For a reviewer**: [Five minutes for a reviewer](docs/documentation.md#five-minutes-for-a-reviewer),
  the five decisions of Sam's morning with a link to the screen of each.
- **To run it**: `docker compose up -d` in a clone of this repo
  ([Install via GitHub](#1-install-via-github)), or `zpm "install advent-desk"` on an
  SCO instance that is already running ([Install via IPM](#2-install-via-ipm)).

The four contest tasks:

| Contest task | SCO features | Screen |
|---|---|---|
| 1. Supplier Performance KPI | Analytics cubes `AdventDeskDeliveries` and `AdventDeskPurchaseOrders`. Business KPIs `SupplierOnTimeDelivery` and `PurchaseOrdersOnTime`, expanded by supplier | [Suppliers](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/suppliers), see [Cubes and Business KPIs](#cubes-and-business-kpis) |
| 2. Next-Expiring Lot API | SCO inventory data (`SC_Data.ProductInventory`). IRIS REST API: `GET /api/advent-desk/v1/lots/next?item=` | [Pick next lot](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/lots), see [API](#api) |
| 3. Humidity Alerts | Data integration: a Business Service of the SCO production reads the forecast of Open-Meteo. Business KPIs `WarehouseHumidityHigh` and `HumidityDampDays`. Issue Management: an SCO issue for every damp day | [Humidity](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/humidity), see [The humidity forecast](#the-humidity-forecast) |
| 4. Warehouse Dashboard | Business KPIs over analytics cubes, among them `InventoryExpiringSoon`, `InventoryExpired`, `SalesOrdersLate` and `RevenueByBasket`. The same cubes and KPIs on a dashboard in SCO Workbench | [Today](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/), see [Today](#today) |

### Proof

- **254 unit tests** (`%UnitTest`, [src/AdventDesk/Test](src/AdventDesk/Test)) and
  an API smoke test ([scripts/smoke-test.sh](scripts/smoke-test.sh)) run in GitHub
  Actions against the real SCO image with the contest dataset, on December 11 and on
  December 14, when the nightly task has written three more days.
- **178 Playwright tests** in 43 spec files ([frontend/e2e](frontend/e2e)) go through
  the screens of the web interface in Chrome.
- **The late-delivery model is right about "late or not" for 79.3% of the trucks**,
  against 57.5% for always answering "on time" (AUC 0.887). Counted on the contest
  dataset: 1,667 delivered shipments, of which every fifth (334) is held out and
  asked of a model that has not seen it. "Was the model right?" on the
  [Suppliers screen](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/suppliers)
  sets the chances the desk gave the trucks against how they arrived
  ([how it is compared](docs/documentation.md#the-model-against-what-happened)).
- **The three lines at the top** are what an installation started with
  `ADVENT_DESK_TODAY=2026-12-11` shows, and the smoke test checks them there.
- **The four contest tasks** are checked on
  [one screen of the demo](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/contest)
  each time the page opens.

### Limits

- **The days after December 11 are synthetic.** The contest dataset ends there, and
  the nightly task writes each later day itself: how early or late a truck or a store
  delivery arrives is copied from what the same supplier or store did in the
  dataset. The online demo shows the real date, so its numbers today are those of a
  simulated season and not the three lines at the top. The weather forecast is the
  only part of a later day that is real.
- **The model has seen three weeks.** It is a logistic regression fitted on the
  deliveries of November 20 to December 11 from six suppliers, and after December 11
  it is retrained on synthetic deliveries.
- **The humidity is outdoor air** at the address of the warehouse, from Open-Meteo,
  not a sensor inside the building.
- **The season ends on Christmas Eve.** After December 24 the desk stays on that day.

This README is the short version. If you want to know more about a screen, an
endpoint or how a number is computed, see the
[full documentation](docs/documentation.md).

### Technologies Used

- **Frontend**: React + TypeScript
- **Backend**: InterSystems Supply Chain Orchestrator (data model, analytics cubes,
  Business KPIs, Issue Management, production), ObjectScript REST API, Embedded
  Python, IntegratedML, IRIS Vector Search
- **Data**: the contest dataset, our [own dataset](own-dataset/README.md) and the
  weather forecast of [Open-Meteo](https://open-meteo.com/)

## Video

**Demo**: [Advent Desk demo: Sam's Monday morning on InterSystems Supply Chain Orchestrator](https://youtu.be/dwimqH_CbnE), 3:36

[![The demo video of Advent Desk on YouTube: Sam's Monday morning](docs/img/demo-video-preview.png)](https://youtu.be/dwimqH_CbnE)

**Promotion**: [Advent Desk on YouTube](https://youtu.be/DHtgN3C44ew), 3:23

[![The promotion video of Advent Desk on YouTube](docs/img/video-preview.png)](https://youtu.be/DHtgN3C44ew)

## Online Demo

[advent-desk.sandbox.banksia.global](https://advent-desk.sandbox.banksia.global)

- **User**: `sam`
- **Password**: `cookies-before-coffee`

Start with the [tour](https://advent-desk.sandbox.banksia.global/advent-desk/index.html#/tour),
which plays Sam's morning in about 90 seconds.

## How to Run

You need git and Docker with about 4 GB of memory for containers. The first start
pulls the SCO image (6.5 GB). No key and no account is needed.

### 1. Install via GitHub

- Clone this repo and start the stack:

```bash
git clone https://github.com/banksiaglobal/advent-desk.git
cd advent-desk
docker compose up -d
```

- Wait until the `sco` service is `healthy`. It takes a few minutes: the first start
  loads the contest dataset into SCO and builds the cubes and the web interface.

```bash
docker compose ps
```

- Open the application and sign in as `sam` with the password `cookies-before-coffee`:

```
http://localhost:52773/
```

Also available:

- API in Swagger UI: http://localhost:52773/advent-desk/swagger.html
- SCO Management Portal: http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC
  (user `SuperUser`, the default account of the SCO image)

Two settings, both in `.env` (copy [.env.example](.env.example) to `.env`) and both
set before `docker compose up -d`:

- **Port 52773 or 1972 is taken.** 1972 is also the port of an IRIS installed on the
  same machine. Set `WEB_PORT` or `SCO_SUPERSERVER_PORT` to a free port.
- **The date.** The desk follows the real date up to Christmas Eve, the last day of
  its season, and stays on December 24 after it. To start it on an earlier day of the
  season, set `ADVENT_DESK_TODAY`, for example `ADVENT_DESK_TODAY=2026-12-18`, before
  the first start.

### 2. Install via IPM

For an SCO instance that is already running. The package
[advent-desk](https://openexchange.intersystems.com/package/advent-desk) is in the
registry of the Developer Community. It installs the SCO components and the REST
API, without the web interface.

- The SCO image has no IPM. Install it in the `%SYS` namespace
  (`docker exec -it <sco container> iris session IRIS -U %SYS`):

```objectscript
s r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" d r.Get("/packages/zpm/latest/installer"),$system.OBJ.LoadStream(r.HttpResponse.Data,"c")
zpm "enable -map -globally"
```

- Install the package in the `SC` namespace. The second line tells IPM where the
  registry is: a fresh IPM on the SCO image has no repository, and without that line
  it answers `No repositories are configured and enabled in this namespace`.

```objectscript
zn "SC"
zpm "repo -reset-defaults"
zpm "install advent-desk"
```

- Check that it worked: the installation ends with `Activate SUCCESS`, and
  `zpm "list"` shows `advent-desk 0.1.2`.

More, with the unit tests of the installed package and the way to load the package
from a copy of this repo: [Install with IPM](docs/documentation.md#install-with-ipm).

## Description of System

### Features

One thought holds them together: the desk lives by the real calendar and works while
Sam sleeps.

It lives by the real calendar:

- the contest dataset ends on December 11, so a nightly task writes each new day of
  orders, shipments and lots, and the desk shows the real date. Its season ends on
  Christmas Eve: after December 24 the desk stays on that day;
- the humidity forecast for the warehouse, read every hour, and an SCO issue for
  every damp day;
- the gift baskets that cannot be built by Christmas Eve, and the part each waits for.

It works while Sam sleeps:

- the night shift logs SCO issues for trucks at risk, asks their suppliers and
  prepares write-offs and letters to stores for Sam's signature;
- every truck gets its chance of arriving late within seconds of being shipped
  (IntegratedML);
- alerts by e-mail and Telegram when no screen is open.

In the morning Sam decides:

- seven numbers and a to-do list on one screen, ordered by the gift baskets and the
  revenue that depend on each line;
- on-time delivery for every supplier, and the supplier to call;
- the lot to pack first for an item, on the desk and on a phone at the shelf;
- SCO issues with advice for each, written by a BPL process, and similar past cases
  found by IRIS Vector Search;
- questions in plain words ("What if North Pole is two days late?"), with every
  figure of the answer checked against the data;
- the morning report as a PDF, an MCP server for AI assistants, and dashboards in
  SCO Workbench, Apache Superset and Tableau.

### Cubes and Business KPIs

Contest task 1, supplier performance. `SupplierOnTimeDelivery` and
`PurchaseOrdersOnTime` are SCO Business KPIs over our own analytics cubes, and both
expand by supplier. The Suppliers screen shows every supplier and names the one to
call.

```bash
curl -u sam:cookies-before-coffee "http://localhost:52773/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier"
```

![The card of North Pole Confections: the verdict, the weeks and the trucks on the road](docs/img/supplier-card.png)

### API

Contest task 2, the lot to pack next for an item. The answer is the in-stock lot
that expires first. Expired lots and lots that expire in fewer than 21 days are
skipped, because they cannot reach a store in time.

```bash
curl -u sam:cookies-before-coffee "http://localhost:52773/api/advent-desk/v1/lots/next?item=PART003"
```

![The lot to take on a phone, and the QR labels of the shelves](docs/img/pick-on-phone.png)

### The humidity forecast

Contest task 3, humidity alerts. A Business Service in the SCO production reads the
forecast for the warehouse from Open-Meteo every hour (Embedded Python). A day above
the threshold of the Business KPI `WarehouseHumidityHigh` is damp: SCO raises an
issue for it, and the to-do list tells Sam by which evening to clear the loading
dock.

The map of the trucks on the road shows the same forecast along their ways. One
slider moves the trucks and the weather together, up to Christmas Eve.

![Trucks on the road, with the humidity forecast over the map](docs/img/truck-map-humidity.png)

### Today

Contest task 4, the warehouse dashboard. It is the first screen after signing in:
seven coupons (baskets short by Christmas Eve, suppliers on time, lots expiring soon,
expired lots, the dampest day ahead, late store deliveries, open issues) and the
to-do list. Each coupon says where its number comes from and opens the screen behind
it.

![Today, the first screen after signing in: the seven coupons](docs/img/hero-today.png)

The to-do list is ordered by what is at stake: safety first, then the revenue of the
baskets that depend on each line.

![The to-do list of Today, ordered by what is at stake, and the revenue by basket](docs/img/today-coupons.png)

### Night shift

Nobody sits at the desk at night, and the new day arrives then: trucks have come or
not, lots have expired. The desk goes through it by itself. What it is allowed to
do, it does and writes into a journal: it logs an SCO issue for a truck at risk and
asks the supplier when the truck arrives. What needs Sam, it prepares for his
signature: a write-off of expired lots, a letter to a store. Sam sets for each kind
of action whether the desk does it by itself, with a signature or not at all, and in
the morning he reads what was done and what waits for him.

![Night shift: what the desk did by itself, and what waits for a signature](docs/img/night-shift.png)

### Order now

For a gift basket that stays short even if every truck arrives, the desk says what
to order, from whom and for which day, and why this supplier. One press of **Order
now** writes the decision into SCO as a purchase order. It can be taken back while
the supplier has not shipped it.

![The card of a basket that is short, with the order the desk proposes](docs/img/basket-order-now.png)

### Seen this before?

The Issues screen has the open issues of SCO Issue Management, each with what SCO
suggests. **Seen this before?** opens the past cases most like the issue and what
worked then. IRIS Vector Search finds them among earlier seasons and the issues that
were closed with a comment.

![An issue with "Seen this before?" open: two past cases and what worked](docs/img/issues-seen-before.png)

### Ask the desk

Sam can type a question the way he would ask a colleague: "Who should I call
first?", "What if North Pole is two days late?". A Claude model answers through
read-only tools of the API and never sees the database. Every number of the answer
is checked against the data the desk read for the question, and the answer says so:
"7 figures checked against the data of the desk". Without an API key, plain rules
answer the same kinds of questions.

![Ask the desk: a question, the answer and the mark of the checked figures](docs/img/ask-the-desk.png)

### Alerts by e-mail and in Telegram

When no screen is open, the desk still tells Sam: a truck that is likely late, a lot
that can no longer reach a store, damp days ahead, a supplier that broke a promise.
The alerts go by e-mail and to a Telegram chat. One run of the rules is one message,
and each alert in it has the link that opens the desk at the right screen.

The online demo has both channels on. It writes to the public Telegram channel
[@advent_desk_alerts](https://t.me/advent_desk_alerts), and it e-mails a mailbox of
its own, which opens with the account of the demo:
[advent-desk.sandbox.banksia.global/mailbox/](https://advent-desk.sandbox.banksia.global/mailbox/).
To see a message arrive, open Alerts on the demo and press "Send a test" on the
e-mail card.

![An e-mail of the desk in the mailbox of the demo: the alerts of one night, each with a link to its screen](docs/img/alerts-mailbox-message.png)

<img src="docs/img/telegram-alert.png" alt="The Telegram channel of the demo on a phone: the alerts of one night, and the pinned message about the desk" width="720">

### SCO production

Advent Desk works inside the production of SCO. The installer adds 9 Business
Services, 4 BPL processes and 7 Business Operations to it, among them the weather
forecast, the scoring of new shipments, the purchase orders and the questions to
suppliers.

![The SCO production with the Advent Desk services, processes and operations](docs/img/sco-production.png)

When SCO raises an issue, it sends the issue to the BPL process "Advent Desk issue
analysis". The process looks at what the issue is about (an expired lot, a late
supplier, a damp day or a basket at risk) and writes the advice into SCO.

![The BPL process "Advent Desk issue analysis"](docs/img/sco-bpl-issue-analysis.png)

"What if this truck is late?" goes to the Scenario Analysis module of SCO. For each
of five delays (1, 2, 3 or 7 days late, or not arriving at all) SCO asks the BPL
process "Advent Desk baskets lost" how many gift baskets could not be built.

![Visual trace of a scenario analysis: SCO asks "Advent Desk baskets lost" about each of the five delays](docs/img/sco-visual-trace.png)

More about each of these: [docs/documentation.md](docs/documentation.md).

### Community ideas

Advent Desk implements three ideas that have the status Community Opportunity on the
[InterSystems Ideas Portal](https://ideas.intersystems.com/). What each of them
gives Sam:

- **[DP-I-110, Real-Time IntegratedML Utility](https://ideas.intersystems.com/ideas/DP-I-110).**
  A truck gets its chance of arriving late within seconds of being shipped and not
  once a night, so the supplier to call is already the right one when Sam opens the
  desk. Package [`AdventDesk.RealTimeML`](src/AdventDesk/RealTimeML), see
  [Real-time IntegratedML utility](docs/documentation.md#real-time-integratedml-utility).
- **[DPI-I-282, PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282).**
  Sam takes the morning to the huddle at the dock door on two or three printed
  pages, or mails it to his boss, with the same numbers as the screens. Class
  [`AdventDesk.Report.Morning`](src/AdventDesk/Report/Morning.cls), see
  [The morning report as PDF](docs/documentation.md#the-morning-report-as-pdf).
- **[DPI-I-767, Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767).**
  When Sam's IT colleague connects a scanner, a script or a BI tool to the desk, the
  page with every address of the API is already there and cannot fall behind the
  code, so Sam does not wait for anyone to write it. Class
  [`AdventDesk.API.Docs`](src/AdventDesk/API/Docs.cls), see
  [The API documents itself](docs/documentation.md#the-api-documents-itself).

## What Was Hard

- **No AutoML in the image.** The SCO Community image has no AutoML provider, so
  IntegratedML cannot fit a model there by itself. We fit the late-delivery model in
  Embedded Python with numpy, write it out as PMML and import it with the PMML
  provider, which the image does have.
- **The contest data ends on December 11.** A nightly task writes each new day of
  orders, shipments and lots, and two installations write the same days.
- **The bill of materials did not load.** The data loader of SCO reports success and
  does not load the contest `BOM.csv`. Our installer loads that file itself.
- **Two issues for one expired lot.** In 2 of 147 installations in GitHub Actions
  every expired lot got two SCO issues. We did not catch the second caller in the
  act, so the desk removes such duplicates each time it has SCO look at the KPIs.
- **Eight licence units.** A browser session holds one for 15 minutes, and in our
  test one user took seven of the eight. The requests of the REST API hold none.
- **IPM on the SCO image.** The usual installer of IPM fails in the `SC` namespace of
  the image. It works from `%SYS`.

We wrote up the seven problems we met in SCO, each with the steps to reproduce it:
[docs/sco-bug-reports/](docs/sco-bug-reports/README.md). What else we learned
about the image is in [docs/sco-notes.md](docs/sco-notes.md).

## Bonus Table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | [own-dataset/](own-dataset/README.md): humidity history of the warehouse, a storm week, lots for the next-lot rule and a casebook of past cases. The Humidity screen, the storm scenario and the similar past cases read it | + |
| Business Intelligence Visualization | Tableau workbook [tableau/advent-desk.twb](tableau/advent-desk.twb), connected live to the SCO data over JDBC: the dashboard "Whom to call". [Details](docs/documentation.md#dashboard-in-tableau) | + |
| Embedded Python | The weather service of the SCO production: [`AdventDesk.Weather.OpenMeteo`](src/AdventDesk/Weather/OpenMeteo.cls). The fit of the late-delivery model: [`AdventDesk.ML.LateDelivery`](src/AdventDesk/ML/LateDelivery.cls). The PDF report: [`AdventDesk.Report.Morning`](src/AdventDesk/Report/Morning.cls) | + |
| Docker Container Usage | `docker compose up -d`, see [Install via GitHub](#1-install-via-github) | + |
| IPM Package Deployment | `zpm "install advent-desk"`: the package [advent-desk](https://openexchange.intersystems.com/package/advent-desk) built from [module.xml](module.xml). The steps and how to check the installation: [Install via IPM](#2-install-via-ipm) | + |
| Online Demo | [advent-desk.sandbox.banksia.global](https://advent-desk.sandbox.banksia.global), user `sam`, password `cookies-before-coffee` | + |
| Implement an InterSystems Community Idea | Three ideas with the status Community Opportunity, and what each gives Sam ([Community ideas](#community-ideas)). [DP-I-110, Real-Time IntegratedML Utility](https://ideas.intersystems.com/ideas/DP-I-110): a truck gets its chance of arriving late within seconds of being shipped, so the supplier to call is already the right one when Sam opens the desk ([`AdventDesk.RealTimeML`](src/AdventDesk/RealTimeML)). [DPI-I-282, PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282): Sam takes the morning to the huddle at the dock door on paper, or mails it to his boss ([`AdventDesk.Report.Morning`](src/AdventDesk/Report/Morning.cls)). [DPI-I-767, Automatically Expose Interactive API Documentation](https://ideas.intersystems.com/ideas/DPI-I-767): whoever connects a scanner or a BI tool to the desk finds every address of the API on a page that cannot fall behind the code ([`AdventDesk.API.Docs`](src/AdventDesk/API/Docs.cls)) | + |
| Find a Bug in Supply Chain Orchestrator | Filed in [sco-bug-reports](https://github.com/intersystems-community/sco-bug-reports): [#42](https://github.com/intersystems-community/sco-bug-reports/issues/42), [#43](https://github.com/intersystems-community/sco-bug-reports/issues/43), [#44](https://github.com/intersystems-community/sco-bug-reports/issues/44). All seven problems we met, with steps to reproduce: [docs/sco-bug-reports/](docs/sco-bug-reports/README.md) | + |
| Complete the Survey | Survey completed, the answers were submitted to InterSystems through the contest form | + |
| First Article on Developer Community | [Meet Advent Desk: a Monday-morning desk on InterSystems Supply Chain Orchestrator](https://community.intersystems.com/post/meet-advent-desk-monday-morning-desk-intersystems-supply-chain-orchestrator) | + |
| Second Article on Developer Community | [Tutorial: IntegratedML without AutoML. A late-truck model in Supply Chain Orchestrator](https://community.intersystems.com/post/tutorial-integratedml-without-automl-late-truck-model-supply-chain-orchestrator) | + |
| Video | The demo: [Advent Desk demo: Sam's Monday morning on InterSystems Supply Chain Orchestrator](https://youtu.be/dwimqH_CbnE), 3:36 | + |

## Developers of Project

- [Mariia Nesterenko](https://community.intersystems.com/user/maria-nesterenko): Backend Developer
- [Elena Karpova](https://community.intersystems.com/user/elena-karpova): Frontend Developer

We are the team of [Banksia Global](https://banksiaglobal.com/) company and we are always open to something new
and interesting!
