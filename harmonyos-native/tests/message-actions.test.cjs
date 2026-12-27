const { test } = require('node:test');
const assert = require('node:assert/strict');
const { ThreadLedger, generate } = require('../build/test/RemoteState.cjs');
const user = {id:'m1', threadId:'thread', metadata:{optimisticId:'optimistic-client'}, message:{role:'user',parts:[{type:'text',text:'original'}]}};
const answer = {id:'a1', threadId:'thread', message:{role:'assistant',parts:[{type:'text',text:'hello\n world'}]}};
const target = {thread:'thread',target:'m1'};
function state(messages = [user, answer]) {
  const ledger = new ThreadLedger('thread');
  ledger.snapshot({id:'thread', messages}, ledger.fence());
  return ledger;
}

test('wire references server ID while the row key stays stable', () => {
  const ledger = state();
  assert.equal(ledger.rows()[0].id, 'optimistic-client');
  const reply = ledger.reply({thread:'thread',target:'a1'});
  assert.deepEqual(reply, {threadId:'thread',messageId:'a1',role:'assistant',excerpt:'hello world'});
  const body = JSON.parse(generate('thread','provider:model','response','optimistic-2','UTC',reply));
  assert.deepEqual(body.data.userMessageMetadata.replyTo,reply);
  assert.equal(body.data.userMessage.parts[0].text,'response');
  ledger.optimistic('optimistic-2','response',reply);
  assert.equal(ledger.rows().at(-1).quote,'hello world');
});
test('reply excerpts cap unicode safely', () => {
  const ledger = state([{...user,message:{role:'user',parts:[{type:'text',text:'🌱'.repeat(400)}]}}]);
  const preview = ledger.reply(target).excerpt;
  assert.equal(Array.from(preview).length,280);
  assert.ok(preview.endsWith('🌱…'));
});
test('editing uses replaceMessageId, never truncates the local path prematurely', () => {
  const ledger = state();
  const before = ledger.rows();
  const {data} = JSON.parse(ledger.revise('edit',{...target,text:' edited '},'provider:model','UTC'));
  assert.equal(data.replaceMessageId,'m1');
  assert.equal(data.retryOfMessageId,null);
  assert.equal(data.userMessage.parts[0].text,'edited');
  assert.ok(!data.userMessageMetadata.optimisticId);
  assert.deepEqual(ledger.rows(),before);
  ledger.snapshot({id:'thread',messages:[{...answer,id:'new'}],messagesOffset:3}, ledger.fence(),false,true);
  assert.deepEqual(ledger.rows().map(r=>r.id),['new']);
});
test('retry points at assistant answer or regenerates a trailing user turn', () => {
  const ledger = state();
  for (const id of ['m1','a1']) {
    const {data} = JSON.parse(ledger.revise('retry',{...target,target:id},'model','UTC'));
    assert.equal(data.retryOfMessageId,'a1');
    assert.equal(data.userMessage,null);
    assert.equal(data.replaceMessageId,null);
  }
  const tail = JSON.parse(state([user]).revise('retry',target,'model','UTC'));
  assert.equal(tail.data.regenerate,true);
});
test('reject cross-thread, pending, stale, empty and attachment-losing actions', () => {
  const ledger = state();
  assert.throws(()=>ledger.reply({...target,thread:'other'}));
  assert.throws(()=>ledger.revise('edit',{...target,text:' '},'','UTC'));
  assert.throws(()=>ledger.revise('edit',{...target,text:'original'},'','UTC'));
  assert.throws(()=>ledger.revise('edit',{...target,target:'a1',text:'bad'},'','UTC'));
  const mixed = state([{...user,message:{role:'user',parts:[{type:'file'},{type:'text',text:'hello'}]}}]);
  assert.throws(()=>mixed.revise('edit',{...target,text:'new'},'','UTC'));
  ledger.optimistic('optimistic-pending','draft');
  assert.throws(()=>ledger.target({...target,target:'optimistic-pending'}));
  assert.throws(()=>ledger.revise('retry',target,'','UTC'));
  ledger.event({type:'message_deleted',data:{id:'m1',threadId:'thread'}});
  assert.throws(()=>ledger.target(target));
});
