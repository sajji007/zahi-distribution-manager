# Google Drive configuration guide

## What works today
ZDM does **not** talk to Google Drive directly yet. On Android, **Backup → Backup now** opens the share menu. Choose **Drive** and save the file in the customer's **own** Google account. This uses the customer's Drive app; ZDM never sees their Google password. The backup file is already encrypted, so Google cannot read it.

On Windows, the customer can point the backup folder at their Google Drive for desktop folder (for example `G:\My Drive\ZDM Backups`), and Drive for desktop uploads it.

Neither way has been tested on a real device yet.

## Direct Drive upload (not built, not verified)
A direct, scheduled upload would need each customer's own sign-in with Google. ZDM must **not** use one shared Zahi Tech Google account for customer data. The steps below are what Zahi Tech would do to build it; they have not been done.

1. In Google Cloud Console, create a project for Zahi Tech (free).
2. Enable the **Google Drive API**.
3. Set up the **OAuth consent screen** (External), app name "Zahi Distribution Manager", with the scope `https://www.googleapis.com/auth/drive.file` only. This scope lets the app see only files it created, not the rest of the customer's Drive.
4. Create OAuth client IDs:
   - **Android**: package name `com.zahitech.zdm_app` and the SHA-1 of the release keystore (`keytool -list -v -keystore zdm-release.jks -alias zdm`).
   - **Desktop app** for Windows (sign-in in the browser with a loopback redirect).
5. Add the `google_sign_in` and `googleapis` packages and upload backups to a folder named "ZDM Backups" in the signed-in customer's Drive.
6. Before releasing to many customers, Google's app verification is needed for the consent screen.
7. Test on a real Android phone and a Windows computer with a real Google account before calling it working.

Client IDs are not secret, but must not be mixed with any other product's (for example Zahi Karigar's).
