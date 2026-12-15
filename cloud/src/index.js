// ZDM Cloud — Zahi Distribution Manager relay, owner login, cloud backup
// and online order page. Runs on Cloudflare Workers + D1 (free plan).
//
// What the server can and cannot see:
// * Sync messages between the office PC and the phones are end-to-end
//   encrypted (AES-256-GCM, keys made when a phone is paired). The server
//   only stores and forwards them.
// * The owner summary and cloud backups are encrypted with the company key.
//   That key is wrapped with a key made from the owner's password on the
//   device; the password never leaves the device.
// * The online order page is the one exception: the products the owner
//   chooses to publish, and the orders shops place there, are readable,
//   because shops use a plain browser link.

import { ownerPage, shopPage } from './pages.js';

const MAX_BODY = 1_900_000;            // D1 rows top out near 2 MB
const MSG_KEEP_DAYS = 14;
const SESSION_DAYS = 30;
const BACKUPS_KEPT = 5;
const LOGIN_FAILS = 10;
const LOCK_MINUTES = 15;

export default {
  async fetch(req, env, ctx) {
    if (req.method === 'OPTIONS') return cors(new Response(null, { status: 204 }));
    try {
      return cors(await route(req, env));
    } catch (e) {
      if (e instanceof HttpError) return cors(json({ error: e.code, message: e.message }, e.status));
      console.log('error', e && e.stack || e);
      return cors(json({ error: 'server', message: 'Server error' }, 500));
    }
  },
  async scheduled(_ev, env) {
    await purge(env);
  },
};

class HttpError extends Error {
  constructor(status, code, message) { super(message || code); this.status = status; this.code = code; }
}
const bad = (code, msg) => new HttpError(400, code, msg);
const denied = (msg = 'Not signed in') => new HttpError(401, 'auth', msg);

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json; charset=utf-8' } });
}
function html(text) {
  return new Response(text, {
    headers: {
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
      'content-security-policy': "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'",
      'referrer-policy': 'no-referrer',
    },
  });
}
function cors(res) {
  const h = new Headers(res.headers);
  h.set('access-control-allow-origin', '*');
  h.set('access-control-allow-headers', 'authorization, content-type');
  h.set('access-control-allow-methods', 'GET, POST, OPTIONS');
  return new Response(res.body, { status: res.status, headers: h });
}

const now = () => new Date().toISOString();
const plusMinutes = (m) => new Date(Date.now() + m * 60000).toISOString();

function randomB64(n = 32) {
  const b = new Uint8Array(n);
  crypto.getRandomValues(b);
  return b64(b);
}
function b64(bytes) {
  let s = '';
  for (const x of bytes) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
async function sha256(text) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return b64(new Uint8Array(d));
}
function eq(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
function companyCode() {
  // 8 characters, no look-alikes (0/O, 1/I/L).
  const abc = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  const b = new Uint8Array(8);
  crypto.getRandomValues(b);
  return Array.from(b, (x) => abc[x % abc.length]).join('');
}

async function body(req) {
  const len = Number(req.headers.get('content-length') || 0);
  if (len > MAX_BODY + 4096) throw new HttpError(413, 'too_large', 'Message too large');
  const text = await req.text();
  if (text.length > MAX_BODY + 4096) throw new HttpError(413, 'too_large', 'Message too large');
  try { return text ? JSON.parse(text) : {}; } catch { throw bad('bad_json', 'Invalid JSON'); }
}
function str(v, name, max = 400) {
  if (typeof v !== 'string' || !v.length || v.length > max) throw bad('bad_field', `Missing or invalid ${name}`);
  return v;
}
function optStr(v, name, max = 400) {
  if (v === undefined || v === null || v === '') return null;
  return str(v, name, max);
}
const normEmail = (e) => str(e, 'email', 200).trim().toLowerCase();
function checkEmail(e) {
  const x = normEmail(e);
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(x)) throw bad('bad_email', 'Invalid email');
  return x;
}
const bearer = (req) => {
  const h = req.headers.get('authorization') || '';
  return h.startsWith('Bearer ') ? h.slice(7).trim() : '';
};

async function rateLimit(env, key, limit, minutes = 10) {
  const win = String(Math.floor(Date.now() / (minutes * 60000)));
  await env.DB.prepare('INSERT INTO rate (key, win, n, at) VALUES (?, ?, 1, ?) ON CONFLICT(key, win) DO UPDATE SET n = n + 1')
    .bind(key, minutes + ':' + win, now()).run();
  const row = await env.DB.prepare('SELECT n FROM rate WHERE key = ? AND win = ?').bind(key, minutes + ':' + win).first();
  if (row && row.n > limit) throw new HttpError(429, 'slow_down', 'Too many tries, please wait a few minutes');
}
const ip = (req) => req.headers.get('cf-connecting-ip') || 'local';

async function office(req, env) {
  const t = bearer(req);
  if (!t) throw denied();
  const c = await env.DB.prepare('SELECT * FROM companies WHERE office_token_hash = ?').bind(await sha256(t)).first();
  if (!c) throw denied('Office link is not valid');
  await env.DB.prepare('UPDATE companies SET office_seen = ? WHERE id = ?').bind(now(), c.id).run();
  return c;
}
async function device(req, env) {
  const t = bearer(req);
  if (!t) throw denied();
  const d = await env.DB.prepare("SELECT * FROM devices WHERE token_hash = ? AND status = 'active'").bind(await sha256(t)).first();
  if (!d) throw denied('This phone is not linked any more');
  await env.DB.prepare('UPDATE devices SET last_seen = ? WHERE company_id = ? AND device_id = ?')
    .bind(now(), d.company_id, d.device_id).run();
  return d;
}
async function session(req, env) {
  const t = bearer(req);
  if (!t) throw denied();
  const s = await env.DB.prepare('SELECT * FROM sessions WHERE token_hash = ?').bind(await sha256(t)).first();
  if (!s || s.expires_at < now()) throw denied('Please sign in again');
  const u = await env.DB.prepare('SELECT * FROM users WHERE email = ? AND company_id = ?').bind(s.email, s.company_id).first();
  if (!u) throw denied('Please sign in again');
  return { s, u };
}

async function route(req, env) {
  const url = new URL(req.url);
  const p = url.pathname.replace(/\/+$/, '') || '/';
  const m = req.method;

  if (m === 'GET' && (p === '/' || p === '/owner')) return html(ownerPage());
  if (m === 'GET' && /^\/s\/[A-Z0-9]{8}\/[A-Za-z0-9_-]{20,64}$/.test(p)) return html(shopPage());
  if (m === 'GET' && p === '/v1/health') return json({ ok: true, service: 'zdm-cloud', at: now() });

  // ---- company + owner accounts ------------------------------------------
  if (m === 'POST' && p === '/v1/company/register') {
    await rateLimit(env, 'reg|' + ip(req), 5, 60);
    const b = await body(req);
    const email = checkEmail(b.email);
    const name = str(b.name, 'name', 120);
    const officeId = str(b.office_id, 'office_id', 80);
    const officePub = str(b.office_pub, 'office_pub', 100);
    const auth = str(b.auth, 'auth', 100);
    const wrapped = str(b.wrapped_key, 'wrapped_key', 400);
    const exists = await env.DB.prepare('SELECT 1 FROM users WHERE email = ?').bind(email).first();
    if (exists) throw new HttpError(409, 'email_taken', 'This email already has a ZDM Cloud company');
    const id = crypto.randomUUID();
    let code = companyCode();
    for (let i = 0; i < 5 && await env.DB.prepare('SELECT 1 FROM companies WHERE code = ?').bind(code).first(); i++) code = companyCode();
    const officeToken = randomB64();
    const salt = randomB64(16);
    const t = now();
    await env.DB.batch([
      env.DB.prepare('INSERT INTO companies (id, code, name, office_id, office_pub, office_token_hash, created_at, office_seen) VALUES (?,?,?,?,?,?,?,?)')
        .bind(id, code, name, officeId, officePub, await sha256(officeToken), t, t),
      env.DB.prepare('INSERT INTO users (email, company_id, role, name, auth_salt, auth_hash, wrapped_key, created_at) VALUES (?,?,?,?,?,?,?,?)')
        .bind(email, id, 'owner', optStr(b.owner_name, 'owner_name', 120), salt, await sha256(salt + auth), wrapped, t),
    ]);
    return json({ company_id: id, code, office_token: officeToken });
  }

  if (m === 'POST' && p === '/v1/owner/login') {
    await rateLimit(env, 'login|' + ip(req), 30, 10);
    const b = await body(req);
    const email = normEmail(b.email);
    const auth = str(b.auth, 'auth', 100);
    const u = await env.DB.prepare('SELECT * FROM users WHERE email = ?').bind(email).first();
    if (!u) throw denied('Email or password is wrong');
    if (u.locked_until && u.locked_until > now()) throw new HttpError(429, 'locked', 'Too many wrong tries. Try again in 15 minutes');
    if (!eq(await sha256(u.auth_salt + auth), u.auth_hash)) {
      const failed = u.failed + 1;
      await env.DB.prepare('UPDATE users SET failed = ?, locked_until = ? WHERE email = ?')
        .bind(failed >= LOGIN_FAILS ? 0 : failed, failed >= LOGIN_FAILS ? plusMinutes(LOCK_MINUTES) : null, email).run();
      throw denied('Email or password is wrong');
    }
    await env.DB.prepare('UPDATE users SET failed = 0, locked_until = NULL WHERE email = ?').bind(email).run();
    const token = randomB64();
    await env.DB.prepare('INSERT INTO sessions (token_hash, email, company_id, expires_at) VALUES (?,?,?,?)')
      .bind(await sha256(token), email, u.company_id, plusMinutes(SESSION_DAYS * 1440)).run();
    const c = await env.DB.prepare('SELECT id, code, name, summary, summary_at, office_seen FROM companies WHERE id = ?').bind(u.company_id).first();
    return json({ session: token, role: u.role, name: u.name, wrapped_key: u.wrapped_key, company: c });
  }

  if (m === 'GET' && p === '/v1/owner/summary') {
    const { u } = await session(req, env);
    const c = await env.DB.prepare('SELECT id, code, name, summary, summary_at, office_seen FROM companies WHERE id = ?').bind(u.company_id).first();
    return json({ company: c });
  }
  if (m === 'POST' && p === '/v1/owner/logout') {
    const t = bearer(req);
    if (t) await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(await sha256(t)).run();
    return json({ ok: true });
  }
  if (m === 'POST' && p === '/v1/owner/password') {
    // The new auth value and re-wrapped key are made on the device.
    const { u } = await session(req, env);
    const b = await body(req);
    if (!eq(await sha256(u.auth_salt + str(b.old_auth, 'old_auth', 100)), u.auth_hash)) throw denied('Old password is wrong');
    const salt = randomB64(16);
    await env.DB.batch([
      env.DB.prepare('UPDATE users SET auth_salt = ?, auth_hash = ?, wrapped_key = ? WHERE email = ?')
        .bind(salt, await sha256(salt + str(b.auth, 'auth', 100)), str(b.wrapped_key, 'wrapped_key', 400), u.email),
      env.DB.prepare('DELETE FROM sessions WHERE email = ?').bind(u.email),
    ]);
    return json({ ok: true });
  }

  // ---- cloud backup (encrypted on the PC) --------------------------------
  if (m === 'GET' && p === '/v1/owner/backups') {
    const { u } = await session(req, env);
    if (u.role === 'viewer') throw new HttpError(403, 'forbidden', 'Only the owner or an admin can get backups');
    return json({ backups: await listBackups(env, u.company_id) });
  }
  if (m === 'GET' && p === '/v1/owner/backup') {
    const { u } = await session(req, env);
    if (u.role === 'viewer') throw new HttpError(403, 'forbidden', 'Only the owner or an admin can get backups');
    return json(await backupPart(env, u.company_id, url));
  }

  // ---- office (the main PC) ----------------------------------------------
  if (p.startsWith('/v1/office/')) {
    const c = await office(req, env);
    const sub = p.slice('/v1/office/'.length);
    if (m === 'GET' && sub === 'inbox') {
      const after = Number(url.searchParams.get('after') || 0);
      const rows = await env.DB.prepare("SELECT id, kind, device_id, nonce, body, at FROM messages WHERE company_id = ? AND box = 'office' AND id > ? ORDER BY id LIMIT 50")
        .bind(c.id, after).all();
      return json({ messages: rows.results || [] });
    }
    if (m === 'POST' && sub === 'ack') {
      const b = await body(req);
      await env.DB.prepare("DELETE FROM messages WHERE company_id = ? AND box = 'office' AND id <= ?").bind(c.id, Number(b.upto) || 0).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'send') {
      const b = await body(req);
      const dev = str(b.device_id, 'device_id', 80);
      const box = b.nonce ? 'pair:' + dev + ':' + str(b.nonce, 'nonce', 80) : 'device:' + dev;
      if (b.replace) {
        // A newer reply makes older unread replies to this phone useless.
        await env.DB.prepare('DELETE FROM messages WHERE company_id = ? AND box = ? AND kind = ?').bind(c.id, box, str(b.kind, 'kind', 20)).run();
      }
      await env.DB.prepare('INSERT INTO messages (company_id, box, kind, device_id, body, at) VALUES (?,?,?,?,?,?)')
        .bind(c.id, box, str(b.kind, 'kind', 20), dev, str(b.body, 'body', MAX_BODY), now()).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'summary') {
      const b = await body(req);
      await env.DB.prepare('UPDATE companies SET summary = ?, summary_at = ? WHERE id = ?')
        .bind(str(b.summary, 'summary', 900_000), now(), c.id).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'device') {
      const b = await body(req);
      const dev = str(b.device_id, 'device_id', 80);
      await env.DB.prepare(`INSERT INTO devices (company_id, device_id, token_hash, status, created_at) VALUES (?,?,?,'active',?)
        ON CONFLICT(company_id, device_id) DO UPDATE SET token_hash = excluded.token_hash, status = 'active'`)
        .bind(c.id, dev, str(b.token_hash, 'token_hash', 100), now()).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'device/revoke') {
      const b = await body(req);
      const dev = str(b.device_id, 'device_id', 80);
      await env.DB.batch([
        env.DB.prepare("UPDATE devices SET status = 'revoked' WHERE company_id = ? AND device_id = ?").bind(c.id, dev),
        env.DB.prepare('DELETE FROM messages WHERE company_id = ? AND device_id = ?').bind(c.id, dev),
      ]);
      return json({ ok: true });
    }
    if (m === 'GET' && sub === 'devices') {
      const rows = await env.DB.prepare('SELECT device_id, status, created_at, last_seen FROM devices WHERE company_id = ? ORDER BY created_at').bind(c.id).all();
      return json({ devices: rows.results || [], code: c.code, name: c.name });
    }
    if (m === 'GET' && sub === 'users') {
      const rows = await env.DB.prepare('SELECT email, role, name, created_at FROM users WHERE company_id = ? ORDER BY created_at').bind(c.id).all();
      return json({ users: rows.results || [] });
    }
    if (m === 'POST' && sub === 'users') {
      const b = await body(req);
      const email = checkEmail(b.email);
      const role = b.role === 'admin' ? 'admin' : 'viewer';
      const other = await env.DB.prepare('SELECT company_id, role FROM users WHERE email = ?').bind(email).first();
      if (other && other.company_id !== c.id) throw new HttpError(409, 'email_taken', 'This email belongs to another company');
      if (other && other.role === 'owner') throw bad('owner', 'The owner login cannot be changed here');
      const salt = randomB64(16);
      await env.DB.prepare(`INSERT INTO users (email, company_id, role, name, auth_salt, auth_hash, wrapped_key, created_at) VALUES (?,?,?,?,?,?,?,?)
        ON CONFLICT(email) DO UPDATE SET role = excluded.role, name = excluded.name, auth_salt = excluded.auth_salt, auth_hash = excluded.auth_hash, wrapped_key = excluded.wrapped_key, failed = 0, locked_until = NULL`)
        .bind(email, c.id, role, optStr(b.name, 'name', 120), salt, await sha256(salt + str(b.auth, 'auth', 100)), str(b.wrapped_key, 'wrapped_key', 400), now()).run();
      await env.DB.prepare('DELETE FROM sessions WHERE email = ?').bind(email).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'users/remove') {
      const b = await body(req);
      const email = normEmail(b.email);
      await env.DB.batch([
        env.DB.prepare("DELETE FROM users WHERE email = ? AND company_id = ? AND role <> 'owner'").bind(email, c.id),
        env.DB.prepare('DELETE FROM sessions WHERE email = ? AND company_id = ?').bind(email, c.id),
      ]);
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'owner') {
      // Owner email or password changed on the PC (the PC knows the key).
      const b = await body(req);
      const email = checkEmail(b.email);
      const owner = await env.DB.prepare("SELECT email FROM users WHERE company_id = ? AND role = 'owner'").bind(c.id).first();
      const other = await env.DB.prepare('SELECT company_id FROM users WHERE email = ?').bind(email).first();
      if (other && other.company_id !== c.id) throw new HttpError(409, 'email_taken', 'This email belongs to another company');
      const salt = randomB64(16);
      const stmts = [];
      if (owner) stmts.push(env.DB.prepare('DELETE FROM sessions WHERE email = ?').bind(owner.email));
      if (owner) stmts.push(env.DB.prepare('DELETE FROM users WHERE email = ?').bind(owner.email));
      if (other && (!owner || owner.email !== email)) stmts.push(env.DB.prepare('DELETE FROM users WHERE email = ?').bind(email));
      stmts.push(env.DB.prepare('INSERT INTO users (email, company_id, role, name, auth_salt, auth_hash, wrapped_key, created_at) VALUES (?,?,?,?,?,?,?,?)')
        .bind(email, c.id, 'owner', optStr(b.name, 'name', 120), salt, await sha256(salt + str(b.auth, 'auth', 100)), str(b.wrapped_key, 'wrapped_key', 400), now()));
      await env.DB.batch(stmts);
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'rename') {
      const b = await body(req);
      await env.DB.prepare('UPDATE companies SET name = ?, office_pub = COALESCE(?, office_pub) WHERE id = ?')
        .bind(str(b.name, 'name', 120), optStr(b.office_pub, 'office_pub', 100), c.id).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'backup') {
      const b = await body(req);
      const id = str(b.backup_id, 'backup_id', 80);
      const part = Number(b.part), total = Number(b.total);
      if (!Number.isInteger(part) || !Number.isInteger(total) || part < 0 || total < 1 || total > 400 || part >= total) throw bad('bad_part', 'Bad backup part');
      const data = str(b.data, 'data', MAX_BODY);
      await env.DB.prepare('INSERT OR REPLACE INTO backups (company_id, backup_id, part, total, size, label, data, at) VALUES (?,?,?,?,?,?,?,?)')
        .bind(c.id, id, part, total, data.length, optStr(b.label, 'label', 200), data, now()).run();
      if (part === total - 1) await trimBackups(env, c.id);
      return json({ ok: true });
    }
    if (m === 'GET' && sub === 'backups') return json({ backups: await listBackups(env, c.id) });
    if (m === 'GET' && sub === 'backup') return json(await backupPart(env, c.id, url));
    if (m === 'POST' && sub === 'shop') {
      const b = await body(req);
      const enabled = b.enabled ? 1 : 0;
      const catalog = enabled ? str(b.catalog, 'catalog', MAX_BODY) : null;
      await env.DB.prepare(`INSERT INTO shops (company_id, enabled, title, catalog, updated_at) VALUES (?,?,?,?,?)
        ON CONFLICT(company_id) DO UPDATE SET enabled = excluded.enabled, title = excluded.title, catalog = excluded.catalog, updated_at = excluded.updated_at`)
        .bind(c.id, enabled, optStr(b.title, 'title', 120), catalog, now()).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'shop/link') {
      const b = await body(req);
      await env.DB.prepare('INSERT OR REPLACE INTO shop_links (company_id, link_hash, label, prices, created_at) VALUES (?,?,?,?,?)')
        .bind(c.id, str(b.link_hash, 'link_hash', 100), str(b.label, 'label', 120), optStr(b.prices, 'prices', 900_000), now()).run();
      return json({ ok: true });
    }
    if (m === 'POST' && sub === 'shop/unlink') {
      const b = await body(req);
      await env.DB.prepare('DELETE FROM shop_links WHERE company_id = ? AND link_hash = ?').bind(c.id, str(b.link_hash, 'link_hash', 100)).run();
      return json({ ok: true });
    }
    if (m === 'GET' && sub === 'web-orders') {
      const rows = await env.DB.prepare("SELECT id, link_hash, body, at FROM web_orders WHERE company_id = ? AND status = 'sent' ORDER BY at LIMIT 50").bind(c.id).all();
      return json({ orders: rows.results || [] });
    }
    if (m === 'POST' && sub === 'web-orders/status') {
      const b = await body(req);
      const status = str(b.status, 'status', 30);
      if (!['received', 'approved', 'loaded', 'delivered', 'cancelled', 'rejected'].includes(status)) throw bad('bad_status', 'Bad status');
      await env.DB.prepare('UPDATE web_orders SET status = ?, status_note = ?, updated_at = ? WHERE id = ? AND company_id = ?')
        .bind(status, optStr(b.note, 'note', 300), now(), str(b.id, 'id', 80), c.id).run();
      return json({ ok: true });
    }
    throw new HttpError(404, 'not_found', 'Not found');
  }

  // ---- phones ------------------------------------------------------------
  if (m === 'POST' && p === '/v1/device/send') {
    const d = await device(req, env);
    const b = await body(req);
    await rateLimit(env, 'dev|' + d.company_id + '|' + d.device_id, 400, 10);
    await env.DB.prepare("INSERT INTO messages (company_id, box, kind, device_id, body, at) VALUES (?, 'office', ?, ?, ?, ?)")
      .bind(d.company_id, str(b.kind, 'kind', 20), d.device_id, str(b.body, 'body', MAX_BODY), now()).run();
    return json({ ok: true });
  }
  if (m === 'GET' && p === '/v1/device/inbox') {
    const d = await device(req, env);
    const after = Number(url.searchParams.get('after') || 0);
    const rows = await env.DB.prepare('SELECT id, kind, body, at FROM messages WHERE company_id = ? AND box = ? AND id > ? ORDER BY id LIMIT 20')
      .bind(d.company_id, 'device:' + d.device_id, after).all();
    const c = await env.DB.prepare('SELECT office_seen FROM companies WHERE id = ?').bind(d.company_id).first();
    return json({ messages: rows.results || [], office_seen: c && c.office_seen });
  }
  if (m === 'POST' && p === '/v1/device/ack') {
    const d = await device(req, env);
    const b = await body(req);
    await env.DB.prepare('DELETE FROM messages WHERE company_id = ? AND box = ? AND id <= ?')
      .bind(d.company_id, 'device:' + d.device_id, Number(b.upto) || 0).run();
    return json({ ok: true });
  }

  // ---- pairing a phone over the internet ---------------------------------
  // The phone knows the company code and the one-time pair code shown on
  // the office screen. The pair code never reaches the server: the phone
  // sends a proof made with it, the office checks the proof.
  if (m === 'GET' && p === '/v1/pair/office') {
    await rateLimit(env, 'pair|' + ip(req), 20, 10);
    const c = await env.DB.prepare('SELECT id, office_id, office_pub, name FROM companies WHERE code = ?').bind(str(url.searchParams.get('code'), 'code', 20).toUpperCase()).first();
    if (!c) throw new HttpError(404, 'no_company', 'Company code not found');
    return json({ company_id: c.id, office_id: c.office_id, office_pub: c.office_pub, name: c.name });
  }
  if (m === 'POST' && p === '/v1/pair/request') {
    await rateLimit(env, 'pair|' + ip(req), 20, 10);
    const b = await body(req);
    const c = await env.DB.prepare('SELECT id, office_id, office_pub, name FROM companies WHERE code = ?').bind(str(b.code, 'code', 20).toUpperCase()).first();
    if (!c) throw new HttpError(404, 'no_company', 'Company code not found');
    const dev = str(b.device_id, 'device_id', 80);
    const nonce = str(b.nonce, 'nonce', 80);
    await env.DB.prepare("INSERT INTO messages (company_id, box, kind, device_id, nonce, body, at) VALUES (?, 'office', 'pair', ?, ?, ?, ?)")
      .bind(c.id, dev, nonce, str(b.body, 'body', 4000), now()).run();
    return json({ company_id: c.id, office_id: c.office_id, office_pub: c.office_pub, name: c.name });
  }
  if (m === 'GET' && p === '/v1/pair/reply') {
    await rateLimit(env, 'pairpoll|' + ip(req), 200, 10);
    const cid = str(url.searchParams.get('company'), 'company', 80);
    const box = 'pair:' + str(url.searchParams.get('device_id'), 'device_id', 80) + ':' + str(url.searchParams.get('nonce'), 'nonce', 80);
    const row = await env.DB.prepare('SELECT id, kind, body FROM messages WHERE company_id = ? AND box = ? ORDER BY id DESC LIMIT 1').bind(cid, box).first();
    if (row) await env.DB.prepare('DELETE FROM messages WHERE company_id = ? AND box = ?').bind(cid, box).run();
    return json({ reply: row || null });
  }

  // ---- online order page (public, per-shop secret link) ------------------
  const shopApi = p.match(/^\/v1\/shop\/([A-Z0-9]{8})\/([A-Za-z0-9_-]{20,64})(\/order|\/orders)?$/);
  if (shopApi) {
    await rateLimit(env, 'shop|' + ip(req), 300, 10);
    const [, code, link, what] = shopApi;
    const c = await env.DB.prepare('SELECT id, name FROM companies WHERE code = ?').bind(code).first();
    if (!c) throw new HttpError(404, 'not_found', 'Link not found');
    const linkHash = await sha256(link);
    const l = await env.DB.prepare('SELECT label, prices FROM shop_links WHERE company_id = ? AND link_hash = ?').bind(c.id, linkHash).first();
    const s = await env.DB.prepare('SELECT * FROM shops WHERE company_id = ?').bind(c.id).first();
    if (!l || !s || !s.enabled) throw new HttpError(404, 'not_found', 'This order link is not active');
    if (m === 'GET' && !what) {
      const c2 = await env.DB.prepare('SELECT office_seen FROM companies WHERE id = ?').bind(c.id).first();
      // This shop's own rates (special prices) replace the list rates.
      const catalog = JSON.parse(s.catalog || '{}');
      const prices = l.prices ? JSON.parse(l.prices) : {};
      for (const p of catalog.products || []) {
        const k = p.id + '|' + (p.unit_id || '');
        if (prices[k] !== undefined) p.price = prices[k];
      }
      return json({ company: s.title || c.name, shop: l.label, catalog, updated_at: s.updated_at, office_seen: c2.office_seen });
    }
    if (m === 'GET' && what === '/orders') {
      const rows = await env.DB.prepare('SELECT id, body, status, status_note, at, updated_at FROM web_orders WHERE company_id = ? AND link_hash = ? ORDER BY at DESC LIMIT 20')
        .bind(c.id, linkHash).all();
      return json({ orders: (rows.results || []).map((r) => ({ ...r, body: JSON.parse(r.body) })) });
    }
    if (m === 'POST' && what === '/order') {
      await rateLimit(env, 'shoporder|' + c.id + '|' + linkHash, 30, 60);
      const b = await body(req);
      if (!Array.isArray(b.lines) || !b.lines.length || b.lines.length > 200) throw bad('bad_lines', 'Add at least one item');
      const lines = b.lines.map((x) => {
        const qty = Number(x.qty);
        if (!Number.isFinite(qty) || qty <= 0 || qty > 1e6) throw bad('bad_qty', 'Bad quantity');
        return { product_id: str(x.product_id, 'product_id', 80), unit_id: optStr(x.unit_id, 'unit_id', 80), qty };
      });
      const id = str(b.id, 'id', 80);
      const dup = await env.DB.prepare('SELECT id FROM web_orders WHERE id = ?').bind(id).first();
      if (dup) return json({ ok: true, id });
      const t = now();
      await env.DB.prepare('INSERT INTO web_orders (id, company_id, link_hash, body, status, at, updated_at) VALUES (?,?,?,?,?,?,?)')
        .bind(id, c.id, linkHash, JSON.stringify({ lines, note: optStr(b.note, 'note', 500) }), 'sent', t, t).run();
      return json({ ok: true, id });
    }
  }

  throw new HttpError(404, 'not_found', 'Not found');
}

async function listBackups(env, cid) {
  const rows = await env.DB.prepare(`SELECT backup_id, MAX(total) AS total, COUNT(*) AS parts, SUM(size) AS size, MAX(label) AS label, MIN(at) AS at
    FROM backups WHERE company_id = ? GROUP BY backup_id ORDER BY at DESC`).bind(cid).all();
  return (rows.results || []).map((r) => ({ ...r, complete: r.parts === r.total }));
}
async function backupPart(env, cid, url) {
  const row = await env.DB.prepare('SELECT part, total, data, label, at FROM backups WHERE company_id = ? AND backup_id = ? AND part = ?')
    .bind(cid, str(url.searchParams.get('id'), 'id', 80), Number(url.searchParams.get('part') || 0)).first();
  if (!row) throw new HttpError(404, 'not_found', 'Backup not found');
  return row;
}
async function trimBackups(env, cid) {
  const all = await listBackups(env, cid);
  const complete = all.filter((b) => b.complete);
  const keep = new Set(complete.slice(0, BACKUPS_KEPT).map((b) => b.backup_id));
  const newest = complete.length ? complete[0].at : null;
  for (const b of all) {
    // Drop old full backups beyond the last five, and half-uploaded ones
    // older than the newest finished backup.
    if (keep.has(b.backup_id)) continue;
    if (!b.complete && newest && b.at >= newest) continue;
    await env.DB.prepare('DELETE FROM backups WHERE company_id = ? AND backup_id = ?').bind(cid, b.backup_id).run();
  }
}

export async function purge(env) {
  const old = new Date(Date.now() - MSG_KEEP_DAYS * 86400000).toISOString();
  const day = new Date(Date.now() - 86400000).toISOString();
  await env.DB.batch([
    env.DB.prepare('DELETE FROM messages WHERE at < ?').bind(old),
    env.DB.prepare("DELETE FROM messages WHERE box LIKE 'pair:%' AND at < ?").bind(day),
    env.DB.prepare('DELETE FROM sessions WHERE expires_at < ?').bind(now()),
    env.DB.prepare('DELETE FROM rate WHERE at < ?').bind(day),
    env.DB.prepare("DELETE FROM web_orders WHERE status <> 'sent' AND updated_at < ?").bind(new Date(Date.now() - 60 * 86400000).toISOString()),
  ]);
}

export const _test = { sha256, b64, companyCode };
