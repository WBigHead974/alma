// Protocol interoperability, not an SDK/device test. Use the real shared
// responder with synthetic, per-test material. No credentials or network.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const ts = require(path.join(process.env.DEVECO_NODE_HOME, '../../hvigor/hvigor/node_modules/typescript'));
const { RelayHealth } = require('../build/test/RelayHealth.cjs');
if (!globalThis.crypto) globalThis.crypto = crypto.webcrypto;
// Only this isolated test process loads these repository TypeScript sources.
require.extensions['.ts'] = (mod, file) => {
  const compiled = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  });
  mod._compile(compiled.outputText, file);
};
const { E2ESession } = require('../../shared/lib/relayE2E/session.ts');
const { deriveRoutingToken } = require('../../shared/lib/relayE2E/crypto.ts');

class NodeProvider {
  ecdh = crypto.createECDH('prime256v1');
  publicPoint = this.ecdh.generateKeys();
  nonce = crypto.randomBytes(16);
  encode(text) { return new TextEncoder().encode(text); }
  decode(bytes) { return new TextDecoder('utf-8', { fatal: true }).decode(bytes); }
  base64(data) { return Buffer.from(data).toString('base64url'); }
  unbase64(text) { return Buffer.from(text, 'base64url'); }
  digest(data) { return crypto.createHash('sha256').update(data).digest(); }
  agree(point) { return this.ecdh.computeSecret(point); }
  derive(secret, salt, info, length) { return new Uint8Array(crypto.hkdfSync('sha256', secret, salt, info, length)); }
  seal(key, iv, plain) {
    const c = crypto.createCipheriv('aes-256-gcm', key, iv);
    return Buffer.concat([c.update(plain), c.final(), c.getAuthTag()]);
  }
  open(key, iv, data) {
    const c = crypto.createDecipheriv('aes-256-gcm', key, iv);
    c.setAuthTag(data.slice(-16));
    return Buffer.concat([c.update(data.slice(0, -16)), c.final()]);
  }
  dispose() { this.ecdh = undefined; }
}

async function start(t, mismatch = false) {
  const code = crypto.randomBytes(32).toString('base64url');
  const phone = new RelayHealth(new NodeProvider(), code);
  t.after(() => phone.close());
  const replies = [], requests = [];
  const host = new E2ESession({ role: 'responder',
    code: mismatch ? crypto.randomBytes(32).toString('base64url') : code,
    send: data => replies.push(data), onFrame: frame => requests.push(frame),
    onReady: () => {}, onError: () => assert.fail('responder error') });
  const route = phone.route('https://relay.example/team');
  assert.ok(route === `wss://relay.example/team/c/${await deriveRoutingToken(code)}/__alma_e2e__`);
  assert.ok(!route.includes(code));
  await host.onMessage(phone.hello());
  const hello = replies.shift();
  if (mismatch) {
    assert.throws(() => phone.authenticate(hello));
    assert.equal(requests.length, 0);
    return;
  }
  const frames = phone.authenticate(hello);
  await host.onMessage(frames.confirmation);
  assert.ok(host.isReady());
  assert.equal(host.usesBinaryFrames(), false);
  await host.onMessage(frames.request);
  assert.deepEqual(requests, [{ t: 'hreq', id: '1', method: 'GET', path: '/api/health', headers: {} }]);
  const packet = async (type, rest) => {
    await host.sendFrame({ t: type, id: '1', ...rest });
    return replies.shift();
  };
  return { phone, packet, host, requests };
}

test('one authenticated tunnel multiplexes 300 frames, thread socket and HTTP', async t => {
  const { phone, packet, host, requests } = await start(t);
  assert.throws(() => phone.send('{}'));
  phone.receive(await packet('hres', { status: 200 }));
  phone.receive(await packet('hchunk', { b: Buffer.from('{"status":"ok"}') }));
  assert.equal(phone.receive(await packet('hend')), 'Alma');
  await host.onMessage(phone.send(JSON.stringify({ t: 'wopen', id: 'threads', path: '/ws/threads' })));
  assert.equal(requests[1].path, '/ws/threads');
  assert.equal(phone.read(await packet('wopened', { id: 'threads' })).t, 'wopened');
  for (let i=0; i<300; i++) {
    const body = {t: 'wmsg', id: 'threads', s: JSON.stringify({ index: i })};
    await host.onMessage(phone.send(JSON.stringify(body)));
    assert.deepEqual(requests.at(-1), body);
    const answer = await packet('wmsg', body);
    assert.deepEqual(phone.read(answer), body);
    assert.equal(phone.read(answer), undefined);
  }
  await host.onMessage(phone.send(JSON.stringify({ t: 'hreq', id: '2', method: 'GET', path: '/api/threads?fields=list', headers: {} })));
  assert.equal(requests.at(-1).id, '2');
  assert.equal(phone.read(await packet('hres', { id: '2', status: 200 })).status, 200);
  phone.close();
  assert.throws(() => phone.send('{}'));
});

test('official responder: route, encrypted health, replay and split UTF-8', async t => {
  const { phone, packet } = await start(t);
  const head = await packet('hres', { status: 200 });
  assert.equal(phone.receive(head), undefined);
  assert.equal(phone.receive(head), undefined);
  const data = Buffer.from(JSON.stringify({ status: 'ok', name: '电脑' }));
  const split = data.indexOf('电') + 1;
  phone.receive(await packet('hchunk', { b: data.subarray(0, split) }));
  phone.receive(await packet('hchunk', { b: data.subarray(split) }));
  assert.equal(phone.receive(await packet('hend')), '电脑');
  assert.throws(() => phone.hello());
});
test('different pairing data never sends an HTTP request', async t => start(t, true));
test('unauthenticated response is not parsed', async t => {
  const { phone, packet } = await start(t);
  const data = await packet('hres', { status: 200 });
  data[data.length - 1] ^= 1;
  assert.throws(() => phone.receive(data));
});
test('non-2xx health refuses success', async t => {
  const { phone, packet } = await start(t);
  const frame = await packet('hres', { status: 403 });
  assert.throws(() => phone.receive(frame));
});
test('health requires status ok, not just HTTP 200', async t => {
  const { phone, packet } = await start(t);
  phone.receive(await packet('hres', { status: 200 }));
  phone.receive(await packet('hchunk', { b: Buffer.from('{"status":"offline"}') }));
  const end = await packet('hend');
  assert.throws(() => phone.receive(end));
});
test('cancellation rejects late packets and is idempotent', async t => {
  const { phone, packet } = await start(t);
  phone.close(); phone.close();
  const frame = await packet('hres', { status: 200 });
  assert.throws(() => phone.receive(frame));
});
