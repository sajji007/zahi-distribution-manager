# Wi-Fi sync guide

The office computer is the main copy of the data. Phones work offline all day and send their work to the office. No internet is needed.

## How it works
- The office computer listens on **port 47321** on the local network.
- Each phone is paired once with a QR code. Pairing makes a shared key; every sync message is encrypted with AES-GCM using that key, so others on the same Wi-Fi cannot read or change it.
- Each phone has its own invoice number prefix, so two phones never make the same invoice number.
- Every entry from a phone has its own id. If a sync is cut off and repeated, nothing is entered twice.
- An entry the office cannot accept (not enough stock, over credit limit, a locked day) goes to **Sync → Conflicts**. Fix the cause and press **Retry**. Nothing is silently dropped.

## Pairing a phone
1. Office: open **Sync** and turn on **Office sync** (the switch at the top). The screen shows the computer's address.
2. Office: **Sync → Pair a phone**, choose the user and vehicle. A QR code and a one-time code appear. The code works once, for a few minutes.
3. Phone: open the app, **Connect to office**, scan the QR code.
   For a second business on the same phone: open that business on the PC, make its code the same way, and on the phone tap **Connect another business** (login page or Settings).
4. The phone downloads products, customers, prices and its vehicle stock.

## Daily use
- Office: keep **Office sync** turned on while phones sync.
- Phone: **Sync now** whenever it is on the office Wi-Fi.
- The license decides how many phones can be paired (trial: 1).

## Without the same Wi-Fi
- **Hotspot**: turn on the hotspot on one phone or a pocket router and connect the office computer and phones to it.
- **Sync file**: on the phone, **Export file** saves the day's work as a file to share (USB cable, Bluetooth, WhatsApp to yourself). On the office computer use **Sync → Import file**; it shows what is inside before importing. The office can send a file back to a phone with the upload icon next to that phone, and the phone uses **Import file**. Files are encrypted the same way, and a file used twice adds nothing twice.

## Problems
| Problem | What to check |
|---|---|
| Phone says it cannot reach the office | Same Wi-Fi? Office app open? Windows Firewall allowed "Zahi Distribution Manager" on Private networks? Network set to Private, not Public? |
| The office computer's address changed | Pair the phone again. |
| Many entries in Conflicts | Usually stock was not loaded on the vehicle. Load it, then Retry. |

**Tested:** pairing, encrypted sync, repeated sync, conflicts and two phones selling at the same time were tested over a real local HTTP connection in automated tests. Not yet tested on real phones and a real Wi-Fi network.
