# Release notes

## 1.4.25 (29 December 2026, long thermal slips print whole, unverified on devices)

- Long thermal slips are no longer cut (80mm and 58mm, on the PC): a long bill,
  khata or customer list now tells the printer its own length. If the printer
  is set to shorter paper, the rest prints on the next piece, so no line is
  lost. Short bills print exactly as before.

## 1.4.24 (29 December 2026, cash and bank put right, PC colours, unverified on devices)

- Report tables fit the PC screen: every column is visible, long names take two
  lines. No sideways scrolling.
- A customer with udhaar or an advance cannot be deleted; the app says how much
  is left. Customers > Deleted (Owner/Admin, PC) lists customers deleted
  earlier: open the old khata or bring the customer back.
- Stock > Opening stock (Owner/Admin): old godown stock on one page. Type what
  is really there; cash, supplier khata and profit do not change. A wrong
  figure is put right by typing the right one.
- Home page: "Cash in bank" beside "Cash in hand" (Owner/Admin): bank, JazzCash
  and Easypaisa together.
- Home page: tap "Cash in hand" or "Cash in bank" for one "Cash and bank" page
  (Owner/Admin): "Set real amount" makes the app show what is really there (old
  or own money, or short/extra that counts in profit). A wrong one can be deleted.
- Night cash count on the same page: counted cash beside what the app says, kept
  for every night.
- Supplier khata > Old balance: what we owed from before the app, also for a
  supplier already in the list. Cash, stock and profit do not change.
- Settlement in customer and staff khata: type the agreed balance, up or down.
  The difference counts in profit; it can be deleted from the khata.
- Home page tells how many shops paid nothing for 15 days or more (7, 15 or 30
  in Recovery list), with a WhatsApp reminder for each.
- Each of these has its own switch in Settings > Features.
- PC: new dark, easy to read colours. Navy Blue is the default; Dark Green, Deep
  Blue, Deep Indigo, Teal, Maroon and Black and Orange are in Settings >
  Language and look. Text is bolder, bigger and near black. The phone looks the
  same as before.
- No change to saved data.

## 1.4.23 (26 December 2026, delete any wrong entry, unverified on devices)

- Owner/Admin can also delete a wrong Khata discount, sale return, return
  advance and a customer's opening balance: tap the line in the customer's
  khata or in Activity. Khata, cash, stock and profit go back as if the entry
  was never made, also after a fresh start. The amount can be corrected too.
- Khata discount, sale returns and returned advances are listed in Activity.
- Deleted entries are no longer shown in khatas and lists. The Change log
  keeps who deleted what, when and how much.
- No change to saved data.

## 1.4.22 (26 December 2026, audit file and small fixes, unverified on devices)

- Audit file: Backup page on the PC, one Excel file with all accounts of the
  business (summary, every entry that moved profit, journal, khata, discounts,
  bills, payments, purchases, expenses, stock). It opens on any PC without a
  code. Owner/Admin only. No passwords, codes or phone numbers in it. It cannot
  be restored; the locked backup stays as it was.
- Fixed: the bill and receipt picture looked empty on WhatsApp's black screen.
  It is on white now.
- After a sale or a payment: "Send SMS" for shops without WhatsApp. The phone's
  message app opens filled in; the PC shows a QR code for the phone.
- A permission changed on the PC works on the phone at its next sync, without
  logging out and in.
- No change to saved data.

## 1.4.21 (25 December 2026, carton and piece in one product, unverified on devices)

- A product can have "1 Carton = how many pieces" with the carton's own purchase
  and sale rate. Empty sale rate = piece rate x pieces. The cost of a piece is
  the carton cost divided by the pieces, so profit is right either way.
- Stock is kept in pieces as before and shown as "2 ctn 5 pc" in stock, reports
  and lists. Bills print cartons and pieces as their own lines.
- New Sale and order booking have Carton and Piece buttons on each item, and
  both can go in one bill. Delivery on the phone moves by carton or by piece.
- Purchase, opening stock, stock count, transfer and vehicle loading take
  cartons and loose pieces together.
- Less than a carton left: "No full carton, only 20 pieces".
- Changing the pieces in a carton later does not change old bills.
- Old products and data stay as they are. A product already counted in cartons
  is added again with the unit Piece to use both.
- On / Off in Settings > Features ("Carton and piece").
- Fixed: changing the unit of an item in a sale or purchase now changes its rate
  with it, and deleting a line in a purchase no longer shows the wrong quantity
  in the next line.

## 1.4.20 (25 December 2026, everything fits the screen, unverified on devices)

- Categories in Products and New Sale and the status row in Orders go on to the
  next line instead of off the side of the screen. With very many, the rest
  opens with "More"; the chosen one, Low stock and Out of stock always show.
- Tabs that do not fit a phone (Stock, Purchases, Manage, Water, Printer
  settings) show on two or more lines, none hidden.
- No change to data or rules. Same for the PC and the phones.

## 1.4.19 (25 December 2026, last rate on the bill, credit per user, unverified on devices)

- Tap a bill to see what went on it: every item with quantity, rate and
  amount, discount, returned goods, total and paid. On the phone in the
  customer's Old bills; on the PC in the customer's khata and in Activity.
- New user permission "Can see customer credit (udhaar)" (Settings > Users >
  the user, on top). Everyone has it after the update; take the tick off for a
  user and he sees the customers but no balance, khata, udhaar lists or reports,
  and his bills, receipts and WhatsApp messages leave out the old balance. The
  office does not send the balance to his phone. Set in each business on its own.
  For such a user, cash above the bill shows as "Extra, goes to khata", and a
  sale over the credit limit made on the phone waits for the office.
- Deleting a phone on the PC (Sync > Phones) also clears its old record: at its
  next office Wi-Fi sync the phone first sends the work it still has, then its
  data of that business is cleared and it opens on the QR scan. Bills and
  payments stay in the office. Another business on the phone stays.
- A phone deleted or blocked earlier can be connected again with a fresh QR code
  ("Connect another business"); its unsent work comes along.
- An entry waiting for the office can be settled also after its phone is deleted.
- New Sale shows the rate this customer last got for each item, with unit and
  date (PC cart, phone item list, Payment page and the item's own window). On a
  phone it comes from the office for the user's own shops.
- The PC Sync screen shows the app version of each phone: green when it is the
  same as the PC, red with "install" when it is older.
- Update the PC and the phones both.

## 1.4.18 (24 December 2026, New Sale on one screen, Fresh start with ticks, return sale, unverified on devices)

- Deleting or editing a payment, recovery, expense or bank transfer from
  before the fresh start no longer brings old cash or old supplier udhaar
  back. A deleted old recovery still changes the shop's own udhaar.
- Entries already deleted that way in 1.4.17 or earlier are put right by
  themselves, once, when the updated app opens.
- Deleted supplier payments no longer show in the Supplier payments list.
- New Return sale screen: find the customer or the bill number, pick the bill,
  enter the quantity in the bill's own unit (Bag, Carton) or a smaller one.
  Shows the balance before and after. Opens from New Sale, from the Customers
  menu, from a customer and from a bill.
- A bill with returned goods prints "Goods returned" and "Bill after return".
- A return on a bill from before the fresh start does not change today's profit.
- Phone sync runs by itself every 5 seconds on the office Wi-Fi, also with
  nothing to send. The open office copy on the owner phone now gets new data
  in place (before, it stood still until Sync now). The button stays.
- A change made on the phone at the same moment as one on the PC: the phone
  brings fresh data by itself and says to do it again; no need to reopen.
- The PC redraws only when a phone really brought something new.
- Owner phone office: the blue bar on top is one slim line. Pages keep their
  room while typing (the keyboard space was counted twice), the bottom menu
  hides while typing, and very big phone text no longer squeezes the pages
  (Settings > Text size still makes text bigger).
- Second business on the phone: "Connect another business" on the phone's login
  page and in Settings. On the PC open the other business, make its code in
  Sync, scan it once. Then the business is picked at login. Each business keeps
  its own data on the phone; if the scan fails nothing is changed.
- The PC now answers the phones of every business, whichever one is open on it.
  Switching Office sync off is for the whole PC.
- Work left in the business that is not open on the phone is still sent.
- Daily backup also for a business that is not open on the PC but has phones.
- The phone shows the business name on the login, menu and home page.
- WhatsApp from the phone: a bill or a payment goes as a receipt picture and
  opens straight at the customer's chat, with no text in it. The text message
  is its own button. Without WhatsApp on the phone the share list opens.
- Payments: the receipt picture on WhatsApp also on the PC (before: text only).
- Bills and receipts made on a phone carry the shop's own name, address and
  phone on top, in the office's bill design, and the Zahi Tech line at the end
  (before: the software's name on top and a "Provisional" line).
- New Sale on one screen. PC: products on the left; cart, payment, totals and
  Save on the right, all showing at once. Phone: product list with + and -, a
  fixed total bar, then the Payment page. Notes, signature and photo open from
  one button.
- A discount given on the phone now reaches the office bill (before, the phone
  showed it but did not send it). The discount box shows only to staff who may
  give one.
- Fresh start has a tick for each thing: sales/profit/expenses, supplier khata,
  cash and bank, staff khata, stock, customer udhaar, customer list. Only what
  is ticked goes to zero. Stock without a tick keeps its cost, so its profit
  shows when it is sold. Owner password, typed ZERO and a backup first, as before.
- After a fresh start, a purchase bill from before it cannot be edited or
  cancelled.
- The shop's logo and payment QR also print on bills made on the phone. They
  reach the phone at a sync, only when they changed.
- Phone, customer page: "Old bills", the shop's last 5 bills of the last 60
  days, to send again as a receipt picture on WhatsApp or to print. A salesman
  gets only the shops of the own route.
- PC: the WhatsApp receipt picture is copied by itself; in the chat press
  Ctrl+V and Send. If copying fails, its folder opens as before.
- Update the PC first, then the phones.

## 1.4.17 (22 December 2026, main jobs in front, new PC look, unverified on devices)

- Home page: 12 main jobs in front, one tap each, on PC and phone. New ones: Receive payment, Add purchase, Suppliers, Pay supplier, Staff salary. Each shows only if the user may use it and the feature is on.
- Goods and stock: Suppliers and Supplier payments have their own box. On phones the menu groups are tiles, two in a row.
- New PC look: white side menu, flat white cards, khata banners in the main colour instead of yellow.
- Money > "Supplier payments" (who to pay and when) is now called "Supplier dues".

## 1.4.16 (22 December 2026, edit and return purchases, staff salaries, add from Excel, unverified on devices)
- Purchases: tap a purchase bill to open it. Owner/Admin can edit it (rate, quantity, items, supplier, paid) or delete it, with a reason; stock, the supplier's khata, cash and stock cost are corrected and the old bill stays as cancelled. A bill is not deleted once its goods are sold, returned or moved, and bills from before a fresh start are not changed. After an edit, the cost of goods already sold is corrected in total profit (Profit and loss) on the day of the edit; the old bills in Profit check keep the cost they were sold with.
- Purchases: "Return to supplier" on a purchase bill; the amount comes off the supplier's khata or is paid back.
- Suppliers: khata button on each supplier: every bill, payment and return with the running balance.
- Customers and Products: "Add from Excel" (.xlsx or CSV) with an empty list to fill in; the rows are shown first, repeated or wrong ones are left out.
- Customer page: "Khata discount" when the customer owes, "Return advance" when we hold an advance.
- Money > Staff and salaries (also Manage > Staff): add staff with a monthly salary, edit or remove them. "Give money" any time in the month; "Pay salary" at month end cuts what was already given by itself and shows what is left to pay. Each staff member has a khata (earned, given, balance); Owner/Admin can delete a wrong entry. Money taken above the salary carries to the next month. Salary counts as an expense on the day it is recorded.
- Purchase orders tab is hidden unless the business already has purchase orders; Settings > Features > "Purchase orders" shows or hides it (this switch did nothing before).

## 1.4.15 (22 December 2026, fuller fresh start, delete purchase payments, unverified on devices)
- Settings > Fresh start: "Fresh start: keep customers and udhaar" (owner only, PC, password, type ZERO, backup first). Customers and their udhaar, products and rates, and supplier names stay; stock, cash, bank and wallets, every supplier khata, profit and expenses go to zero. Old bills stay as record.
- Purchases > Supplier payments: a payment made with a purchase bill can now be deleted or edited too (owner, with a reason); the amount moves back to the supplier's khata and cash.
- Activity: previous/next day arrows, date picker and a message when a day has nothing.
- Customer khata: tap a bill to reprint it or send it on WhatsApp.

## 1.4.14 (22 December 2026, clear quantity on thermal bills, unverified on devices)
- Thermal bills (80mm, 58mm): items print as a table (Item | Qty | Rate | Amount) by default, all in full black so nothing prints faint.
- Printer settings > Design > "Thermal bill items": choose the table or the old way (item name, then "35 Bag x 3,950" and the amount); the old way also prints in full black now.

## 1.4.13 (21 December 2026, reset of stock and profit, profit check, route slips, unverified on devices)
- Settings > Fresh start: "Set stock, profit and expenses to zero" (owner only, PC only; owner username and password, type ZERO, backup saved first). Customers and their udhaar, suppliers, cash and bank, bills and products stay. Stock, profit and expenses up to today go to zero; then add stock with Add purchase at the real rate, and profit counts from then. Replaces "Start profit from today".
- Reports > Profit and accounts > Profit check: per product, quantity sold and free, sale, sale rate, cost used per unit, purchase rate, profit and profit per unit; flags "Cost differs" and "No purchase rate". Bills from before the reset are left out.
- Cancelling a bill or expense made before the profit start no longer changes today's profit.
- Route customer list print: pick shops from-to and how many on each slip (all, 10, 20, 30); each slip prints on its own so a roll printer cuts after it.

## 1.4.12 (21 December 2026, edit and delete money entries, bill designer, faster sync, unverified on devices)
- Edit and Delete (Owner/Admin only, reason needed; the old entry stays as cancelled): Expenses (tap a row), Purchases > Supplier payments (new tab), recoveries in a customer's statement, Field team > Cash received from staff, Cash to bank (Manage > Accounts). Activity also lists supplier payments and cash to bank.
- Printer settings: new Business tab (logo, business name, phone, address, footers) and Layout tab (bill designer): each part of the bill can be made bigger or smaller, moved up or down, and its words changed; the preview shows it. Printer tab: bill paper A4 / 80mm / 58mm chosen in advance, and a note that a thermal printer shows once its Windows driver is installed.
- 80mm bills fit the printer: laid out 72mm wide by default (most 80mm printers print 72mm), so the right side is not cut. Printer tab: 80mm printer prints 72 / 76 / 80mm wide (per computer).
- "Start profit from today" moved from Reports to Settings (under Fresh start); type PROFIT to use it.
- New Sale (PC) with product boxes on: an empty cart stays small so the boxes fill the screen; it grows once items are added. Boxes without a photo are smaller, with the name on top.
- Phones sync every 5 seconds on the same Wi-Fi (every 10 seconds when nothing new); owner/admin office copy refreshes every 30 seconds. PC Sync screen shows each phone's last sync as time and "seconds ago", refreshed every 10 seconds.

## 1.4.11 (21 December 2026, numbers from 001, new look for Products and Stock, unverified on devices)
- Numbers from 001: bills INV-001, customers CUS-001, purchases P-001. On first start the office PC saves a backup, then numbers its own old bills, customers and purchases again from 001 in date order (links and balances stay; ledger notes get the new bill number). Phone-made numbers keep the phone's start (e.g. D1-INV-...).
- Products: small tiles, about 6 a row, with stock on each tile and Low stock / Out of stock filters. Stock summary in the same look with small boxes on top.
- Printer settings in tabs (Design, What prints, Payment QR, Printer, Texts) with a bill preview beside them and "Print a test bill". Default printer per computer (prints at once) or ask every time.
- Reports: owner button "Start profit from today": every sale made so far shows profit 0 (sale amounts and balances stay), stock with no cost gets the purchase rate on each product, and profit counts from new sales (backup first).
- Reports: groups on the side (Main sale reports first, then Udhaar and recovery, Stock and items, Customers and routes, Salesman and vehicles, Profit and accounts); the report table fits better and shows a sideways scroll bar.
- Dashboard (Owner/Admin, PC and owner phone Office): alerts for low stock and shops above credit limit; salesman monthly targets with progress.
- Two businesses: Owner/Admin same username and password in both (login still asked on switch). Users: owner tick "Also works in" lets one salesman login work in the other business (off by default).
- Suppliers: edit and delete (one with purchases or payments is hidden, its record stays); "New supplier" button when choosing a supplier in Add purchase.

## 1.4.10 (21 December 2026, fixes, unverified on devices)
- Owner phone Office screens no longer show "Free trial: 14 days left"; they show the phone's real license (the office PC's license).
- Phone sync (PC): delete a paired phone from the list (for a phone added twice or no longer used). It cannot sync again; what it already sent stays.
- Routes: "Close route" is now "Delete route" in Edit route (its shops move to General).

## 1.4.9 (21 December 2026, bill printing and route lists, unverified on devices and printers)
- Printer settings: A4 bill design (Classic, Modern, Simple), thermal 80mm/58mm design (Classic, Bold total, Less paper), bill font (Poppins with real bold totals, or Noto Sans). Defaults: A4 Classic, thermal Bold total.
- Printer settings "Print on the bill" ticks: logo, address, phone, customer code, customer mobile (off by default), salesman name, previous balance and total due, paid and remaining, bottles/crates, thank-you line, payment QR.
- Payment QR picture: upload in Printer settings; prints beside Subtotal/Total/Previous balance (Total due below) on thermal, left of the totals on A4. Words under it default "Scan to pay / For online payment", editable.
- Bill copies: 1 copy (shop) or 2 copies (shop copy + office copy, each labelled). Sharing on WhatsApp/PDF stays one copy.
- Deposit slips (Printer settings tick, off by default): bank deposit slip after "Cash to bank", salesman cash slip after "Receive cash", and a day recovery and deposit summary on the Recovery list (Owner/Admin only).
- Customers: pick a route to see its shops in order and print the route's customer list (each shop's own balance; route total only for Owner/Admin). Route sheet also prints.
- Android: a smaller phone-only APK (ZDM-<version>-phone.apk, 64-bit phones) beside the full APK; both update in place.

## 1.4.8 (20 December 2026, owner phone does office work, unverified on devices)
- Owner/admin phone: the Office screens now save changes (add, edit, delete, rates, purchases, stock, bill cancel, users, settings) straight to the office PC over Wi-Fi. If the PC data changed meanwhile, nothing is saved and the phone asks to sync and do it again. Backup, license, pairing and cloud stay on the PC. Manager phones see no Office (it shows company totals). Needs PC and phone both on 1.4.8.
- Sync now button at the top of every phone page and inside Office.
- Phone look: one plain font, compact lists for More and menu groups, bottom bar names fit.
- Company total udhaar/recovery only for Owner and Administrator (Manager and Accountant lose it once on update; each shop's own balance still shows).
- Previous balance when adding a customer on owner, admin and manager phones.
- Routes: route sheet (shops in order with own balance, WhatsApp), route visits report, shops with no bill for 15/30 days.
- Orders: "Usual order" for the booker (4-week weekly average); dashboard warning for orders waiting 2+ days.
- Stock: low stock list with "Add purchase". "Order low stock" button removed from Purchases.
- Office times in local time; first setup option renamed "Connect this phone to the office".

## 1.4.7 (19 December 2026, full office screens on the owner's phone, unverified on devices)
- A phone paired with an owner/admin login gets "Office" first in its menu: at every Wi-Fi sync (at most every 5 minutes, or with Sync now / "Bring office data") it brings a copy of the office data and opens every office screen on it (reports, stock, products, customers, activity, recovery list...). View only: changes are made on the office PC; sales, recovery and orders still go from the phone's own menu. Passwords, PINs, sync keys and cloud tokens are removed from the copy before it leaves the PC.
- Owner/admin phone without a vehicle no longer shows Today's route, My deliveries and Closing; the bottom bar is Office, Dashboard, New Sale, Customers, More.
- Both the PC and the phone need 1.4.7 for this.

## 1.4.6 (19 December 2026, short menu, approvals, company-benefit reports, unverified on devices)
Includes everything in 1.4.5 (which was built but not shared).
- Short office menu of 8 groups (Dashboard, New Sale, Customers, Goods and stock, Orders and delivery, Money, Reports, Settings and tools); each group opens coloured boxes for its pages. F-keys still open pages directly.
- Settings opens as coloured section boxes; tap one to see that section.
- Owner/manager approval on the spot (username + PIN or password) for: discount above the role's limit, credit limit, deleting a bill, damaged/expired/missing stock and stock-count shortages.
- Settings > Limits and safety: largest discount % per role; staff login hours (owner and administrator always). Login locks for 15 minutes after 10 wrong tries.
- New reports: Profit month by month (with year total), Salesman performance and targets, Sold below cost, Rate changes, Sales and recovery away from the shop. Sales report now shows cost and profit for every grouping. Receivables by age shows the oldest unpaid days. Daily closings show the salesman.
- Recovery list (oldest udhaar first) with a WhatsApp reminder per shop; rate list to every shop on WhatsApp one by one; khata PDF for a customer (this month); today's summary on WhatsApp from the dashboard.
- Purchases: "Order low stock" makes purchase orders per supplier. Money > Supplier payments shows what is due and when; the dashboard warns 3 days before.
- Backup screen (PC): copy every backup to a Google Drive for desktop folder.
- Settings > Features (owner and administrator, on PC or phone): switch any screen or tool off; it disappears from the menu, dashboard and phones. All are on by default. A phone's change reaches the office and other phones at the next sync.

## 1.4.5 (19 December 2026, compact phone look, staff totals hidden, owner phone, unverified on devices)
- Phone screens use a compact look: smaller NotoSans text, flat white cards, slim customer rows, flat bottom bar, 4-column menu.
- New permission "See company totals" (Owner, Administrator, Manager, Accountant). Staff see each shop's own balance but not the company total on Customers.
- A phone paired with an owner/admin login gets all shops and an Office summary on its dashboard (sales, recovery, receivables, cash, profit, sales by salesman, highest balances) at every sync.
- Customers: "Over limit" filter; Udhaar and Over limit lists show the biggest balance first.
- A shop with no map point gets one from the first synced sale, recovery or visit that has a location.

## 1.4.4 (19 December 2026, New Sale top to bottom, report totals, unverified on devices)
- New Sale on PC: customer box on top (cursor starts there), product box below it (list as you type, Enter, quantity, Enter), cart below; payment on the right. Works from 900 px wide.
- Product picture boxes are small and switched off by default (Settings > Company: Product pictures in New Sale).
- Every report ends with a Total line; the chosen report opens at full width; Stock report shows quantity, cost value and sale value.

## 1.4.3 (19 December 2026, route in the customer form, unverified on devices)
- Add/edit customer always shows Route (General by default) and Shop no.; "+ New route" makes a route right there.
- Customer list and khata page show the route and shop number.

## 1.4.2 (19 December 2026, point-of-sale look, customer routes, fresh start, unverified on devices)
- Point-of-sale look: dark side menu, coloured total boxes; Reports is one dashboard (totals, all reports as cards, the chosen report beside them).
- New Sale: cursor starts in the customer box (name or mobile, Enter), then the product box (name, item code or barcode, Enter), then quantity (Enter) adds it to the cart.
- Customer routes: General (no route) list, shops numbered 1, 2, 3 (add, remove, drag; saves at once); the next shop number fills itself in the customer form and can be changed.
- Reports and Activity: Today, Yesterday, Last 7 days, This month, Last month; search any bill by number or customer to reprint.
- Cash to bank (and back) in Manage > Accounts; Credit (udhaar) day by day report.
- Settings in cards; one license activation covers every business on the PC.
- Settings > Fresh start: keeps customers (route, shop no., credit limit), staff, users and settings; removes products, stock, bills, payments and balances. A backup is saved first.

## 1.4.1 (19 December 2026, bill branding and printer settings, unverified on devices)
- Every bill ends with "Software by Zahi Tech: 03018820444".
- Settings > Printer: bill text size (small to extra large), an extra line under the business name, and your own thank-you line.

## 1.4.0 (19 December 2026, businesses, routes, insights, WhatsApp bill picture, unverified on devices)
- Each business keeps its own records in its own file; Add business in Settings; pick the business at login.
- Route menu: add, edit and close routes, shop order within a route.
- Users: edit and delete (users with work on record are blocked instead).
- New sale: full-width cash box, Full cash and Bill + old balance buttons; delivery takes cash too.
- Stock value total at cost and at sale price.
- Insights dashboard and new reports: best and slow sellers, dead stock, stock by category, top customers, top payments, payment methods, outstanding by route.
- WhatsApp sends the bill as a picture with previous balance, this bill, total due, cash and balance.
- Colours: Royal Indigo by default; Hara Bazaar, Teal, Gold and Sky in Settings.

## 1.3.0 (19 December 2026, office finalize and two businesses, unverified on devices)
Installs over 1.2.0 on the PC and keeps all data (the company file upgrades itself to schema 6).
- Phone without a vehicle (manager) sees warehouse stock and sells from it.
- Users: tap a user to change role, single permissions, password and PIN. Add user sets staff type from the role.
- Live Wi-Fi/LAN sync: a paired phone syncs every few seconds on the office network and works offline otherwise; the PC remembers "Office sync on".
- Activity screen: every sale, payment, recovery, expense, order and cash handover with who did it; admin edits or deletes (reversal), reprints bills and receipts, change log.
- Staff cash: cash in hand per person, "Receive cash" with today's recoveries ticked one by one, recovery voucher print.
- Orders: office edits booked orders and makes bills for all ticked orders in one click; print all bills of a day or route in shop order.
- Dispatch: vehicle is optional (bill straight from the warehouse); load sheet print.
- Bills print Subtotal, Total, Previous balance, Total due, Paid, Balance.
- Sale: "Bill + old balance" button, change to give back, payment above the bill goes to the old balance.
- Minimum sale rate per product (only admin can sell lower). Admin edits and deletes customers and products (archived/inactive when they have history).
- Two businesses: set a second business name in Settings; each customer belongs to one; both show in New Sale; bills carry the customer's business name; sales report by business.
- Customer form: route and shop number. Reports: market outstanding by route. Team today: route progress.

## 1.2.0 (15 December 2026, field team and cloud, unverified on devices)
Everything from 1.1.0 stays, with the same "Hara Bazaar" look.
- Fixed: on a PC without the Microsoft Visual C++ Redistributable, ZDM and the License Generator stopped with "VCRUNTIME140_1.dll was not found". The needed runtime files now come with the installer and the portable zip.
- Installed on D: or E:, ZDM keeps its data and local backups on that same drive in "ZDM Data" (an existing company in AppData is copied there once). Installed on C:, data stays in AppData as before.
- Uninstall now asks whether to also delete this PC's ZDM data, for a completely fresh start (default: keep it).
- Licensed builds: the Zahi Tech signing key is now built into the License Generator (apps/zahi_license_generator/lib/signing_seed.dart) and its public key into ZDM (apps/zdm_app/lib/license_key.dart). The Generator opens ready to make licenses with no key file or password. Never give the Generator or this repository to anyone.
- One app for everyone: Admin, Manager, Order booker, Salesman, Driver and Warehouse logins, each sees only its own screens. Existing companies get the new Order booker role on update.
- Order booker (phone): "My route" with today's shops, search, done/left filter and a visit sheet per shop: new order, repeat last order, recovery, or no order with a reason. Visits keep GPS (when allowed) and show on the office "Team today" screen.
- Delivery (phone): "My deliveries" with each order, change quantities, cash and digital payment, signature/photo/GPS proof, or mark failed with a reason.
- Office: new Dispatch screen (pick ready orders, see the load summary, assign vehicle and warehouse) with a delivery board, and "Team today" with visits, sales, recovery and map links.
- ZDM Cloud (optional, free Cloudflare plan, see CLOUD.md): internet sync and pairing for phones, owner/admin email login with a live dashboard in the app or any browser, daily encrypted cloud backup with restore, and an online order page with a secret link per shop (share by WhatsApp).
- Screen fit: text size setting (small to extra large) and automatic size for small phones, tablets and big PC screens; side menu from tablet width.
- Own Cloudflare per customer: on the office PC, ZDM Cloud > "Set up cloud on this account" takes a Cloudflare token of the customer's own free account and puts the cloud server there (database, server, link, daily clean-up). "Update cloud server" updates it after a ZDM update. See CLOUD.md.
- Not online yet anywhere: no Cloudflare account has been set up, and the setup has only been tried against a stand-in for Cloudflare's API.

## 1.1.0 (14 December 2026, new look, unverified on devices)
- New interface, design "Hara Bazaar": green and orange colours, Poppins font, soft cards and 3D icons, like a shopping app. It starts from the very first screen (setup and login).
- Phone: bottom menu with Home, Products, a big orange New Sale button, Customers and More (all other screens as big tiles). Windows: green side menu with the F-key next to each item.
- Dashboard: today's sales, recovery, expenses and cash, a 7-day sales chart, quick buttons and today's top products.
- Products: picture cards with stock badges and category filters; a product photo can be added (phone camera or gallery, or a file on Windows). Photos stay on the office PC and are not sent to phones.
- New sale: on a wide Windows screen the products are on the left and the cart on the right; tap a product to add it, +/- to change quantity; adding the same product again increases its quantity.
- Customers: receivables summary, Udhaar filter, and a khata page with big action buttons. Stock: value summary and a card per product with a low-stock bar.
- All pop-up forms are full-screen on the phone and cards on Windows.
- License Generator: same new look, plan buttons, quick "1 month / 1 year / Lifetime" buttons, a summary before making the license, search and Active / Ending soon counts on issued licenses.
- New app icons: green "Z" for the app, orange shield for the License Generator, also on the Windows installer.
- Fixed: Purchases and vehicle detail screens could crash with the new tab style (found by a new test that opens every screen with the real theme on PC and phone sizes, in English and Urdu).

## 1.0.0 update (13 December 2026, unverified on devices)
- After a partial delivery the rest of the order stays reserved, so it cannot be sold to someone else by mistake.
- New screens: purchase orders (create, receive, cancel), stock count, and special rates per customer.
- Proof of delivery: customer signature, photo of the goods, and GPS location (only when the user taps), kept in the database and sent from the phone with sync. Database migration 3 adds this; old data is kept.
- Barcode: USB scanner in every product search on Windows, camera scan on the phone.
- Windows keyboard shortcuts (F1 to F9) and a company logo on printed documents.
- The daily backup is also checked every hour while the app is open.

## 1.0.0 (first build, 12 December 2026, unverified)
First version of Zahi Distribution Manager by Zahi Tech.

- One app for Windows (office) and Android (salesman, driver, warehouse), fully offline, English and Urdu.
- Products with units and cartons, retail, wholesale and distributor prices plus customer prices, weighted-average cost, landed cost on purchases.
- Stock in warehouses and vehicles with FEFO batches, transfers, damaged and expired, no negative stock.
- Orders, pre-sales, van and counter sales, partial delivery, returns, schemes, credit limits with owner override.
- Vehicle loading, unloading and daily closing with cash difference approval and day lock.
- Returnable bottles and the mineral water module (deposits, packages, dispensers, monthly bills).
- Staff, routes, attendance, salary, advances and commission.
- Full double-entry accounting with balance sheet, profit and loss, trial balance and cash flow; 19 reports with CSV export.
- Encrypted Wi-Fi sync and sync files for phones, with conflicts shown for review.
- Encrypted backups (Windows prefers drive E:), restore with safety copy.
- PDF and thermal printing in English and Urdu; WhatsApp messages prepared for the user to send.
- Offline licensing with a 14-day trial, and a separate Windows License Generator for Zahi Tech.

Builds were made on GitHub on 13 December 2026 but have not been tried on devices yet; they are trial-only until rebuilt with the license public key. See KNOWN_LIMITATIONS.md.
