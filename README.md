# Floor Loop

**TL;DR** **Tap Done on the warehouse floor's list, and InterSystems Supply Chain Orchestrator (SCO) does the work:** SCO's issue workflow closes the Issue with your note, writes the purchase order into `SC_Data.PurchaseOrder` and resolves SCO's own scenario-analysis run with the option you picked. **Undo** deletes the order and SCO reopens the same Issue.

**Live demo:** https://hk-holiday-rush-supply-ch.fly.dev (after a quiet spell the page shows the 09:00 snapshot at once while the IRIS server behind it wakes up, which takes under a minute)

**Videos:** a walkthrough of the live app and SCO's own screens (2:39, the main video) and a film (1:31); both go on YouTube at submission and their links replace this line.

### For judges: three minutes

1. Open the live demo. Line 1 is *Order Dark Chocolate Santas by Tue 15 Dec: Office Party Sharing Trays stop Wed 23 Dec*. Its three options (order to 31 Jan, Christmas only, wait) were each tried by SCO's scenario analysis on its own snapshot of SCO's data; the "scenario analysis" link opens SCO's run.
2. Keep **A** and tap **Done**. Under the line Floor Loop lists what SCO did, with the purchase order's number. Check it in SCO's own data API: `curl -u judge:floorloop https://hk-holiday-rush-supply-ch.fly.dev/api/SC/scdata/v1/purchaseorders` (its `sourceOrderId` starts with `FL-`). The Santas chart turns green.
3. Tap **Undo**: the order is gone from SCO's data and the Issue is open again.
4. Sign in to SCO as `judge` / `floorloop`: the [Workflow inbox](https://hk-holiday-rush-supply-ch.fly.dev/csp/sc/_DeepSee.UserPortal.Workflow.zen?$NAMESPACE=SC) has one task per open line, and Done there closes the line on the page too.

### What it does that a dashboard doesn't

- **The pick changes SCO's data.** An order line's Done writes an Open purchase order with one line per weekly delivery; a lot line's *Pull the lots* puts the lots on Hold in `SC_Data.ProductInventory`. Undo takes it back out.
- **SCO prices the options.** Each option is a snapshot in SCO's scenario analysis (template `FloorLoopPartOrder`), and Done resolves the run with the picked snapshot.
- **One list in three places.** Each line is a row on the page, a task in SCO's Workflow inbox and a QR code on the printed floor sheet. Done in one is done in all.
- **It counts shelf life.** For Butter Sugar Cookies a stock count (on hand + trucks + open orders) says covered almost three times over (38,024 for 12,867); the day-by-day replay finds 4,908 short, because 18,894 of the 28,294 on hand expire inside the contest's 21-day window.

### In numbers

- **The Santas:** 970 on the shelf, only 380 can ship; 10,660 short to 31 Jan, 2,988 baskets (USD 170,748 at store prices). SCO's scenario run: *order 10,680 from Harvest Hollow* (USD 34,710) leaves 0 short, and nothing is short in 85% of 200 replays with Harvest Hollow's own past delivery delays; *Christmas only* leaves 10,060 short; *wait* 10,660.
- **The rest of Monday's list** (41 lines, each an SCO Issue a Floor Loop KPI raised): suppliers to call, stores to warn (it ranks the risk better than days left alone: AUC 0.815 against 0.778 on 2,035 past order-cases), lots that must not ship, and trucks to keep wrapped in Monday's damp air (a dew-point model).

![Floor Loop on a phone and on a desktop](docs/floor-loop.png)

## The full tour

1. Open the [live demo](https://hk-holiday-rush-supply-ch.fly.dev). Line 1 is **Order Dark Chocolate Santas by Tue 15 Dec: Office Party Sharing Trays stop Wed 23 Dec**. Its options are in SCO's issue analysis of the Issue (Floor Loop's BPL process writes them into SCO's analysis record), and each was tried by SCO's scenario analysis on its own snapshot of SCO's data (the "scenario analysis" link opens SCO's run: one snapshot per option, its impacts and SCO's recommendation): *A Order 10,680 from Harvest Hollow* (recommended by SCO's rule: fewest units short, then the cheaper order; USD 34,710 at CrunchCo's own purchase price, in weekly deliveries from Mon 21 Dec (ordered on the data's Friday, 9 in 10 of Harvest Hollow's orders reached the dock within 8 days), so every case still has 21 days of shelf life when it ships), *B Order Christmas only* (600, USD 1,950: the December deliveries; 10,060 still short to 31 Jan), *C Wait* (2,988 baskets not built, USD 170,748 at store prices). Harvest Hollow Nut Co. is the fastest supplier that is not on today's call list: its orders reached the dock within 8 days 9 times in 10 over 259 deliveries (every supplier in CrunchCo's data ships every part).
2. Keep **A**, type a note if you like, tap **Done**. Under the line Floor Loop lists what SCO did, as SCO records it: the workflow took option A, SCO closed the Issue with your note (`SC_Data.Issue`), an Open purchase order to Harvest Hollow with one line per weekly delivery is in `SC_Data.PurchaseOrder`, SCO's scenario run is resolved with option A's snapshot (SCO marks the run Resolved with that snapshot and calls Floor Loop's call action, which records the purchase order), and the Visual Trace shows each step. The plan chart replays with the order: no Santas short to 31 Jan if the deliveries land on the dates asked; replayed 200 times with Harvest Hollow's own past delivery delays (each delivery late or early by a delay drawn from its past deliveries), nothing is short in 85% of runs, 62 Santas short on average. **Undo** deletes the order, puts the line back, and SCO reopens the same Issue; SCO's issue analysis gives the options again within about a minute, from a fresh run of SCO's scenario analysis (a Done before they are back answers "still working out this line's options" and changes nothing; once they are back it closes as usual). The supplier, store, lot, damp-air and truck lines are below; open any of them for its options (a supplier line's *Order from the backup* also raises a purchase order; a lot line's *Pull the lots* puts its lots on Hold in `SC_Data.ProductInventory`; an option that fixes nothing closes the Issue as *Risk accepted*).
3. Look at **Humidity at the Harrisburg DC**: 29 hours of damp air from Monday 01:00. The **Damp air** line says what to do about it; the **Truck** lines name the loads that will sweat.
4. In **Can this lot ship?** try `b271d9a8` (expires in 4 days: *don't ship, take 1c9129bd*) or just `candy canes` (the lot to ship next).
5. Under **Check it in SCO**, open every Floor Loop Issue as SCO stores it, the **IRIS BI dashboard**, and **Print as PDF**. Below it, the report builder takes widgets from any saved dashboard, in your order and on your pages, and prints them as one PDF.
6. **QR** on any line opens the phone page; the floor sheet and lot label PDFs are under **On paper**.
7. **SCO itself.** Sign in as `judge` / `floorloop`. The [Workflow inbox](https://hk-holiday-rush-supply-ch.fly.dev/csp/sc/_DeepSee.UserPortal.Workflow.zen?$NAMESPACE=SC) lists one task per open line for the role *FloorLoop Floor*; pick one, **Accept**, type a **Note** if you like, then **Done**, and the line turns done on the page with *by judge in SCO's Workflow inbox* in the Issue's resolution note. SCO's [Message Viewer](https://hk-holiday-rush-supply-ch.fly.dev/csp/sc/EnsPortal.MessageViewer.zen?$NAMESPACE=SC) shows each run of the production (click a session for its Visual Trace: Weather Feed → Floor Planner → Issue Operation, and for each line Floor Planner → Floor Tasks → Floor, then Floor Tasks → Issue Operation once the task is done; each line's issue analysis is its own session: Queue Issue Analysis → Run Issue Analysis → FloorLoop Line Analysis → FloorLoop Issue Options, and `/api/floorloop/issues?line=KEY` links its trace). The production runs hourly while IRIS is up (the Weather Feed's Call Interval is 3600 s), but the demo machine sleeps when nobody uses it, so there are few sessions; `curl -X POST https://hk-holiday-rush-supply-ch.fly.dev/api/floorloop/refresh` starts a run now, SCO's own data API lists the Issues: `curl -u judge:floorloop https://hk-holiday-rush-supply-ch.fly.dev/api/SC/scdata/v1/issues`. Apart from the inbox the role can only read; the demo image disables SuperUser, _SYSTEM and Admin.

On the public demo a line marked done reopens by itself after 10 minutes, so the next visitor finds the full list. **Reopen every line** at the bottom does it at once.

## SCO's scenario analysis tries each option

For each part the plan runs short of, Floor Loop starts a run of SCO's scenario analysis module (scsam) with its template **FloorLoopPartOrder** ([FloorLoop.SAM.Order](src/cls/FloorLoop/SAM/Order.cls), [floorloop/sam.py](src/python/floorloop/sam.py)). SCO copies its data into one snapshot per option and lets the option's transformation change only that copy:

| Option (transformation rule) | What it writes into the snapshot | Impact rules SCO records for it |
|---|---|---|
| `FLOrderToJan31` | an Open purchase order to the line's supplier, one line per weekly delivery to 31 Jan | `ShortUnits`: units still short to 31 Jan (the plan replayed day by day on the snapshot, first expiry first, 21-day rule) |
| `FLOrderChristmasOnly` | the same order cut to the deliveries up to 27 Dec | `BasketsLostUSD`: baskets not built, at store prices |
| `FLOrderNothing` | nothing | `OrderUSD`: the order at CrunchCo's own purchase price; `NothingShortPct`: share of 200 replays, each delivery moved by one of the supplier's own past delays, with nothing short |

The validation rule `FLOrderPossible` drops an option with no deliveries or an inactive supplier; SCO's recommendation rule [FloorLoop.SAM.Rule](src/cls/FloorLoop/SAM/Rule.cls) picks fewer units short, then the cheaper order. The impact rules are Floor Loop's code (the same replay the list uses), run by SCO's scenario engine on SCO's snapshot; the options, their numbers and the recommendation are SCO's records (`GET /api/floorloop/scenario/:run` returns the run as SCO's scenario analysis API gives it; the order lines name their run in `facts.sam.run`). Line 1's issue analysis reads the run into options A, B and C and names it in SCO's analysis record (`supportingData.scenarioRun`; SCO's own `scenarioAnalysisId` field is left empty, because SCO's issue-analysis status task then waits for a run of its own and never offers the options). **Done** resolves the run with the picked option's snapshot (SCO's `resolvescenarioanalysis`), SCO marks the run Resolved with that snapshot and calls the template's call action, [FloorLoop.SAM.Applied](src/cls/FloorLoop/SAM/Applied.cls), which reports the purchase order the Done wrote into `SC_Data`. **Undo** deletes that order, and the line gets a fresh run. `tools/scenario-check.sh` follows line 1 through all of it on a fresh install.

## The problem

The contest dataset is CrunchCo's distribution center in Harrisburg PA on Friday 11 December 2026, 09:00. Sam, the warehouse manager, has three problems: suppliers that deliver late, stock that expires, and humidity. Sam is not going to read a cube. The floor needs to know what to do first, and what it is worth.

Floor Loop answers with one numbered list. Today's calls and floor work come first, then Monday:

<details><summary>Every kind of line, what the floor does and how Floor Loop decides</summary>


| Line | What the floor does | How Floor Loop decides |
|---|---|---|
| **Order a part** (3 parts) | Order the part before the last day an order can land; Done raises the purchase order in SCO | Day by day to 31 Jan, per part: open store orders on their committed ship day (they wait if short) and the demand plan spread over its days, netted of the store orders already booked in each plan period (a planned basket can wait 3 days for its parts, then it is not built), exploded through the BOM. Stock is used first-expiry-first, and a lot counts only while it has more than 21 days of shelf life (task 2's rule). Trucks on the road arrive at their ETA, open purchase orders on their requested date; new stock gets the longest shelf life any lot of that part has today. The order goes to the supplier with the shortest 90th-percentile order-to-dock time in CrunchCo's past deliveries that is not on today's call list, in weekly deliveries matched to the shortfall. Floor Loop's own orders are left out of the line and counted in the "after" replay. The order is then replayed 200 times, each delivery shifted by a delay drawn from that supplier's past deliveries (actual minus requested arrival in `SC_Data.SupplyShipment`), for the odds of nothing short. |
| **Call supplier** (4) | Call the supplier, ask for firm dates; if they can't confirm, the line names the backup | A truck is late when its ETA is after the date agreed on the purchase order. Floor Loop calls only when a late truck carries a part the DC can't cover for store orders due within 7 days, or when 2 or more of the supplier's trucks are late. The backup is the supplier with the lowest late share that is not on today's call list (all six ship all 16 parts); when it is late more often than the supplier itself, the line says a firm date is the better outcome. Trucks past their ETA with no arrival in SCO are counted as *check receiving first*, not as late. |
| **Call store** (10 stores, 29 orders) | Call the store: offer a new date or a split delivery | The 20% of the 149 orders due in the next 7 days with the fewest days left to the committed delivery date, leaving out orders whose odds of arriving on time are 90% or more; equal days left are ordered by the odds. The odds: 1,000 simulated futures per open order, drawn from how late CrunchCo has shipped before and how long its trucks took. |
| **Late orders** (89 past the date; 6 of them left the DC in part, so they count in two groups) | Pick the 10 late orders that stock covers before anything else; ask the carriers about the 69 whose truck is past its ETA with no arrival in SCO | Store orders past their committed delivery date and not closed in SCO. The lines that never left the DC get the stock that can ship first, oldest due date first. A shipment past its ETA with no arrival recorded is one to confirm (SCO has arrivals for 3,934 of the 4,204 store shipments); the 16 still on the road are listed with their ETA. |
| **Pull lots** (15 items, 62 lots) | Pull the named lots; ship from the lot the line names | First-expiry-first-out over SCO's inventory. Stores need 21 days of shelf life, so lots expiring within 21 days must not ship. |
| **Damp air** (Monday) | Keep dock doors shut between trucks, keep cookies and chocolate away from the doors | Open-Meteo hourly humidity and dew point at the DC. A damp spell is 3 or more hours at 85% RH or more whose air, warmed to the DC's 15 °C, is still 65% RH or more. Monday: 29 hours, dew point up to 13.2 °C, 89% RH indoors. A humid but cold spell is shown as harmless. |
| **Truck** (7, Monday) | Leave the stretch wrap on for N hours after it arrives | Hourly weather along each truck's route (25 points) gives the cartons' temperature at the dock. Water forms on them when the dock air's dew point is above it. |

Every line shows the money at stake: for a part line, the baskets the plan can't build, at store prices (a basket short of two parts counts on both lines, so part lines overlap and are never added up); late cargo and store orders waiting for a short part at purchase price (from SCO's purchase order lines), store order value (for late orders: those to ship now or to confirm), stock at purchase price. Within each part the biggest money comes first; supplier calls about a part the DC is short of come before the rest.

Why the dew point and not "humidity above 80%": water only forms where the cartons are colder than the dew point of the dock air. That is **7** of the 62 trucks still on the road (shipped, due from Fri 11 Dec 09:00 on), all due Monday, by 1.3 to 2.4 °C. A rule on outdoor relative humidity at each truck's arrival hour flags **15**: the same 7, plus 8 arriving Friday 09:00 in humid air whose cartons are 0.1 to 1.0 °C warmer than its dew point. On Monday the two agree, and on this data the 7 are exactly the trucks that arrive in Monday's damp spell; what the dew point adds is how long to keep each load wrapped (the margin and wrap hours on each line), and a quiet alarm on humid days that are not cold enough to wet a carton. Carton temperatures come from a heat model over the route's hourly weather, not from sensors.

</details>

## Contest tasks

| Task | Where in Floor Loop |
|---|---|
| 1. Supplier Performance KPI (Analytics Cube, Business KPI) | Cube `FloorLoopSupplier` on `SC.Data.SupplyShipment`, KPIs `FloorLoopSupplierOnTime` (the on-time share the task names: delivered shipments that arrived on or before the committed date, per supplier) and `FloorLoopSupplierLate` (the late share, with watch (35%) and warning (40%) thresholds; the page shows this one). SCO's percentage KPIs round the share up (Harvest Hollow 99 of 259 late = 38.2% shows as 39). It feeds the supplier line: cube `FloorLoopSupplierCall` on `SC.Data.Supplier` and issue KPI `FloorLoopSuppliersToCall` raise one SCO Issue per supplier to call. |
| 2. Next-Expiring Lot API (IRIS REST) | `GET /api/floorloop/fefo/:item?days=21` ([FloorLoop.FEFO](src/cls/FloorLoop/FEFO.cls), ObjectScript and SQL over `SC_Data.ProductInventory`). Returns the lot to ship plus every skipped lot and why. A lot is shippable when it expires *after* today + 21 days; `days` changes the window. Issue KPI `FloorLoopLotsToPull` raises one Issue per lot that must not ship. |
| 3. Humidity Alerts (Data Integration, Business KPI, Issue Management) | Interoperability items added to SCO's own production: **FloorLoop Weather Feed** (Open-Meteo hourly temperature, humidity and dew point for the DC and 24 points on the supplier routes, stored in `FloorLoop_Data.WeatherHour`) → **FloorLoop Floor Planner** → **FloorLoop Issue Operation**, which runs SCO's KPI issue update. Issue KPI `FloorLoopDampAir` raises an SCO Issue on the DC's location when damp air is coming; `FloorLoopTrucksToHold` raises one per truck that will sweat. `FloorLoopRHAlarmTrucks` keeps the plain humidity > 80% rule for comparison. |
| 4. Warehouse Dashboard (Cube, KPI, Dashboard) | IRIS BI dashboard `FloorLoop/Sam` (six pivots over the Floor Loop cubes, [FloorLoop.BI.Dashboards](src/cls/FloorLoop/BI/Dashboards.cls)), shown read-only at `/floorloop/bi.html`. The web page shows the same KPIs as tiles and bars: % of stock that can't ship, late store orders, order value by basket, supplier lateness, the humidity chart and the list. Eight cubes, thirteen KPIs. |

## How it uses SCO

- **SCO data model.** The organiser's CSVs are loaded into SCO's own `SC_Data` tables (locations, suppliers, orders, shipments, inventory). Floor Loop's own tables hold only what it computes (weather hours, truck verdicts, supplier calls, damp spells, the floor's actions).
- **IRIS BI cubes.** `FloorLoopPartOrder`, `FloorLoopSupplier`, `FloorLoopSupplierCall`, `FloorLoopSite`, `FloorLoopTruck`, `FloorLoopLot`, `FloorLoopPromise` and `FloorLoopRevenue` ([src/cls/FloorLoop/Cube](src/cls/FloorLoop/Cube)).
- **Business KPIs.** Thirteen KPIs created through SCO's KPI API from [data/kpis.json](data/kpis.json). Seven are issue KPIs.
- **Issue Management.** SCO raises the Issues itself (`SC.Core.Util.KpiIssueUtil`). Done closes them with a resolution note that says what was done, the option picked, your note and who did it: the Issue SCO analysed goes through SCO's issue workflow (below, resolution *bpl*), the line's other Issues through `SC.Core.API.KPI.IssueApiImpl.closeIssueWithComment` (resolution *manual*).
- **Issue analysis and its workflow.** Each open line gets one SCO issue analysis, run by SCO's own *Queue Issue Analysis* and *Run Issue Analysis* items through `IssueApiImpl.RunIssueAnalysis` (the call behind `POST /api/SC/scbi/v1/runissueanalysis/:uid`). The Issue names **FloorLoop Line Analysis** as its business process ([LineAnalysis.cls](src/cls/FloorLoop/Interop/LineAnalysis.cls), BPL on `SC.Core.BP.IssueContext`), which writes the root cause, the impact and the recommendation on SCO's analysis record and adds SCO action scenarios: option A is what the line says to do, the others are the real alternatives. A supplier line's options each carry a cost and a time computed from CrunchCo's data in SCO: the call is free and keeps the late truck's ETA; ordering from the backup costs the shortfall at CrunchCo's own purchase price (the backup's price is not in the data) and takes the backup's median door-to-door days, and that option is marked not feasible when it would land after the store orders' date; waiting costs the expected loss, the supplier's late share times the store orders waiting on the part. Other lines give the money at stake if nobody acts (for a truck, the value of the stock exposed to condensation, not a loss). It then waits in SCO's issue workflow (Issue and analysis status *workflow*) on a task for the role *FloorLoop Issue Options*. Done sends the floor's pick through SCO's `IssueApiImpl.CompleteWorkflow` (the call behind `POST /api/SC/scbi/v1/completeissueworkflow/:uid`); the process records the chosen option and reports it with `IssueUtil.WorkflowActionStatus`, and SCO closes the Issue. An option that changes stock is carried out in SCO's data by the same process ([act.py](src/python/floorloop/act.py)): a part line's *Order* (or *Order Christmas only*) inserts an Open `SC_Data.PurchaseOrder` to the fastest supplier with one `PurchaseOrderLine` per weekly delivery, each with its own requested delivery date, and replays the plan with it; *Order from* the backup inserts an Open `SC_Data.PurchaseOrder` with its `PurchaseOrderLine` rows (source *Floor Loop*), *Pull the lots* sets each lot's `SC_Data.ProductInventory.status` to Hold (*Ship the in-date ones anyway* holds only the expired ones), and the analysis record's status message names what changed; Undo and the demo reset delete the order or restore each lot's status. Calls, wraps and keeping doors shut are things people do, so those options only close the Issue. SCO's workflow call takes about 5 s, so it runs in its own process: Done closes the Issues and turns the line done first (a few seconds on the 512 MB demo machine), and the order or hold appears on the line a few seconds later. Floor Loop sets the Queue Issue Analysis service to poll every second (SCO starts one queued analysis per poll), and while its analyses start it runs SCO's own status check (`SC.Core.Tasks.CheckIssueAnalysisStatus`, which SCO's master task runs once a minute) every 2 s, so a fresh list of 41 lines is analysed in a minute or two (the three parts to order wait for their SCO scenario runs, a few seconds each). `GET /api/floorloop/issues` lists the Floor Loop Issues straight from `SC_Data.Issue`.
- **Interoperability.** Nine items in `SC.Core.BP.SCDefaultProduction`: the three above, the issue analysis process and its option tasks (**FloorLoop Line Analysis**, **FloorLoop Issue Options**), and the Workflow loop. **FloorLoop Floor Tasks** is a BPL process ([FloorTasks.cls](src/cls/FloorLoop/Interop/FloorTasks.cls)): for each open line it sends an `EnsLib.Workflow.TaskRequest` to **FloorLoop Floor** (an `EnsLib.Workflow.Operation`, so a task in that role's inbox), waits for it, and when the action is *Done* sends **FloorLoop Issue Operation** a `CloseLine` request that closes the line's SCO Issues. **FloorLoop Line Feed** hands it the lines again after a reset. Done on the page or phone completes the open task through `EnsLib.Workflow.Engine.CompleteTask`, so the two never disagree. **FloorLoop Demo Reopen** (public demo only, every minute) opens lines marked done more than 10 minutes ago again; it does nothing unless `FLOORLOOP_REOPEN_MINUTES` or `^FloorLoop("reopenMinutes")` is set.
- **IRIS BI.** The `FloorLoop/Sam` dashboard, a view-only web application for it (`/bi`, whose role holds only `%DeepSee_Portal` use and the SC database: no Analyzer, no Architect, no edits), and the dashboard PDF printer.
- **Embedded Python** for the weather feed, the condensation and damp-air models, the supplier calls, the promise odds, the list text, QR codes ([segno](https://pypi.org/project/segno/)) and the PDFs ([fpdf2](https://pypi.org/project/fpdf2/)): [src/python/floorloop](src/python/floorloop).
- **GS1 Digital Link.** Each lot label's QR is `/01/<GTIN>/10/<lot>`; IRIS answers it ([FloorLoop.GS1](src/cls/FloorLoop/GS1.cls)). The dataset has no GTINs, so the labels use illustrative ones on GS1's demo prefix 952.

## Community Idea: PDF reports for IRIS BI

[DPI-I-282](https://ideas.intersystems.com/ideas/DPI-I-282) asks to "organize widgets on a list or several, and then print this view in a PDF file". `GET /api/floorloop/dashboard.pdf?name=Folder/Name.dashboard` does that for any saved IRIS BI dashboard: [FloorLoop.BI.Print](src/cls/FloorLoop/BI/Print.cls) opens the dashboard definition, runs every pivot widget's MDX through `%DeepSee.ResultSet` at print time and [pdf.py](src/python/floorloop/pdf.py) lays the results out on A4, in reading order: chart widgets as bars plus their numbers, table widgets as tables, the MDX under each. No Java or print server. `dashboard.json` returns the same data. KPI widgets (scorecards, meters) print as a table of the KPI's series, run at print time; other widget types are listed, not drawn. The public demo keeps the last print of each dashboard and makes a fresh one in the background, so the PDF you get can be a few minutes old; its footer says when it was printed. A wrong name lists the dashboards that exist.

The idea's other half, organising the widgets: the [IRIS BI page](https://hk-holiday-rush-supply-ch.fly.dev/floorloop/bi.html) has a **report builder**. It lists every saved dashboard and its widgets (`GET /api/floorloop/dashboards.json`); add widgets from any of them, move them up and down, put page breaks where you want them, give the report a title, and **Print this report as PDF** (`GET /api/floorloop/report.pdf?w=FloorLoop/Sam.dashboard:3,|,FloorLoop/Sam.dashboard:1&title=...`, each widget named by its dashboard and its place in reading order, `|` for a new page). The page address keeps the report, so it can be bookmarked or shared.

## Does it beat a simple rule?

**Parts to order.** The simple check is a count: on hand + on trucks + on order against what stores and the plan need. It finds the Santas and gingerbread short too (10,070 and 4,244), but says butter cookies are covered almost three times over; the replay, which uses each lot only while it has more than 21 days of shelf life, finds 4,908 short from Mon 11 Jan. The replay is arithmetic on SCO's data, not a forecast, so there is no outcome to backtest it on: the dataset's past stock movements do not add up to today's inventory (receipts minus shipments differ from the stock counts), so an earlier day's inventory can't be rebuilt.

**The order's odds.** The 85% for line 1 replays Option A's six deliveries 200 times, each shifted by a delay drawn from Harvest Hollow's own past deliveries (actual arrival minus the date asked, in `SC_Data.SupplyShipment`; the supplier KPI's late share for Harvest Hollow, 99 of 259 deliveries (38.2%, which SCO's KPI shows rounded up as 39), is against the date the supplier committed to, a different date). Does a supplier's past delay predict its next deliveries? [analysis/delay_backtest.py](analysis/delay_backtest.py) replays the dataset at the same three dates as the store-call backtest, knowing only the deliveries that had arrived by then, and predicts each supply shipment due in the next 7 days: 2,182 shipments. Predicted on or before the date asked: 85.1%; really were: 86.7% (Harvest Hollow: 93.8% predicted, 93.1% real, 349 shipments). Brier score 0.103 with each supplier's own delays, 0.116 with all suppliers pooled, 0.133 assuming every delivery lands on the date asked ([analysis/delay_backtest.json](analysis/delay_backtest.json)). Within 3 days of the date asked the model is a little optimistic: 97.3% predicted, 94.8% real.

**Store calls.** [analysis/promise_backtest.py](analysis/promise_backtest.py) replays the dataset at three past dates (27 Nov, 1 Dec, 4 Dec) using only what was known on each date: 2,035 open orders, of which 58.7% later missed their committed date. Each method picks the 20% of orders it would call about; how many of those really missed?

| Call list (20% of orders) | Really missed | 95% interval | Ranking (AUC) |
|---|---|---|---|
| Floor Loop: fewest days left, orders its odds call safe (90%+) left out, ties by the odds | **97.1%** | 95.1 to 98.8 | **0.815** |
| Fewest days left to the committed date | 95.1% | 92.4 to 97.8 | 0.778 |
| Lowest simulated odds alone | 87.7% | 84.5 to 91.2 | 0.764 |
| Already overdue to ship | 67.6% | | |
| Not shipped yet | 60.2% | | |

On the call list itself Floor Loop and days left alone are within noise of each other (difference 2.0 points, 95% interval -0.5 to 4.4); over all orders Floor Loop ranks better (AUC difference 0.038, interval 0.020 to 0.055), and on each of the three dates on its own. The simulated odds alone do worse than days left; they earn their place by keeping safe orders off the list and breaking ties. Every number on the page and here comes from [numbers.json](numbers.json), which [analysis/make_numbers.py](analysis/make_numbers.py) writes from the running app and the backtest output. To rerun the backtest from a clone (Python 3, standard library only, a few minutes on one core): `bash analysis/get_dataset.sh && python3 analysis/promise_backtest.py analysis/dataset /tmp/backtest.json`; its numbers match [analysis/promise_backtest.json](analysis/promise_backtest.json), and every case with its odds is in [promise_backtest_rows.json](analysis/promise_backtest_rows.json).

Limits, plainly:
- The condensation rule is textbook physics (cargo sweats when it is colder than the dew point of the air around it; [Britannia P&I](https://britanniapandi.com/wp-content/uploads/2025/02/Britannia-Loss-Prevention-Insight-Essential-Guide-To-Understanding-Cargo-Ventilation.pdf), [TIS-GDV](https://www.tis-gdv.de/tis_e/containe/klima/klima-htm/)). The carton temperature uses a first-order lag with a 7-hour time constant for outer cartons, from a [measured pallet study](https://oa.upm.es/5314/2/INVE_MEM_2009_69910.pdf); [ASHRAE](https://www.ashrae.org/file%20library/technical%20resources/bookstore/cold-weather-shipping-acclimation-and-best-practices.pdf) gives 24 to 48 hours for acclimation. It has not been checked against real wet cartons.
- How much the 7 depend on those assumptions ([analysis/sweat_sensitivity.py](analysis/sweat_sensitivity.py), results in [sweat_sensitivity.json](analysis/sweat_sensitivity.json)): with a time constant anywhere from 3.5 to 14 hours and a starting load temperature from 12 to 21 °C, the list is the same 7 trucks; at 24 hours one drops out. A dock whose air is 1 °C drier than outdoors drops it to 5 of the 7. The arrival hour matters most: every ETA in the data is 09:00, and a 06:00 arrival keeps 3 of the 7, a 12:00 or 15:00 arrival all 7. In no run does one of the 8 trucks only the humidity alarm flags turn wet. So a real ETA hour belongs on the line before the floor acts on it.
- The damp-air thresholds (85% outdoors for 3 hours, 65% once warmed to 15 °C) are settings in [damp.py](src/python/floorloop/damp.py) and [config.py](src/python/floorloop/config.py), not measured for CrunchCo's stock.
- The dataset has every arrival at 09:00 and route lengths that do not match transit times, so routes are straight lines from the supplier's city. 110 shipments are still *Shipped* in SCO; those whose ETA has passed are treated as *check receiving*, since the data can't tell a lost truck from a missed receipt, and are left out of the truck check: 62 are still on the road.
- Money is at purchase price per unit, averaged over CrunchCo's purchase order lines.
- The backtest resamples cases, and an order can appear at more than one date, so the intervals are a little narrow. The 4 December replay has only 266 cases.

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

`tools/clean-install-check.sh` does everything below from a fresh clone: `docker compose up -d --build` (with `FL_NOCACHE=1`, every layer rebuilt), `Verify()`, the REST API, line 1's Done with option A that raises the purchase order in SCO and replays the plan with it, and the store-call backtest rerun from the contest CSVs. [logs/clean-install.txt](logs/clean-install.txt) is its last run, on the commit it names, in a fresh 4-core sandbox with no Docker cache: SCO image pulled, built and started in 180 s, up after 183 s, ALL OK, purchase order raised with nothing short after it, backtest reproduced (97.1%, 95.1%, 87.7%).

### Check the install

In an IRIS terminal in the SC namespace (`docker compose exec iris iris session IRIS -U SC` for the Docker install):

```objectscript
do ##class(FloorLoop.Setup).Verify()
```

It prints one line per check and ends with `ALL OK`: the dataset in `SC_Data`, the stored weather, the eight cubes with their fact counts, the thirteen KPIs with their values, the open Issues per issue KPI (3, 4, 1, 7, 62, 29 and 1 on the contest data), the SCO issue analyses, the BI dashboard, the nine production items and the four web applications.

### Weather

The Weather Feed has a **Live** setting. Off (the default) it loads the hourly Open-Meteo data bundled in [data/weather](data/weather) (fetched 11 Dec 2026 01:44 UTC: observed hours up to then, forecast after), so every install sees the same Monday. On, it calls Open-Meteo every hour (free, no key) and falls back to the bundled data if the call fails.

## REST API

<details><summary>Every endpoint</summary>


Base path `/api/floorloop`, JSON unless noted.

| Method | Path | Returns |
|---|---|---|
| GET | `/fefo/:item?days=21` | Next-expiring shippable lot for an item, and the lots skipped. The item can be its id (`PART003`, `part 3`), its name as people say it (`butter cookies`) or its GTIN; `days` takes `21`, `21d` or `3 weeks`. Two matching items get a *did you mean* |
| GET | `/lot/:code` or `/lot?code=` | Ship / don't ship for one lot, and the lot to take instead. Reads the code as the floor types or scans it: `LOT 6af9dd79`, `#eddf1318`, a pasted GS1 link, `(01)…(10)…` or a raw scanner string. A typo gets a *did you mean*; a GTIN that doesn't match the lot gets a warning |
| GET | `/lines` | The list, open and done lines, with the money at stake and SCO's record of each |
| GET | `/lines/:key` | One line |
| POST | `/lines/:key/done` | Body `{"note": "...", "by": "...", "option": "B"}` (all optional). Closes the line's SCO Issues with the note; `option` is one of SCO's options for the line (`analysis.options` in `/lines`), the recommended one if left out, and an option the line's analysis does not offer is a 400 with nothing closed. An option that fixes nothing (`analysis.options[].name` such as *Wait for the late trucks*) closes the Issue with a note that starts *accepted the risk*, and the line comes back with `"accepted": true`. Done on a line someone just closed answers `"already": true` (two taps at once close it once). Answers within about 6 s; when the demo machine is busy it answers `202 {"pending": true}` and the line reads done a moment later (`GET /lines/:key`). |
| POST | `/lines/:key/undo` | Undoes a Done: the line is open again, SCO raises its Issues again and the inbox gets its task back. Same timing as Done: `202 {"pending": true}` when the machine is busy. |
| GET | `/issues`, `/issues?line=KEY`, `/issues/:uid` | The Floor Loop Issues as SCO stores them in `SC_Data.Issue`; for one line or Issue, also SCO's issue analysis, its action scenarios and a link to its Visual Trace |
| GET | `/weather` | The DC's hourly weather for the next 5 days, the same air indoors, and the damp spell |
| GET | `/dashboard` | All thirteen KPI values |
| GET | `/kpi/:name` | One KPI, by its name or in words (`suppliers to call`) |
| GET | `/dashboard.pdf?name=`, `/dashboard.json?name=` | The pivot widgets of any IRIS BI dashboard printed as a PDF (default `FloorLoop/Sam.dashboard`) |
| GET | `/dashboards.json` | Every saved IRIS BI dashboard and its widgets |
| GET | `/report.pdf?w=&title=`, `/report.json` | A report of widgets from any dashboards, in the order given: `Folder/Name.dashboard:N` per widget, `\|` for a new page |
| GET | `/sheet.pdf` | The floor sheet: the open lines with a QR code each (PDF) |
| GET | `/labels.pdf` | Lot labels with GS1 Digital Link QR codes (PDF) |
| GET | `/qr?d=TEXT` | QR code (SVG) |
| POST | `/reset` | Demo reset: forgets floor actions and re-raises the Issues |
| POST | `/refresh` | Starts what the production's hourly run does, in the background (202; at most one every 5 minutes, else 429) |
| GET | `/health`, `/stats` | Status and the counts behind numbers.json |

`GET /01/<GTIN>/10/<lot>` (GS1 Digital Link) redirects a phone to the lot's verdict page, or returns JSON with `Accept: application/json`.

</details>

## Bonus table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | [data/weather/route-hourly.json](data/weather/route-hourly.json): 27,950 hourly readings (temperature, humidity, dew point) for the DC, the 6 supplier cities and 18 points along their routes, from Open-Meteo, loaded into `FloorLoop_Data.WeatherHour`; it drives the damp-air and truck lines | + |
| Embedded Python | [src/python/floorloop](src/python/floorloop) and `[ Language = python ]` methods in [Setup.cls](src/cls/FloorLoop/Setup.cls) and [REST.cls](src/cls/FloorLoop/REST.cls) | + |
| Docker | [Dockerfile](Dockerfile), [docker-compose.yml](docker-compose.yml) | + |
| IPM package | [module.xml](module.xml); check with `do ##class(FloorLoop.Setup).Verify()` | + |
| Online Demo | https://hk-holiday-rush-supply-ch.fly.dev | + |
| Video on YouTube | A walkthrough (2:39) of the live app and SCO's own screens: line 1, the Dark Chocolate Santas the plan runs short of, the options SCO's issue analysis gives, the order and Done, what SCO did (the Issue closed, the purchase order in SCO's data API, Message Viewer and Visual Trace) and the plan replayed with the order; then the rest of the list, the store-call backtest, the lot check, the floor sheet and phone, the Workflow inbox and the BI dashboard PDF. And a film (1:31). Links at the top | + |
| Implement a Community Idea | [DPI-I-282 PDF reports for IRIS BI](https://ideas.intersystems.com/ideas/DPI-I-282): `/api/floorloop/dashboard.pdf` prints the pivot and KPI widgets of any IRIS BI dashboard, and the report builder on the IRIS BI page puts widgets from any dashboards on your own list and pages and prints it ([above](#community-idea-pdf-reports-for-iris-bi)) | + |

## Project layout

<details><summary>The folders</summary>


```
src/cls/FloorLoop/     ObjectScript: REST API, FEFO, GS1, cubes, BI dashboard and PDF, setup, production items
src/python/floorloop/  Embedded Python: loader, weather, condensation, damp air, suppliers, promise odds, money, list, PDF
data/                  KPI definitions and the weather data
web/                   The page, the phone page and the BI page (static, served by IRIS)
analysis/              Backtest and the script that writes numbers.json
fly/                   How the online demo runs on one small Fly.io machine
```

</details>

## Credits and licence

- Dataset: [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup) (MIT, InterSystems Corporation), downloaded at install, not stored here.
- Weather: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0).
- Font: [Archivo](https://github.com/google/fonts/tree/main/ofl/archivo) (SIL Open Font License).
- Floor Loop: [MIT](LICENSE).

Built by AI agents (Claude) run by Touko Ursin.
