import assert from 'node:assert/strict';
import { once } from 'node:events';
import { request } from 'node:http';
import { test } from 'node:test';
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
async function setup(t, fetchImpl, timeoutMs) {
  assert.equal(typeof fetchImpl, 'function');
  const server = createRelay({ apiKey: 'fixture-only', fetchImpl, timeoutMs });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise(resolve => server.close(resolve)));
  return 'http://127.0.0.1:' + server.address().port + '/v1/rest';
}

const post = (url, data = input, options = {}) => fetch(url, {
  method: 'POST', body: JSON.stringify(data),
  headers: { 'Content-Type': 'application/json; charset=utf-8' }, ...options
});

test('missing key prevents relay creation', () => {
  for (const apiKey of [undefined, '', '   ']) {
    assert.throws(() => createRelay({ apiKey }), /DEEPSEEK_API_KEY/);
  }
});

test('fixed non-streaming JSON model contract and no history across requests', async t => {
  const calls = [];
  const url = await setup(t, async (endpoint, options) => {
    calls.push({ endpoint, ...options });
    return completion(reply);
  });
  const updated = { ...input, scene: 'study', need: 'stiff', correction: '现在只剩 1 分钟' };
  for (const data of [input, updated]) {
    const response = await post(url, data);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await response.json(), reply);
    const call = calls.at(-1);
    assert.equal(call.endpoint, 'https://api.deepseek.com/chat/completions');
    assert.equal(call.redirect, 'error');
    assert.equal(call.method, 'POST');
    assert.equal(call.headers.Authorization, 'Bearer fixture-only');
    const body = JSON.parse(call.body);
    assert.equal(body.model, 'deepseek-flash');
    assert.deepEqual(body.thinking, { type: 'disabled' });
    assert.deepEqual(body.response_format, { type: 'json_object' });
    assert.equal(body.stream, false);
    assert.deepEqual(body.messages.map(m => m.role), ['system', 'user']);
    assert.match(body.messages[0].content, /JSON/);
    assert.deepEqual(JSON.parse(body.messages[1].content), data);
  }
});

test('a correction can supply the reason but cannot substitute a learning task', async t => {
  const correction = '只有一分钟，不能出去了';
  const update = { ...reply, plans: ['quiet'], movement: 'stay', minutes: 1, reasonQuote: '不能出去了' };
  const url = await setup(t, async () => completion(update));
  const data = { ...input, correction };
  assert.deepEqual(await (await post(url, data)).json(), update);
  update.nextAction = '不能出去了';
  assert.equal((await post(url, data)).status, 502);
});

test('rejects unexpected fields, unsupported conditions and malformed input before fetch', async t => {
  let calls = 0;
  const url = await setup(t, async () => { calls++; });
  for (const invalid of [
    { history: [] }, { expected: {} }, { note: ' \n' }, { note: '\ud800' }, { minutes: 2 },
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
    () => { throw new Error('private provider message'); },
    () => new Response('private provider message', { status: 401 }),
    () => new Response('not json'),
    () => new Response('x'.repeat(70_000)),
    () => completion(reply, 'length'),
    () => Response.json({ choices: [{ finish_reason: 'stop', message: { content: '  ' } }] })
  ];
  const url = await setup(t, async () => failures.shift()());
  while (failures.length) {
    const response = await post(url);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
  }
});

test('upstream deadline aborts the provider and returns a safe timeout', async t => {
  let signal;
  const url = await setup(t, async (_, options) => {
    signal = options.signal;
    await once(signal, 'abort');
    signal.throwIfAborted();
  }, 30);
  const response = await post(url);
  assert.equal(response.status, 504);
  assert.equal(signal.aborted, true);
  assert.deepEqual(await response.json(), { error: 'timeout' });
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
