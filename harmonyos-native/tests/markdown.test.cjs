const test = require('node:test');
const assert = require('node:assert/strict');
const { blocks, inlineParts } = require('../build/test/MessageBlocks.cjs');

test('headings, nested lists and multi-line quotes preserve structure', () => {
  const items = blocks('## 对照\r\n1. one\r\n  - two\n> first\n> second');
  assert.deepEqual(items.map(v => v.kind), ['title','list','list','quote']);
  assert.equal(items[0].level, 2);
  assert.equal(items[1].marker, '1.');
  assert.equal(items[2].level, 1);
  assert.equal(items[3].text, 'first\nsecond');
});
test('inline style runs, links and code remain native display data', () => {
  const items = inlineParts('**重点** *斜体* `a_b_c` [文档](https://example.org/a)');
  assert.deepEqual(items.filter(v => v.kind !== 'text').map(v => v.kind), ['bold','italic','code','link']);
  assert.equal(items.at(-1).href, 'https://example.org/a');
  for (const value of ['foo_bar_baz', '[x](javascript:danger)', '<script>ignored()</script>', '未结束的 **内容']) {
    assert.deepEqual(inlineParts(value), [{kind:'text',text:value,href:''}]);
  }
});
test('streaming code preserves whitespace and nested fences', () => {
  const input = '````ts\n  let a = 0\n```\n// test';
  assert.equal(blocks(input)[0].text, '  let a = 0\n```\n// test');
  assert.equal(blocks(input+'\n````\n正文')[1].text, '正文');
  assert.equal(blocks('~~~\n  x\n~~~')[0].lang, '');
  assert.equal(blocks('```\nno label\n```')[0].text, 'no label');
});
test('tables keep escaped separators and pipes inside code spans', () => {
  const out = blocks('| A | B |\n| :--- | ---: |\n| a\\|b | `x|y` |');
  assert.deepEqual(out[0].table,[['A','B'],['a|b','`x|y`']]);
  assert.equal(blocks('ordinary | line\nno divider')[0].kind, 'text');
});
