import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker, { purge } from '../src/index.js';
import { makeD1 } from './d1shim.mjs';

function setup() {
  const env = { DB: makeD1(new URL('../schema.sql', import.meta.url).pathname) };
  let n = 0;
  const call = async (method, path, { body, token, ip } = {}) => {
    const r = await worker.fetch(new Request('https://zdm.test' + path, {
      method,
      headers: { 'content-type': 'application/json', 'cf-connecting-ip': ip || ('10.0.0.' + (n++ % 200)), ...(token ? { authorization: 'Bearer ' + token } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
    }), env, {});
    const text = await r.text();
    let json; try { json = JSON.parse(text); } catch { json = text; }
    return { status: r.status, json, headers: r.headers };
  };
  return { env, call };
}
const reg = { name: 'Ali Traders', office_id: 'office-1', office_pub: 'PUB', email: 'Owner@Example.com', auth: 'AUTH1', wrapped_key: 'WRAP1', owner_name: 'Ali' };

test('register, login, lockout, summary', async () => {
  const { call } = setup();
  const r = await call('POST', '/v1/company/register', { body: reg });
  assert.equal(r.status, 200);
  assert.match(r.json.code, /^[A-Z0-9]{8}$/);
  assert.equal((await call('POST', '/v1/company/register', { body: reg })).status, 409);

  assert.equal((await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', auth: 'nope' } })).status, 401);
  const ok = await call('POST', '/v1/owner/login', { body: { email: ' OWNER@example.com', auth: 'AUTH1' } });
  assert.equal(ok.status, 200);
  assert.equal(ok.json.wrapped_key, 'WRAP1');
  assert.equal(ok.json.role, 'owner');

  await call('POST', '/v1/office/summary', { token: r.json.office_token, body: { summary: 'ENC' } });
  const s = await call('GET', '/v1/owner/summary', { token: ok.json.session });
  assert.equal(s.json.company.summary, 'ENC');
  assert.equal((await call('GET', '/v1/owner/summary', { token: 'bad' })).status, 401);

  for (let i = 0; i < 10; i++) await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', auth: 'x' } });
  const locked = await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', auth: 'AUTH1' } });
  assert.equal(locked.status, 429);

  await call('POST', '/v1/owner/logout', { token: ok.json.session });
  assert.equal((await call('GET', '/v1/owner/summary', { token: ok.json.session })).status, 401);
});

test('viewers and owner change', async () => {
  const { call } = setup();
  const c = (await call('POST', '/v1/company/register', { body: reg })).json;
  await call('POST', '/v1/office/users', { token: c.office_token, body: { email: 'man@x.pk', auth: 'A2', wrapped_key: 'W2', role: 'admin', name: 'Manager' } });
  const users = await call('GET', '/v1/office/users', { token: c.office_token });
  assert.deepEqual(users.json.users.map((u) => u.role).sort(), ['admin', 'owner']);
  assert.equal((await call('POST', '/v1/owner/login', { body: { email: 'man@x.pk', auth: 'A2' } })).status, 200);
  await call('POST', '/v1/office/users/remove', { token: c.office_token, body: { email: 'owner@example.com' } });
  assert.equal((await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', auth: 'AUTH1' } })).status, 200, 'owner cannot be removed');
  await call('POST', '/v1/office/owner', { token: c.office_token, body: { email: 'new@x.pk', auth: 'A3', wrapped_key: 'W3' } });
  assert.equal((await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', auth: 'AUTH1' } })).status, 401);
  assert.equal((await call('POST', '/v1/owner/login', { body: { email: 'new@x.pk', auth: 'A3' } })).json.role, 'owner');
});

test('relay between office and a phone', async () => {
  const { call } = setup();
  const c = (await call('POST', '/v1/company/register', { body: reg })).json;
  // pairing over the internet
  assert.equal((await call('GET', '/v1/pair/office?code=' + c.code)).json.office_pub, 'PUB');
  assert.equal((await call('GET', '/v1/pair/office?code=ZZZZZZZZ')).status, 404);
  const pr = await call('POST', '/v1/pair/request', { body: { code: c.code.toLowerCase(), device_id: 'dev1', nonce: 'N1', body: 'HELLO' } });
  assert.equal(pr.json.office_pub, 'PUB');
  let inbox = await call('GET', '/v1/office/inbox', { token: c.office_token });
  assert.equal(inbox.json.messages[0].kind, 'pair');
  assert.equal(inbox.json.messages[0].nonce, 'N1');
  await call('POST', '/v1/office/send', { token: c.office_token, body: { device_id: 'dev1', nonce: 'N1', kind: 'pair_reply', body: 'OK' } });
  assert.equal((await call('GET', `/v1/pair/reply?company=${c.company_id}&device_id=dev1&nonce=WRONG`)).json.reply, null);
  assert.equal((await call('GET', `/v1/pair/reply?company=${c.company_id}&device_id=dev1&nonce=N1`)).json.reply.body, 'OK');
  assert.equal((await call('GET', `/v1/pair/reply?company=${c.company_id}&device_id=dev1&nonce=N1`)).json.reply, null, 'read once');
  await call('POST', '/v1/office/ack', { token: c.office_token, body: { upto: inbox.json.messages[0].id } });

  await call('POST', '/v1/office/device', { token: c.office_token, body: { device_id: 'dev1', token_hash: await hash('DEVTOKEN') } });
  assert.equal((await call('POST', '/v1/device/send', { token: 'DEVTOKEN', body: { kind: 'sync', body: 'ENV1' } })).status, 200);
  inbox = await call('GET', '/v1/office/inbox', { token: c.office_token });
  assert.deepEqual(inbox.json.messages.map((m) => [m.kind, m.device_id, m.body]), [['sync', 'dev1', 'ENV1']]);
  await call('POST', '/v1/office/send', { token: c.office_token, body: { device_id: 'dev1', kind: 'reply', body: 'R1' } });
  await call('POST', '/v1/office/send', { token: c.office_token, body: { device_id: 'dev1', kind: 'reply', body: 'R2', replace: true } });
  const di = await call('GET', '/v1/device/inbox', { token: 'DEVTOKEN' });
  assert.deepEqual(di.json.messages.map((m) => m.body), ['R2']);
  await call('POST', '/v1/device/ack', { token: 'DEVTOKEN', body: { upto: di.json.messages[0].id } });
  assert.equal((await call('GET', '/v1/device/inbox', { token: 'DEVTOKEN' })).json.messages.length, 0);

  await call('POST', '/v1/office/device/revoke', { token: c.office_token, body: { device_id: 'dev1' } });
  assert.equal((await call('POST', '/v1/device/send', { token: 'DEVTOKEN', body: { kind: 'sync', body: 'X' } })).status, 401);
  assert.equal((await call('GET', '/v1/office/inbox', { token: 'nope' })).status, 401);
});

test('backups keep the last five and can be read by the owner', async () => {
  const { call } = setup();
  const c = (await call('POST', '/v1/company/register', { body: reg })).json;
  for (let i = 0; i < 7; i++) {
    for (let p = 0; p < 2; p++) {
      await call('POST', '/v1/office/backup', { token: c.office_token, body: { backup_id: 'b' + i, part: p, total: 2, data: 'D' + i + p, label: 'L' + i } });
    }
    await new Promise((r) => setTimeout(r, 3));
  }
  const list = (await call('GET', '/v1/office/backups', { token: c.office_token })).json.backups;
  assert.equal(list.length, 5);
  assert.equal(list[0].backup_id, 'b6');
  const s = (await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', auth: 'AUTH1' } })).json.session;
  const part = await call('GET', '/v1/owner/backup?id=b6&part=1', { token: s });
  assert.equal(part.json.data, 'D61');
});

test('online order page', async () => {
  const { call } = setup();
  const c = (await call('POST', '/v1/company/register', { body: reg })).json;
  const link = 'abcdefghijklmnopqrstuvwxyz012345';
  assert.equal((await call('GET', `/v1/shop/${c.code}/${link}`)).status, 404);
  await call('POST', '/v1/office/shop', { token: c.office_token, body: { enabled: true, title: 'Ali Traders', catalog: JSON.stringify({ products: [{ id: 'p1', unit_id: 'u1', name: 'Tea', price: 500 }] }) } });
  await call('POST', '/v1/office/shop/link', { token: c.office_token, body: { link_hash: await hash(link), label: 'Bilal Store', prices: JSON.stringify({ 'p1|u1': 450 }) } });
  const page = await call('GET', `/s/${c.code}/${link}`);
  assert.match(page.json, /Online order/);
  const cat = await call('GET', `/v1/shop/${c.code}/${link}`);
  assert.equal(cat.json.shop, 'Bilal Store');
  assert.equal(cat.json.catalog.products[0].name, 'Tea');
  assert.equal(cat.json.catalog.products[0].price, 450, 'shop special rate');
  assert.equal((await call('POST', `/v1/shop/${c.code}/${link}/order`, { body: { id: 'o1', lines: [] } })).status, 400);
  assert.equal((await call('POST', `/v1/shop/${c.code}/${link}/order`, { body: { id: 'o1', lines: [{ product_id: 'p1', qty: 3 }], note: 'jaldi' } })).status, 200);
  await call('POST', `/v1/shop/${c.code}/${link}/order`, { body: { id: 'o1', lines: [{ product_id: 'p1', qty: 3 }] } });
  const wo = await call('GET', '/v1/office/web-orders', { token: c.office_token });
  assert.equal(wo.json.orders.length, 1);
  assert.equal(JSON.parse(wo.json.orders[0].body).note, 'jaldi');
  await call('POST', '/v1/office/web-orders/status', { token: c.office_token, body: { id: 'o1', status: 'received' } });
  assert.equal((await call('GET', '/v1/office/web-orders', { token: c.office_token })).json.orders.length, 0);
  const mine = await call('GET', `/v1/shop/${c.code}/${link}/orders`);
  assert.equal(mine.json.orders[0].status, 'received');
  await call('POST', '/v1/office/shop', { token: c.office_token, body: { enabled: false } });
  assert.equal((await call('GET', `/v1/shop/${c.code}/${link}`)).status, 404);
});

test('owner page and purge', async () => {
  const { env, call } = setup();
  const p = await call('GET', '/owner');
  assert.match(p.json, /Owner \/ Admin login/);
  assert.match(p.headers.get('content-security-policy'), /frame-ancestors 'none'/);
  env.DB.raw.prepare("INSERT INTO messages (company_id, box, kind, body, at) VALUES ('c','office','sync','x','2000-01-01T00:00:00Z')").run();
  await purge(env);
  assert.equal(env.DB.raw.prepare('SELECT COUNT(*) n FROM messages').get().n, 0);
});

async function hash(t) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(t));
  let s = ''; for (const x of new Uint8Array(d)) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
