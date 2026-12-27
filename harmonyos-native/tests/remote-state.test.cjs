const { test } = require('node:test');
const assert = require('node:assert/strict');
const { ThreadLedger, RemoteState, generate, listThreads, modelList } = require('../build/test/RemoteState.cjs');
const row = (id, text, role = 'assistant') => ({ id, threadId: 't', message: { role, parts: [{ type: 'text', text }] } });
const event = (type, data) => ({ type, data: { threadId: 't', ...data } });
const delta = (n, text) => event('message_delta', { messageId: 'm', deltas: [{ type: 'text_append', partIndex: 0, seq: n, text }] });

test('project mapping folds worktrees; skips archived and private helper lanes', () => {
  const state = new RemoteState();
  listThreads(JSON.stringify([{ id: 't', workspaceId: 'tree', title: 'a' }, { id: '2', metadata: { gtdStatus: 'archived' } },
    { id: '3', metadata: { botLane: {} } }, { id: '4', metadata: { personalRun: {} } }]),
    JSON.stringify([{ id: 'p', name: 'Root' }, { id: 'tree', isWorktree: true, parentWorkspaceId: 'p' }]), state);
  assert.equal(state.projects.length, 1);
  assert.equal(state.threads.length, 1);
  assert.equal(state.threads[0].projectId, 'p');
});
test('wire format uses the selected provider:model, never a second message POST', () => {
  const [model] = modelList('{"data":[{"id":"x","providerId":"local"}]}');
  const cmd = JSON.parse(generate('t', model.id, '你好', 'optimistic-1', 'Asia/Shanghai'));
  assert.equal(cmd.type, 'generate_response');
  assert.equal(cmd.data.model, 'local:x');
  assert.equal(cmd.data.userMessage.parts[0].text, '你好');
  assert.equal(cmd.data.userMessageMetadata.optimisticId, 'optimistic-1');
  assert.throws(() => generate('t', model.id, ' ', 'id', 'UTC'));
});
test('stable client key, exactly one message after echo, duplicates and old snapshot', () => {
  const l = new ThreadLedger('t');
  const before = l.fence();
  l.optimistic('optimistic-1', 'abc');
  assert.equal(l.confirmed('optimistic-1'), false);
  const echo = { ...row('server-id', 'abc', 'user'), metadata: { optimisticId: 'optimistic-1' } };
  l.event(event('message_added', echo)); l.event(event('message_added', echo));
  l.snapshot({ id: 't', messages: [] }, before);
  assert.equal(l.confirmed('optimistic-1'), true);
  assert.deepEqual(l.rows(), [{ id: 'optimistic-1', serverId: 'server-id', editable: true, role: 'user', text: 'abc' }]);
  assert.equal(l.first(), 'server-id');
});
test('late snapshots cannot erase streamed text; gaps trigger resync and duplicates do not append', () => {
  const l = new ThreadLedger('t');
  l.event(event('message_added', row('m', 'a')));
  const before = l.fence();
  l.event(delta(1, 'b')); l.event(delta(1, 'b'));
  assert.equal(l.event(delta(3, 'd')), true);
  l.snapshot({ id: 't', messages: [row('m', 'a')] }, before);
  assert.equal(l.rows()[0].text, 'ab');
  l.event(delta(2, 'c')); l.event(delta(3, 'd'));
  assert.equal(l.rows()[0].text, 'abcd');
});
test('other threads, stale deletions and resets never leak across navigation', () => {
  const l = new ThreadLedger('t');
  l.event(event('message_added', { ...row('m', 'other'), threadId: 'other' }));
  assert.deepEqual(l.rows(), []);
  l.event(event('message_added', row('m', 'original')));
  const fence = l.fence();
  l.event(event('message_deleted', { id: 'm' }));
  l.snapshot({ id: 't', messages: [row('m', 'old')] }, fence);
  assert.deepEqual(l.rows(), []);
  assert.equal(l.event(event('thread_generating', { isGenerating: false, reason: 'reset' })), false);
  assert.throws(() => l.snapshot({ id: 'other', messages: [] }, 0));
});
test('prepending a history page keeps active tail and removes overlap', () => {
  const l = new ThreadLedger('t');
  l.snapshot({ id: 't', messages: [row('b', 'b'), row('c', 'c')], messagesOffset: 1 }, l.fence());
  l.snapshot({ id: 't', messages: [row('a', 'a'), row('b', 'b')], messagesOffset: 0 }, l.fence(), true);
  assert.deepEqual(l.rows().map(m => m.id), ['a','b','c']);
  assert.equal(l.offset, 0);
});
