# Submission text (as it will be posted on InterSystems Open Exchange)

Application name: Floor Loop
Contest: InterSystems Programming Contest: Holiday Rush Supply Chain (Open Exchange contest 50)
Short description: CrunchCo's Office Party Trays run out of Dark Chocolate Santas on 23 Dec unless an order goes in by 15 Dec. Floor Loop finds that inside SCO, SCO's issue analysis prices the options, and Done writes the purchase order into SCO.
Demo URL: https://hk-holiday-rush-supply-ch.fly.dev
Video: walkthrough of the live app and SCO's own screens (this one goes in the OpenExchange video field); film (1:31)
GitHub: https://github.com/ToukoUrsin/floor-loop (public at submission)
Ideas Portal link: https://ideas.intersystems.com/ideas/DPI-I-282
Publish in Package Manager: yes (module.xml)
Long description: the GitHub README (Open Exchange option "Use GitHub README as long description"). Its TL;DR, identical on Open Exchange and GitHub:

**TL;DR** CrunchCo's Office Party Trays run out of Dark Chocolate Santas on **Wed 23 Dec**, and the last day an order can still land in time is **Tue 15 Dec**. Floor Loop finds that inside InterSystems Supply Chain Orchestrator (SCO): it plays SCO's stock, trucks, open orders and demand plan forward to 31 Jan with the contest's 21-day shelf-life rule, raises an SCO Issue for each part the plan runs short of, and SCO's issue analysis prices the options. Tap **Done** and SCO's issue workflow closes the Issue and writes the purchase order into SCO's own data.

- **Line 1, the Santas:** the plan needs 19,024 until 31 Jan. The DC holds 970, but only 380 can ship (350 expired, 240 expire inside the 21-day window); 1,898 are on trucks and 5,372 on open orders, so 11,374 are missing: 3,190 baskets (USD 182,304 at store prices). Option A orders 11,420 from Cocoa Ridge in 6 weekly deliveries (USD 37,115); Done puts that purchase order in `SC_Data.PurchaseOrder` and the page replays the plan with it: nothing short.
- **The same replay** finds Gingerbread Cookies short from Sat 2 Jan and Butter Sugar Cookies from Mon 11 Jan. The simple count (on hand + on trucks + on order against the need) says butter cookies are covered almost three times over (38,024 for 13,496); the replay finds 5,132 short, because 18,894 of the 28,294 on hand expire inside the 21-day window.
- **Store calls:** of the store orders its odds pick, 87.7% really missed their date, against 71.5% for the best days-of-slack rule (a backtest you rerun with one command).
- **Damp air:** a dew-point model of each truck's cartons names the 7 trucks to keep wrapped in Monday's damp air (a model, not checked against real wet cartons).
