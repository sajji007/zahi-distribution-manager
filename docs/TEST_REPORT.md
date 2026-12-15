# Testing report

All numbers below come from real test runs in the build environment on 13 December 2026 (Linux, Flutter 3.50.3, Dart 3.14.3, SQLite 3.54.1). Nothing here was run on Windows, on an Android phone, or on real printers.

| Package / app | Command | Result |
|---|---|---|
| `packages/zdm_core` | `dart test` | **50 passed**, 0 failed |
| `packages/zdm_license` | `dart test` | **8 passed**, 0 failed |
| `packages/zdm_print` | `flutter test` | **7 passed**, 0 failed |
| `apps/zdm_app` | `flutter analyze` / `flutter test` | no errors or warnings / **13 passed**, 0 failed |
| `apps/zahi_license_generator` | `flutter analyze` / `flutter test` | no issues / **3 passed**, 0 failed |
| `cloud` (ZDM Cloud server, Node 22, local D1 stand-in) | `node --test` | **6 passed**, 0 failed |
| **Total** | | **87 passed, 0 failed** |

Numbers above are for version 1.2.0 (15 December 2026). The cloud tests run the real server code against a local SQLite stand-in for Cloudflare D1, not on Cloudflare. The new app test opens every menu screen with the real theme and fonts at a PC size (1400×900) and a phone size (400×860), in English and Urdu.

## GitHub Actions run, version 1.1.0 new interface (14 December 2026)
Run 49218437567 (https://github.com/sajji007/zahi-distribution-manager/actions/runs/49218437567), commit 6b0d88b:
- **test** job: all 74 tests passed.
- **android** job: APK and AAB built (artifact `zdm-android-UNVERIFIED`, 121.7 MB zipped), debug-signed.
- **windows** job: app EXE, installer `ZDM-Setup-1.1.0.exe`, portable zip (artifact `zdm-windows-UNVERIFIED`, 34.5 MB) and License Generator (artifact `zahitech-license-generator-INTERNAL`, 12.1 MB).
- Still no license public key (trial only) and not installed on any device: UNVERIFIED.

## GitHub Actions run, update build (13 December 2026)
Run 49070163111 (https://github.com/sajji007/zahi-distribution-manager/actions/runs/49070163111), commit 33186d4:
- **test** job: all 72 tests passed again.
- **android** job: `app-release.apk` (87.6 MB) and `app-release.aab` (79.0 MB) built, debug-signed. The run before it (49069100081) failed on Android because the release lint check crashed inside the image_picker plugin on JDK 17; fixed by moving to JDK 21 and turning off that check for release builds.
- **windows** job: `zdm_app.exe`, `zahi_license_generator.exe` and `ZDM-Setup-1.0.0.exe` built.
- Still no license public key (trial only) and not installed on any device: UNVERIFIED.

## GitHub Actions run, first build (13 December 2026)
Private repository `sajji007/zahi-distribution-manager`, run 49066336232 (https://github.com/sajji007/zahi-distribution-manager/actions/runs/49066336232), Flutter 3.50.3:
- **test** job (Ubuntu): all of the tests above ran again and passed.
- **android** job: `app-release.apk` (86.7 MB) and `app-release.aab` (78.2 MB) built. Debug-signed (no release keystore secret yet).
- **windows** job: `zdm_app.exe`, `zahi_license_generator.exe` and the installer `ZDM-Setup-1.0.0.exe` built; portable zips made.
- The first run (49064957013) failed on Windows because the runner had no `unzip`; fixed by installing it in the workflow.
- Both builds had no `ZDM_LICENSE_PUBLIC_KEY`, so they can only run the 14-day trial (1 phone) until a build is made with the License Generator's public key.
- The built files were **not installed or opened** on any computer or phone yet: they stay UNVERIFIED.

## What the tests cover
**Business rules (zdm_core):**
- Money math in paisa, rounding, parsing.
- Every journal balances; trial balance, P&L, balance sheet and cash flow agree.
- Products with units and cartons, opening stock, weighted-average cost, landed cost (10 @ Rs 100 + 10 @ Rs 120 + Rs 200 transport = 20 units worth Rs 2,400, supplier owed Rs 1,400 after part payment).
- Stock never goes negative; FEFO batches; transfers; damaged/expired.
- Orders: reservation, full and partial delivery (6 then 4, a third delivery refused; the 4 not yet delivered stay reserved), cancellation.
- Credit limit blocks a salesman; owner override is recorded in the audit log.
- Sales returns: good back to stock, damaged apart, cash refund, over-return refused.
- Schemes: buy 10 get 1 (free goods cost Rs 60 posted to promotion cost, revenue Rs 1,200), overlapping schemes refused.
- Vehicle loading, unloading and the **Rs 26,500 daily closing scenario** from the spec, including difference, explanation, approval and day lock.
- Returnable bottles, security deposits as a liability, lost bottle charged (Rs 700), water packages and monthly bills.
- Users, roles, permissions, login lockout, setup wizard.
- Sync over a real local HTTP connection: pairing, encryption, repeated sync without double entry, conflicts, sync files, and **two phones selling offline at the same time** with one reply lost (vehicle stock ends at 30 and 5, two invoices with different number prefixes, trial balance still zero).
- Backup: create, check, restore with safety copy; wrong code and changed file refused; password backups; keeping 30 automatic backups.
- License activation inside the core (device limits, module limits).
- Signature, photo and GPS point from a phone reach the office once (re-sent events add nothing); wrong picture type or unknown record refused; the shop gets its first location.
- Migrations: data kept on reopen; newer database refused.

**Licensing (zdm_license):** signature check, tampered license refused, wrong device refused, expiry, trial, clock moved back, module and device limits, the command-line generator end to end.

**Printing (zdm_print):** A4, 80 mm and 58 mm invoice, receipt and closing PDFs in English and Urdu (Urdu shaping checked visually); company logo printed at the top.

**App screens (zdm_app):**
1. Setup wizard → recovery code → login (wrong password refused).
2. All 16 owner screens open in English and in Urdu right-to-left.
3. Add a product with opening stock through the form.
4. Counter sale through the sale screen: stock 100 → 90, cash recorded.
5. A paired phone (real local sync server) shows its vehicle stock and sends a closing.
6. All 19 reports run on real data with no error; the balance sheet balances; Manage screen shows routes, staff, schemes and journals.
7. Sales return through the screen: damaged packs kept out of stock, khata reduced from Rs 500 to Rs 350.
8. Purchase order received from its tab (stock 0 → 100, order marked received); stock count of 97 against 100 posts the shortage; special rate Rs 45 for one customer is used on the next sale.
9. A barcode typed by a USB scanner picks the right product and unit; a signature drawn on the pad is saved with the sale as a PNG.
10. Company logo saved (a non-picture file refused) and shown in Settings; F3 and F4 open Customers and Products.

**License Generator:** create key, issue and verify a license, bad input refused.

## Not tested
- Windows EXE, installer, APK and AAB were built on GitHub but not yet installed or run on a real PC or phone.
- No test on a real Android phone, a real Windows PC, a real Wi-Fi network, Windows Firewall, or real thermal/A4 printers.
- Camera QR and barcode scanning, delivery photo, GPS and file sharing on real devices.
- Google Drive upload (see GOOGLE_DRIVE_GUIDE.md).
- Long-running use with large data (thousands of customers, a year of invoices).
