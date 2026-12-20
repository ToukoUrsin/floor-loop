# Floor Loop

**TL;DR** **The warehouse floor's list, where every line is an InterSystems Supply Chain Orchestrator (SCO) Issue, and for each part to order SCO's scenario analysis has tried every option on its own snapshot of SCO's data. Tap Done, and the pick runs through SCO:** SCO's issue workflow takes it and closes the Issue with your note, Floor Loop's business process (in SCO's production) writes the purchase order into `SC_Data.PurchaseOrder`, and SCO's scenario-analysis run is resolved with the option you picked. **Undo** deletes the order and SCO reopens the same Issue.

**Would Sam use it on a Monday morning in December?** It is the list he works through, not a report about it: 41 lines, each an SCO Issue with the money at stake, on the page, on his phone, on the printed floor sheet (a QR code per line) and in SCO's own Workflow inbox. Done in one is done in all.

**Live demo:** https://hk-holiday-rush-supply-ch.fly.dev (after a quiet spell the page shows the 09:00 snapshot at once while the IRIS server behind it wakes up, which takes under a minute)

**Videos:** [a walkthrough of the live app and SCO's own screens](https://youtu.be/wBSn0UPRQt8) (3:01, the main video; Touko Ursin opens it in his own voice) and [a film](https://youtu.be/eu7kFWOjU0c) (1:33).

### For judges: three minutes

1. Open the live demo. Line 1 is *Order Dark Chocolate Santas by Tue 15 Dec: Office Party Sharing Trays stop Wed 23 Dec*. Its three options (order to 31 Jan, Christmas only, wait) were each tried by SCO's scenario analysis on its own snapshot of SCO's data; the "scenario analysis" link shows SCO's record of the run (SCO's scenario analysis API, through Floor Loop's REST API).
2. Keep **A** and tap **Done**. Under the line Floor Loop lists what SCO did, with the purchase order's number. Check it in SCO's own data API with that number: `curl -u judge:floorloop 'https://hk-holiday-rush-supply-ch.fly.dev/api/SC/scdata/v1/purchaseorders?sourceOrderId=FL-...'`. The Santas chart turns green.
3. Tap **Undo**: the order is gone from SCO's data and the Issue is open again.
4. Sign in to SCO as `judge` / `floorloop`: the [Workflow inbox](https://hk-holiday-rush-supply-ch.fly.dev/csp/sc/_DeepSee.UserPortal.Workflow.zen?$NAMESPACE=SC) has one task per open line, and Done there closes the line on the page too.

### What it does that a dashboard doesn't

- **The pick changes SCO's data.** An order line's Done writes an Open purchase order with one line per weekly delivery; a lot line's *Pull the lots* puts the lots on Hold in `SC_Data.ProductInventory`. Undo takes it back out.
- **SCO's scenario analysis tries each option.** Each option is its own snapshot of SCO's data in SCO's scenario analysis (template `FloorLoopPartOrder`; Floor Loop's impact rules measure each snapshot), and Done resolves the run with the picked snapshot.
- **One list in three places.** Each line is a row on the page, a task in SCO's Workflow inbox and a QR code on the printed floor sheet. Done in one is done in all.
- **It counts shelf life.** For Butter Sugar Cookies a stock count (on hand + trucks + open orders) says covered almost three times over (38,024 for 12,867); the day-by-day replay finds 4,908 short, because 18,894 of the 28,294 on hand expire inside the contest's 21-day window.

### In numbers

- **The Santas:** 970 on the shelf, only 380 can ship; 10,660 short to 31 Jan, 2,988 baskets (USD 170,748 at store prices). SCO's scenario run: *order 10,680 from Harvest Hollow* (USD 34,710) leaves 0 short, and nothing is short in 85% of 200 replays with Harvest Hollow's own past delivery delays; *Christmas only* leaves 10,060 short; *wait* 10,660.
- **The rest of Monday's list** (41 lines, each an SCO Issue a Floor Loop KPI raised): suppliers to call, stores to warn (it ranks the risk better than days left alone: AUC 0.815 against 0.778 on 2,035 past order-cases), lots that must not ship, and trucks to keep wrapped in Monday's damp air (a dew-point model).

![Floor Loop on a phone and on a desktop](docs/floor-loop.png)

## SCO's scenario analysis tries each option

For each part the plan runs short of, Floor Loop starts a run of SCO's scenario analysis module (scsam) with its template **FloorLoopPartOrder** ([FloorLoop.SAM.Order](src/cls/FloorLoop/SAM/Order.cls), [floorloop/sam.py](src/python/floorloop/sam.py)). SCO copies its data into one snapshot per option and lets the option's transformation change only that copy:

| Option (transformation rule) | What it writes into the snapshot | Impact rules SCO records for it |
|---|---|---|
| `FLOrderToJan31` | an Open purchase order to the line's supplier, one line per weekly delivery to 31 Jan | `ShortUnits`: units still short to 31 Jan (the plan replayed day by day on the snapshot, first expiry first, 21-day rule) |
| `FLOrderChristmasOnly` | the same order cut to the deliveries up to 27 Dec | `BasketsLostUSD`: baskets not built, at store prices |
| `FLOrderNothing` | nothing | `OrderUSD`: the order at CrunchCo's own purchase price; `NothingShortPct`: share of 200 replays, each delivery moved by one of the supplier's own past delays, with nothing short |

The validation rule `FLOrderPossible` drops an option with no deliveries or an inactive supplier; SCO's recommendation rule [FloorLoop.SAM.Rule](src/cls/FloorLoop/SAM/Rule.cls) picks fewer units short, then the cheaper order. The impact rules are Floor Loop's code (the same replay the list uses), run by SCO's scenario engine on SCO's snapshot; the options, their numbers and the recommendation are SCO's records (`GET /api/floorloop/scenario/:run` returns the run as SCO's scenario analysis API gives it; the order lines name their run in `facts.sam.run`). Line 1's issue analysis reads the run into options A, B and C (the letters mean the same on every part line: A order to 31 Jan, B Christmas only, C wait; B is left out where no delivery falls before 27 Dec) and names it in SCO's analysis record (`supportingData.scenarioRun`; SCO's own `scenarioAnalysisId` field is left empty, because SCO's issue-analysis status task then waits for a run of its own and never offers the options). **Done** resolves the run with the picked option's snapshot (SCO's `resolvescenarioanalysis`), SCO marks the run Resolved with that snapshot and calls the template's call action, [FloorLoop.SAM.Applied](src/cls/FloorLoop/SAM/Applied.cls), which reports the purchase order the Done wrote into `SC_Data`. **Undo** deletes that order, and the line gets a fresh run. `tools/scenario-check.sh` follows line 1 through all of it on a fresh install.

## Contest tasks

| Task | Where in Floor Loop |
|---|---|
| 1. Supplier Performance KPI (Analytics Cube, Business KPI) | Cube `FloorLoopSupplier` on `SC.Data.SupplyShipment`, KPIs `FloorLoopSupplierOnTime` (the on-time share the task names: delivered shipments that arrived on or before the committed date, per supplier) and `FloorLoopSupplierLate` (the late share, with watch (35%) and warning (40%) thresholds; the page shows this one). SCO's percentage KPIs round the share up (Harvest Hollow 99 of 259 late = 38.2% shows as 39). It feeds the supplier line: cube `FloorLoopSupplierCall` on `SC.Data.Supplier` and issue KPI `FloorLoopSuppliersToCall` raise one SCO Issue per supplier to call. |
| 2. Next-Expiring Lot API (IRIS REST) | `GET /api/floorloop/fefo/:item?days=21` ([FloorLoop.FEFO](src/cls/FloorLoop/FEFO.cls), ObjectScript and SQL over `SC_Data.ProductInventory`). Returns the lot to ship plus every skipped lot and why. A lot is shippable when it expires *after* today + 21 days; `days` changes the window. Issue KPI `FloorLoopLotsToPull` raises one Issue per lot that must not ship. |
| 3. Humidity Alerts (Data Integration, Business KPI, Issue Management) | Data Integration is an Interoperability pipeline in SCO's own production (business service, business process, business operation): **FloorLoop Weather Feed** (Open-Meteo hourly temperature, humidity and dew point for the DC and 24 points on the supplier routes, stored in `FloorLoop_Data.WeatherHour`) → **FloorLoop Floor Planner** → **FloorLoop Issue Operation**, which runs SCO's KPI issue update. Issue KPI `FloorLoopDampAir` raises an SCO Issue on the DC's location when damp air is coming; `FloorLoopTrucksToHold` raises one per truck that will sweat. `FloorLoopRHAlarmTrucks` keeps the plain humidity > 80% rule for comparison. |
| 4. Warehouse Dashboard (Cube, KPI, Dashboard) | IRIS BI dashboard `FloorLoop/Sam` (eight pivots over the Floor Loop cubes, including order value by basket and late store orders, [FloorLoop.BI.Dashboards](src/cls/FloorLoop/BI/Dashboards.cls)), shown read-only at `/floorloop/bi.html`. The web page shows the same KPIs as tiles and bars: % of stock that can't ship, late store orders, order value by basket, supplier lateness, the humidity chart and the list. Eight cubes, thirteen KPIs. |

## Community Idea: PDF reports for IRIS BI

[DPI-I-282](https://ideas.intersystems.com/ideas/DPI-I-282) asks to "organize widgets on a list or several, and then print this view in a PDF file". `GET /api/floorloop/dashboard.pdf?name=Folder/Name.dashboard` does that for any saved IRIS BI dashboard: [FloorLoop.BI.Print](src/cls/FloorLoop/BI/Print.cls) opens the dashboard definition, runs every pivot widget's MDX through `%DeepSee.ResultSet` at print time and [pdf.py](src/python/floorloop/pdf.py) lays the results out on A4, in reading order: chart widgets as bars plus their numbers, table widgets as tables, the MDX under each. No Java or print server. `dashboard.json` returns the same data. KPI widgets (scorecards, meters) print as a table of the KPI's series, run at print time; other widget types are listed, not drawn. The public demo keeps the last print of each dashboard and makes a fresh one in the background, so the PDF you get can be a few minutes old; its footer says when it was printed. A wrong name lists the dashboards that exist. The idea also says the export should be built inside the DeepSeeWeb ecosystem; Floor Loop's export runs on IRIS BI's own saved dashboards through its REST API and is not a DeepSeeWeb plugin, so whether this counts for the bonus is the experts' call.

The idea's other half, organising the widgets: the [IRIS BI page](https://hk-holiday-rush-supply-ch.fly.dev/floorloop/bi.html) has a **report builder**. It lists every saved dashboard and its widgets (`GET /api/floorloop/dashboards.json`); add widgets from any of them, move them up and down, put page breaks where you want them, give the report a title, and **Print this report as PDF** (`GET /api/floorloop/report.pdf?w=FloorLoop/Sam.dashboard:3,|,FloorLoop/Sam.dashboard:1&title=...`, each widget named by its dashboard and its place in reading order, `|` for a new page). The page address keeps the report, so it can be bookmarked or shared.

## Install

Needs Docker with Compose, about 8 GB of disk for the SCO image and 2 GB of free RAM. No API keys.

```bash
git clone https://github.com/ToukoUrsin/floor-loop.git
cd floor-loop
docker compose up -d --build
```

The build pulls `intersystems/supplychainorchestrator-community:2026.1-1.7.3`, downloads the contest CSVs from [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) at a pinned commit, loads them into SCO, builds the cubes, creates the KPIs, raises the Issues, imports the BI dashboard and adds Floor Loop to the production. It takes 5 to 15 minutes, most of it the image pull.

Then open:
- Floor Loop: http://localhost:52773/floorloop/index.html
- IRIS BI dashboard: http://localhost:52773/floorloop/bi.html
- Phone page for one line: http://localhost:52773/floorloop/m.html#l=LINE_KEY (the QR codes open this)
- Management Portal: http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC (superuser / SYS)

IRIS Community Edition refuses to start on a machine with more than 20 CPU cores. On such a machine build with `DOCKER_BUILDKIT=0 docker build --cpuset-cpus 0-3 -t floor-loop .` and add `cpuset: "0-3"` under the `iris` service before `docker compose up -d`.

### Install with IPM into an existing SCO

IPM is not part of the SCO image; install it once ([instructions](https://github.com/intersystems/ipm#installing-ipm)) and enable it with `zpm "enable -map -globally"` in %SYS. Then, from a clone:

```objectscript
zn "SC"
zpm "load /path/to/floor-loop"
```

IPM installs the two Python packages from requirements.txt, copies the web and data files to `<mgr>/floorloop` and runs `FloorLoop.Setup`, which downloads the dataset once over HTTPS (about 40 s on a fresh SCO). To redo the setup any time: `do ##class(FloorLoop.Setup).Run()`.

### The whole check in one script

`tools/clean-install-check.sh` does everything below from a fresh clone: `docker compose up -d --build` (with `FL_NOCACHE=1`, every layer rebuilt), `Verify()`, the REST API, line 1's Done with option A that raises the purchase order in SCO and replays the plan with it, and the store-call backtest rerun from the contest CSVs. [logs/clean-install.txt](logs/clean-install.txt) is its last run, on the commit it names, in a fresh 4-core sandbox with no Docker cache: SCO image pulled, built and started in 240 s, up after 250 s, ALL OK, purchase order raised with nothing short after it, backtest reproduced (97.1%, 95.1%, 87.7%).

### Check the install

In an IRIS terminal in the SC namespace (`docker compose exec iris iris session IRIS -U SC` for the Docker install):

```objectscript
do ##class(FloorLoop.Setup).Verify()
```

It prints one line per check and ends with `ALL OK`: the dataset in `SC_Data`, the stored weather, the eight cubes with their fact counts, the thirteen KPIs with their values, the open Issues per issue KPI (3, 4, 1, 7, 62, 29 and 1 on the contest data), the SCO issue analyses, the BI dashboard, the nine production items and the four web applications.

### Weather

The Weather Feed has a **Live** setting. Off (the default) it loads the hourly Open-Meteo data bundled in [data/weather](data/weather) (fetched 11 Dec 2026 01:44 UTC: observed hours up to then, forecast after), so every install sees the same Monday. On, it calls Open-Meteo every hour (free, no key) and falls back to the bundled data if the call fails.

## Bonus table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | [data/weather/route-hourly.json](data/weather/route-hourly.json): 27,950 hourly readings (temperature, humidity, dew point) for the DC, the 6 supplier cities and 18 points along their routes, from Open-Meteo, loaded into `FloorLoop_Data.WeatherHour`; it drives the damp-air and truck lines | + |
| Embedded Python | [src/python/floorloop](src/python/floorloop) and `[ Language = python ]` methods in [Setup.cls](src/cls/FloorLoop/Setup.cls) and [REST.cls](src/cls/FloorLoop/REST.cls) | + |
| Docker | [Dockerfile](Dockerfile), [docker-compose.yml](docker-compose.yml) | + |
| IPM package | [module.xml](module.xml); check with `do ##class(FloorLoop.Setup).Verify()` | + |
| Online Demo | https://hk-holiday-rush-supply-ch.fly.dev | + |
| Find a bug in Supply Chain Orchestrator (first) | [sco-bug-reports #109](https://github.com/intersystems-community/sco-bug-reports/issues/109): issue analysis never leaves `running custom bp` when the analysis process sets `scenarioAnalysisId` | + |
| Find a bug in Supply Chain Orchestrator (second) | [sco-bug-reports #110](https://github.com/intersystems-community/sco-bug-reports/issues/110): `completeissueworkflow` stores the comment HTML-escaped in `resolutionNote` | + |
| First Article on Developer Community | [Wiring SCO scenario analysis into an Issue workflow: what worked and what broke](https://community.intersystems.com/post/wiring-sco-scenario-analysis-issue-workflow-what-worked-and-what-broke) | + |
| Video on YouTube | A walkthrough (3:01; Touko Ursin opens it in his own voice) of the live app and SCO's own screens: line 1, the Dark Chocolate Santas the plan runs short of, the options SCO's issue analysis gives, the order and Done, what SCO did (the Issue closed, the purchase order in SCO's data API, Message Viewer and Visual Trace) and the plan replayed with the order; then the rest of the list, the store-call backtest, the lot check, the floor sheet and phone, the Workflow inbox and the BI dashboard PDF. And a film (1:33). [Walkthrough](https://youtu.be/wBSn0UPRQt8), [film](https://youtu.be/eu7kFWOjU0c) | + |
| Implement a Community Idea | [DPI-I-282 PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282): `/api/floorloop/dashboard.pdf` prints the pivot and KPI widgets of any IRIS BI dashboard, and the report builder on the IRIS BI page puts widgets from any dashboards on your own list and pages and prints it ([above](#community-idea-pdf-reports-for-iris-bi)); built on IRIS BI's own dashboards, not inside DeepSeeWeb as the idea asks | + |
| Complete the Survey | The contest's SCO participant questionnaire, filled in on 20 Dec 2026 | + |

## More

The details are in [docs/HOW.md](docs/HOW.md): [the full tour](docs/HOW.md#the-full-tour), [every kind of line and how Floor Loop decides it](docs/HOW.md#the-problem), [how it uses SCO](docs/HOW.md#how-it-uses-sco), [does it beat a simple rule?](docs/HOW.md#does-it-beat-a-simple-rule) (the backtests), [the REST API](docs/HOW.md#rest-api) and [the folders](docs/HOW.md#project-layout).

## Credits and licence

- Dataset: [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) (MIT, InterSystems Corporation), downloaded at install, not stored here.
- Weather: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0).
- Font: [Archivo](https://github.com/google/fonts/tree/main/ofl/archivo) (SIL Open Font License).
- Floor Loop: [MIT](LICENSE).

Built by AI agents (Claude) run by Touko Ursin.
