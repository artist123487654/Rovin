import assert from 'node:assert/strict';
import test from 'node:test';
import { codexCatalog } from './agents.ts';

test('Codex model/list follows cursors and returns native IDs and reasoning levels', async () => {
  let calls = 0;
  const result = await codexCatalog(async (method, params) => {
    assert.equal(method, 'model/list');
    if (++calls === 1) {
      assert.deepEqual(params, {});
      return {data: [{id:'first'}, {model:'hidden', hidden:true}], nextCursor:'next'};
    }
    assert.deepEqual(params, {cursor:'next'});
    return {data:[{model:'future', isDefault:true,
      supportedReasoningEfforts:[{reasoningEffort:'next_level'}]}], nextCursor:'next'};
  });
  assert.equal(calls, 2);
  assert.deepEqual(result.models.map(row => row.id), ['first', 'future']);
  assert.equal(result.defaultModel,'future');
  assert.deepEqual(result.models[1].efforts, ['next_level']);
});
