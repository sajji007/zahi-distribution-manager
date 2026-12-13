# Installation and build guide

## 1. For customers

### Windows (office computer)
1. Run `ZDM-Setup-1.0.0.exe`. It installs to `C:\Program Files\Zahi Tech\Zahi Distribution Manager` and makes a desktop icon.
2. Your company data is kept in your user AppData folder, not in Program Files, so uninstalling or updating the program does not delete it.
3. The first time, the setup wizard asks for the business name, owner, phone, business type, the admin username and password, and the main warehouse.
4. The wizard then shows a **backup recovery code** once. Write it on paper. Automatic backups can only be opened with it.
5. The software starts as a **trial** (one phone allowed). To activate, open **License**, copy the activation code and send it to Zahi Tech. Paste the license text you receive back and press **Activate**.
6. When Windows Firewall asks about "Zahi Distribution Manager", allow it on **Private networks**, so phones can sync over Wi-Fi (port 47321).

A portable zip (`ZDM-Windows-portable.zip`) is also produced. Unzip and run `zdm_app.exe`.

### Android (field phones)
1. Install `app-release.apk` (allow "install from this source" once).
2. Open the app and choose **Connect to office**, then scan the QR code shown on the office computer under **Sync → Pair device**.
3. The phone works fully offline after pairing. It sends its work when it is on the same Wi-Fi or hotspot as the office, or by sync file.

The `.aab` file is only for publishing on Google Play.

## 2. For Zahi Tech: building

### Requirements
- Flutter 3.50 or newer (Dart 3.14), tested with Flutter 3.50.3.
- Android: Android SDK with build-tools and Java 17.
- Windows: Windows 10/11 with Visual Studio 2022 "Desktop development with C++", and Inno Setup 6 for the installer.

### Run all tests
```
cd packages/zdm_core && dart pub get && dart test
cd ../zdm_license && dart pub get && dart test
cd ../zdm_print && flutter pub get && flutter test
cd ../../apps/zdm_app && flutter pub get && flutter test
cd ../zahi_license_generator && flutter pub get && flutter test
```

### Android release
1. Make a release keystore once (keep it and its passwords safe, never in a repository):
   ```
   keytool -genkey -v -keystore zdm-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias zdm
   ```
2. Create `apps/zdm_app/android/key.properties`:
   ```
   storePassword=...
   keyPassword=...
   keyAlias=zdm
   storeFile=/full/path/zdm-release.jks
   ```
   Without this file the build is signed with the debug key (fine for testing, not for customers).
3. Build, passing the License Generator's **public** key:
   ```
   cd apps/zdm_app
   flutter build apk --release --dart-define=ZDM_LICENSE_PUBLIC_KEY=<public key>
   flutter build appbundle --release --dart-define=ZDM_LICENSE_PUBLIC_KEY=<public key>
   ```
   Output: `build/app/outputs/flutter-apk/app-release.apk` and `build/app/outputs/bundle/release/app-release.aab`.

### Windows release
```
cd apps\zdm_app
flutter build windows --release --dart-define=ZDM_LICENSE_PUBLIC_KEY=<public key>
cd ..\..
"C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\zdm_setup.iss
```
Output: `apps\zdm_app\build\windows\x64\runner\Release\` and `installer\Output\ZDM-Setup-1.0.0.exe`.

### License Generator (Zahi Tech only)
```
cd apps\zahi_license_generator
flutter build windows --release
```
Keep this program on Zahi Tech's own computer. See SECURITY_AUDIT.md for how the signing key is kept.

### GitHub Actions
`.github/workflows/build.yml` runs all of the above on GitHub's machines. Repository secrets it reads:
- `ZDM_LICENSE_PUBLIC_KEY` (public key, not secret, but kept there for convenience)
- `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` (optional; without them the APK is debug-signed)

The built files are uploaded as artifacts with "UNVERIFIED" in their names until someone installs and checks them on real devices.

**Status (13 Dec 2026):** the workflow ran successfully on GitHub and built the APK, AAB, Windows EXE, installer and License Generator. None of them has been installed on a real device yet. The builds were made without `ZDM_LICENSE_PUBLIC_KEY` (trial only) and without the Android release keystore (debug-signed).
