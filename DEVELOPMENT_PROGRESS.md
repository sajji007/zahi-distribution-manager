# Zahi Distribution Manager — Development Progress

Product of Zahi Tech. Separate from Zahi Karigar (no shared code, data or keys).

## Layout
- `packages/zdm_core` — pure Dart business engine (SQLite, ledger, stock, sales, sync). All business rules live here.
- `packages/zdm_license` — offline Ed25519 license format, verification, trial guard; `signing.dart` + `bin/zdm_license_tool.dart` for Zahi Tech only.
- `packages/zdm_print` — PDF layouts for invoices, receipts and closing sheets (A4, 80mm, 58mm; Urdu with Noto Naskh Arabic).
- `apps/zdm_app` — Flutter app for Windows and Android (18 screens, owner and field modes).
- `apps/zahi_license_generator` — separate Windows tool for Zahi Tech only.
- `installer/`, `.github/workflows/build.yml` — Windows installer script and build workflow.
- `docs/` — guides and reports (see docs/README.md).

## Status by stage
| Stage | Scope | State |
|---|---|---|
| 1 | Database, migrations, money, ledger | Done, tested |
| 2 | Products, units, customers, suppliers, inventory | Done, tested |
| 3 | Orders, invoices, delivery, recovery, returns, schemes | Done, tested |
| 4 | Vehicles, loading, unloading, daily closing, expenses | Done, tested (Rs 26,500 scenario) |
| 5 | Returnable containers, mineral water module | Done, tested |
| 6 | Users/PIN login, roles, setup wizard, reports, CSV, WhatsApp text, commissions | Done, tested |
| 7 | Offline sync: Wi-Fi (encrypted) + file packages, conflicts | Done, tested over real localhost HTTP |
| 8 | Licensing (Ed25519, trial, clock check, device/module limits), License Generator engine + CLI, encrypted backup/restore, printing (A4/80mm/58mm PDF in English and Urdu, thermal text) | Done, tested |
| 9 | App screens, License Generator app, docs, build workflow | Done; built on GitHub, not tried on devices |
| 10 | Remaining items: reservation after partial delivery, PO / stock count / special rate screens, signature + photo + GPS (migration 3), barcode scan, F-key shortcuts, logo, hourly backup check | Done, tested (13 Dec 2026) |

## Test runs (real, in this build environment, 13 Dec 2026)
- `packages/zdm_core`: 44 passed.
- `packages/zdm_license`: 8 passed.
- `packages/zdm_print`: 7 passed.
- `apps/zdm_app`: analyze clean (no errors/warnings), 10 widget tests passed.
- `apps/zahi_license_generator`: analyze clean, 3 passed.
- Total 72 passed, 0 failed. Details: docs/TEST_REPORT.md. Module by module: docs/MODULE_STATUS.md.

## GitHub (13 Dec 2026)
- Private repo sajji007/zahi-distribution-manager created with Sajjad's yes; code pushed to main.
- Build run 49066336232 succeeded: tests, APK 86.7 MB, AAB 78.2 MB, Windows EXE, installer ZDM-Setup-1.0.0.exe, License Generator. First run failed (no unzip on Windows runner), fixed.
- Update build run 49070163111 succeeded (commit 33186d4): tests, APK 87.6 MB, AAB 79.0 MB, Windows EXE, installer, License Generator. Run 49069100081 failed on Android (plugin lint crash on JDK 17), fixed with JDK 21.
- Artifacts are UNVERIFIED (not installed on a device). No ZDM_LICENSE_PUBLIC_KEY secret yet (trial only); no Android keystore secrets (debug-signed).

## Not possible in this environment (this build machine)
- Android SDK download is blocked here, so APK/AAB cannot be built here. Windows EXE and installer need Windows.
- Builds run on GitHub Actions (private repo), not here.
- Google Drive: share-sheet method only; direct API not built and not verified.
- No test on real phones, Wi-Fi, firewall or printers.

## Remaining work (in order)
1. Sajjad: run the License Generator on his PC, create the signing key, and give the public key; add it as repo secret ZDM_LICENSE_PUBLIC_KEY and rebuild. Later: Android release keystore secrets.
2. Install on a real Windows PC and Android phone; pair over Wi-Fi; try camera scan, photo, signature and GPS; print on a real 80 mm printer; record results in TEST_REPORT.md.
3. Direct Google Drive upload needs Zahi Tech's own Google Cloud project (Sajjad's step); share-sheet method works meanwhile.

## Next step
Sajjad installs the UNVERIFIED builds and tests everything (his plan: "phir isko mukammal test karenge"); he creates the license key so licensed builds can be made (step 1).
