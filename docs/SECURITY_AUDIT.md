# Security audit report

Self-review of version 1.0.0 by the developer, 12 December 2026. This is not an independent audit or penetration test.

## Findings that are in place
| Area | What ZDM does | Checked by |
|---|---|---|
| Passwords and PINs | PBKDF2-SHA256, 60,000 rounds, random salt per user. Passwords are never stored or logged in plain text. | Tests |
| Login lockout | 5 wrong tries lock the user for 15 minutes; every failed login is in the audit log. | Tests |
| Auto-lock | The app locks after idle minutes set in Settings (default 15). | Code review |
| Permissions | Every service call checks the user's permission in the core, not only in the screens. A salesman sees only their own route's customers. | Tests |
| Audit trail | Logins, overrides, price changes, closings, reversals, voids and settings changes are written to `audit_log`. Posted journals are never edited or deleted. | Tests |
| License signing key | The Ed25519 private key exists only in the License Generator, encrypted with the Zahi Tech password (PBKDF2-SHA256, 200,000 rounds, AES-256-GCM) in `%APPDATA%\ZahiTech\LicenseGenerator\signing_key.json`. The customer app contains only the **public** key, given at build time with `--dart-define`. No private key is in the source. | Code review, tests |
| License checks | Signature, device code, expiry, device and module limits checked offline. Moving the clock back more than 2 hours makes the app read-only until fixed. | Tests |
| Sync | Pairing with X25519 + HKDF-SHA256 and a one-time code; every message AES-GCM encrypted and authenticated. Unknown or blocked phones are refused. Each entry has a unique id, so a replayed message cannot post twice. | Tests over real local HTTP |
| Backups | AES-256-GCM over the compressed database; header authenticated; key from the recovery code or the user's password via PBKDF2-SHA256. Changed files are refused. A safety copy is made before any restore. | Tests |
| WhatsApp | The app only prepares the text and opens WhatsApp; the user reads and sends it. No automatic or bulk sending. | Code review |
| Secrets in the repository | `.gitignore` excludes databases, backups, `signing_key.json`, `issued_licenses.jsonl`, keystores and `key.properties`. | Code review |
| Network | No internet service is used. The only listener is the office sync port 47321, on the local network, when the owner turns sync on. | Code review |

## Risks and advice
1. **Database file is not encrypted on disk.** Anyone with access to the Windows user account or a rooted phone can copy the SQLite file. Advice: Windows user passwords and BitLocker; phone screen lock. (Encrypting the database itself, e.g. SQLCipher, is a possible later step.)
2. **Android allows plain HTTP to the office** (network security config). The payload is encrypted and authenticated, so this exposes only that a sync is happening, not the data.
3. **License Generator computer** is the most valuable machine. Keep it offline when not issuing, use a strong password, and keep an offline copy of `signing_key.json` (it is useless without the password). If the key is lost, new licenses cannot be signed for existing builds.
4. **Recovery code** opens all automatic backups. Treat it like a key to the shop.
5. **A rooted or modified phone** could change its own data before sync. The office re-checks stock, credit limits and locked days on every entry, but it cannot know a price the salesman typed was not agreed. Price changes beyond the allowed list are permission-checked and logged.
6. **Release signing**: keep the Android keystore and its passwords out of the repository; in GitHub use repository secrets only.
7. No independent penetration test has been done.
