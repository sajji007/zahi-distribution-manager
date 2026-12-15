# Module status (feature completion report)

Key: **Implemented** = code written. **Tested** = automated tests ran and passed here. **Untested** = written but no test. **Blocked** = needs something not available here. **Remaining** = not built yet.

| # | Module | Core logic | Screens | Status |
|---|---|---|---|---|
| 1 | Setup wizard, company, modules | Implemented | Implemented | Tested (core + screen) |
| 2 | Dashboard | Implemented | Implemented | Screen opens (tested); figures come from tested reports |
| 3 | Products, units, cartons, prices, barcode field | Implemented | Implemented | Tested (core + screen). Customer special rates: screen on the customer page, tested |
| 4 | Customers, credit limits, khata | Implemented | Implemented | Tested |
| 5 | Suppliers | Implemented | Implemented (in Purchases) | Tested (core) |
| 6 | Purchases, landed cost, supplier payments | Implemented | Implemented | Tested (core). Purchase orders: own tab (create, receive, cancel), receive tested on screen |
| 7 | Inventory: FEFO, transfers, adjustments, damaged/expired, no negative stock | Implemented | Implemented | Tested (core). Stock count screen (start, count, post): tested on screen |
| 8 | Routes, visit days, visit order | Implemented | Implemented (Manage) | Tested (core + screen shows). GPS point on sale/payment (Android, only when the user taps): sync tested in core; real GPS not tried on a phone |
| 9 | Orders (draft → delivered/cancelled), reservation, partial delivery | Implemented | Implemented | Tested (core). Undelivered part stays reserved after a partial delivery |
| 10 | Pre-sales, van sales, counter sales | Implemented | Implemented | Tested (core + counter sale screen) |
| 11 | Vehicles, loading, unloading | Implemented | Implemented | Tested (core) |
| 12 | Delivery with signature/photo | Implemented (kept in the database, synced from phone) | Implemented (sale and order delivery) | Signature tested on screen; phone camera photo not tried on a real phone |
| 13 | Recovery and receipts | Implemented | Implemented | Tested |
| 14 | Returnable containers | Implemented | Implemented (Water) | Tested |
| 15 | Mineral water: deposits as liability, packages, dispensers, monthly bills | Implemented | Implemented | Tested (core) |
| 16 | Sales returns | Implemented | Implemented (customer page) | Tested (core + screen) |
| 17 | Schemes and promotions | Implemented | Implemented (Manage) | Tested (core) |
| 18 | Staff, attendance, salary, advance, commission | Implemented | Implemented (Manage) | Tested (core commission); attendance/salary screens untested |
| 19 | Daily closing, difference approval, day lock (Rs 26,500 case) | Implemented | Implemented | Tested |
| 20 | Double-entry accounting, journals, reversals, BS, P&L, TB, cash flow | Implemented | Implemented (Reports, Manage) | Tested |
| 21 | Expenses with approval | Implemented | Implemented | Tested (core) |
| 22 | Users, roles, permissions, lockout, auto-lock | Implemented | Implemented | Tested |
| 23 | Wi-Fi sync (encrypted), sync files, conflicts, two phones at once | Implemented | Implemented | Tested over local HTTP; **real Wi-Fi untested** |
| 24 | Android backup to customer's own Google Drive | Share-sheet method implemented | Implemented | **Blocked** (needs real device and account); direct API **Remaining** |
| 25 | Windows backup (prefers E:), encrypted, restore, 30 kept | Implemented | Implemented | Tested (core); scheduled Android backup **Remaining** |
| 26 | Printing A4/80 mm/58 mm, PDF, Urdu | Implemented | Implemented | PDFs tested; **real printers untested** |
| 27 | CSV export | Implemented | Implemented | Tested |
| 28 | WhatsApp templates with user review | Implemented | Implemented | Text tested; opening WhatsApp untested on device |
| 29 | Reports (19) | Implemented | Implemented | All run on test data without error |
| 30 | Offline licensing, trial, device/module limits, clock check | Implemented | Implemented | Tested |
| 31 | License Generator (Windows, separate) | Implemented | Implemented | Tested; Windows EXE built on GitHub, not yet run |
| 32 | English/Urdu, RTL, dark theme | Implemented | Implemented | Tested (all screens open in Urdu RTL) |
| 33 | Keyboard shortcuts, barcode scanning in sale/product search, logo upload | Implemented | Implemented | F-key shortcuts, USB-scanner barcode and logo tested; phone camera scan not tried on a real phone |
| 34 | Future cloud interfaces | Sync and backup are behind interfaces | — | Design only |
| 35 | Order booker role, route visits (order, repeat, recovery, no-order reason) | Implemented | Implemented (My route) | Tested (core + phone screen) |
| 36 | Delivery on phone (quantities, payment, proof, failed with reason) | Implemented | Implemented (My deliveries) | Tested (core); screen opens in tests |
| 37 | Dispatch and delivery board, Team today | Implemented | Implemented | Tested (core + dispatch screen) |
| 38 | ZDM Cloud: internet sync/pairing, owner/admin email login, live dashboard | Implemented | Implemented (ZDM Cloud, Owner login, web /owner) | Tested against a local copy of the server; **not deployed** (needs owner's Cloudflare account) |
| 39 | Cloud backup (daily, encrypted, 5 kept) and restore from owner login | Implemented | Implemented | Tested against the local server; **not deployed** |
| 40 | Online order page (secret link per shop, orders become booked orders) | Implemented | Implemented | Tested against the local server; **not deployed** |
| 41 | Text size and screen fit (phone, tablet, PC) | Implemented | Implemented | Tested (setting changes text scale) |
| 42 | Own Cloudflare setup from the office PC (customer's account, token not saved), update cloud server | Implemented | Implemented (ZDM Cloud) | Tested against a stand-in Cloudflare API; **not run on real Cloudflare** |
| 36 | New interface 1.1.0 (Design 1 "Hara Bazaar") and product photos | Implemented (photos in core, tested) | Implemented | Every menu screen opens on PC and phone size in English and Urdu (tested); looks checked on screenshots, not on a device |
| 35 | Builds: Windows EXE, installer, APK, AAB | Built on GitHub Actions (13 Dec 2026) | — | Built, **not installed on a device yet** (unverified); trial-only and debug-signed until the public key and keystore are added |
