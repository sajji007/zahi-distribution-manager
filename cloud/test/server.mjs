// Local ZDM Cloud for tests: node --experimental-sqlite test/server.mjs <port>
import http from 'node:http';
import worker from '../src/index.js';
import { makeD1 } from './d1shim.mjs';

const env = { DB: makeD1(new URL('../schema.sql', import.meta.url).pathname) };
const port = Number(process.argv[2] || 8787);
http.createServer(async (req, res) => {
  const chunks = [];
  for await (const c of req) chunks.push(c);
  const body = Buffer.concat(chunks);
  const r = await worker.fetch(new Request('http://127.0.0.1:' + port + req.url, {
    method: req.method, headers: req.headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : body,
  }), env, {});
  res.writeHead(r.status, Object.fromEntries(r.headers));
  res.end(Buffer.from(await r.arrayBuffer()));
}).listen(port, '127.0.0.1', () => console.log('ready ' + port));
