# Advent Desk for Supply Chain

A Monday-morning desk for Sam, the warehouse manager at CrunchCo Distribution.
Built on InterSystems Supply Chain Orchestrator (SCO) for the
[InterSystems "Holiday Rush Supply Chain" contest](https://community.intersystems.com/post/intersystems-programming-contest-holiday-rush-supply-chain).

Status: data API with a live calendar. The stack starts with one command, the contest
dataset is loaded into the SCO data model, and the endpoints for lots, suppliers,
stores and the Today screen answer from it. After the dataset ends (December 11, 2026)
a Task Manager task writes one more day of warehouse life every night, so the desk
shows the real date. The endpoints for humidity, issues, the advent calendar and
baskets at risk are in the contract and answer `501` until they are built.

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
| Advent Desk web interface | http://localhost:52773/advent-desk/index.html (after the frontend is built into `frontend/dist`) |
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

## How it is put together

```
docker-compose.yml        SCO Community Edition + InterSystems Web Gateway
webgateway/               Web Gateway configuration (from sco-community-setup-example)
scripts/iris-init.sh      runs in the SCO container after IRIS starts: dataset, classes, installer
scripts/fetch-dataset.sh  downloads the contest dataset and checks it against dataset.sha256
src/AdventDesk/           ObjectScript classes, loaded into the SC namespace
  Config.cls              application settings, first of all the application date
  Setup/Installer.cls     web applications, application user, settings, daily task
  Setup/Dataset.cls       loads the CSV files into the SC_Data tables
  Core/Dates.cls          date helpers shared by every calculation
  Core/Lots.cls           lot statuses and the next-lot rule (contest task 2)
  API/Dispatch.cls        REST routes of /api/advent-desk/v1
  API/*.cls               one class per screen: Meta, Today, Lots, Suppliers, Shipments, Stores
  ML/LateDelivery.cls     late-delivery model: features in SQL, fit in Embedded Python
  Feed/Daily.cls          the daily feed: writes the days after the dataset ends
  Feed/Random.cls         seeded random numbers, so every installation writes the same days
  Tasks/DailyFeed.cls     Task Manager task that runs the feed every night
  Test/*.cls              %UnitTest classes and their runner
scripts/run-tests.sh      runs the unit tests inside the SCO container
scripts/smoke-test.sh     calls every implemented endpoint and checks the answers
.github/workflows/        the same two checks on every push
api/openapi.yaml          API contract shared with the frontend
docs/sco-notes.md         what we verified inside the SCO image
module.xml                IPM package definition
```

Packages planned next: `AdventDesk.Analytics.*` (cubes and Business KPI definitions),
`AdventDesk.Interop.*` (weather production).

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

## API

The contract is [api/openapi.yaml](api/openapi.yaml), with an example response for
every endpoint. Paste it into https://editor.swagger.io to browse it.

- Base URL: `http://localhost:52773/api/advent-desk/v1`
- Authentication: HTTP Basic with the application account
- Implemented: `/meta`, `/today`, `/items`, `/lots/next`, `/lots`, `/writeoff`,
  `/suppliers`, `/suppliers/{id}`, `/shipments/inbound`, `/stores`
- Endpoints that are in the contract but not built yet answer `501` with
  `{"error":{"code":"not_implemented", ...}}`

The lot to pack next (contest task 2):

```bash
curl -u sam "http://localhost:52773/api/advent-desk/v1/lots/next?item=PART003"
```

It answers with the in-stock lot that expires first, after skipping lots that are
expired and lots that expire in fewer than 21 days from the application date,
because those could not reach a store in time.

### The late-delivery model

`GET /shipments/inbound` gives every supply shipment on the road a chance of arriving
after its committed delivery date. IntegratedML cannot train in the SCO Community
image, so the model is a logistic regression fitted in Embedded Python with numpy,
which the image already has. Nothing is installed into the image.

- Features are the SQL view `AdventDesk_ML.ShipmentFeatures`: planned transit days,
  estimated against committed arrival, committed against requested arrival, lines,
  quantity, supplier and carrier. All of them are known on the day a shipment ships.
- The installer trains the model on the delivered shipments and scores the ones on
  the road into the table `AdventDesk_ML.LatePrediction`.
- A fifth of the delivered shipments is held out to measure quality. On the contest
  dataset the model is right about "late or not" for 79.3% of them, against 57.5% for
  always answering "on time" (AUC 0.887). `/shipments/inbound` reports these numbers.
- A shipment that is already past its committed date gets no chance: it is late.

To retrain and rescore by hand, in an IRIS terminal:

```
do ##class(AdventDesk.ML.LateDelivery).Refresh(1)
```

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

Tests. The unit tests cover the date helpers, the next-lot rule, the late-delivery
model and the daily feed. The smoke test calls every implemented endpoint. On
December 11 it compares the answers with the contest dataset, on a later date it
checks their shape:

```bash
docker compose exec -T sco /opt/advent-desk/scripts/run-tests.sh
```

```bash
scripts/smoke-test.sh
```

GitHub Actions runs both on every push, once on December 11 and once three days
later, after the feed has written three days (`.github/workflows/tests.yml`).

To write the missing days by hand, in an IRIS terminal:

```
do ##class(AdventDesk.Feed.Daily).Run()
```

An IRIS terminal in the SCO namespace:

```bash
docker compose exec sco iris session IRIS -U SC
```

Frontend. The web application `/advent-desk` serves static files from `frontend/dist`.
Two things to keep in mind:

- IRIS serves files as they are and has no fallback to `index.html` (even
  `/advent-desk/` answers 404), so the React app needs hash routing
  (`/advent-desk/index.html#/suppliers`) and a relative base path.
- Static files are served without a login. Only the API asks for credentials.
- During development run Vite on its own port and proxy `/api` to
  `http://localhost:52773`, so the browser never makes a cross-origin call.

SCO Workbench (cubes, KPIs, dashboards, issues without code) is not part of this
compose file. Start it from the contest setup repository and point it at
`localhost:52773`, namespace `SC`.

## License

[MIT](LICENSE)
