const { test } = require('node:test');
const assert = require('node:assert/strict');
const { parsePairingLink } = require('../build/test/PairingLink.cjs');
const code = require('node:crypto').randomBytes(32).toString('base64url');
const link = (url) => `alma://connect?e2e=1&k=${code}&u=${encodeURIComponent(url)}`;

test('preserve self-hosted relay prefixes, normalize host and port', () => {
  const item = parsePairingLink(` ${link('https://Relay.example:9443/sub/one/')} `);
  assert.equal(item.host, 'relay.example:9443');
  assert.equal(item.serverUrl, 'https://relay.example:9443/sub/one');
  assert.ok(item.code === code);
  assert.equal(parsePairingLink(link('https://192.168.1.50')).host, '192.168.1.50');
});

test('reject ambiguous, downgraded, malformed and oversized links', () => {
  const good = link('https://relay.example');
  for (const bad of [good + '&e2e=1', good + '&k=a', good + '&u=x', good.replace('e2e=1', 'e2e=0'),
    good.replace(code, 'x'), good.replace(code, '%GG'), 'alma://connect?u=https%3A%2F%2Fexample.org',
    good.replace('connect', 'open'), good + 'x'.repeat(4096)]) {
    assert.ok(!parsePairingLink(bad));
  }
});

test('reject credentials, hidden path changes, bad hosts, unsafe transport and URL extras', () => {
  for (const target of ['http://test', 'wss://test', 'https://u:p@test', 'https://test:65536', 'https://test:0',
    'https://test/a/../b', 'https://test/a/%2e%2E', 'https://test/c/old', 'https://test?x=1', 'https://test#suffix',
    'https://127.1', 'https://0177.0.0.1', 'https://300.1.1.1', 'https://test\n', 'https://test\\evil']) {
    assert.ok(!parsePairingLink(link(target)));
  }
});
