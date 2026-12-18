# Advent Desk in Tableau

`advent-desk.twb` is a Tableau workbook with one dashboard, "Whom to call". Sam
picks a supplier, looks at how its deliveries went week by week and at its late
shipments one by one, and decides whom to call.

| Sheet | What it shows |
| --- | --- |
| Suppliers | a bar per supplier: its share of late deliveries, the worst on top; the number of deliveries is in the tooltip |
| Weeks | deliveries by the week they arrived in, on time and late |
| Late shipments | the late deliveries one by one, the latest first: committed day, arrived day, days late |

A click on a supplier narrows Weeks and Late shipments to it. A click on the same
bar brings all suppliers back.

The workbook reads the view `AdventDesk_BI.SupplyDeliveries` live, over JDBC, with
the read-only account for BI tools (see
[SQL views for BI tools](../docs/documentation.md#sql-views-for-bi-tools)). There is no data
and no password in the file. On time is blue and late is orange-red, as on the
Superset dashboard.

Tableau Desktop is commercial software with a 14-day trial
(https://www.tableau.com/products/desktop). It is not part of the Docker stack,
and nothing else in Advent Desk needs it. The workbook was opened with Tableau
Desktop 2026.3.

## Opening the workbook

1. Start the stack, from the root of the repository:

   ```bash
   docker compose up -d
   ```

2. Make the account Tableau signs in with. Choose a password:

   ```bash
   docker compose exec -e ADVENT_DESK_BI_PASSWORD='choose one' sco iris session IRIS -U SC '##class(AdventDesk.BI.Views).Reader()'
   ```

   It answers `BI account advent_bi may read the views of AdventDesk_BI`. If
   Superset was started with `scripts/superset.sh`, the account is already there:
   skip this step and take the password from `ADVENT_DESK_BI_PASSWORD` in
   `superset/.env`. Making the account again gives it a new password, and Superset
   would no longer get in with the old one.

3. Give Tableau the JDBC driver of InterSystems IRIS. It is in the SCO image, and
   Tableau looks for drivers in a folder of its own.

   macOS:

   ```bash
   mkdir -p ~/Library/Tableau/Drivers
   ```

   ```bash
   docker compose cp sco:/usr/irissys/dev/java/lib/1.8/intersystems-jdbc-3.10.5.jar ~/Library/Tableau/Drivers/
   ```

   Windows, in a terminal that runs as administrator (the folder is under
   `Program Files`; make it first if it is not there):

   ```
   docker compose cp sco:/usr/irissys/dev/java/lib/1.8/intersystems-jdbc-3.10.5.jar "C:\Program Files\Tableau\Drivers"
   ```

   Start Tableau again if it was open: it reads the folder when it starts.

4. Open `tableau/advent-desk.twb` in Tableau Desktop. It asks for the password of
   `advent_bi`; the address (`jdbc:IRIS://localhost:1972/SC`) and the user name
   are in the workbook. The dashboard "Whom to call" is the first tab.

## Things to know

- The connection is Tableau's "Other Databases (JDBC)" with the dialect SQL92. To
  make such a connection by hand: Connect, To a Server, More, Other Databases
  (JDBC); URL `jdbc:IRIS://localhost:1972/SC`, dialect SQL92, user `advent_bi`.
- Every sheet asks IRIS again; nothing is extracted. The workbook has one data
  source on purpose: the Community Edition of IRIS has few licence units, and the
  desk needs them too.
- The workbook tells Tableau two things about IRIS instead of letting it find them
  out by trial (the `connection-customization` part of the file): to group by the
  columns and not by their position, because IRIS takes `GROUP BY 1` for a constant
  and answers with one row and no error; and not to try temporary tables, because
  the account only reads.
- The stack on another port or machine: change the address in Tableau (Data,
  the data source, Edit Connection), or `JDBC_URL` in `make_workbook.py`.
- The days are timestamps at midnight in the views, shown as a month and a day.
- A shipment number is shown in capital letters: IRIS groups text in upper case
  unless a view says `%EXACT`, and the view does not say it for this column.

## Making the workbook again

`make_workbook.py` writes the workbook. It needs Python 3 and nothing else:

```bash
python3 tableau/make_workbook.py
```

A rerun overwrites `advent-desk.twb`. What was changed by hand in Tableau and
saved into that file is lost then, so a change belongs either in the script or in
a workbook that is no longer generated. `python3 tableau/make_workbook.py --check`
says whether the file is still what the script writes.

The file declares itself the way Tableau Desktop does in the workbooks it saves:
format version 18.1, and a list of the later features it uses
(`document-format-change-manifest`). Tableau checks a workbook against a schema
put together from that list, so an element of a newer feature needs its name in
the list. The unit tests check that every column the workbook reads is in the
view, with the type Tableau expects.
