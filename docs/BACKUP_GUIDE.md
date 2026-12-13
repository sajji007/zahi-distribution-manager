# Backup and recovery guide

## What a backup is
A single file named like `ZDM-backup-20261212103000-auto-1a2b3c.zdmbak`. Inside is the whole company database, compressed and encrypted with AES-256-GCM. Without the code or password it cannot be opened or changed.

## Where backups go
- Windows: `E:\ZahiTech\ZDM Backups` if drive E: exists, otherwise D:, otherwise Documents. C: is avoided because it is lost first when Windows is reinstalled. You can change the folder in **Backup → Change folder** (a USB drive is a good choice).
- Android: the app's documents folder. Use **Backup now** and choose Google Drive (or any app) in the share menu to keep a copy outside the phone.

## Automatic backups
- Once a day after login. The newest 30 automatic backups are kept; older automatic ones are deleted. Manual backups are never deleted by the app.
- Automatic backups are opened with the **backup recovery code** from the setup wizard. A user allowed to manage backups (the owner by default) can see it again on the Backup screen.

## Manual backup with your own password
**Backup → Backup with my own password**. Only that password opens it. If the password is lost, the backup cannot be opened by anyone, including Zahi Tech.

## Restore
1. **Backup → Restore** and pick the file.
2. Enter the recovery code or the password.
3. The app first makes a safety backup of the current data, then restores.
4. The license is tied to the computer, so on a new computer you may need a new license from Zahi Tech.

## Good habits
- Copy a backup to a USB drive or your own Google Drive every week.
- Keep the recovery code on paper, away from the computer.
- Try a restore once on a spare computer so you know it works.

**Tested:** backup, restore, wrong code refused, tampered file refused, and keeping 30 automatic backups were tested in automated tests.
