-- ZDM Cloud (Cloudflare D1). The server only relays encrypted sync
-- messages and keeps the encrypted owner summary: it cannot read company
-- data. Passwords never reach it (the app sends a derived key only).
CREATE TABLE IF NOT EXISTS companies (
  id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
  office_id TEXT NOT NULL, office_pub TEXT NOT NULL, office_token_hash TEXT NOT NULL UNIQUE,
  summary TEXT, summary_at TEXT, office_seen TEXT, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS users (
  email TEXT PRIMARY KEY, company_id TEXT NOT NULL, role TEXT NOT NULL, name TEXT,
  auth_salt TEXT NOT NULL, auth_hash TEXT NOT NULL, wrapped_key TEXT NOT NULL,
  failed INTEGER NOT NULL DEFAULT 0, locked_until TEXT, created_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS ix_users_company ON users(company_id);
CREATE TABLE IF NOT EXISTS devices (
  company_id TEXT NOT NULL, device_id TEXT NOT NULL, token_hash TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'active', created_at TEXT NOT NULL, last_seen TEXT,
  PRIMARY KEY (company_id, device_id));
CREATE TABLE IF NOT EXISTS messages (
  id INTEGER PRIMARY KEY AUTOINCREMENT, company_id TEXT NOT NULL, box TEXT NOT NULL,
  kind TEXT NOT NULL, device_id TEXT, nonce TEXT, body TEXT NOT NULL, at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS ix_messages_box ON messages(company_id, box, device_id, id);
CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY, email TEXT NOT NULL, company_id TEXT NOT NULL, expires_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS rate (
  key TEXT NOT NULL, win TEXT NOT NULL, n INTEGER NOT NULL DEFAULT 0, at TEXT, PRIMARY KEY (key, win));
CREATE TABLE IF NOT EXISTS backups (
  company_id TEXT NOT NULL, backup_id TEXT NOT NULL, part INTEGER NOT NULL, total INTEGER NOT NULL,
  size INTEGER NOT NULL, label TEXT, data TEXT NOT NULL, at TEXT NOT NULL,
  PRIMARY KEY (company_id, backup_id, part));
-- Online order page (optional, the owner turns it on). The catalog is the
-- one thing kept readable, because shops open it in a plain browser.
CREATE TABLE IF NOT EXISTS shops (
  company_id TEXT PRIMARY KEY, enabled INTEGER NOT NULL DEFAULT 0, title TEXT, catalog TEXT, updated_at TEXT);
CREATE TABLE IF NOT EXISTS shop_links (
  company_id TEXT NOT NULL, link_hash TEXT NOT NULL, label TEXT NOT NULL, prices TEXT, created_at TEXT NOT NULL,
  PRIMARY KEY (company_id, link_hash));
CREATE TABLE IF NOT EXISTS web_orders (
  id TEXT PRIMARY KEY, company_id TEXT NOT NULL, link_hash TEXT NOT NULL, body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'sent', status_note TEXT, at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS ix_web_orders ON web_orders(company_id, link_hash, at);
