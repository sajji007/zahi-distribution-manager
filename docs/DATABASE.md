# Database and migrations

- Engine: SQLite (bundled through `sqlite3`), one file per company in the app's support folder. WAL mode, foreign keys on.
- Ids: random UUID-style text ids, so entries made on different phones never clash.
- Money: whole numbers in **paisa** (Rs 1 = 100). No floating point anywhere in money math.
- Quantities: whole numbers in the product's base unit (bottle, piece). Cartons and other units are converted with their factor.
- Stock cost: weighted average per product. Landed costs (transport, loading) are spread over purchase lines.
- Every money event posts a balanced double-entry journal. Posted entries are never edited or deleted; corrections are reversing entries.
- Every important action is written to `audit_log` with user, device and time.

## Tables (77)
settings, sequences, roles, staff, users, audit_log, cities, zones, areas, accounts, journal_entries, journal_lines, locations, vehicles, routes, container_types, suppliers, products, product_units, batches, supplier_prices, customers, customer_prices, stock_balances, product_costs, stock_movements, stock_reservations, stock_adjustments, stock_counts, stock_count_lines, stock_transfers, purchase_orders, purchase_order_lines, purchases, purchase_lines, purchase_returns, purchase_return_lines, supplier_payments, schemes, orders, order_lines, invoices, invoice_lines, delivery_failures, receipts, receipt_allocations, customer_refunds, credit_notes, sales_returns, sales_return_lines, loadings, loading_lines, loading_containers, vehicle_unloads, vehicle_closings, closing_adjustments, expense_categories, expenses, container_balances, container_movements, customer_deposits, subscriptions, prepaid_packages, dispenser_rentals, monthly_bills, production_runs, attendance, staff_transactions, devices, outbox, inbox, sync_conflicts, imported_packages, backup_history, m_vehicle_allocation, m_applied_events, m_customer_balances.

The full SQL is in [schema.sql](schema.sql). The source of truth is `packages/zdm_core/lib/src/db/schema.dart`.

## Migrations
- Migrations are a numbered list in `schema.dart` (`zdmMigrations`). The database's `PRAGMA user_version` records how many have run.
- On open, each missing migration runs inside a transaction, then `user_version` goes up by one. If one fails, nothing from it is kept.
- A database made by a newer version of ZDM (higher `user_version`) is refused, so an old program can never damage newer data.
- Rule for future versions: only **add** migrations at the end; never change one that has shipped.
- Migration 1: the full business schema. Migration 2: phone cache tables. Migration 3: `attachments` (signature and photo kept as BLOBs, so they are in every backup) and `lat`/`lng` on invoices and receipts.
- Tested: reopening keeps all data; a database from a newer version is refused.
