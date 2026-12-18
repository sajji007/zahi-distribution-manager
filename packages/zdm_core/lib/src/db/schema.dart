/// Versioned database migrations. Each entry upgrades the schema by one
/// version. Never edit a released migration; append a new one instead.
///
/// Conventions:
/// * every id is a TEXT UUID (stable across devices)
/// * money columns are INTEGER paisa
/// * quantity columns are INTEGER base units of the product
/// * dates are TEXT 'YYYY-MM-DD' (Asia/Karachi business date)
/// * timestamps are TEXT ISO-8601 UTC
const List<String> zdmMigrations = [_v1, _v2, _v3, _v4, _v5, _v6];

const _v1 = r'''
CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE sequences (name TEXT PRIMARY KEY, next INTEGER NOT NULL);

CREATE TABLE roles (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, permissions TEXT NOT NULL,
  is_system INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
CREATE TABLE staff (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, phone TEXT, kind TEXT NOT NULL,
  salary_monthly INTEGER NOT NULL DEFAULT 0,
  sales_commission_bp INTEGER NOT NULL DEFAULT 0,
  sales_commission_fixed INTEGER NOT NULL DEFAULT 0,
  recovery_commission_bp INTEGER NOT NULL DEFAULT 0,
  daily_sales_target INTEGER NOT NULL DEFAULT 0,
  monthly_sales_target INTEGER NOT NULL DEFAULT 0,
  monthly_recovery_target INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);
CREATE TABLE users (
  id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE COLLATE NOCASE, display_name TEXT NOT NULL,
  role_id TEXT NOT NULL REFERENCES roles(id), staff_id TEXT REFERENCES staff(id),
  password_hash TEXT, pin_hash TEXT, extra_permissions TEXT NOT NULL DEFAULT '[]',
  denied_permissions TEXT NOT NULL DEFAULT '[]',
  failed_attempts INTEGER NOT NULL DEFAULT 0, locked_until TEXT,
  active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);
CREATE TABLE audit_log (
  id TEXT PRIMARY KEY, at TEXT NOT NULL, user_id TEXT, device_id TEXT, action TEXT NOT NULL,
  entity TEXT, entity_id TEXT, details TEXT);
CREATE INDEX ix_audit_at ON audit_log(at);

CREATE TABLE cities (id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE zones (id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, city_id TEXT REFERENCES cities(id));
CREATE TABLE areas (id TEXT PRIMARY KEY, name TEXT NOT NULL, city_id TEXT REFERENCES cities(id),
  zone_id TEXT REFERENCES zones(id), UNIQUE(name, city_id));

CREATE TABLE accounts (
  id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, name_ur TEXT,
  type TEXT NOT NULL CHECK (type IN ('asset','liability','equity','income','expense')),
  subtype TEXT, parent_id TEXT REFERENCES accounts(id), is_system INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
CREATE TABLE journal_entries (
  id TEXT PRIMARY KEY, entry_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL,
  source_type TEXT NOT NULL, source_id TEXT, source_key TEXT NOT NULL UNIQUE,
  memo TEXT, reversal_of TEXT REFERENCES journal_entries(id), reversed_by TEXT,
  created_by TEXT, created_at TEXT NOT NULL);
CREATE INDEX ix_je_date ON journal_entries(date);
CREATE TABLE journal_lines (
  id TEXT PRIMARY KEY, entry_id TEXT NOT NULL REFERENCES journal_entries(id),
  account_id TEXT NOT NULL REFERENCES accounts(id),
  debit INTEGER NOT NULL DEFAULT 0 CHECK (debit >= 0),
  credit INTEGER NOT NULL DEFAULT 0 CHECK (credit >= 0),
  party_type TEXT, party_id TEXT, vehicle_id TEXT, route_id TEXT, staff_id TEXT, location_id TEXT,
  memo TEXT);
CREATE INDEX ix_jl_entry ON journal_lines(entry_id);
CREATE INDEX ix_jl_account ON journal_lines(account_id);
CREATE INDEX ix_jl_party ON journal_lines(party_type, party_id);
-- Posted financial records are never edited or deleted: reversal entries are used.
CREATE TRIGGER trg_jl_no_update BEFORE UPDATE ON journal_lines BEGIN SELECT RAISE(ABORT, 'posted journal lines are immutable'); END;
CREATE TRIGGER trg_jl_no_delete BEFORE DELETE ON journal_lines BEGIN SELECT RAISE(ABORT, 'posted journal lines are immutable'); END;
CREATE TRIGGER trg_je_no_delete BEFORE DELETE ON journal_entries BEGIN SELECT RAISE(ABORT, 'posted journal entries are immutable'); END;

CREATE TABLE locations (
  id TEXT PRIMARY KEY, type TEXT NOT NULL CHECK (type IN ('warehouse','vehicle','damaged','expired','in_transit')),
  name TEXT NOT NULL, address TEXT, vehicle_id TEXT, active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
CREATE TABLE vehicles (
  id TEXT PRIMARY KEY, number TEXT NOT NULL UNIQUE COLLATE NOCASE, type TEXT,
  driver_id TEXT REFERENCES staff(id), salesman_id TEXT REFERENCES staff(id),
  capacity_base INTEGER NOT NULL DEFAULT 0, route_id TEXT, location_id TEXT NOT NULL REFERENCES locations(id),
  cash_account_id TEXT NOT NULL REFERENCES accounts(id), active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);
CREATE TABLE routes (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, zone_id TEXT REFERENCES zones(id),
  area_id TEXT REFERENCES areas(id), salesman_id TEXT REFERENCES staff(id),
  vehicle_id TEXT REFERENCES vehicles(id), visit_days TEXT NOT NULL DEFAULT '',
  daily_sales_target INTEGER NOT NULL DEFAULT 0, monthly_sales_target INTEGER NOT NULL DEFAULT 0,
  monthly_recovery_target INTEGER NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);

CREATE TABLE container_types (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, name_ur TEXT, kind TEXT NOT NULL,
  deposit_amount INTEGER NOT NULL DEFAULT 0, lost_charge INTEGER NOT NULL DEFAULT 0,
  damaged_charge INTEGER NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);

CREATE TABLE suppliers (
  id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, contact_person TEXT,
  phone TEXT, whatsapp TEXT, address TEXT, city TEXT, payment_terms_days INTEGER NOT NULL DEFAULT 0,
  notes TEXT, archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);

CREATE TABLE products (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, name_ur TEXT, sku TEXT NOT NULL UNIQUE COLLATE NOCASE,
  barcode TEXT, image_path TEXT, category TEXT, brand TEXT, manufacturer TEXT,
  supplier_id TEXT REFERENCES suppliers(id), base_unit TEXT NOT NULL,
  purchase_price INTEGER NOT NULL DEFAULT 0, retail_price INTEGER NOT NULL DEFAULT 0,
  wholesale_price INTEGER NOT NULL DEFAULT 0, distributor_price INTEGER NOT NULL DEFAULT 0,
  min_stock INTEGER NOT NULL DEFAULT 0, max_stock INTEGER NOT NULL DEFAULT 0,
  tax_rate_bp INTEGER NOT NULL DEFAULT 0, tax_inclusive INTEGER NOT NULL DEFAULT 1,
  track_batch INTEGER NOT NULL DEFAULT 0, track_expiry INTEGER NOT NULL DEFAULT 0,
  container_type_id TEXT REFERENCES container_types(id),
  active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);
CREATE INDEX ix_products_barcode ON products(barcode);
-- Prices in products are per BASE unit. A unit's factor is how many base units it contains.
CREATE TABLE product_units (
  id TEXT PRIMARY KEY, product_id TEXT NOT NULL REFERENCES products(id), name TEXT NOT NULL,
  factor INTEGER NOT NULL CHECK (factor > 0), is_base INTEGER NOT NULL DEFAULT 0,
  sale_price INTEGER, purchase_price INTEGER, barcode TEXT, allow_sale INTEGER NOT NULL DEFAULT 1,
  allow_purchase INTEGER NOT NULL DEFAULT 1, UNIQUE(product_id, name));
CREATE TABLE batches (
  id TEXT PRIMARY KEY, product_id TEXT NOT NULL REFERENCES products(id), batch_no TEXT NOT NULL,
  mfg_date TEXT, expiry_date TEXT, created_at TEXT NOT NULL, UNIQUE(product_id, batch_no));
CREATE TABLE supplier_prices (
  supplier_id TEXT NOT NULL, product_id TEXT NOT NULL, unit_id TEXT NOT NULL, price INTEGER NOT NULL,
  PRIMARY KEY (supplier_id, product_id, unit_id));

CREATE TABLE customers (
  id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, shop_name TEXT,
  mobile TEXT, whatsapp TEXT, address TEXT, area_id TEXT REFERENCES areas(id),
  city_id TEXT REFERENCES cities(id), route_id TEXT REFERENCES routes(id), visit_seq INTEGER NOT NULL DEFAULT 0,
  category TEXT NOT NULL DEFAULT 'general', price_tier TEXT NOT NULL DEFAULT 'retail',
  salesman_id TEXT REFERENCES staff(id), credit_limit INTEGER NOT NULL DEFAULT 0,
  payment_terms_days INTEGER NOT NULL DEFAULT 0, lat REAL, lng REAL, delivery_days TEXT NOT NULL DEFAULT '',
  billing_mode TEXT NOT NULL DEFAULT 'per_delivery', notes TEXT,
  archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);
CREATE INDEX ix_customers_route ON customers(route_id, visit_seq);
CREATE INDEX ix_customers_mobile ON customers(mobile);
CREATE TABLE customer_prices (
  customer_id TEXT NOT NULL, product_id TEXT NOT NULL, unit_id TEXT NOT NULL, price INTEGER NOT NULL,
  PRIMARY KEY (customer_id, product_id, unit_id));

CREATE TABLE stock_balances (
  product_id TEXT NOT NULL, location_id TEXT NOT NULL, batch_id TEXT NOT NULL DEFAULT '',
  qty INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (product_id, location_id, batch_id));
CREATE TABLE product_costs (
  product_id TEXT PRIMARY KEY, qty INTEGER NOT NULL DEFAULT 0, value INTEGER NOT NULL DEFAULT 0,
  last_unit_cost_milli INTEGER NOT NULL DEFAULT 0);
CREATE TABLE stock_movements (
  id TEXT PRIMARY KEY, txn_id TEXT NOT NULL, txn_type TEXT NOT NULL, date TEXT NOT NULL,
  product_id TEXT NOT NULL, batch_id TEXT NOT NULL DEFAULT '', from_location_id TEXT, to_location_id TEXT,
  qty INTEGER NOT NULL CHECK (qty > 0), value INTEGER NOT NULL DEFAULT 0, reason TEXT, note TEXT,
  created_by TEXT, created_at TEXT NOT NULL);
CREATE INDEX ix_sm_product ON stock_movements(product_id, date);
CREATE INDEX ix_sm_txn ON stock_movements(txn_id);
CREATE TABLE stock_reservations (
  id TEXT PRIMARY KEY, order_id TEXT NOT NULL, product_id TEXT NOT NULL, location_id TEXT NOT NULL,
  qty INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'active', created_at TEXT NOT NULL);
CREATE INDEX ix_res_active ON stock_reservations(product_id, location_id, status);
CREATE TABLE stock_adjustments (
  id TEXT PRIMARY KEY, adj_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL, location_id TEXT NOT NULL,
  kind TEXT NOT NULL, reason TEXT NOT NULL, created_by TEXT, journal_id TEXT, created_at TEXT NOT NULL);
CREATE TABLE stock_counts (
  id TEXT PRIMARY KEY, count_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL, location_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open', created_by TEXT, posted_adjustment_id TEXT, created_at TEXT NOT NULL);
CREATE TABLE stock_count_lines (
  id TEXT PRIMARY KEY, count_id TEXT NOT NULL REFERENCES stock_counts(id), product_id TEXT NOT NULL,
  batch_id TEXT NOT NULL DEFAULT '', system_qty INTEGER NOT NULL, counted_qty INTEGER NOT NULL);
CREATE TABLE stock_transfers (
  id TEXT PRIMARY KEY, transfer_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL,
  from_location_id TEXT NOT NULL, to_location_id TEXT NOT NULL, kind TEXT NOT NULL, ref_id TEXT,
  note TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE purchase_orders (
  id TEXT PRIMARY KEY, po_no TEXT NOT NULL UNIQUE, supplier_id TEXT NOT NULL REFERENCES suppliers(id),
  date TEXT NOT NULL, expected_date TEXT, status TEXT NOT NULL DEFAULT 'open', notes TEXT,
  total INTEGER NOT NULL DEFAULT 0, created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE purchase_order_lines (
  id TEXT PRIMARY KEY, po_id TEXT NOT NULL REFERENCES purchase_orders(id), product_id TEXT NOT NULL,
  unit_id TEXT NOT NULL, qty INTEGER NOT NULL, base_qty INTEGER NOT NULL, price INTEGER NOT NULL,
  received_base_qty INTEGER NOT NULL DEFAULT 0);
CREATE TABLE purchases (
  id TEXT PRIMARY KEY, purchase_no TEXT NOT NULL UNIQUE, supplier_id TEXT NOT NULL REFERENCES suppliers(id),
  supplier_invoice_no TEXT NOT NULL, date TEXT NOT NULL, warehouse_id TEXT NOT NULL, po_id TEXT,
  subtotal INTEGER NOT NULL, discount INTEGER NOT NULL DEFAULT 0, transport INTEGER NOT NULL DEFAULT 0,
  other_costs INTEGER NOT NULL DEFAULT 0, tax INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL,
  paid INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'posted', journal_id TEXT,
  notes TEXT, created_by TEXT, created_at TEXT NOT NULL, UNIQUE (supplier_id, supplier_invoice_no));
CREATE TABLE purchase_lines (
  id TEXT PRIMARY KEY, purchase_id TEXT NOT NULL REFERENCES purchases(id), product_id TEXT NOT NULL,
  unit_id TEXT NOT NULL, qty INTEGER NOT NULL, base_qty INTEGER NOT NULL, free_base_qty INTEGER NOT NULL DEFAULT 0,
  price INTEGER NOT NULL, discount INTEGER NOT NULL DEFAULT 0, landed_alloc INTEGER NOT NULL DEFAULT 0,
  inventory_value INTEGER NOT NULL, batch_id TEXT NOT NULL DEFAULT '', returned_base_qty INTEGER NOT NULL DEFAULT 0);
CREATE TABLE purchase_returns (
  id TEXT PRIMARY KEY, return_no TEXT NOT NULL UNIQUE, purchase_id TEXT REFERENCES purchases(id),
  supplier_id TEXT NOT NULL, date TEXT NOT NULL, location_id TEXT NOT NULL, total INTEGER NOT NULL,
  reason TEXT NOT NULL, settlement TEXT NOT NULL, journal_id TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE purchase_return_lines (
  id TEXT PRIMARY KEY, return_id TEXT NOT NULL, purchase_line_id TEXT, product_id TEXT NOT NULL,
  base_qty INTEGER NOT NULL, amount INTEGER NOT NULL, cost INTEGER NOT NULL, batch_id TEXT NOT NULL DEFAULT '');
CREATE TABLE supplier_payments (
  id TEXT PRIMARY KEY, payment_no TEXT NOT NULL UNIQUE, supplier_id TEXT NOT NULL, date TEXT NOT NULL,
  amount INTEGER NOT NULL CHECK (amount > 0), method TEXT NOT NULL, account_id TEXT NOT NULL,
  purchase_id TEXT, ref TEXT, journal_id TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE schemes (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL
    CHECK (type IN ('percent','fixed','qty_discount','buy_x_get_y')),
  product_id TEXT, category TEXT, customer_category TEXT, unit_id TEXT,
  min_base_qty INTEGER NOT NULL DEFAULT 0, buy_base_qty INTEGER NOT NULL DEFAULT 0,
  free_base_qty INTEGER NOT NULL DEFAULT 0, free_product_id TEXT, value INTEGER NOT NULL DEFAULT 0,
  start_date TEXT NOT NULL, end_date TEXT NOT NULL, supplier_funded INTEGER NOT NULL DEFAULT 0,
  supplier_id TEXT, active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);

CREATE TABLE orders (
  id TEXT PRIMARY KEY, order_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL REFERENCES customers(id),
  salesman_id TEXT, route_id TEXT, vehicle_id TEXT, date TEXT NOT NULL, delivery_date TEXT,
  status TEXT NOT NULL, notes TEXT, subtotal INTEGER NOT NULL DEFAULT 0, discount INTEGER NOT NULL DEFAULT 0,
  total INTEGER NOT NULL DEFAULT 0, credit_override_by TEXT, device_id TEXT, created_by TEXT,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 1);
CREATE INDEX ix_orders_status ON orders(status, delivery_date);
CREATE TABLE order_lines (
  id TEXT PRIMARY KEY, order_id TEXT NOT NULL REFERENCES orders(id), product_id TEXT NOT NULL,
  unit_id TEXT NOT NULL, unit_name TEXT NOT NULL, factor INTEGER NOT NULL, qty INTEGER NOT NULL,
  base_qty INTEGER NOT NULL, price INTEGER NOT NULL, discount INTEGER NOT NULL DEFAULT 0,
  free_base_qty INTEGER NOT NULL DEFAULT 0, scheme_id TEXT, delivered_base_qty INTEGER NOT NULL DEFAULT 0);

CREATE TABLE invoices (
  id TEXT PRIMARY KEY, invoice_no TEXT NOT NULL UNIQUE, kind TEXT NOT NULL,
  customer_id TEXT NOT NULL REFERENCES customers(id), order_id TEXT, delivery_key TEXT UNIQUE,
  vehicle_id TEXT, location_id TEXT NOT NULL, salesman_id TEXT, route_id TEXT, date TEXT NOT NULL,
  subtotal INTEGER NOT NULL, discount INTEGER NOT NULL DEFAULT 0, tax INTEGER NOT NULL DEFAULT 0,
  total INTEGER NOT NULL, paid_at_sale INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'posted',
  journal_id TEXT, signature_path TEXT, photo_path TEXT, notes TEXT, credit_override_by TEXT,
  device_id TEXT, content_hash TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE INDEX ix_inv_date ON invoices(date);
CREATE INDEX ix_inv_customer ON invoices(customer_id);
CREATE TABLE invoice_lines (
  id TEXT PRIMARY KEY, invoice_id TEXT NOT NULL REFERENCES invoices(id), order_line_id TEXT,
  product_id TEXT NOT NULL, unit_id TEXT NOT NULL, unit_name TEXT NOT NULL, factor INTEGER NOT NULL,
  qty INTEGER NOT NULL, base_qty INTEGER NOT NULL, price INTEGER NOT NULL, discount INTEGER NOT NULL DEFAULT 0,
  free_base_qty INTEGER NOT NULL DEFAULT 0, scheme_id TEXT, tax INTEGER NOT NULL DEFAULT 0,
  line_total INTEGER NOT NULL, cogs INTEGER NOT NULL DEFAULT 0, free_cost INTEGER NOT NULL DEFAULT 0,
  returned_base_qty INTEGER NOT NULL DEFAULT 0, batch_alloc TEXT);
CREATE TABLE delivery_failures (
  id TEXT PRIMARY KEY, order_id TEXT NOT NULL, date TEXT NOT NULL, reason TEXT NOT NULL,
  created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE receipts (
  id TEXT PRIMARY KEY, receipt_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL REFERENCES customers(id),
  date TEXT NOT NULL, amount INTEGER NOT NULL CHECK (amount > 0), method TEXT NOT NULL,
  account_id TEXT NOT NULL, kind TEXT NOT NULL CHECK (kind IN ('sale_payment','recovery','advance')),
  invoice_id TEXT, vehicle_id TEXT, salesman_id TEXT, ref TEXT, journal_id TEXT,
  status TEXT NOT NULL DEFAULT 'posted', device_id TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE INDEX ix_rcpt_date ON receipts(date);
CREATE TABLE receipt_allocations (
  receipt_id TEXT NOT NULL, invoice_id TEXT NOT NULL, amount INTEGER NOT NULL,
  PRIMARY KEY (receipt_id, invoice_id));
CREATE TABLE customer_refunds (
  id TEXT PRIMARY KEY, refund_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL, date TEXT NOT NULL,
  amount INTEGER NOT NULL CHECK (amount > 0), method TEXT NOT NULL, account_id TEXT NOT NULL,
  reason TEXT NOT NULL, kind TEXT NOT NULL, ref_id TEXT, vehicle_id TEXT, journal_id TEXT,
  created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE credit_notes (
  id TEXT PRIMARY KEY, note_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL, date TEXT NOT NULL,
  amount INTEGER NOT NULL CHECK (amount > 0), reason TEXT NOT NULL, source TEXT NOT NULL, ref_id TEXT,
  journal_id TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE sales_returns (
  id TEXT PRIMARY KEY, return_no TEXT NOT NULL UNIQUE, invoice_id TEXT REFERENCES invoices(id),
  customer_id TEXT NOT NULL, date TEXT NOT NULL, location_id TEXT NOT NULL, reason TEXT NOT NULL,
  settlement TEXT NOT NULL, total INTEGER NOT NULL, journal_id TEXT, authorized_by TEXT,
  vehicle_id TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE sales_return_lines (
  id TEXT PRIMARY KEY, return_id TEXT NOT NULL, invoice_line_id TEXT, product_id TEXT NOT NULL,
  base_qty INTEGER NOT NULL, condition TEXT NOT NULL, amount INTEGER NOT NULL, cost INTEGER NOT NULL);

CREATE TABLE loadings (
  id TEXT PRIMARY KEY, loading_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL, vehicle_id TEXT NOT NULL,
  driver_id TEXT, salesman_id TEXT, route_id TEXT, warehouse_id TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'initial', status TEXT NOT NULL DEFAULT 'draft', notes TEXT,
  confirmed_by TEXT, confirmed_at TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE loading_lines (
  id TEXT PRIMARY KEY, loading_id TEXT NOT NULL REFERENCES loadings(id), product_id TEXT NOT NULL,
  unit_id TEXT NOT NULL, qty INTEGER NOT NULL, base_qty INTEGER NOT NULL, batch_id TEXT NOT NULL DEFAULT '',
  order_id TEXT);
CREATE TABLE loading_containers (
  loading_id TEXT NOT NULL, container_type_id TEXT NOT NULL, empty_qty INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (loading_id, container_type_id));
CREATE TABLE vehicle_unloads (
  id TEXT PRIMARY KEY, unload_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL, vehicle_id TEXT NOT NULL,
  warehouse_id TEXT NOT NULL, created_by TEXT, created_at TEXT NOT NULL);
CREATE TABLE vehicle_closings (
  id TEXT PRIMARY KEY, vehicle_id TEXT NOT NULL, date TEXT NOT NULL, status TEXT NOT NULL,
  data TEXT NOT NULL, expected_cash INTEGER NOT NULL, handed_cash INTEGER NOT NULL DEFAULT 0,
  difference INTEGER NOT NULL DEFAULT 0, explanation TEXT, submitted_by TEXT, approved_by TEXT,
  approved_at TEXT, journal_id TEXT, created_at TEXT NOT NULL, UNIQUE (vehicle_id, date));
CREATE TABLE closing_adjustments (
  id TEXT PRIMARY KEY, closing_id TEXT NOT NULL, amount INTEGER NOT NULL, reason TEXT NOT NULL,
  journal_id TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE expense_categories (
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, name_ur TEXT, account_id TEXT NOT NULL REFERENCES accounts(id),
  active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE expenses (
  id TEXT PRIMARY KEY, expense_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL,
  category_id TEXT NOT NULL REFERENCES expense_categories(id), amount INTEGER NOT NULL CHECK (amount > 0),
  method TEXT NOT NULL, account_id TEXT NOT NULL, vehicle_id TEXT, route_id TEXT, warehouse_id TEXT,
  staff_id TEXT, description TEXT, attachment_path TEXT, status TEXT NOT NULL,
  approved_by TEXT, journal_id TEXT, device_id TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE container_balances (
  container_type_id TEXT NOT NULL, holder_type TEXT NOT NULL, holder_id TEXT NOT NULL, state TEXT NOT NULL,
  qty INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (container_type_id, holder_type, holder_id, state));
CREATE TABLE container_movements (
  id TEXT PRIMARY KEY, txn_id TEXT NOT NULL, txn_type TEXT NOT NULL, date TEXT NOT NULL,
  container_type_id TEXT NOT NULL, from_holder_type TEXT NOT NULL, from_holder_id TEXT NOT NULL,
  from_state TEXT NOT NULL, to_holder_type TEXT NOT NULL, to_holder_id TEXT NOT NULL, to_state TEXT NOT NULL,
  qty INTEGER NOT NULL CHECK (qty > 0), note TEXT, created_by TEXT, created_at TEXT NOT NULL);
CREATE INDEX ix_cm_txn ON container_movements(txn_id);
CREATE TABLE customer_deposits (
  id TEXT PRIMARY KEY, deposit_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL, container_type_id TEXT,
  date TEXT NOT NULL, kind TEXT NOT NULL CHECK (kind IN ('received','refunded','adjusted')),
  qty INTEGER NOT NULL DEFAULT 0, amount INTEGER NOT NULL CHECK (amount > 0), method TEXT,
  account_id TEXT, vehicle_id TEXT, note TEXT, journal_id TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE subscriptions (
  id TEXT PRIMARY KEY, customer_id TEXT NOT NULL, product_id TEXT NOT NULL, unit_id TEXT NOT NULL,
  qty INTEGER NOT NULL, frequency TEXT NOT NULL CHECK (frequency IN ('daily','weekly','monthly')),
  days TEXT NOT NULL DEFAULT '', start_date TEXT NOT NULL, end_date TEXT, active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL);
CREATE TABLE prepaid_packages (
  id TEXT PRIMARY KEY, package_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL, product_id TEXT NOT NULL,
  name TEXT NOT NULL, total_base_qty INTEGER NOT NULL, used_base_qty INTEGER NOT NULL DEFAULT 0,
  amount INTEGER NOT NULL, recognized_amount INTEGER NOT NULL DEFAULT 0, date TEXT NOT NULL,
  method TEXT, journal_id TEXT, status TEXT NOT NULL DEFAULT 'active', created_at TEXT NOT NULL);
CREATE TABLE dispenser_rentals (
  id TEXT PRIMARY KEY, customer_id TEXT NOT NULL, serial TEXT NOT NULL UNIQUE, monthly_rent INTEGER NOT NULL,
  start_date TEXT NOT NULL, end_date TEXT, active INTEGER NOT NULL DEFAULT 1, notes TEXT, created_at TEXT NOT NULL);
CREATE TABLE monthly_bills (
  id TEXT PRIMARY KEY, bill_no TEXT NOT NULL UNIQUE, customer_id TEXT NOT NULL, month TEXT NOT NULL,
  data TEXT NOT NULL, opening_balance INTEGER NOT NULL, closing_balance INTEGER NOT NULL,
  rental_journal_id TEXT, created_at TEXT NOT NULL, UNIQUE (customer_id, month));
CREATE TABLE production_runs (
  id TEXT PRIMARY KEY, run_no TEXT NOT NULL UNIQUE, date TEXT NOT NULL, product_id TEXT NOT NULL,
  location_id TEXT NOT NULL, base_qty INTEGER NOT NULL, unit_cost INTEGER NOT NULL DEFAULT 0,
  empties_used INTEGER NOT NULL DEFAULT 0, notes TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE attendance (
  id TEXT PRIMARY KEY, staff_id TEXT NOT NULL, date TEXT NOT NULL, status TEXT NOT NULL,
  note TEXT, UNIQUE (staff_id, date));
CREATE TABLE staff_transactions (
  id TEXT PRIMARY KEY, txn_no TEXT NOT NULL UNIQUE, staff_id TEXT NOT NULL, date TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('salary','advance','commission','advance_recovery','bonus')),
  amount INTEGER NOT NULL CHECK (amount > 0), period TEXT, method TEXT, account_id TEXT, note TEXT,
  journal_id TEXT, created_by TEXT, created_at TEXT NOT NULL);

CREATE TABLE devices (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL, user_id TEXT, staff_id TEXT, vehicle_id TEXT,
  key_b64 TEXT, number_prefix TEXT NOT NULL UNIQUE, last_counter INTEGER NOT NULL DEFAULT 0,
  last_seen TEXT, status TEXT NOT NULL DEFAULT 'active', paired_at TEXT NOT NULL);
CREATE TABLE outbox (
  event_id TEXT PRIMARY KEY, seq INTEGER NOT NULL, type TEXT NOT NULL, payload TEXT NOT NULL,
  hash TEXT NOT NULL, created_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending',
  attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT, acked_at TEXT);
CREATE TABLE inbox (
  event_id TEXT PRIMARY KEY, device_id TEXT NOT NULL, seq INTEGER NOT NULL, type TEXT NOT NULL,
  hash TEXT NOT NULL, received_at TEXT NOT NULL, status TEXT NOT NULL, result TEXT);
CREATE TABLE sync_conflicts (
  id TEXT PRIMARY KEY, event_id TEXT NOT NULL UNIQUE, device_id TEXT NOT NULL, type TEXT NOT NULL,
  reason TEXT NOT NULL, payload TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open', resolved_by TEXT,
  resolved_at TEXT, note TEXT, created_at TEXT NOT NULL);
CREATE TABLE imported_packages (
  package_id TEXT PRIMARY KEY, device_id TEXT NOT NULL, direction TEXT NOT NULL, imported_at TEXT NOT NULL,
  summary TEXT);
CREATE TABLE backup_history (
  id TEXT PRIMARY KEY, at TEXT NOT NULL, kind TEXT NOT NULL, path TEXT, size INTEGER, sha256 TEXT,
  status TEXT NOT NULL, message TEXT);
''';

/// v2: mobile (field device) cache tables used by salesman/driver mode.
const _v2 = r'''
CREATE TABLE m_vehicle_allocation (product_id TEXT PRIMARY KEY, qty INTEGER NOT NULL);
CREATE TABLE m_applied_events (event_id TEXT PRIMARY KEY);
CREATE TABLE m_customer_balances (customer_id TEXT PRIMARY KEY, balance INTEGER NOT NULL,
  container_balance INTEGER NOT NULL DEFAULT 0);
''';

/// v3: proof of delivery (signature / photo kept in the database) and the
/// GPS point where a sale or payment was made.
const _v3 = r'''
CREATE TABLE attachments (
  id TEXT PRIMARY KEY, entity TEXT NOT NULL, entity_id TEXT NOT NULL, kind TEXT NOT NULL, mime TEXT NOT NULL,
  data BLOB NOT NULL, created_at TEXT NOT NULL, created_by TEXT);
CREATE INDEX ix_attachments_entity ON attachments(entity, entity_id);
ALTER TABLE invoices ADD COLUMN lat REAL;
ALTER TABLE invoices ADD COLUMN lng REAL;
ALTER TABLE receipts ADD COLUMN lat REAL;
ALTER TABLE receipts ADD COLUMN lng REAL;
''';

/// v4 (1.2): shop visits by order bookers, dispatch details on orders, and
/// the ZDM Cloud link (relay message log).
const _v4 = r'''
CREATE TABLE visits (
  id TEXT PRIMARY KEY, customer_id TEXT NOT NULL REFERENCES customers(id), user_id TEXT, staff_id TEXT,
  device_id TEXT, route_id TEXT, date TEXT NOT NULL, at TEXT NOT NULL, lat REAL, lng REAL,
  outcome TEXT NOT NULL CHECK (outcome IN ('order','sale','recovery','no_order')),
  reason TEXT, order_id TEXT, amount INTEGER NOT NULL DEFAULT 0, notes TEXT, created_at TEXT NOT NULL);
CREATE INDEX ix_visits_date ON visits(date, user_id);
CREATE INDEX ix_visits_customer ON visits(customer_id, date);
ALTER TABLE orders ADD COLUMN loading_id TEXT;
ALTER TABLE orders ADD COLUMN dispatched_at TEXT;
ALTER TABLE orders ADD COLUMN delivered_at TEXT;
ALTER TABLE devices ADD COLUMN last_lat REAL;
ALTER TABLE devices ADD COLUMN last_lng REAL;
ALTER TABLE devices ADD COLUMN last_loc_at TEXT;
ALTER TABLE devices ADD COLUMN via TEXT;
CREATE TABLE m_last_lines (customer_id TEXT NOT NULL, product_id TEXT NOT NULL, unit_id TEXT NOT NULL, qty INTEGER NOT NULL,
  PRIMARY KEY (customer_id, product_id, unit_id));
CREATE TABLE m_visits_done (customer_id TEXT NOT NULL, date TEXT NOT NULL, outcome TEXT NOT NULL, PRIMARY KEY (customer_id, date));
CREATE TABLE cloud_log (
  id TEXT PRIMARY KEY, at TEXT NOT NULL, direction TEXT NOT NULL, kind TEXT NOT NULL, device_id TEXT,
  status TEXT NOT NULL, message TEXT);
''';

/// v5 (1.2): cash a staff member hands to the office (staff cash in hand).
const _v5 = r'''
CREATE TABLE cash_handovers (
  id TEXT PRIMARY KEY, user_id TEXT NOT NULL, date TEXT NOT NULL, amount INTEGER NOT NULL CHECK (amount > 0),
  received_by TEXT, note TEXT, status TEXT NOT NULL DEFAULT 'posted', created_at TEXT NOT NULL);
CREATE INDEX ix_handover_user ON cash_handovers(user_id, date);
''';

/// v6 (1.3): two businesses in one company (customers carry their
/// business; products and stock are shared) and a minimum sale rate.
const _v6 = r'''
ALTER TABLE customers ADD COLUMN business INTEGER NOT NULL DEFAULT 1;
ALTER TABLE products ADD COLUMN min_price INTEGER NOT NULL DEFAULT 0;
''';
