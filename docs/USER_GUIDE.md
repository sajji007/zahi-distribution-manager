# User manual / Istemal ka tareeqa

Each section is in English, then in Roman Urdu. The app itself can be switched to Urdu in **Settings → Language**.

## 1. First start / Pehli dafa
- Fill in the setup wizard: business name, owner, phone, business type, admin username and password, main warehouse.
- Write down the **backup recovery code** that is shown once.
- *Roman Urdu:* Pehli dafa wizard mein karobar ka naam, malik ka naam, phone, admin ka username aur password, aur godown ka naam likhein. Jo **backup recovery code** dikhaya jaye, use kaghaz par likh kar sambhal lein.

## 2. Login and users / Login aur users
- Each person has their own username and password, and a role: Owner, Administrator, Manager, Accountant, Warehouse Keeper, Salesman, Delivery Driver, Cashier.
- The role decides what they can see. A salesman cannot see profit or change prices unless allowed.
- Add users in **Settings → Users**. The app locks itself after the minutes set in **Settings → Auto-lock**.
- *Roman Urdu:* Har banday ka apna username aur password hota hai. Role se tay hota hai ke woh kya dekh sakta hai. Naye user **Settings → Users** mein banayein.

## 3. Products and stock / Maal aur stock
- **Products → Add**: name, SKU or barcode, base unit (bottle, piece), extra units (carton = 12 bottles), purchase price, retail, wholesale and distributor price, minimum stock, opening stock.
- **Stock**: see stock in every warehouse and vehicle, transfer between them, adjust with a reason, mark damaged or expired. Stock never goes below zero unless the owner turns that on in Settings.
- Items with batches are sold first-expiry-first-out.
- *Roman Urdu:* **Products** mein naya maal daalein, unit aur carton ka hisaab, rate aur opening stock. **Stock** mein har godown aur gaari ka stock nazar aata hai. Stock minus mein nahi jata.

## 4. Purchases / Khareed
- **Purchases → New**: pick the supplier, add lines, add transport and other costs. These costs are spread over the items (landed cost).
- Pay the supplier now or later. The supplier's balance shows what you owe.
- *Roman Urdu:* Supplier chunein, maal aur kiraya waghera daalein. Kiraya maal ki qeemat mein shamil ho jata hai. Supplier ka baqaya alag nazar aata hai.

## 5. Customers and recovery / Gahak aur wasooli
- **Customers**: name, shop, phone, route, credit limit, price type, opening balance.
- Open a customer to see the khata (statement), receive payment, or prepare a balance reminder on WhatsApp.
- A sale over the credit limit is stopped. The owner can allow it, and that is recorded.
- *Roman Urdu:* Gahak ka khata kholein, wasooli lein, ya WhatsApp par baqaya ki yaad-dihani tayyar karein. Credit limit se zyada udhaar par system rok deta hai; owner ijazat de sakta hai.

## 6. Sales, orders and delivery / Sale, order aur delivery
- **Sale**: counter sale or van sale. Pick the customer, add items, cash, bank or wallet payment, empties collected. Schemes (buy 10 get 1, discounts) apply by themselves.
- **Book order**: the salesman takes an order; the stock is reserved. **Orders** shows each order's state (Draft, Confirmed, Loaded, Delivered, Partly delivered, Cancelled).
- **Returns**: open the customer, press **Returns**, pick the invoice, enter quantities and condition. Good stock goes back to stock, damaged or expired goes to its own place. Credit the khata, refund money or replace the goods.
- *Roman Urdu:* **Sale** se seedhi bikri. **Book order** se order, jis ka maal reserve ho jata hai. Wapas aane wala maal gahak ke page par **Returns** se — achha maal stock mein, kharab maal alag.

## 7. Vehicles, loading and daily closing / Gaari, loading aur din ka hisaab
- **Vehicles → Load**: move stock from the warehouse to the vehicle. The driver and salesman sell from it.
- At the end of the day: **Unload** what is left, then **Daily closing**. The system works out expected cash: cash sales + recovery − expenses. The salesman enters handed cash. A difference needs an explanation and the owner's approval. After approval the day is locked.
- *Roman Urdu:* Subah godown se gaari mein maal load karein. Shaam ko bacha maal utaarein aur **Daily closing** karein. System batata hai kitna cash hona chahiye; farq ho to wajah likhni hoti hai aur owner approve karta hai. Phir woh din lock ho jata hai.

## 8. Bottles and water / Bottle aur paani
- **Water**: returnable bottles (19 L etc.) per customer: given, received, balance. Security deposits are kept as money owed to the customer, not as income. Lost bottles can be charged.
- Monthly packages and delivery schedules are under Water.
- *Roman Urdu:* Har gahak ke paas kitni bottle hain, kitni wapas aayi. Security deposit aamdani nahi, gahak ki amanat hai.

## 9. Expenses / Kharche
- **Expenses → Add**: category, amount, vehicle (optional), paid from (cash, bank). Expenses entered by staff wait for approval.
- *Roman Urdu:* Kharcha likhein. Staff ka kharcha owner ke approve karne tak pending rehta hai.

## 10. Manage: routes, staff, schemes, accounts / Intezam
- **Routes**: visit days, salesman, vehicle, targets. Open a route to set the visit order of its customers (drag to reorder).
- **Staff**: salary, commission %, attendance, salary, advance and advance recovery, commission for the month.
- **Schemes**: buy X get Y, percent, fixed or quantity discount, with start and end dates. Two schemes on the same item at the same time are refused.
- **Accounts**: chart of accounts and journal entries for owner capital, withdrawals and bank transfers. A wrong journal is reversed, never deleted.
- *Roman Urdu:* Route, staff ki tankhwa aur commission, schemes, aur accounts ki entries yahan hain. Ghalat entry delete nahi hoti, ulti (reverse) entry se theek hoti hai.

## 11. Reports / Reports
Sales (by day, month, customer, salesman, route, vehicle, product, category), recovery, receivables and aging, stock, bottles, daily closings, expenses, purchases, returns, damaged stock, deposits, commission, vehicle profit, profit and loss, trial balance, balance sheet, cash flow, audit trail. Every report exports to CSV (opens in Excel).
- *Roman Urdu:* Har report CSV mein nikal sakti hai jo Excel mein khulti hai.

## 12. Printing and WhatsApp / Print aur WhatsApp
- Invoices, receipts and closing sheets print on A4, 80 mm or 58 mm, in English or Urdu, or save as PDF.
- WhatsApp: the app prepares the message and opens WhatsApp. **You check it and press send yourself.** Nothing is sent automatically.
- *Roman Urdu:* WhatsApp ka message app tayyar karti hai, bhejna aap ne khud hai.

## 13. Phones and sync / Phone aur sync
See [WIFI_SYNC_GUIDE.md](WIFI_SYNC_GUIDE.md).

## 14. Backup / Backup
See [BACKUP_GUIDE.md](BACKUP_GUIDE.md).
