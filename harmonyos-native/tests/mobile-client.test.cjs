// Isolated harness: load the actual ArkTS controller with in-memory OS substitutes.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const ts = require(path.join(process.env.DEVECO_NODE_HOME, '../../hvigor/hvigor/node_modules/typescript'));
const state = require('../build/test/RemoteState.cjs');
const { blocks } = require('../build/test/MessageBlocks.cjs');
const mock = { saved: null, connections: [], commands: [], requests: [] };
class PairStore {
  async save(link) { mock.saved = link; }
  async load() { return mock.saved; }
  async forget() { mock.saved = null; }
}
class RemoteTunnel {
  constructor() { mock.connections.push(this); this.live = true; }
  isOpen() { return this.live; }
  async open() { return 'Test computer'; }
  close() { this.live = false; this.onDrop?.(); }
  async request(url, body, update) {
    mock.requests.push({url, body, update});
    if (url === '/api/threads?fields=list') return '[{"id":"t","title":"Sample"}]';
    if (url.startsWith('/api/workspaces')) return '[]';
    if (url === '/api/models') return '{"data":[{"id":"a","providerId":"demo"},{"id":"b","providerId":"demo"}]}';
    if (url === '/api/settings') return '{"chat":{"defaultModel":"demo:b"}}';
    if (url === '/api/threads' && body) return '{"id":"new"}';
    if (url === '/api/threads/t/branch' && JSON.parse(body).targetMessageId === 'answer') return '{"id":"fork"}';
    if (url.startsWith('/api/threads/') && update) return '{}';
    if (url.includes('?tail=')) return JSON.stringify({id:url.split('/')[3].split('?')[0],messages:[]});
    throw new Error('unexpected path');
  }
  command(msg) { mock.commands.push(JSON.parse(msg)); }
}
function clientClass() {
  const input = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/network/MobileClient.ets'),'utf8');
  const compiled = ts.transpileModule(input, { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } });
  const generateRandomUUID = (entropyCache = true) => require('node:crypto').randomUUID({ disableEntropyCache: !entropyCache });
  const deps = {'@kit.ArkTS':{util:{generateRandomUUID}}, '../model/RemoteState':state,
    './PairStore':{PairStore}, './RemoteTunnel':{RemoteTunnel}};
  const result = {};
  require('node:vm').runInNewContext(compiled.outputText, { exports: result, require: key=>deps[key], setTimeout, clearTimeout });
  return result.MobileClient;
}
const settle = () => new Promise(resolve=>setImmediate(resolve));
test('pair, create, change model, send once, stop, reconnect and forget', async t => {
  const Client = clientClass();
  const client = new Client();
  t.after(()=>client.hide());
  let current, unpaired = 0;
  client.changed = s => { current = s; };
  client.unpaired = () => { unpaired++; };
  const tunnel = new RemoteTunnel();
  await client.accept({host:'example.test'}, tunnel, 'Test computer');
  await settle();
  assert.equal(current.online, true);
  assert.equal(current.threads[0].id, 't');
  await client.action('create', ''); await settle();
  assert.equal(current.activeId, 'new');
  assert.equal(current.model, 'demo:b');
  await client.action('model', 'demo:a');
  assert.equal(mock.requests.at(-1).update, true);
  await client.action('send', 'hello');
  await client.action('send', 'duplicate click');
  assert.equal(mock.commands.length, 1);
  assert.equal(mock.commands[0].data.model, 'demo:a');
  await client.action('stop','');
  assert.equal(mock.commands.at(-1).type, 'stop_generation');
  client.hide(); client.show(); await settle();
  assert.equal(mock.connections.length, 2);
  assert.equal(mock.commands.length, 2);
  assert.equal(current.online, true);
  await client.action('disconnect',''); client.hide(); client.show(); await settle();
  assert.equal(mock.connections.length, 2);
  await client.action('reconnect',''); await settle();
  assert.equal(current.online, true);
  await client.action('forget','');
  assert.equal(mock.saved, null);
  assert.equal(unpaired, 1);
});
test('branch uses the real message ID once, and Back returns to the original chat', async t => {
  const Client = clientClass();
  const client = new Client();
  const tunnel = new RemoteTunnel();
  t.after(() => client.hide());
  let current;
  client.changed = s => { current = s; };
  await client.accept({host:'example.test'}, tunnel, 'Test computer');
  await settle();
  await client.action('open', 't'); await settle();
  tunnel.onEvent(JSON.stringify({type:'message_added', data:{id:'answer',threadId:'t',message:{role:'assistant',parts:[{type:'text',text:'answer'}]}}}));
  const payload = JSON.stringify({thread:'t',target:'answer'});
  await Promise.all([client.action('branch', payload), client.action('branch', payload)]);
  await settle();
  assert.equal(current.activeId, 'fork');
  assert.equal(mock.requests.filter(req=>req.url.endsWith('/branch')).length,1);
  await client.action('back',''); await settle();
  assert.equal(current.activeId,'t');
  await client.action('back',''); await settle();
  assert.equal(current.activeId,'');
});

test('render partial code fences and pipe tables without evaluating HTML', () => {
  const parts=blocks('## A\nHi\n|Apple|Pear|\n|---|---|\n|1|2|\n```ts\nconst x = 1;');
  assert.deepEqual(parts.map(b=>b.kind),['title','text','table','code']);
  assert.equal(parts[2].table[1][1],'2');
  assert.equal(parts[3].lang,'ts');
  assert.equal(parts[3].text,'const x = 1;');
});
