# Zahi Distribution Manager (ZDM)

**Zahi Tech** — *Stock • Sales • Delivery • Recovery*

Offline distribution software for Pakistani distributors (water, beverages, FMCG, dairy, general goods). Money is in PKR. Screens are in English and Urdu (right to left). One Flutter codebase runs on Windows (office) and Android (salesman, driver, warehouse phones).

ZDM is a separate product from Zahi Karigar. It shares no code, data or keys with it.

## Folder layout
| Folder | What it is |
|---|---|
| `packages/zdm_core` | Business engine in pure Dart: SQLite database, migrations, double-entry ledger, stock, sales, recovery, closing, sync, backup. Every rule lives here and is tested here. |
| `packages/zdm_license` | Offline license format (Ed25519). Customer software only *verifies*. |
| `packages/zdm_print` | PDF invoices, receipts and closing sheets for A4, 80 mm and 58 mm, in English and Urdu. |
| `apps/zdm_app` | The Flutter app for Windows and Android. |
| `apps/zahi_license_generator` | Separate Windows tool, for Zahi Tech only, that signs licenses. Never ship it to customers. |
| `installer/zdm_setup.iss` | Inno Setup script for the Windows installer. |
| `.github/workflows/build.yml` | Build workflow: tests, APK, AAB, Windows EXE, installer, License Generator. |
| `docs/` | These guides and reports. |

## Guides
- [Installation and build guide](INSTALL.md)
- [User manual (English + Roman Urdu)](USER_GUIDE.md)
- [Wi-Fi sync guide](WIFI_SYNC_GUIDE.md)
- [Backup and recovery guide](BACKUP_GUIDE.md)
- [Google Drive configuration guide](GOOGLE_DRIVE_GUIDE.md)
- [Database and migrations](DATABASE.md) and the full [SQL schema](schema.sql)

## Reports
- [Module status / feature completion](MODULE_STATUS.md)
- [Testing report](TEST_REPORT.md)
- [Security audit](SECURITY_AUDIT.md)
- [Known limitations](KNOWN_LIMITATIONS.md)
- [Release notes](RELEASE_NOTES.md)
