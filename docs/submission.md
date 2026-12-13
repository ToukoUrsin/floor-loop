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

**TL;DR** CrunchCo's Office Party Trays run out of Dark Chocolate Santas on **Wed 23 Dec**, and the last day an order can still land in time is **Tue 15 Dec**. Floor Loop finds that inside InterSystems Supply Chain Orchestrator (SCO): it plays SCO's stock, trucks, open orders and demand plan forward to 31 Jan with the contest's 21-day shelf-life rule, raises an SCO Issue for each part the plan runs short of, and Floor Loop's issue-analysis process, run by SCO's issue analysis, prices the options. Tap **Done** and SCO's issue workflow closes the Issue and writes the purchase order into SCO's own data.

- **Line 1, the Santas:** the plan needs 18,310 until 31 Jan. The DC holds 970, but only 380 can ship (350 expired, 240 expire inside the 21-day window); 1,898 are on trucks and 5,372 on open orders, so 10,660 are missing: 2,988 baskets (USD 170,748 at store prices). Option A orders 10,680 from Harvest Hollow Nut Co. in 6 weekly deliveries (USD 34,710); Done puts that purchase order in `SC_Data.PurchaseOrder` and the page replays the plan with it: no Santas short to 31 Jan if the deliveries land on the dates asked; replayed 200 times with Harvest Hollow's own past delivery delays (each delivery late or early by a delay drawn from its past deliveries), nothing is short in 85% of runs, 62 Santas short on average.
- **The same replay** finds Gingerbread Cookies short from Sun 3 Jan and Butter Sugar Cookies from Mon 11 Jan. The simple count (on hand + on trucks + on order against the need) says butter cookies are covered almost three times over (38,024 for 12,867); the replay finds 4,908 short, because 18,894 of the 28,294 on hand expire inside the 21-day window.
- **Store calls:** the list calls about the orders with the fewest days left to their committed date, leaving out the ones Floor Loop's simulated odds call safe. Replayed on 2,035 past order-cases, 97.1% of the orders on that list really missed their date (days left alone: 95.1%; base rate 58.7%), and it ranks all orders better than days left alone (AUC 0.815 against 0.778).
- **Damp air:** a dew-point model of each truck's cartons names the 7 trucks to keep wrapped in Monday's damp air (a model, not checked against real wet cartons).
