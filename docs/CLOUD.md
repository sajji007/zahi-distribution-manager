# ZDM Cloud (version 1.2.0)

ZDM Cloud lets the office PC, the phones and the owner work over the internet,
not only on the same Wi-Fi. It is optional: without it ZDM works fully offline
as before.

## What it does
- **Internet sync**: phones send their sales, orders, visits, recoveries and
  deliveries to the office PC through the cloud, and get rates and stock back.
  Pairing over the internet uses the company code and a 6-digit pair code
  shown on the office PC.
- **Owner / admin email login**: the owner signs in with email and password
  (in the app: Settings > Owner login, or in any browser at `<cloud link>/owner`)
  and sees today's sales, recovery, cash, team, receivables and low stock.
  More logins can be added: Admin (can get backups) and Manager (view only).
- **Cloud backup**: the office PC sends an encrypted backup once a day (the
  last 5 are kept). After signing in, the owner can restore one onto a new PC.
- **Online order page**: each shop can get its own secret link. The shop opens
  it in a browser, sees its own prices and places an order. The order arrives
  on the office PC as a booked order (number starting `web-`).

## What the server can and cannot read
- Sync messages are end-to-end encrypted between office and phone. The server
  only stores and forwards them.
- The owner summary and the cloud backups are encrypted with the company key.
  That key is locked with a key made from the owner's password on the device;
  the password itself is never sent.
- The online order page is the exception: the products and prices published
  for a shop, and the orders shops place, are readable by the server, because
  a shop uses a plain browser link.

## One Cloudflare account per customer
Each customer company gets its own free Cloudflare account, made with that
company's own email (the dealer may make it in front of them). The company's
data stays in that account; nothing runs on Zahi Tech's account, and nothing
uses Google Cloud or Firebase. Every account gets its own free limits.

## Cost
Cloudflare free plan only: Workers (100,000 requests a day) and D1 database
(5 GB). No card or paid plan is needed. A normal distributor with a few
phones syncing every 5 minutes stays far below the limits.

## Setting it up for a customer (from the office PC)
1. Make a free Cloudflare account with the customer's email at dash.cloudflare.com.
2. In Cloudflare: My Profile > API Tokens > Create Token > template
   "Edit Cloudflare Workers", add the permission Account > D1 > Edit, then
   Create Token and copy it.
3. In ZDM on the office PC: ZDM Cloud > "Set up cloud on this account" >
   paste the token. ZDM makes the database, uploads the server, turns on the
   link `https://zdm-cloud.<name>.workers.dev` and fills it in. The token is
   used only then and is not saved.
4. Enter the owner's email and a strong password > Link.

After a ZDM update, "Update cloud server" on the ZDM Cloud screen (with a
token of the same account) puts the new server code there; all data stays.

The GitHub workflow "ZDM Cloud deploy" (needs the secrets
`CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`) is kept for a test server
of Zahi Tech's own; customers do not need it.

If a home internet provider blocks `workers.dev` links, put a free
Cloudflare Pages site or a custom domain in front of the worker; the app only
needs the final link.

## Trying it without Cloudflare
`cd cloud && node --experimental-sqlite test/server.mjs 8787` runs the same
server on a PC (Node 22) for testing on a local network.
