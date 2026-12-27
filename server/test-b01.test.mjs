import assert from 'node:assert/strict';
import { test } from 'node:test';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { measure } from './test-b01.mjs';

const scheduled = 'scheduled silent=true generic=true once=true remainingMs=';
const natural = [
  scheduled + '119550', 'background remainingMs=99800', 'active remainingMs=49900',
  'background remainingMs=42200', 'active remainingMs=-17100', 'removeRequested remainingMs=-17120'
];
const early = [
  scheduled + '59550', 'removeRequested remainingMs=51700',
  'background remainingMs=40100', 'active remainingMs=-17100'
];

// A 13.5 s setup delay and 450 ms of notification scheduling must not shift
// the 70 s foreground check or either Notification Center capture.
function simulator(events, options = {}) {
  const log = [], activations = [], shots = {};
  let time = 0;
  const device = {
    launch: async first => {
      if (!first) activations.push(time - 13050);
      return first || !options.restart ? '123' : '456';
    },
    trace: async () => {
      if (options.disabled) return '';
      if (time < 13500 || !events.length) return 'ready\n';
      return 'ready\n' + events.slice(0, time < 14000 ? 1 : undefined).join('\n') + '\n';
    },
    shot: async name => {
      shots[name] = time - 13050;
      time += options.latency ?? 130;
    },
    log: async line => { log.push(line); },
    now: () => time,
    wait: async delay => { time += delay; }
  };
  return { device, log, activations, shots };
}

test('B01 natural uses the app deadline and leaves delivery for manual review', async () => {
  const s = simulator(natural);
  await measure('natural', s.device);
  assert.deepEqual(s.activations, [70000, 137000]);
  assert.deepEqual(Object.values(s.shots), [4000, 18000, 72000, 110000, 122000, 130000, 140000]);
  assert.match(s.log.at(-1), /待人工核对.*休息时间到了/);
});

test('B01 early waits beyond the original minute and requires a prior cancellation request', async () => {
  const s = simulator(early);
  await measure('early', s.device);
  assert.deepEqual(s.activations, [77000]);
  assert.equal(s.shots['06-notifications'], 70000);
  assert.match(s.log.at(-1), /待人工核对.*应无新提醒/);
  await assert.rejects(measure('early', simulator(early.filter(e => !e.startsWith('remove'))).device), /撤销请求/);
});

test('B01 rejects stale or wrong sessions, missing mode and process relaunches', async () => {
  await assert.rejects(measure('natural', simulator(early).device), /时长不符/);
  await assert.rejects(measure('early', simulator([], { disabled: true }).device), /启动标记/);
  await assert.rejects(measure('natural', simulator([]).device), /调度超时/);
  await assert.rejects(measure('natural', simulator(natural, { restart: true }).device), /进程重启/);
  await assert.rejects(measure('natural', simulator([...natural, natural[0]]).device), /额外调度/);
});

test('B01 cannot accept missing, late, or foreground-only transitions', async () => {
  for (const timeline of [
    natural.slice(0, 3), natural.filter(e => !e.startsWith('background')),
    natural.map(e => e.replace('49900', '1000')), natural.map(e => e.replace('-17100', '1000')),
    natural.map(e => e.replace('-17120', '51200'))
  ]) {
    await assert.rejects(measure('natural', simulator(timeline).device), /后台|撤销请求/);
  }
  await assert.rejects(measure('natural', simulator(natural, { latency: 20000 }).device), /时间窗口/);
});

test('B01 accepts only anonymous expected fields and a one-shot silent generic notice', async () => {
  for (const field of ['silent', 'generic', 'once', 'private-content']) {
    const bad = simulator(natural.map(line => field === 'private-content'
      ? line + ' ' + field : line.replace(field + '=true', field + '=false')));
    await assert.rejects(measure('natural', bad.device), /通知内容/);
    assert.doesNotMatch(bad.log.join('\n'), /private-content/);
  }
});

test('B01 refuses a wildcard or booted selector before running simctl', () => {
  const cli = fileURLToPath(new URL('./test-b01.mjs', import.meta.url));
  for (const target of ['booted', 'all']) {
    const result = spawnSync(process.execPath, [cli, target, 'natural', '.'], { encoding: 'utf8' });
    assert.equal(result.status, 1);
    assert.match(result.stderr, /专用模拟器完整 UDID/);
  }
});
