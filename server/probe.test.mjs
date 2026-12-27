import assert from 'node:assert/strict';
import { test } from 'node:test';
import { instructionFor } from './contract.mjs';
import { parseProbeCommand, probeOnce } from './probe.mjs';
import { createCompletion } from './relay.mjs';

test('the isolated probe requires an exact one-shot command, never arbitrary input or offline G', async () => {
  let calls = 0;
  const options = { apiKey: 'fixture-only', fetchImpl: async () => { calls++; } };
  const run = createCompletion(options);
  const client = new AbortController();
  for (const command of ['', 'A', 'SEND G 3', 'SEND A 30', 'SEND A 2', 'SEND A 3\nSEND B 3', 'SEND 原话 5',
    'SEND A 3 R6 EXAMPLE', 'SEND A 5 arbitrary', 'SEND G 8 RULES', 'SEND A 3 R6\n', ['SEND A 3']]) {
    assert.equal(parseProbeCommand(command), null);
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
  assert.ok(timings.every(t => !t.probe)); // No send callback, no evidence of a send.
});

test('interleaved controls alter just rules or examples for identical A/E payloads, one send each', async () => {
  const timings = [], sent = [];
  const run = createCompletion({
    apiKey: 'fixture-only',
    fetchImpl: async (_, { body }, markSent) => {
      markSent(sent.length > 0);
      assert.equal(JSON.parse(body).max_tokens, 512);
      sent.push(JSON.parse(body).messages);
      return new Response('private-body', { status: 429 });
    },
    onTiming: row => timings.push(row)
  });
  const commands = ['SEND A 3 R6', 'SEND E 3 RULES', 'SEND A 3 R7', 'SEND E 3 EXAMPLE',
    'SEND A 3 EXAMPLE', 'SEND E 3 R7', 'SEND A 3 RULES', 'SEND E 3 R6'];
  const since = Date.now();
  for (const command of commands) {
    assert.equal(await probeOnce(command, run, new AbortController().signal), true);
  }
  assert.equal(sent.length, commands.length);
  assert.deepEqual(sent.slice(0, 4), sent.slice(4).reverse());
  const [baseline, rules, both, example] = sent.slice(0, 4).map(([system]) => system.content.split('输入示例 '));
  assert.notEqual(baseline[0], both[0]);
  assert.notEqual(baseline[1], both[1]);
  assert.deepEqual(rules, [both[0], baseline[1]]);
  assert.deepEqual(example, [baseline[0], both[1]]);
  assert.match(baseline[1], /"plans":\["guide","quiet"\]/);
  assert.match(both[1], /"plans":\["quiet"\].*"movement":"stay".*"wantsGuide":null/);
  assert.ok(sent.every(([system]) => system.content.includes('八字段') && !system.content.includes('schedule')));
  assert.ok(sent.every(([, user]) => user.content === sent[0][1].content));
  assert.deepEqual(timings.map(t => t.probe.command), commands);
  assert.ok(timings.every(t => t.timeoutMs === 3000 && Date.parse(t.probe.sentAt) >= since &&
    Date.parse(t.probe.sentAt) <= Date.now()));
  assert.doesNotMatch(JSON.stringify(timings), /fixture-only|private-body|接口|电脑|Authorization/);
});

test('a probe without a historical variant uses the production schedule prompt', async () => {
  const sent = [];
  const run = createCompletion({
    apiKey: 'fixture-only',
    fetchImpl: async (_, { body }) => {
      sent.push(JSON.parse(body).messages);
      return new Response(null, { status: 429 });
    }
  });
  assert.equal(await probeOnce('SEND A 3', run, new AbortController().signal), true);
  assert.equal(sent.length, 1);
  const [[system, user]] = sent;
  assert.equal(system.content, instructionFor(JSON.parse(user.content)));
  assert.match(system.content, /九字段.*\n[\s\S]*"schedule":\[/u);
});
