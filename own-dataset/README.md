# Advent Desk own dataset

Data that the contest dataset does not have. Advent Desk loads it into Supply Chain
Orchestrator next to the contest data. The humidity files and the lots are built by
[scripts/build-own-dataset.py](../scripts/build-own-dataset.py); the casebook is
written by hand.

## humidity-history.csv

Hourly air humidity at the CrunchCo warehouse (`LOC-WARE-001`, 40.26407, -76.79541,
the coordinates in `locations.csv` of the contest dataset), from 2026-10-01 to
2026-12-05: 1,584 readings.

| Column | Meaning |
| --- | --- |
| `ReadingTime` | start of the hour, UTC, `YYYY-MM-DD HH:MM:SS` |
| `LocationId` | uid of the location in `SC_Data.Location` |
| `RelativeHumidity` | relative humidity 2 m above ground, percent |
| `Temperature` | air temperature 2 m above ground, degrees Celsius |
| `DewPoint` | dew point 2 m above ground, degrees Celsius |
| `Precipitation` | rain and snow in the hour, millimetres |

Source: the [Historical Weather API](https://open-meteo.com/en/docs/historical-weather-api)
of Open-Meteo, which serves the ERA5 reanalysis of the Copernicus Climate Change
Service. It is outdoor air at the address of the warehouse, not a sensor inside the
building.

Licence: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), as Open-Meteo
offers its data. Weather data by [Open-Meteo.com](https://open-meteo.com/)
(Zippenfenig, P., 2023, Open-Meteo.com Weather API). ERA5: Hersbach, H. et al., 2023,
ERA5 hourly data on single levels from 1940 to present, Copernicus Climate Change
Service. The values are unchanged; rows are one per hour instead of one array per
variable.

Where it goes: the object `HumidityReading`, which the installer adds to the SCO data
model (`SC_Data.HumidityReading`, `GET /api/SC/scdata/v1/humidityreadings`), with
`kind` = `history` and `source` = `open-meteo-archive`. It is loaded on every
installation; a reading that is already there is left alone.

Where it is used: the Humidity screen of the web interface (`#/humidity`) and its
endpoint `GET /api/advent-desk/v1/humidity/history`
([`AdventDesk.API.Humidity`](../src/AdventDesk/API/Humidity.cls)). The hours are
gathered into UTC days; a day is damp when its average humidity is above the
threshold. In this history 17 of the 66 days are above 80% on average, the longest
damp spell is December 2 to 5, and December 5 is the dampest day (93%).

## storm-forecast.csv

The last seven days of `humidity-history.csv` (2026-11-29 to 2026-12-05), one row
per day: three ordinary days, then the damp spell of December 2 to 5.

| Column | Meaning |
| --- | --- |
| `DayOffset` | 0 for the application date, 1 for the day after, up to 6 |
| `HistoryDay` | the day of the history the row was gathered from |
| `RelativeHumidity` | average relative humidity of the day, percent |
| `PeakHumidity`, `LowHumidity` | highest and lowest hourly value of the day |
| `Temperature` | average air temperature of the day, degrees Celsius |
| `Precipitation` | rain and snow of the day, millimetres |

Source and licence: as `humidity-history.csv`; the values are averages and sums of
its hours.

Where it goes: the object `HumidityDay` of the SCO data model
(`SC_Data.HumidityDay`, `GET /api/SC/scdata/v1/humiditydays`), with `scenario` =
`storm` and `source` = `scenario-file`, as the seven days from the application date
on. The installer writes them, and the nightly task moves them to the new date.

Where it is used: the storm scenario of the humidity forecast
(`GET /api/advent-desk/v1/humidity`,
[`AdventDesk.Weather.Forecast`](../src/AdventDesk/Weather/Forecast.cls)). The desk
shows the forecast of Open-Meteo unless the scenario is switched to `storm`; then
this week stands in for it, with four days above the 80% threshold and a peak of 93%,
so the humidity alert, its coupon and its to-do can be shown whatever the weather is.

## lots.csv

48 lots, three for each of the 16 parts of the contest dataset, in the format of its
`productInventory.csv` (`id,LocationId,ProductId,Quantity,UoM,ExpirationDate`).

They are laid out so that every edge of the next-lot rule has a lot on it, counted
from 2026-12-11, the last day of the contest dataset: expired 40, 12 and 1 days ago, expiring on the day itself,
tomorrow, in 7, 14 and 20 days (too close to ship, the window is 21 days), in exactly
21 days, in 22, 30, 45, 60, 90, 180 and 365 days. Every case is there three times,
every part has three different cases. Quantities are multiples of ten between 40 and
600, from a seeded generator, so the file is the same on every build.

Licence: MIT, like the rest of the repository.

Where it goes: `SC_Data.ProductInventory`, on request only, because it is extra stock
and changes every number of the application:

```bash
docker compose exec -T sco iris session IRIS -U SC '##class(AdventDesk.Setup.OwnDataset).LoadLotsNow()'
```

Like all data in Advent Desk, the lots cannot be taken out again. The unit tests load
them inside a transaction and roll it back.

## past-cases.csv

The casebook of the warehouse: 25 cases of earlier seasons (October 2024 to December
2025), each with what went wrong and what was done about it. Six are about suppliers
that delivered late, six about expired lots, five about humidity on the loading dock,
five about baskets that could not be built, three about things Sam logged by hand.

| Column | Meaning |
| --- | --- |
| `CaseId` | `CASE-001` to `CASE-025` |
| `When` | the month it happened, `YYYY-MM` |
| `Kind` | `supplier`, `expiry`, `humidity`, `basket` or `manual`: the sources of an issue in Advent Desk |
| `What` | what went wrong, one sentence |
| `Fix` | what was done about it and how it ended |

Source: written for this project. The suppliers, parts and baskets are the ones of
the contest dataset, which is fictional itself; the events, numbers and fixes are
made up, and they are nobody's real records. The contest dataset starts in 2026, so
it has no history of what was done about a problem, which is what a search for
similar cases needs.

Licence: MIT, like the rest of the repository.

Where it goes: the table `AdventDesk_Data.PastCase`, on every installation, each case
with a vector of its kind and its `What` in a `VECTOR(DOUBLE, 256)` column
([`AdventDesk.Issues.Similar`](../src/AdventDesk/Issues/Similar.cls)). The table
follows the file: a case that changed is replaced, a case the file no longer has is
taken out.

Where it is used: `GET /api/advent-desk/v1/issues/{id}/similar`
([`AdventDesk.API.Issues`](../src/AdventDesk/API/Issues.cls)) ranks the cases against
the issue with IRIS Vector Search and answers with the three most similar ones. The
SCO issues a person closed with a comment are searched together with them.

## Rebuilding

```bash
python3 scripts/build-own-dataset.py
```

`--from` and `--to` choose another period for the humidity history, `--offline`
builds `lots.csv` only. Only the Python standard library is needed. `past-cases.csv`
is not built: edit it by hand and install again.
