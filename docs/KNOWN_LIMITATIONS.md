# Known limitations (version 1.1.0)

## Not built yet
- Direct Google Drive upload from the app. It needs Zahi Tech's own Google Cloud setup (see GOOGLE_DRIVE_GUIDE.md). Until then the phone's share sheet sends the backup to the customer's own Drive.
- Background backup on Android while the app is closed. The daily backup runs when someone logs in, and every hour while the app is open.

## Not verified
- The Windows EXE, installer, APK and AAB are built on GitHub (version 1.1.0 on 14 Dec 2026, see TEST_REPORT.md) but have not been installed or tried on a real PC or phone. The new look was checked only on screenshots made by the tests.
- These first builds have no license public key, so they run only as the 14-day trial; and the APK/AAB are debug-signed (not for the Play Store).
- Not tried on real phones, a real Wi-Fi network, Windows Firewall, or real printers.
- Phone camera (barcode scan and delivery photo) and GPS have not been tried on a real phone; in tests they are skipped because a test computer has no camera or GPS.

## Behaviour to know
- Product photos are kept small (under 400 KB) and stay on the office PC; phones show a coloured picture with the product's first letters instead.
- Location is taken only when the salesman taps Add location, never in the background. The first sale or payment with a location also marks the shop on the map.
- Photos are made small (about 1280 pixels) so phone sync stays quick; pictures over 2 MB are refused.
- Windows Firewall asks once to allow the app on private networks (port 47321).
- Moving the computer clock back more than 2 hours puts the app in read-only mode until it is corrected.
- The database on disk is not encrypted (backups are). See SECURITY_AUDIT.md.
- A license is tied to one computer's activation code; a new computer needs a new license.
