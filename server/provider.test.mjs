import assert from 'node:assert/strict';
import { test } from 'node:test';
import { checkModel, providerFor } from './provider.mjs';

const key = 'fixture-only';
const providers = [
  ['tongji', 'https://agi.tongji.edu.cn/v1', 'DeepSeek-V4.1-Flash', 'TONGJI_API_KEY'],
  ['deepseek', 'https://api.deepseek.com', 'deepseek-flash', 'DEEPSEEK_API_KEY']
];

test('Tongji is the default and provider URLs and credentials are fixed', () => {
  assert.equal(providerFor().name, 'tongji');
  for (const [name, baseURL, model, keyVariable] of providers) {
    const provider = providerFor(name);
    assert.equal(provider.name, name);
    assert.equal(provider.baseURL, baseURL);
    assert.equal(provider.model, model);
    assert.equal(provider.keyVariable, keyVariable);
    assert.ok(Object.isFrozen(provider));
  }
  for (const name of ['', null, ['tongji'], 'constructor', '__proto__', 'https://example.invalid']) {
    assert.throws(() => providerFor(name));
  }
});

test('a forged provider, missing key or malformed credential never initiates a request', async () => {
  let calls = 0;
  const fetchImpl = async () => { calls++; };
  const forged = { ...providerFor(), baseURL: 'https://example.invalid' };
  await assert.rejects(checkModel(forged, key, fetchImpl));
  for (const value of [undefined, '', '   ', 'Bearer ' + key, key + '\nextra']) {
    await assert.rejects(checkModel(providerFor(), value, fetchImpl));
  }
  assert.equal(calls, 0);
});

for (const [name, baseURL, model] of providers) {
  test(name + ' checks the exact model ID via a single authenticated GET without a prompt', async () => {
    const calls = [];
    const result = await checkModel(providerFor(name), key, async (url, options) => {
      calls.push({ url, ...options });
      return Response.json({ data: [{ id: 'other-model' }, { id: model }] });
    });
    assert.equal(result, undefined);
    assert.equal(calls.length, 1);
    const [call] = calls;
    assert.equal(String(call.url), baseURL + '/models');
    assert.equal(call.method, 'GET');
    assert.equal(call.body, undefined);
    assert.equal(call.redirect, 'error');
    assert.equal(new Headers(call.headers).get('Authorization'), 'Bearer ' + key);
    assert.ok(call.signal instanceof AbortSignal);
  });
}

test('model identity requires an exact case-sensitive data[].id match', async () => {
  const provider = providerFor();
  for (const body of [
    null, { models: [{ id: provider.model }] }, { data: { id: provider.model } },
    { data: [{ name: provider.model }] }, { data: [{ id: provider.model.toLowerCase() }] },
    { data: [{ id: provider.model + '-extra' }] }, { data: [{ id: providerFor('deepseek').model }] }
  ]) {
    await assert.rejects(checkModel(provider, key, async () => Response.json(body)));
  }
});

test('HTTP diagnostics include the status but never the credential, status text or response body', async () => {
  for (const status of [401, 403, 429, 500]) {
    let calls = 0;
    const fetchImpl = async () => {
      calls++;
      return new Response('private-body ' + key, { status, statusText: 'private-status' });
    };
    await assert.rejects(checkModel(providerFor(), key, fetchImpl), error => {
      assert.match(error.message, new RegExp(String(status)));
      assert.doesNotMatch(String(error), /fixture-only|private-body|private-status/);
      return true;
    });
    assert.equal(calls, 1);
  }
});

test('network and decoding failures never surface sensitive text', async () => {
  const sensitive = 'private-response ' + key;
  for (const fetchImpl of [
    async () => { throw new Error(sensitive); },
    async () => new Response(sensitive),
    async () => Response.json({ data: [{ id: sensitive }] })
  ]) {
    await assert.rejects(checkModel(providerFor(), key, fetchImpl), error => {
      assert.doesNotMatch(String(error), /private-response|fixture-only/);
      assert.match(error.message, /\p{Script=Han}/u);
      return true;
    });
  }
});
