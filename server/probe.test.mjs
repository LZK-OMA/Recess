import assert from 'node:assert/strict';
import { test } from 'node:test';
import { probeOnce } from './probe.mjs';
import { createCompletion } from './relay.mjs';

test('the isolated probe requires an exact one-shot command, never arbitrary input or offline G', async () => {
  let calls = 0;
  const options = { apiKey: 'fixture-only', fetchImpl: async () => { calls++; } };
  const run = createCompletion(options);
  const client = new AbortController();
  for (const command of ['', 'A', 'SEND G 3', 'SEND A 30', 'SEND A 2', 'SEND A 3\nSEND B 3', 'SEND 原话 5']) {
    assert.equal(await probeOnce(command, run, client.signal), false);
  }
  client.abort();
  assert.equal(await probeOnce('SEND A 3', run, client.signal), false);
  assert.equal(calls, 0);
});

test('each probe sends only the selected fictional input and reports one independent window', async () => {
  const calls = [];
  const timings = [];
  const options = {
    apiKey: 'fixture-only',
    fetchImpl: async (url, { body }) => {
      const messages = JSON.parse(body).messages;
      calls.push(JSON.parse(messages[1].content));
      return new Response('private-body', { status: 429 });
    },
    onTiming: entry => timings.push(entry)
  };
  const run = createCompletion(options);
  for (const command of ['SEND A 3', 'SEND C 5', 'SEND E 8']) {
    assert.equal(await probeOnce(command, run, new AbortController().signal), true);
  }
  assert.equal(calls.length, 3);
  assert.deepEqual(calls[0], calls[2]);
  assert.deepEqual(calls[1], {
    note: '坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。',
    minutes: 5, scene: 'classroom', movement: 'unspecified', sound: 'unspecified'
  });
  assert.doesNotMatch(JSON.stringify(calls), /history|expected|follow_up|silent/);
  assert.deepEqual(timings.map(t => t.timeoutMs), [3000, 5000, 8000]);
  assert.deepEqual(timings.map(t => t.gap), ['first', 'short', 'short']);
  assert.ok(timings.every(t => t.outcome === 'failed'));
});
