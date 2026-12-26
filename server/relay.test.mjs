import assert from 'node:assert/strict';
import { once } from 'node:events';
import { request } from 'node:http';
import { test } from 'node:test';
import { instruction, validInput, validReply } from './contract.mjs';
import { createRelay } from './relay.mjs';

const input = {
  note: '还没看第 12 页，回来先看插图。', minutes: 3,
  movement: 'stay', sound: 'silent'
};
const reply = {
  plans: ['quiet', 'view'], progress: '还没看第 12 页', nextAction: '先看插图',
  need: null, movement: null, wantsGuide: null, minutes: null, reasonQuote: null
};
const completion = (value, reason = 'stop') => Response.json({
  choices: [{ finish_reason: reason, message: { content: JSON.stringify(value) } }]
});

// Only a real loopback connection is exercised. Every upstream is injected.
async function setup(t, fetchImpl, { providerName, timeoutMs, onFailure } = {}) {
  assert.equal(typeof fetchImpl, 'function');
  const server = createRelay({ apiKey: 'fixture-only', fetchImpl, providerName, timeoutMs, onFailure });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise(resolve => server.close(resolve)));
  return 'http://127.0.0.1:' + server.address().port + '/v1/rest';
}

const post = (url, data = input, options = {}) => fetch(url, {
  method: 'POST', body: JSON.stringify(data),
  headers: { 'Content-Type': 'application/json; charset=utf-8' }, ...options
});

test('missing keys and unlisted provider names prevent relay creation', () => {
  const fetchImpl = async () => assert.fail('Invalid configuration must not call a provider');
  for (const apiKey of [undefined, '', '   ']) {
    assert.throws(() => createRelay({ apiKey, fetchImpl }), /TONGJI_API_KEY/);
    assert.throws(() => createRelay({ apiKey, fetchImpl, providerName: 'deepseek' }), /DEEPSEEK_API_KEY/);
  }
  for (const providerName of ['custom', 'https://example.invalid', '__proto__']) {
    assert.throws(() => createRelay({ apiKey: 'fixture-only', fetchImpl, providerName }));
  }
});

for (const [providerName, endpoint, model] of [
  [undefined, 'https://agi.tongji.edu.cn/v1/chat/completions', 'DeepSeek-V4.1-Flash'],
  ['deepseek', 'https://api.deepseek.com/chat/completions', 'deepseek-flash']
]) {
  test(model + ' uses only its own wire options with no history', async t => {
    const calls = [];
    const url = await setup(t, async (target, options) => {
      calls.push({ target, ...options });
      return completion(reply);
    }, { providerName });
    const updated = { ...input, scene: 'study', need: 'stiff', correction: '现在只剩 1 分钟' };
    for (const data of [input, updated]) {
      const response = await post(url, data);
      assert.equal(response.status, 200);
      assert.equal(response.headers.get('cache-control'), 'no-store');
      assert.deepEqual(await response.json(), reply);
      const call = calls.at(-1);
      assert.equal(String(call.target), endpoint);
      assert.equal(call.redirect, 'error');
      assert.equal(call.method, 'POST');
      const headers = new Headers(call.headers);
      assert.equal(headers.get('Authorization'), 'Bearer fixture-only');
      assert.equal(headers.get('Content-Type'), 'application/json');
      const body = JSON.parse(call.body);
      assert.equal(body.model, model);
      assert.equal(body.stream, false);
      assert.ok(!call.body.includes('fixture-only'));
      if (providerName === 'deepseek') {
        assert.deepEqual(body.thinking, { type: 'disabled' });
        assert.deepEqual(body.response_format, { type: 'json_object' });
        assert.ok(!Object.hasOwn(body, 'reasoning_effort'));
      } else {
        assert.equal(body.reasoning_effort, 'none');
        assert.ok(!Object.hasOwn(body, 'thinking'));
        assert.ok(!Object.hasOwn(body, 'response_format'));
      }
      assert.deepEqual(body.messages.map(m => m.role), ['system', 'user']);
      assert.equal(body.messages[0].content, instruction);
      assert.deepEqual(JSON.parse(body.messages[1].content), data);
    }
    assert.equal(calls.length, 2);
  });

  test(model + ' rejects access errors without retry, failover or disclosing input', async t => {
    const calls = [];
    const diagnostics = [];
    let status;
    const url = await setup(t, async target => {
      calls.push(String(target));
      return new Response('private-provider-body', { status });
    }, { providerName, onFailure: message => diagnostics.push(message) });
    for (status of [401, 403]) {
      const response = await post(url);
      assert.equal(response.status, 502);
      assert.deepEqual(await response.json(), { error: 'upstream_failed' });
      assert.deepEqual(calls.splice(0), [endpoint]);
      assert.equal(diagnostics.length, 1);
      const message = diagnostics.pop();
      assert.match(message, new RegExp(String(status)));
      assert.match(message, /\p{Script=Han}/u);
      assert.doesNotMatch(message, /fixture-only|private-provider-body|插图|第 12 页/);
    }
  });
}

test('a correction can supply the reason but cannot substitute a learning task', async t => {
  const correction = '只有一分钟，不能出去了';
  const update = { ...reply, plans: ['quiet'], movement: 'stay', minutes: 1, reasonQuote: '不能出去了' };
  const url = await setup(t, async () => completion(update));
  const data = { ...input, correction };
  assert.deepEqual(await (await post(url, data)).json(), update);
  update.nextAction = '不能出去了';
  assert.equal((await post(url, data)).status, 502);
});

test('prompt demonstrates the eight fields with evidence independent of selected options', () => {
  const example = JSON.parse(instruction.match(/^输入示例 (.+)$/mu)[1]);
  const output = JSON.parse(instruction.match(/^输出示例 (.+)$/mu)[1]);
  assert.equal(validInput(example), true);
  assert.equal(validReply(output, example), true);
  assert.equal(output.minutes, null);
  assert.ok(output.progress.includes('还没'));
  assert.match(instruction, /JSON/u);
  assert.match(instruction, /，,。；;！!/u);
  assert.match(instruction, /问号/u);
  assert.match(instruction, /换行/u);
});

test('prompt keeps known counts separate from planned checks and honors a feasible guide request', () => {
  const pairs = [...instruction.matchAll(/^输入示例 (.+)\n输出示例 (.+)$/gmu)];
  assert.ok(pairs.length >= 2);
  const example = JSON.parse(pairs[1][1]);
  const output = JSON.parse(pairs[1][2]);
  assert.equal(validInput(example), true);
  assert.equal(validReply(output, example), true);
  assert.equal(example.sound, 'unspecified');
  assert.ok([3, 5].includes(example.minutes));
  assert.equal(output.wantsGuide, true);
  assert.equal(output.plans[0], 'guide');
  assert.equal(output.minutes, null);
  assert.equal(output.movement, null);
  assert.match(output.reasonQuote, /想听.*引导/u);
  assert.match(output.progress, /有 \d+ 行/u);
  assert.match(output.nextAction, /核对.*几行/u);
  assert.equal(example.note, output.reasonQuote + '。' + output.progress + '，回来' + output.nextAction + '。');
  assert.match(instruction, /手选静音[^。]*优先/u);
  assert.match(instruction, /新时长[^。]*minutes[^。]*movement[^。]*stay/u);
  assert.match(instruction, /纯问句/u);
});

test('the relay checks exact source inclusion and leaves whole-clause roles to Swift', async t => {
  const data = { ...input, note: '清单有 13 个项目，回来检查哪些需要补图。' };
  const progress = '清单有 13 个项目';
  const nextAction = '检查哪些需要补图';
  const diagnostics = [];
  let candidate;
  let calls = 0;
  const url = await setup(t, async () => {
    calls++;
    return completion(candidate);
  }, { onFailure: message => diagnostics.push(message) });
  for (const card of [
    { progress, nextAction }, { progress: null, nextAction },
    { progress: '13 个项目', nextAction }, { progress: nextAction, nextAction: progress }
  ]) {
    candidate = { ...reply, ...card };
    const response = await post(url, data);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), candidate);
  }
  assert.deepEqual(diagnostics, []);
  candidate = { ...reply, progress: '清单有13个项目', nextAction };
  const response = await post(url, data);
  assert.equal(response.status, 502);
  assert.deepEqual(await response.json(), { error: 'upstream_failed' });
  assert.equal(calls, 5);
  assert.equal(diagnostics.length, 1);
  assert.match(diagnostics[0], /^\[relay\.progress_excerpt\]/u);
  assert.doesNotMatch(diagnostics[0], /清单|补图|fixture-only/u);
});

test('the relay preserves empty cards, echoed minutes and punctuation for Swift validation', async t => {
  const diagnostics = [];
  let candidate;
  let calls = 0;
  const url = await setup(t, async () => {
    calls++;
    return completion(candidate);
  }, { onFailure: message => diagnostics.push(message) });
  for (const [note, result] of [
    ['要不要歇一会儿？', { ...reply, progress: null, nextAction: null }],
    [input.note, { ...reply, minutes: input.minutes, progress: '还没看第 12 页，', nextAction: '先看插图。' }]
  ]) {
    candidate = result;
    const response = await post(url, { ...input, note });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), result);
  }
  assert.equal(calls, 2);
  assert.deepEqual(diagnostics, []);
});

test('rejects unexpected fields, unsupported conditions and malformed input before fetch', async t => {
  let calls = 0;
  const url = await setup(t, async () => { calls++; });
  for (const invalid of [
    { history: [] }, { expected: {} }, { note: ' \n' }, { note: '\ud800' }, { minutes: 2 },
    { providerName: 'deepseek' }, { baseURL: 'https://example.invalid' }, { apiKey: 'fixture-only' },
    { minutes: '3' }, { scene: null }, { need: '' }, { movement: 'leave' }, { sound: true },
    { correction: ' ' }, { correction: [] }
  ]) {
    assert.equal((await post(url, { ...input, ...invalid })).status, 400);
  }
  for (const body of ['{', 'null', '[]', Buffer.from([0xff])]) {
    assert.equal((await post(url, input, { body })).status, 400);
  }
  const big = '字'.repeat(3000);
  assert.equal((await post(url, { ...input, note: big })).status, 413);
  const stream = (async function* () { yield big; })();
  assert.equal((await post(url, input, { body: stream, duplex: 'half' })).status, 413);
  assert.equal(calls, 0);
});

test('rejects browser requests, alternate hosts and other routes without CORS', async t => {
  let calls = 0;
  const url = await setup(t, async () => { calls++; });
  for (const fields of [{ Origin: 'null' }, { 'Sec-Fetch-Site': 'cross-site' }]) {
    const response = await post(url, input, { headers: { 'Content-Type': 'application/json', ...fields } });
    assert.equal(response.status, 403);
    assert.equal(response.headers.has('access-control-allow-origin'), false);
  }
  const wrongHost = request(url, { method: 'POST', headers: { Host: 'example.invalid' } });
  wrongHost.end();
  const [response] = await once(wrongHost, 'response');
  response.resume();
  assert.equal(response.statusCode, 403);
  assert.equal((await post(url, input, { headers: { 'Content-Type': 'text/plain' } })).status, 415);
  assert.equal((await post(url + '?note=x')).status, 404);
  assert.equal((await fetch(url)).status, 405);
  assert.equal(calls, 0);
});

test('rejects non-extractive text, missing keys, invalid enums and provider metadata', async t => {
  let candidate;
  const url = await setup(t, async () => completion(candidate));
  for (const invalid of [
    { plans: [] }, { plans: ['timer'] }, { plans: ['quiet', 'quiet'] }, { plans: 'quiet' },
    { progress: '已看完第 12 页' }, { nextAction: '求解' }, { nextAction: ' ' },
    { need: 'foo' }, { movement: 'unspecified' }, { minutes: 1.5 }, { wantsGuide: 1 },
    { reasonQuote: '虚构原因' }, { reasonQuote: undefined }, { history: [] }
  ]) {
    candidate = { ...reply, ...invalid };
    const response = await post(url);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
  }
});

test('provider failures, truncated output and oversized responses never return raw data', async t => {
  const failures = [
    () => { throw new Error('private provider message fixture-only'); },
    () => new Response('private provider message', { status: 401 }),
    () => new Response('private provider message instead of JSON'),
    () => new Response('x'.repeat(70_000)),
    () => completion(reply, 'length'),
    () => Response.json({ choices: [{ finish_reason: 'stop', message: { content: '  ' } }] })
  ];
  const diagnostics = [];
  let fail;
  const url = await setup(t, async () => fail(), { onFailure: message => diagnostics.push(message) });
  for (fail of failures) {
    const response = await post(url);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
    assert.equal(diagnostics.length, 1);
    assert.doesNotMatch(diagnostics.pop(), /fixture-only|private provider message|插图|第 12 页/);
  }
});

test('validation reports a fixed terminal code, never raw content, and never re-sends', async t => {
  const diagnostics = [];
  const sensitive = 'private-model-output fixture-only ' + input.note;
  let calls = 0;
  let fixture;
  const url = await setup(t, async () => {
    calls++;
    return fixture;
  }, { onFailure: message => diagnostics.push(message) });
  const cases = [
    ['response_size', new Response(sensitive + 'x'.repeat(65_536))],
    ['envelope_json', new Response(sensitive)],
    ['envelope', Response.json({ choices: [], detail: sensitive })],
    ['truncated', completion(reply, 'length')],
    ['incomplete', completion(reply, sensitive)],
    ['content_json', Response.json({ choices: [{ finish_reason: 'stop', message: { content: sensitive } }] })],
    ['schema', completion({ ...reply, [sensitive]: null })],
    ['schema', completion({ ...reply, progress: undefined })],
    ['plans', completion({ ...reply, plans: [sensitive] })],
    ['conditions', completion({ ...reply, movement: sensitive })],
    ['progress_excerpt', completion({ ...reply, progress: sensitive })],
    ['next_action_excerpt', completion({ ...reply, nextAction: sensitive })],
    ['reason_excerpt', completion({ ...reply, reasonQuote: sensitive })]
  ];
  for (const [code, mock] of cases) {
    fixture = mock;
    const response = await post(url);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
    assert.equal(diagnostics.length, 1);
    const diagnostic = diagnostics.pop();
    assert.ok(diagnostic.startsWith('[relay.' + code + '] '), diagnostic);
    assert.doesNotMatch(diagnostic, /private-model-output|fixture-only|插图|第 12 页/);
  }
  assert.equal(calls, cases.length);
});

test('upstream deadline aborts the provider and returns a safe timeout', async t => {
  let signal;
  const diagnostics = [];
  const url = await setup(t, async (_, options) => {
    signal = options.signal;
    await once(signal, 'abort');
    signal.throwIfAborted();
  }, { timeoutMs: 30, onFailure: message => diagnostics.push(message) });
  const response = await post(url);
  assert.equal(response.status, 504);
  assert.equal(signal.aborted, true);
  assert.deepEqual(await response.json(), { error: 'timeout' });
  assert.equal(diagnostics.length, 1);
  assert.match(diagnostics[0], /^\[relay\.upstream_timeout\] .*超时/u);
});

test('closing the client cancels the provider before the deadline', { timeout: 2000 }, async t => {
  const started = Promise.withResolvers();
  const aborted = Promise.withResolvers();
  const url = await setup(t, async (_, { signal }) => {
    started.resolve();
    await once(signal, 'abort');
    aborted.resolve(signal.reason.name);
    signal.throwIfAborted();
  });
  const client = new AbortController();
  const result = post(url, input, { signal: client.signal }).catch(error => error.name);
  await started.promise;
  client.abort();
  assert.equal(await result, 'AbortError');
  assert.equal(await aborted.promise, 'AbortError');
});
