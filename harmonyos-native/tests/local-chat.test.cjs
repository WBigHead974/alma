const test = require('node:test');
const assert = require('node:assert/strict');
const { appendLocal, filterLocal } = require('../build/test/LocalChat.cjs');
const draft = { id: 1, project: '工作', title: '新会话', messages: [] };
const other = { id: 2, project: '个人空间', title: '旅行', messages: [] };

test('blank drafts do not create rows', () => {
  assert.equal(appendLocal(draft, ' \n\t '), draft);
});

test('first send titles an empty chat without mutating its previous state', () => {
  const first = appendLocal(draft, ' 设计 ');
  assert.equal(first.title, '设计');
  assert.equal(appendLocal(first, '第二条').title, '设计');
  assert.equal(first.messages.length, 1);
  assert.equal(draft.messages.length, 0);
  assert.equal(appendLocal(other, '海边').title, '旅行');
});

test('identical sends keep distinct stable identities within and across chats', () => {
  const first = appendLocal(draft, 'ok');
  const second = appendLocal(first, 'ok');
  assert.equal(second.messages[0].sendKey, first.messages[0].sendKey);
  assert.notEqual(second.messages[0].sendKey, second.messages[1].sendKey);
  assert.notEqual(first.messages[0].sendKey, appendLocal(other, 'ok').messages[0].sendKey);
});

test('project, title and message filters are case-insensitive and scoped', () => {
  const work = appendLocal(appendLocal(draft, '页面'), 'HarmonyOS');
  const chats = [work, other];
  assert.deepEqual(filterLocal(chats, '', '  HARMONY '), [work]);
  assert.deepEqual(filterLocal(chats, '个人空间', 'Harmony'), []);
  assert.deepEqual(filterLocal(chats, '', '旅行'), [other]);
  assert.deepEqual(filterLocal(chats, '', '工作'), [work]);
  assert.deepEqual(filterLocal(chats, '', ''), chats);
});
