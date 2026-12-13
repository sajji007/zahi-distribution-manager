# Release notes

## 1.0.0 update (13 December 2026, unverified on devices)
- After a partial delivery the rest of the order stays reserved, so it cannot be sold to someone else by mistake.
- New screens: purchase orders (create, receive, cancel), stock count, and special rates per customer.
- Proof of delivery: customer signature, photo of the goods, and GPS location (only when the user taps), kept in the database and sent from the phone with sync. Database migration 3 adds this; old data is kept.
- Barcode: USB scanner in every product search on Windows, camera scan on the phone.
- Windows keyboard shortcuts (F1 to F9) and a company logo on printed documents.
- The daily backup is also checked every hour while the app is open.

## 1.0.0 (first build, 12 December 2026, unverified)
First version of Zahi Distribution Manager by Zahi Tech.

- One app for Windows (office) and Android (salesman, driver, warehouse), fully offline, English and Urdu.
- Products with units and cartons, retail, wholesale and distributor prices plus customer prices, weighted-average cost, landed cost on purchases.
- Stock in warehouses and vehicles with FEFO batches, transfers, damaged and expired, no negative stock.
- Orders, pre-sales, van and counter sales, partial delivery, returns, schemes, credit limits with owner override.
- Vehicle loading, unloading and daily closing with cash difference approval and day lock.
- Returnable bottles and the mineral water module (deposits, packages, dispensers, monthly bills).
- Staff, routes, attendance, salary, advances and commission.
- Full double-entry accounting with balance sheet, profit and loss, trial balance and cash flow; 19 reports with CSV export.
- Encrypted Wi-Fi sync and sync files for phones, with conflicts shown for review.
- Encrypted backups (Windows prefers drive E:), restore with safety copy.
- PDF and thermal printing in English and Urdu; WhatsApp messages prepared for the user to send.
- Offline licensing with a 14-day trial, and a separate Windows License Generator for Zahi Tech.

Builds were made on GitHub on 13 December 2026 but have not been tried on devices yet; they are trial-only until rebuilt with the license public key. See KNOWN_LIMITATIONS.md.
