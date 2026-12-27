import assert from 'node:assert/strict';
import { once } from 'node:events';
import { Agent, createServer, request } from 'node:http';
import https from 'node:https';
import { test } from 'node:test';
import { instruction, instructionFor, isRelayRejection, replyIssue, validInput, validReply } from './contract.mjs';
import { checkModel, providerFor, requestUpstream } from './provider.mjs';
import { createRelay, intervalGroup } from './relay.mjs';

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
const step = (plan, minutes) => ({ plan, minutes });

// Only a real loopback connection is exercised. Every upstream is injected.
async function setup(t, fetchImpl, { providerName, timeoutMs, onFailure, onTiming } = {}) {
  assert.equal(typeof fetchImpl, 'function');
  const server = createRelay({ apiKey: 'fixture-only', fetchImpl, providerName, timeoutMs, onFailure, onTiming });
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
      assert.equal(body.max_tokens, 640);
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
  update.reasonQuote = input.note;
  assert.deepEqual(await (await post(url, data)).json(), { ...update, reasonQuote: null });
  update.nextAction = '不能出去了';
  assert.equal((await post(url, data)).status, 502);
});

test('all 30 integer durations reach the provider once and retain eight-field compatibility', async t => {
  const sent = [];
  const url = await setup(t, async (_, { body }) => {
    sent.push(JSON.parse(JSON.parse(body).messages[1].content));
    return completion(reply);
  });
  for (let minutes = 1; minutes <= 30; minutes++) {
    const request = { ...input, minutes };
    const response = await post(url, request);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), reply);
    assert.deepEqual(sent.at(-1), request);
  }
  assert.equal(sent.length, 30);
  for (const minutes of [-1, 0, 31, 3.1, Number.MAX_SAFE_INTEGER + 1, Infinity, NaN, '2', undefined]) {
    assert.equal(validInput({ ...input, minutes }), false);
  }
});

test('single steps obey the actual duration limits of each activity', () => {
  const supported = {
    quiet: Array.from({ length: 30 }, (_, i) => i + 1),
    ease: [1, 2, 3], view: [1, 2, 3, 4, 5], walk: [3, 4, 5], guide: [3, 5]
  };
  for (const [plan, allowed] of Object.entries(supported)) {
    for (let minutes = 1; minutes <= 30; minutes++) {
      const candidate = { ...reply, plans: [plan], schedule: [step(plan, minutes)] };
      assert.equal(validReply(candidate, { ...input, minutes }), allowed.includes(minutes), plan + minutes);
    }
  }
});

test('only approved ordered combinations fit the selected time, independent of other candidates', () => {
  const ease = minutes => step('ease', minutes);
  const view = minutes => step('view', minutes);
  const quiet = minutes => step('quiet', minutes);
  const walk = minutes => step('walk', minutes);
  const accepted = [
    [ease(1), view(1)], [ease(1), view(2)], [ease(2), view(1)],
    [ease(2), quiet(28)], [view(3), quiet(12)], [ease(2), view(3), quiet(5)],
    [walk(3), quiet(1)], [walk(5), quiet(25)]
  ];
  const rejected = [
    [ease(0), quiet(3)], [ease(1.5), view(1.5)], [walk(3), quiet(0)],
    [ease(2), view(2)], [ease(3), quiet(1)], [view(4), quiet(1)], [walk(2), quiet(1)],
    [walk(6), quiet(1)], [step('guide', 3), quiet(2)], [quiet(1), view(1)],
    [view(2), ease(1)], [ease(1), ease(1)], [ease(1), walk(3)], [walk(3), view(2)],
    [ease(1), quiet(1), view(1)], [view(1), ease(1), quiet(1)], [ease(1), view(1), quiet(1), quiet(1)]
  ];
  for (const schedule of [...accepted, ...rejected]) {
    const minutes = schedule.reduce((sum, segment) => sum + segment.minutes, 0);
    const candidate = { ...reply, plans: [schedule[0].plan], schedule };
    assert.equal(validReply(candidate, { ...input, minutes }), accepted.includes(schedule), JSON.stringify(schedule));
  }
  assert.equal(replyIssue({ ...reply, schedule: [view(3)] }, input), 'schedule');
  assert.equal(replyIssue({ ...reply, schedule: [quiet(2)] }, input), 'schedule');
});

test('only an explicit correction changes the scheduled total, never a conflicting original duration', async t => {
  const original = { ...input, minutes: 15, note: '只休息两分钟。' + input.note };
  const corrected = { ...original, correction: '只剩两分钟，不能离座了。' };
  const long = { ...reply, minutes: 2, schedule: [step('quiet', 15)] };
  const short = { ...reply, minutes: 2, movement: 'stay', schedule: [step('quiet', 2)] };
  let result;
  const url = await setup(t, async () => completion(result));
  for (const [request, output] of [[original, long], [corrected, short],
    [{ ...original, correction: '不能离座了。' }, { ...long, movement: 'stay', minutes: null }]]) {
    result = output;
    assert.deepEqual(await (await post(url, request)).json(), output);
  }
  assert.equal(replyIssue(short, original), 'schedule');
  assert.equal(replyIssue(long, corrected), 'schedule');
  for (const minutes of [0, 31]) {
    assert.equal(replyIssue({ ...short, minutes }, corrected), 'schedule');
  }
});

test('an invalid schedule cannot be dropped, repaired, retried or disclosed', async t => {
  const sensitive = 'provider-private ' + input.note;
  const valid = step('quiet', 3);
  const malformed = [
    null, false, {}, 'quiet', [], [null], ['quiet'], [{}], [{ plan: 'quiet' }], [{ minutes: 3 }],
    [step('timer', 3)], [step(sensitive, 3)], [{ ...valid, [sensitive]: true }],
    ...[0, -1, 1.5, true, '3', null, Number.MAX_SAFE_INTEGER + 1].map(n => [step('quiet', n)])
  ];
  const failures = [], timings = [];
  let candidate, calls = 0;
  const url = await setup(t, async () => {
    calls++;
    return completion(candidate);
  }, { onFailure: message => failures.push(message), onTiming: event => timings.push(event) });
  for (const schedule of malformed) {
    candidate = { ...reply, schedule, reasonQuote: sensitive };
    const response = await post(url);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
    const entry = timings.at(-1);
    assert.equal(entry.issue, 'schedule');
    assert.equal(entry.timeoutMs, 2800);
    assert.equal(entry.reasonDropped, false);
    assert.ok(isRelayRejection(entry.issue, entry.detail));
  }
  assert.equal(calls, malformed.length);
  assert.equal(failures.length, calls);
  assert.doesNotMatch(JSON.stringify([failures, timings]), /provider-private|fixture-only|插图/);
  candidate = { ...reply, schedule: [valid] };
  assert.equal(replyIssue({ ...candidate, extra: true }, input), 'schema');
  for (const key of Object.keys(reply)) {
    const missing = { ...candidate };
    delete missing[key];
    assert.equal(replyIssue(missing, input), 'schema', key);
  }
  candidate.reasonQuote = sensitive;
  assert.deepEqual(await (await post(url)).json(), { ...candidate, reasonQuote: null });
  assert.equal(timings.at(-1).reasonDropped, true);
});

test('an unsupported E citation is removed without repairing any other field', async t => {
  const data = { ...input, movement: 'unspecified', sound: 'unspecified', scene: 'library',
    note: '脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。' };
  const result = { ...reply, need: 'tired', movement: 'stay',
    progress: '接口有 10 条', nextAction: '看看筛完剩几条', reasonQuote: '虚构理由，允许离座' };
  const events = [];
  let candidate = result;
  let calls = 0;
  const url = await setup(t, async () => {
    calls++;
    return completion(candidate);
  }, { onTiming: entry => events.push(entry) });
  assert.equal(replyIssue(result, data), 'reason_excerpt');
  const response = await post(url, data);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ...result, reasonQuote: null });
  assert.equal(events[0].reasonDropped, true);
  assert.equal(events[0].outcome, 'ok');
  for (const invalid of [
    { plans: ['timer'] }, { movement: 'leave' }, { wantsGuide: 'yes' }, { minutes: 1.5 },
    { progress: '接口有 12 条' }, { nextAction: '检查数据' }, { extra: true }
  ]) {
    candidate = { ...result, ...invalid };
    assert.equal((await post(url, data)).status, 502);
    assert.equal(events.at(-1).outcome, 'failed');
    assert.equal(events.at(-1).reasonDropped, false);
  }
  assert.equal(calls, 8);
  assert.equal(events.length, calls);
  assert.doesNotMatch(JSON.stringify(events), /虚构|离座|接口|fixture-only|tired|library/);
});

test('prompt separates extracted conditions from the scheduled minutes', () => {
  const example = JSON.parse(instruction.match(/^输入示例 (.+)$/mu)[1]);
  const output = JSON.parse(instruction.match(/^输出示例 (.+)$/mu)[1]);
  assert.equal(validInput(example), true);
  assert.equal(validReply(output, example), true);
  assert.equal(output.minutes, null);
  assert.deepEqual(output.schedule, [{ plan: 'quiet', minutes: example.minutes }]);
  assert.match(instruction, /仅 correction 明改时用新值/u);
  assert.ok(output.progress.includes('还没'));
  assert.match(output.nextAction, /^稍后/u);
  assert.match(instruction, /保留“稍后”[^。]*“我打算”/u);
  assert.match(instruction, /JSON/u);
  assert.match(instruction, /，,。；;！!/u);
  assert.match(instruction, /问号/u);
  assert.match(instruction, /换行/u);
});

test('only the affirmative guide example recommends sound, independently of known counts', () => {
  const prompt = instructionFor({ note: '我想听一段引导。' });
  assert.notEqual(instructionFor({ note: '数据有 8 条，回来核对剩几条。' }), prompt);
  assert.notEqual(instructionFor({ note: '不想听一段引导。' }), prompt);
  const example = JSON.parse(prompt.match(/^输入示例 (.+)$/mu)[1]);
  const output = JSON.parse(prompt.match(/^输出示例 (.+)$/mu)[1]);
  assert.equal(validInput(example), true);
  assert.equal(validReply(output, example), true);
  assert.equal(example.sound, 'unspecified');
  assert.ok([3, 5].includes(example.minutes));
  assert.equal(output.wantsGuide, true);
  assert.equal(output.plans[0], 'guide');
  assert.equal(output.minutes, null);
  assert.equal(output.movement, null);
  assert.match(output.reasonQuote, /想听.*引导/u);
  assert.equal(output.nextAction, null);
  assert.equal(example.note, output.reasonQuote + '。' + output.progress + '。');
  assert.match(instruction, /手选静音[^。]*优先/u);
  assert.match(instruction, /新时长[^。]*minutes[^。]*movement[^。]*stay/u);
  assert.match(instruction, /纯问句/u);
});

test('counts, restrictions and negated progress are independent of the chosen break and local history', async t => {
  const facts = '接口有 10 条';
  const task = '看看筛完剩几条';
  const note = '脑子有点累，想出去走走，可电脑没人看。' + facts + '，回来' + task + '。';
  const request = { note, scene: 'library', minutes: 3, movement: 'unspecified', sound: 'unspecified' };
  const candidate = { ...reply, plans: ['quiet'], progress: facts, nextAction: task,
    need: 'tired', movement: 'stay', reasonQuote: '可电脑没人看' };
  const calls = [];
  const url = await setup(t, async (_, { body }) => {
    calls.push(JSON.parse(body).messages);
    return completion(candidate);
  });
  for (const data of [request, request, { ...request, need: 'tired' }]) {
    assert.deepEqual(await (await post(url, data)).json(), candidate);
    assert.deepEqual(JSON.parse(calls.at(-1)[1].content), data);
  }
  assert.equal(calls.length, 3);
  assert.deepEqual(calls[0], calls[1]);
  assert.deepEqual(calls[0][0], calls[2][0]);
  const prompt = calls[0][0].content;
  assert.doesNotMatch(prompt, /电脑|接口|筛完|history|10 条/);
  assert.match(prompt, /非空字符串数组.*"quiet","view","walk","ease","guide"/);
  assert.match(prompt, /转折否定优先/);
  const example = note => JSON.parse(instructionFor({ note }).match(/^输出示例 (.+)$/mu)[1]);
  const count = example(note);
  assert.deepEqual(count.plans, ['quiet']);
  assert.equal(count.movement, 'stay');
  assert.equal(count.need, 'tired');
  assert.equal(count.wantsGuide, null);
  assert.equal(count.minutes, null);
  assert.match(count.progress, /有 \d+ 题/);
  assert.match(count.nextAction, /核对剩几题/);
  const other = example('物品无人照看。数据有 23 条，回来查剩几条。');
  assert.deepEqual(other, count);
  const v2 = example('表里有 7 行，稍后核对剩 3 行的数据。');
  assert.equal(v2.movement, null);
  assert.equal(v2.wantsGuide, null);
  assert.match(v2.nextAction, /^稍后.*剩 \d+ 章/);
  const b = example('想去走走，可电脑没人看。还没看接口，回来先检查请求。');
  assert.match(b.progress, /^还没/);
  assert.equal(b.movement, 'stay');
  assert.deepEqual(b.plans, ['quiet']);
});

test('a seat restriction still permits the shoulder and eye example, an activity veto does not', () => {
  const example = note => JSON.parse(instructionFor({ note }).match(/^输出示例 (.+)$/mu)[1]);
  const note = '坐久了，眼睛有点酸，不能离座。';
  assert.deepEqual(example(note).schedule.map(step => step.plan), ['ease', 'view', 'quiet']);
  for (const veto of ['不能活动', '不愿舒展', '不想动', '看不到远处', '只想安静']) {
    assert.deepEqual(example(note + veto).plans, ['quiet']);
  }
  assert.deepEqual(example('回来查一下久坐和眼睛酸的关系。').plans, ['quiet']);
});

test('explicit quiet corrections override the prior example without inferring a sound veto from inactivity', () => {
  const original = { note: '眼睛酸，肩膀有点僵。想走走，可电脑没人看。已写完提纲，回来复核小节。',
    minutes: 5, need: 'stiff', movement: 'unspecified', sound: 'unspecified' };
  for (const [correction, movement] of [
    ['我不想动了，只想安静坐着', 'stay'], ['不想活动。现在只想安静。', 'stay'],
    ['我只想安静一会儿。', null], ['改成静休吧。', null]
  ]) {
    const data = { ...original, correction };
    const prompt = instructionFor(data);
    const [, source, response] = prompt.match(/^输入示例 (.+)\n输出示例 (.+)$/mu);
    const example = JSON.parse(source), output = JSON.parse(response);
    assert.ok(validInput(example) && validReply(output, example));
    assert.ok(example.correction.includes(output.reasonQuote));
    assert.ok(example.note.endsWith(output.progress + '，回来' + output.nextAction + '。'));
    assert.deepEqual(output.plans, ['quiet']);
    assert.deepEqual(output.schedule, [step('quiet', example.minutes)]);
    assert.equal(output.minutes, null);
    assert.equal(output.need, 'quiet');
    assert.equal(output.movement, movement);
    assert.equal(output.wantsGuide, false);
    assert.ok(!prompt.includes(original.note) && !prompt.includes(correction));
    for (const variant of ['R6', 'R7', 'EXAMPLE', 'RULES']) {
      assert.equal(instructionFor(data, variant), instructionFor(original, variant));
    }
  }
  for (const correction of ['我不想动了', '我不想安静坐着', '回来核对只想安静的例句']) {
    const prompt = instructionFor({ ...original, correction });
    const output = JSON.parse(prompt.match(/^输出示例 (.+)$/mu)[1]);
    assert.equal(output.wantsGuide, null);
  }
});

test('seated combinations keep the movement restriction out of candidates and reject unknown names unchanged', async t => {
  const data = { note: '眼睛酸，肩膀有点僵。想走走，可电脑没人看。刚写好报告，回来检查图表。',
    minutes: 15, scene: 'study', movement: 'unspecified', sound: 'unspecified' };
  const prompt = instructionFor(data);
  assert.match(prompt, /stay 只能填 movement/u);
  const example = JSON.parse(prompt.match(/^输出示例 (.+)$/mu)[1]);
  assert.equal(example.movement, 'stay');
  assert.deepEqual(example.plans, ['ease', 'quiet']);
  assert.deepEqual(example.schedule, [step('ease', 2), step('view', 3), step('quiet', 5)]);
  assert.equal(instructionFor({ ...data, minutes: 8 }), prompt);
  const short = instructionFor({ ...data, minutes: 5 });
  assert.equal(instructionFor({ ...data, minutes: 7 }), short);
  const [, source, response] = short.match(/^输入示例 (.+)\n输出示例 (.+)$/mu);
  assert.ok(validReply(JSON.parse(response), JSON.parse(source)));
  assert.deepEqual(JSON.parse(response).schedule, [step('ease', 1), step('view', 2), step('quiet', 3)]);
  const candidate = { ...example, progress: '刚写好报告', nextAction: '检查图表', reasonQuote: null,
    schedule: [step('ease', 2), step('view', 3), step('quiet', 10)] };
  const events = [];
  let calls = 0, result = candidate;
  const url = await setup(t, async () => {
    calls++;
    return completion(result);
  }, { onTiming: event => events.push(event) });
  assert.deepEqual(await (await post(url, data)).json(), candidate);
  for (const invalid of ['stay', 'stiff', 'ease+view+quiet', 'provider-private']) {
    result = { ...candidate, plans: ['ease', invalid] };
    const response = await post(url, data);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
    assert.equal(events.at(-1).issue, 'plans');
    assert.equal(events.at(-1).detail, 'unknown');
  }
  assert.equal(calls, 5);
  assert.equal(events.length, calls);
  assert.doesNotMatch(JSON.stringify(events), /肩膀|图表|stay|stiff|ease|provider-private/);
});

test('production examples respect long eye breaks and preserve prior stiffness on a seat-only correction', () => {
  const example = input => {
    const [, original, result] = instructionFor(input).match(/^输入示例 (.+)\n输出示例 (.+)$/mu);
    const output = JSON.parse(result);
    assert.ok(validReply(output, JSON.parse(original)));
    return output;
  };
  const eyes = { note: '眼睛有点累，不想动，别出声。回来继续看第 17 页。', minutes: 30 };
  assert.deepEqual(example(eyes).schedule.map(s => s.plan), ['view', 'quiet']);
  const seated = { note: '坐久了，能出去走走。回来接着看第 3 页。', need: 'stiff', correction: '不能离座了' };
  for (const minutes of [3, 4, 5]) {
    assert.deepEqual(example({ note: seated.note, minutes }).schedule, [{ plan: 'walk', minutes }]);
  }
  assert.equal(example(seated).plans[0], 'ease');
  assert.equal(example({ ...seated, correction: '不能离座，也不想活动' }).plans[0], 'quiet');
  assert.equal(example({ ...seated, need: 'tired' }).plans[0], 'quiet');
});

test('each production prompt has one fixed nine-field example and never interpolates the user note', () => {
  const prompts = new Set();
  for (const data of [
    { note: 'private-note' }, { note: '有 10 条，private-note' },
    { note: '不能出去，有 10 条，private-note' }, { note: '不能走，private-note' },
    { note: '想听引导。private-note' }, { note: '刚看到了第 12 页，回来读第 23 页。private-note' },
    { note: '我打算查看共 6 页的附录。private-note' },
    { note: '回来读第 23 页。private-note' },
    { note: '休息完再看图 5，private-note', correction: 'private-update' },
    { note: '眼睛酸，肩膀也有点僵。可电脑没人看。private-note' }
  ]) {
    const prompt = instructionFor(data);
    prompts.add(prompt);
    assert.doesNotMatch(prompt, /private-|第 23 页|图 5/);
    const pairs = [...prompt.matchAll(/^输入示例 (.+)\n输出示例 (.+)$/gmu)];
    assert.equal(pairs.length, 1);
    const example = JSON.parse(pairs[0][1]);
    const output = JSON.parse(pairs[0][2]);
    assert.ok(validInput(example) && validReply(output, example));
    assert.equal(Object.keys(output).length, 9);
    assert.equal(output.schedule[0].plan, output.plans[0]);
    if (data.note.includes('肩膀')) {
      assert.deepEqual(output.plans, ['ease', 'quiet']);
      assert.deepEqual(output.schedule.map(step => step.plan), ['ease', 'view', 'quiet']);
      assert.equal(example.minutes, 10);
      assert.equal(output.minutes, null);
    }
    if (data.note.includes('打算')) {
      assert.equal(output.progress, null);
      assert.match(output.nextAction, /^我打算.+页.+/);
      assert.equal(example.note, output.nextAction + '。');
    }
    if (data.note.includes('刚看到')) {
      assert.match(output.progress, /^刚看到.+第 17 页$/);
      assert.match(output.nextAction, /^接着读第 18 页/);
    }
  }
  assert.equal(prompts.size, 10);
  for (const note of ['坐久了，回来核对眼睛酸的原因。', '眼睛酸，肩膀并没有发僵。']) {
    const output = JSON.parse(instructionFor({ note }).match(/^输出示例 (.+)$/mu)[1]);
    assert.deepEqual(output.plans, ['quiet']);
  }
});

test('future reading locations remain one action before and after a correction', async t => {
  const action = '接着看教材第 42 页图 3 下面那段';
  const note = '坐久了有点僵，能出去走两步。回来' + action + '。';
  const original = { note, minutes: 5, scene: 'classroom', movement: 'unspecified', sound: 'unspecified' };
  const revision = { ...original, need: 'stiff', movement: 'walk', correction: '只剩一分钟，也不能出去了。' };
  const correct = { ...reply, plans: ['walk'], movement: 'walk', need: 'stiff', progress: null, nextAction: action };
  const revised = { ...correct, plans: ['ease'], movement: 'stay', minutes: 1, need: null };
  let candidate;
  let upstream;
  const url = await setup(t, async (_, options) => {
    upstream = JSON.parse(options.body).messages;
    return completion(candidate);
  });
  for (const [request, result] of [[original, correct], [revision, revised]]) {
    candidate = result;
    assert.deepEqual(await (await post(url, request)).json(), result);
    assert.deepEqual(JSON.parse(upstream[1].content), request);
    const prompt = upstream[0].content;
    assert.match(prompt, /卡片始终只摘 note，改口也不变/);
    assert.ok(!prompt.includes(action));
    const example = JSON.parse(prompt.match(/^输出示例 (.+)$/mu)[1]);
    assert.equal(example.progress, null);
    assert.equal(example.nextAction, '接着读讲义第 18 页表 2 下的注释');
    assert.equal(example.movement, result.movement);
    assert.equal(example.minutes, request.correction ? 3 : null);
    // Never turn a partial/wrong-role model answer into a successful card.
    // Exact substrings still have to pass verifiedCard in Swift.
    for (const progress of ['第 42 页图 3', action]) {
      candidate = { ...result, progress };
      assert.deepEqual(await (await post(url, request)).json(), candidate);
    }
    candidate = { ...result, nextAction: action.replace('42', '43') };
    assert.equal((await post(url, request)).status, 502);
  }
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
    { history: [] }, { expected: {} }, { note: ' \n' }, { note: '\ud800' }, { schedule: [] },
    { minutes: 0 }, { minutes: 31 }, { minutes: 1.5 }, { minutes: null }, { minutes: true },
    { variant: 'R6' }, { variant: 'R7' }, { probe: {} }, { timeoutMs: 8000 },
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
    { reasonQuote: ' ' }, { reasonQuote: [] }, { reasonQuote: '字'.repeat(81) },
    { reasonQuote: '\ud800' }, { reasonQuote: undefined }, { history: [] }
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
    ['reason_format', completion({ ...reply, reasonQuote: [sensitive] })]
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

test('plans and conditions keep their top-level codes and emit one anonymous cause per failed attempt', async t => {
  const privateText = 'provider-secret ' + input.note;
  const cases = [
    ['plans', 'not_array', { plans: privateText }],
    ['plans', 'empty', { plans: [] }],
    ['plans', 'too_many', { plans: ['quiet', 'view', 'ease', 'guide', 'walk', 'quiet'] }],
    ['plans', 'duplicate', { plans: ['quiet', 'view', 'quiet'] }],
    ['plans', 'item_type', { plans: [{ [privateText]: true }] }],
    ['plans', 'unknown', { plans: ['quiet', privateText] }],
    ['conditions', 'need_type', { need: [privateText] }],
    ['conditions', 'need_enum', { need: privateText }],
    ['conditions', 'movement_type', { movement: { [privateText]: true } }],
    ['conditions', 'movement_enum', { movement: 'canLeave' }],
    ['conditions', 'wants_guide_type', { wantsGuide: 'false' }],
    ['conditions', 'minutes_type', { minutes: '3' }],
    ['conditions', 'minutes_integer', { minutes: 1.5 }],
    ['conditions', 'minutes_integer', { minutes: Number.MAX_SAFE_INTEGER + 1 }],
    ['plans', 'empty', { plans: [], movement: privateText, reasonQuote: privateText }]
  ];
  const failures = [], timings = [];
  let candidate, calls = 0;
  const url = await setup(t, async () => {
    calls++;
    return completion(candidate);
  }, { onFailure: message => failures.push(message), onTiming: entry => timings.push(entry) });
  for (const [issue, detail, fields] of cases) {
    candidate = { ...reply, ...fields };
    assert.equal(replyIssue(candidate, input), issue);
    assert.equal(validReply(candidate, input), false);
    const response = await post(url);
    assert.equal(response.status, 502);
    assert.deepEqual(await response.json(), { error: 'upstream_failed' });
    assert.equal(failures.length, calls);
    assert.ok(failures.at(-1).startsWith('[relay.' + issue + '] detail=' + detail + ' '));
    const event = timings.at(-1);
    assert.deepEqual([event.outcome, event.last, event.issue, event.detail], ['failed', 'checked', issue, detail]);
    assert.ok(isRelayRejection(event.issue, event.detail));
    assert.equal(event.reasonDropped, false);
  }
  // The wire contract accepts all five distinct plans and any safe integer.
  // Feasibility and whether a correction needs a new duration belong to Swift.
  for (candidate of [reply, { ...reply, plans: ['quiet', 'view', 'ease', 'guide', 'walk'],
    need: 'tired', movement: 'stay', wantsGuide: false, minutes: 2 }]) {
    assert.deepEqual(await (await post(url)).json(), candidate);
    assert.equal(timings.at(-1).outcome, 'ok');
    assert.equal(timings.at(-1).issue, undefined);
    assert.equal(timings.at(-1).detail, undefined);
  }
  assert.equal(failures.length, cases.length);
  assert.equal(calls, cases.length + 2);
  assert.equal(timings.length, calls);
  assert.doesNotMatch(JSON.stringify([failures, timings]), /provider-secret|fixture-only|第 12 页|插图|canLeave/);
});

test('upstream deadline aborts the provider and returns a safe timeout', async t => {
  let signal;
  const diagnostics = [];
  const timings = [];
  const url = await setup(t, async (_, options) => {
    signal = options.signal;
    await once(signal, 'abort');
    signal.throwIfAborted();
  }, { timeoutMs: 30, onFailure: message => diagnostics.push(message), onTiming: entry => timings.push(entry) });
  const response = await post(url);
  assert.equal(response.status, 504);
  assert.equal(signal.aborted, true);
  assert.deepEqual(await response.json(), { error: 'timeout' });
  assert.equal(diagnostics.length, 1);
  assert.match(diagnostics[0], /^\[relay\.upstream_timeout\] .*超时/u);
  assert.equal(timings.length, 1);
  assert.deepEqual(timings[0], {
    outcome: 'timeout', timeoutMs: 30, connection: 'unknown', gap: 'first', last: 'start',
    sentMs: null, headersMs: null, bodyMs: null, checkedMs: null,
    totalMs: timings[0].totalMs, reasonDropped: false
  });
});

test('closing the client cancels the provider before the deadline', { timeout: 2000 }, async t => {
  const started = Promise.withResolvers();
  const aborted = Promise.withResolvers();
  const timings = [];
  const url = await setup(t, async (_, { signal }) => {
    started.resolve();
    await once(signal, 'abort');
    aborted.resolve(signal.reason.name);
    signal.throwIfAborted();
  }, { onTiming: timing => timings.push(timing) });
  const client = new AbortController();
  const result = post(url, input, { signal: client.signal }).catch(error => error.name);
  await started.promise;
  client.abort();
  assert.equal(await result, 'AbortError');
  assert.equal(await aborted.promise, 'AbortError');
  assert.deepEqual(timings.map(t => t.outcome), ['cancelled']);
});

test('a transport ignoring abort cannot delay 504 or overwrite its single timing', { timeout: 2000 }, async t => {
  const timings = [];
  const late = Promise.withResolvers();
  const url = await setup(t, (_, options, sent) => {
    sent(true);
    return late.promise;
  }, { timeoutMs: 40, onTiming: timing => timings.push(timing) });
  assert.equal((await post(url)).status, 504);
  late.resolve(completion(reply));
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(timings.length, 1);
  const [entry] = timings;
  assert.equal(entry.outcome, 'timeout');
  assert.equal(entry.last, 'sent');
  assert.equal(entry.connection, 'reused');
  assert.equal(entry.headersMs, null);
});

test('timing separates completed reads from decoding and validation failures', async t => {
  const events = [];
  let response;
  const url = await setup(t, async () => response, { onTiming: entry => events.push(entry) });
  assert.equal((await post(url, { ...input, timeoutMs: 8000 })).status, 400);
  assert.equal(events.length, 0);
  for (response of [new Response('private-body'), completion({ ...reply, plans: [] }), completion(reply)]) {
    await post(url);
  }
  assert.deepEqual(events.map(e => [e.outcome, e.last]), [
    ['failed', 'body'], ['failed', 'checked'], ['ok', 'checked']
  ]);
  for (const entry of events) {
    assert.equal(entry.timeoutMs, 2800);
    assert.ok(entry.bodyMs !== null && entry.bodyMs >= entry.headersMs);
    assert.equal(entry.sentMs, null);
    assert.equal(entry.reasonDropped, false);
  }
  assert.doesNotMatch(JSON.stringify(events), /private|fixture|插图|Bearer|reply|Authorization/);
});

test('idle interval buckets are separate from actual connection reuse and request deadlines', () => {
  assert.equal(intervalGroup(100), 'first');
  assert.equal(intervalGroup(25_100, 100), 'short');
  assert.equal(intervalGroup(25_101, 100), 'medium');
  assert.equal(intervalGroup(60_100, 100), 'medium');
  assert.equal(intervalGroup(60_101, 100), 'long');
});

test('one connection serves the model check and serial POSTs without retry or redirect', async t => {
  const timings = [];
  const requests = [];
  let mode = 'ok';
  const upstream = createServer(async (req, res) => {
    let body = '';
    for await (const part of req) body += part;
    requests.push({ path: req.url, port: req.socket.remotePort, method: req.method, body });
    if (req.method === 'GET') return res.end(JSON.stringify({ data: [{ id: providerFor().model }] }));
    if (mode === 'redirect') return res.writeHead(307, { Location: '/not-allowed' }).end();
    if (mode === 'disconnect') return res.destroy();
    if (mode === 'headers') return res.write('{"choices":');
    if (mode === 'sent') return;
    res.end(await completion(reply).text());
  });
  upstream.listen(0, '127.0.0.1');
  await once(upstream, 'listening');
  const agent = new Agent({ keepAlive: true });
  t.after(() => {
    agent.destroy();
    upstream.closeAllConnections();
    upstream.close();
  });
  // Exercise the production transport with just TLS and the remote address
  // replaced. The simulated gateway receives only requests on loopback.
  const transport = t.mock.method(https, 'request', (target, options, callback) =>
    request({ ...options, agent, hostname: '127.0.0.1', port: upstream.address().port,
      path: new URL(target).pathname }, callback));
  await checkModel(providerFor(), 'fixture-only');
  const url = await setup(t, requestUpstream, {
    timeoutMs: 180, onTiming: timing => timings.push(timing)
  });
  for (mode of ['ok', 'ok', 'disconnect', 'ok', 'redirect', 'sent', 'headers', 'ok']) {
    const response = await post(url);
    const timeout = mode === 'sent' || mode === 'headers';
    assert.equal(response.status, timeout ? 504 : (mode === 'ok' ? 200 : 502));
    if (timeout) assert.equal(timings.at(-1).last, mode);
  }
  assert.equal(transport.mock.callCount(), 9);
  const pool = transport.mock.calls[0].arguments[1].agent;
  assert.ok(pool instanceof https.Agent && pool.options.keepAlive);
  assert.equal(pool.options.timeout, 60_000);
  assert.ok(transport.mock.calls.every(c => c.arguments[1].agent === pool));
  assert.equal(requests.length, 9);
  assert.equal(requests[0].path, '/v1/models');
  assert.equal(requests[0].body, '');
  assert.equal(requests[0].port, requests[2].port);
  for (const req of requests.slice(1)) {
    assert.equal(req.path, '/v1/chat/completions');
    assert.equal(req.method, 'POST');
    assert.equal(JSON.parse(req.body).messages[1].content, JSON.stringify(input));
  }
  assert.equal(timings.length, 8);
  assert.equal(timings[0].gap, 'first');
  assert.ok(timings.slice(1).every(t => t.gap === 'short'));
  assert.deepEqual(timings.slice(0, 4).map(t => t.connection), ['reused', 'reused', 'reused', 'new']);
  for (const e of timings.filter(t => t.outcome === 'ok')) {
    const times = [e.sentMs, e.headersMs, e.bodyMs, e.checkedMs, e.totalMs];
    assert.ok(times.every(Number.isSafeInteger));
    assert.deepEqual(times, [...times].sort((a, b) => a - b));
  }
});
