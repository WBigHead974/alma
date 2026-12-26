const assert = require('node:assert/strict');
const test = require('node:test');
const { modelProblemText } = require('../build/test/AgentModels.cjs');

const command = 'agy models';
const missing = { code: 'missing', command };
for (const [problem, expected] of [
  [missing, '那边没有安装 agy'],
  [{ code: 'timeout', command }, '“agy models” 太久没有回应'],
  [{ code: 'empty', command }, '“agy models” 没有列出任何模型'],
  [{ code: 'failed', command: 'omp models --json', detail: 'addon is 19.8.6' },
    '“omp models --json” 出错了: addon is 19.8.6'],
  [{ code: 'unknown', command }, '“agy models” 出错了']
]) {
  test(`empty agent model list: ${problem.code}`, () => {
    assert.equal(modelProblemText(0, false, problem), expected);
  });
}

test('hide stale diagnostics during loading or when models exist', () => {
  assert.equal(modelProblemText(0, true, missing), '');
  assert.equal(modelProblemText(1, false, missing), '');
});

test('accept older hosts and ignore incomplete or malformed problems', () => {
  for (const problem of [undefined, null, 'no', {}, { code: 'failed' }, { command }, { code: 'empty', command: ' ' }]) {
    assert.equal(modelProblemText(0, false, problem), '');
  }
});
