# Submission text (as it will be posted on InterSystems Open Exchange)

Application name: Floor Loop
Contest: InterSystems Programming Contest: Holiday Rush Supply Chain (Open Exchange contest 50)
Short description: Tap Done on the warehouse floor's list: SCO's issue workflow closes the Issue, Floor Loop's process writes the purchase order into SC_Data, and SCO's scenario-analysis run is resolved with the option picked. Line 1: CrunchCo's Santas run out on 23 Dec unless ordered by 15 Dec.
Demo URL: https://hk-holiday-rush-supply-ch.fly.dev
Video: walkthrough of the live app and SCO's own screens (this one goes in the OpenExchange video field); film (1:33)
GitHub: https://github.com/ToukoUrsin/floor-loop (public at submission)
Ideas Portal link: https://ideas.intersystems.com/ideas/DPI-I-282
Publish in Package Manager: yes (module.xml; published through the Open Exchange form at submission)
Long description: the GitHub README (Open Exchange option "Use GitHub README as long description"). Its opening, identical on Open Exchange and GitHub:

**TL;DR** **The warehouse floor's list, where every line is an InterSystems Supply Chain Orchestrator (SCO) Issue, and for each part to order SCO's scenario analysis has tried every option on its own snapshot of SCO's data. Tap Done, and the pick runs through SCO:** SCO's issue workflow takes it and closes the Issue with your note, Floor Loop's business process (in SCO's production) writes the purchase order into `SC_Data.PurchaseOrder`, and SCO's scenario-analysis run is resolved with the option you picked. **Undo** deletes the order and SCO reopens the same Issue.

**Would Sam use it on a Monday morning in December?** It is the list he works through, not a report about it: 41 lines, each an SCO Issue with the money at stake, on the page, on his phone, on the printed floor sheet (a QR code per line) and in SCO's own Workflow inbox. Done in one is done in all.

**Live demo:** https://hk-holiday-rush-supply-ch.fly.dev (after a quiet spell the page shows the 09:00 snapshot at once while the IRIS server behind it wakes up, which takes under a minute)

**Videos:** a walkthrough of the live app and SCO's own screens (3:01, the main video; Touko Ursin opens it in his own voice) and a film (1:33); both go on YouTube at submission and their links replace this line.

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
