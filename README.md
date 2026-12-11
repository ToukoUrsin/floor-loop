# Floor Loop

**TL;DR** Floor Loop turns InterSystems Supply Chain Orchestrator into the list a warehouse floor works from on Monday morning: 7 inbound trucks to keep wrapped because water will form on cold cartons, 62 lots that must not ship, and 9 stores to call because their order will probably be late. SCO's Business KPIs raise one SCO Issue per problem; when someone taps Done on a phone, or scans the line's QR code, the Issue closes and the KPI count drops. The same list prints as a one-page PDF made by IRIS, with QR labels for every lot.

**Live demo:** https://hk-holiday-rush-supply-ch.fly.dev (opens the 09:00 snapshot at once; the live IRIS server wakes up within a minute after a quiet spell)

![Floor Loop on a phone and on a desktop](docs/floor-loop.png)

## Try it in two minutes

1. Open the [live demo](https://hk-holiday-rush-supply-ch.fly.dev). The headline and the six tiles are SCO Business KPI values, read live from IRIS.
2. Under **Monday's list**, tap **Done** on the first truck. The SCO Issue behind it closes and the *trucks to keep wrapped* tile goes from 7 to 6.
3. Tap **Show QR** on a line and scan it with a phone: the phone page has one big **Mark done** button that does the same.
4. Under **Can this lot ship?**, try `b271d9a8`: it expires in 4 days, so the answer is *don't ship, take 1c9129bd instead*. The answer comes from the Next-Expiring Lot API.
5. Under **On paper**, open the floor sheet PDF and the lot labels PDF. Each label's QR code is a GS1 Digital Link that answers *ship / don't ship* when scanned.
6. **Reset the demo** (bottom of the page) re-raises every Issue.

## The problem

The contest dataset is CrunchCo's distribution center in Harrisburg PA on Friday 11 December 2026, with Sam, the warehouse manager, facing three problems: suppliers that deliver late, stock that expires, and humidity. Sam is not going to read a cube. On Monday at 09:00 the floor needs to know what to do first.

Floor Loop answers with one numbered list, trucks first because they arrive first:

| Line | What the floor does | How Floor Loop decides |
|---|---|---|
| **Truck** (7) | Keep the load wrapped for N hours after it arrives | Hourly weather along each truck's route (25 points) gives the cartons' temperature at the dock. If the dock air's dew point is above it, water will form on them. |
| **Lots** (15 items, 62 lots) | Pull the lots that expire within 3 weeks; ship from the named lot | First-expiry-first-out over SCO's inventory, skipping expired lots and lots inside the 21-day window. |
| **Store call** (9) | Call the store before the order is late | 1,000 simulated futures per open order, drawn from how late CrunchCo has shipped before and how long its trucks took. Orders with under 30% odds of arriving by the committed date. |

Why the dew point and not "humidity above 80%": a rule on outdoor relative humidity would flag **48** of the 110 trucks on the road. Water only forms where the cartons are colder than the dew point of the dock air, and that is **7** trucks, by 1.3 to 2.4 °C.

## Contest tasks

| Task | Where in Floor Loop |
|---|---|
| 1. Supplier Performance KPI (Analytics Cube, Business KPI) | Cube `FloorLoopSupplier` on `SC.Data.SupplyShipment`, KPI `FloorLoopSupplierLate`: share of delivered shipments that arrived after the purchase order's committed date, per supplier, with watch (35%) and warning (40%) thresholds. Shown as bars on the page. |
| 2. Next-Expiring Lot API (IRIS REST) | `GET /api/floorloop/fefo/:item?days=21` ([FloorLoop.FEFO](src/cls/FloorLoop/FEFO.cls), ObjectScript and SQL over `SC_Data.ProductInventory`). Returns the lot to ship plus every skipped lot and why. A lot is shippable when it expires *after* today + 21 days; `days` changes the window. |
| 3. Humidity Alerts (Data Integration, Business KPI, Issue Management) | Interoperability production items added to SCO's own production: **FloorLoop Weather Service** (Open-Meteo hourly temperature, humidity and dew point) → **FloorLoop Floor Planner** (business process) → **FloorLoop Issue Operation**, which runs SCO's KPI issue update. KPI `FloorLoopTrucksToHold` raises one SCO Issue per truck that will sweat; `FloorLoopRHAlarmTrucks` keeps the plain humidity > 80% rule for comparison. |
| 4. Warehouse Dashboard (Cube, KPI, Dashboard) | The web page: % of stock expiring, late store orders, store order value by basket, supplier lateness, the three issue KPIs and Monday's list. Five cubes, eight KPIs. |

## How it uses SCO

- **SCO data model.** The organiser's CSVs are loaded into SCO's own `SC_Data` tables (locations, suppliers, orders, shipments, inventory). Nothing is kept in a side database.
- **IRIS BI cubes.** `FloorLoopSupplier`, `FloorLoopTruck`, `FloorLoopLot`, `FloorLoopPromise` and `FloorLoopRevenue` ([src/cls/FloorLoop/Cube](src/cls/FloorLoop/Cube)).
- **Business KPIs.** Eight KPIs created through SCO's KPI API from [data/kpis.json](data/kpis.json). Three are issue KPIs.
- **Issue Management.** SCO raises the Issues itself (`SC.Core.Util.KpiIssueUtil`). Floor Loop closes them with `SC.Core.API.KPI.IssueApiImpl.closeIssueWithComment`, so the Issue's history says who closed it and how.
- **Interoperability.** Three items in `SC.Core.BP.SCDefaultProduction` (above).
- **Embedded Python** for the weather feed, the condensation model, the promise odds, the list text, QR codes ([segno](https://pypi.org/project/segno/)) and the PDFs ([fpdf2](https://pypi.org/project/fpdf2/)): [src/python/floorloop](src/python/floorloop).
- **GS1 Digital Link.** Each lot label's QR is `/01/<GTIN>/10/<lot>`; IRIS answers it ([FloorLoop.GS1](src/cls/FloorLoop/GS1.cls)).

## Does the list beat a simple rule?

The store-call line is the one that could be replaced by a spreadsheet rule, so it was tested against the best date-only rule we found. [analysis/promise_backtest.py](analysis/promise_backtest.py) replays the dataset at three past dates (27 Nov, 1 Dec, 4 Dec) using only what was known on each date: 2,035 open orders, of which 58.7% later missed their committed date. Each method picks the 20% of orders it would call about; how many of those really missed?

| Call list (20% of orders) | Really missed | 95% interval |
|---|---|---|
| Floor Loop odds (simulated from past slips and transit times in SCO) | **87.7%** | 84.8 to 91.6 |
| Best date-only rule (days of slack to the committed date) | 71.5% | 66.6 to 75.7 |
| Already overdue to ship | 68.1% | |
| Not shipped yet | 60.0% | |

Floor Loop's call list is 16.2 points more accurate than the best rule (95% interval 13.0 to 20.9). Ranking quality (AUC) is 0.764 against 0.686. Every number on the page and here comes from [numbers.json](numbers.json), which [analysis/make_numbers.py](analysis/make_numbers.py) writes from the running app and the backtest output.

Limits, plainly:
- The condensation rule is textbook physics (cargo sweats when it is colder than the dew point of the air around it; [Britannia P&I](https://britanniapandi.com/wp-content/uploads/2025/02/Britannia-Loss-Prevention-Insight-Essential-Guide-To-Understanding-Cargo-Ventilation.pdf), [TIS-GDV](https://www.tis-gdv.de/tis_e/containe/klima/klima-htm/)). The carton temperature uses a first-order lag with a 7-hour time constant for outer cartons, from a [measured pallet study](https://oa.upm.es/5314/2/INVE_MEM_2009_69910.pdf); [ASHRAE](https://www.ashrae.org/file%20library/technical%20resources/bookstore/cold-weather-shipping-acclimation-and-best-practices.pdf) gives 24 to 48 hours for acclimation. It has not been checked against real wet cartons.
- The dataset has every arrival at 09:00 and route lengths that do not match transit times, so routes are straight lines from the supplier's city.
- The backtest resamples cases, and an order can appear at more than one date, so the intervals are a little narrow. The 4 December replay has only 266 cases.

## Install

Needs Docker with Compose, about 8 GB of disk for the SCO image and 2 GB of free RAM. No API keys.

```bash
git clone https://github.com/ToukoUrsin/floor-loop.git
cd floor-loop
docker compose up -d --build
```

The build pulls `intersystems/supplychainorchestrator-community:2026.1-1.7.3`, downloads the contest CSVs from [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) at a pinned commit, loads them into SCO, builds the cubes, creates the KPIs, raises the Issues and adds Floor Loop to the production. It takes 5 to 15 minutes, most of it the image pull.

Then open:
- Floor Loop: http://localhost:52773/floorloop/index.html
- Phone page for one line: http://localhost:52773/floorloop/m.html#l=LINE_KEY (the QR codes open this)
- Management Portal: http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC (superuser / SYS)

IRIS Community Edition refuses to start on a machine with more than 20 CPU cores. On such a machine build with `DOCKER_BUILDKIT=0 docker build --cpuset-cpus 0-3 -t floor-loop .` and add `cpuset: "0-3"` under the `iris` service before `docker compose up -d`.

### Install with IPM into an existing SCO

IPM is not part of the SCO image; install it once ([instructions](https://github.com/intersystems/ipm#installing-ipm)) and enable it with `zpm "enable -map -globally"` in %SYS. Then:

```objectscript
zn "SC"
zpm "install floor-loop"
```

or from a clone: `zpm "load /path/to/floor-loop"`. IPM installs the two Python packages from requirements.txt, copies the web and data files to `<mgr>/floorloop` and runs `FloorLoop.Setup`, which downloads the dataset once over HTTPS (about 40 s on a fresh SCO). To redo the setup any time: `do ##class(FloorLoop.Setup).Run()`.

### Weather

The Weather Service has a **Live** setting. Off (the default) it loads the hourly weather snapshot taken on the dataset's day, so every install sees the same Monday. On, it calls Open-Meteo (free, no key) and falls back to the snapshot if the call fails.

## REST API

Base path `/api/floorloop`, JSON unless noted.

| Method | Path | Returns |
|---|---|---|
| GET | `/fefo/:item?days=21` | Next-expiring shippable lot for an item, and the lots skipped. The item can be its id (`PART003`, `part 3`), its name as people say it (`butter cookies`) or its GTIN; `days` takes `21`, `21d` or `3 weeks`. Two matching items get a *did you mean* |
| GET | `/lot/:code` or `/lot?code=` | Ship / don't ship for one lot, and the lot to take instead. Reads the code as the floor types or scans it: `LOT 6af9dd79`, `#eddf1318`, a pasted GS1 link, `(01)…(10)…` or a raw scanner string. A typo gets a *did you mean*; a GTIN that doesn't match the lot gets a warning |
| GET | `/lines` | Monday's list |
| POST | `/lines/:key/done` | Marks a line done and closes its SCO Issues |
| GET | `/dashboard` | All eight KPI values |
| GET | `/kpi/:name` | One KPI, by its name or in words (`trucks to hold`) |
| GET | `/sheet.pdf` | The floor sheet (PDF) |
| GET | `/labels.pdf` | Lot labels with GS1 Digital Link QR codes (PDF) |
| GET | `/qr?d=TEXT` | QR code (SVG) |
| POST | `/reset` | Demo reset: forgets floor actions and re-raises the Issues |
| POST | `/refresh` | What the production's hourly run does |
| GET | `/health`, `/stats` | Status and the counts behind numbers.json |

`GET /01/<GTIN>/10/<lot>` (GS1 Digital Link) redirects a phone to the lot's verdict page, or returns JSON with `Accept: application/json`.

## Bonus table

| Bonus | Added | Proof |
|---|---|---|
| Build Your Own Dataset | + | [data/weather/route-hourly.json](data/weather/route-hourly.json): 27,950 hourly readings (temperature, humidity, dew point) for the warehouse, the 6 supplier cities and 18 points along their routes, from Open-Meteo, loaded into `FloorLoop_Data.WeatherHour` and used for every truck line |
| Embedded Python | + | [src/python/floorloop](src/python/floorloop) and `[ Language = python ]` methods in [Setup.cls](src/cls/FloorLoop/Setup.cls) and [REST.cls](src/cls/FloorLoop/REST.cls) |
| Docker | + | [Dockerfile](Dockerfile), [docker-compose.yml](docker-compose.yml) |
| IPM package | + | [module.xml](module.xml) |
| Online Demo | + | https://hk-holiday-rush-supply-ch.fly.dev |
| Implement a Community Idea | + | [DPI-I-282 PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282): `/api/floorloop/sheet.pdf` prints the IRIS BI KPI values and the list as a PDF made inside IRIS ([pdf.py](src/python/floorloop/pdf.py)) |

## Project layout

```
src/cls/FloorLoop/     ObjectScript: REST API, FEFO, GS1, cubes, setup, production items
src/python/floorloop/  Embedded Python: loader, weather, condensation, promise odds, list, PDF
data/                  KPI definitions and the weather snapshot
web/                   The page and the phone page (static, served by IRIS)
analysis/              Backtest and the script that writes numbers.json
fly/                   How the online demo runs on one small Fly.io machine
```

## Credits and licence

- Dataset: [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) (MIT, InterSystems Corporation), downloaded at install, not stored here.
- Weather: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0).
- Font: [Archivo](https://github.com/google/fonts/tree/main/ofl/archivo) (SIL Open Font License).
- Floor Loop: [MIT](LICENSE).

Built by AI agents (Claude) run by Touko Ursin.
