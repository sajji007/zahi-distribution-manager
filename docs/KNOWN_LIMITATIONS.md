# Known limitations (version 1.0.0)

## Not built yet
- GPS location on routes and visits.
- Barcode scanning in the sale and product search (the camera is used only for pairing phones). A USB barcode scanner that types into the search box works like a keyboard.
- Signature and photo capture at delivery (the database has the fields).
- Screens for purchase orders, stock counts and customer-specific prices (the core functions exist and are tested).
- Keyboard shortcuts on Windows, and company logo upload.
- Direct Google Drive upload and scheduled backup on Android (share-sheet method works instead).

## Not verified
- The Windows EXE, installer, APK and AAB were built on GitHub (13 Dec 2026) but have not been installed or tried on a real PC or phone.
- These first builds have no license public key, so they run only as the 14-day trial; and the APK/AAB are debug-signed (not for the Play Store).
- Not tried on real phones, a real Wi-Fi network, Windows Firewall, or real printers.

## Behaviour to know
- After a partial delivery, the undelivered part of an order is no longer reserved; it can be sold to someone else before the next delivery.
- Windows Firewall asks once to allow the app on private networks (port 47321).
- Moving the computer clock back more than 2 hours puts the app in read-only mode until it is corrected.
- The database on disk is not encrypted (backups are). See SECURITY_AUDIT.md.
- A license is tied to one computer's activation code; a new computer needs a new license.
