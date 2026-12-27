import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const cli = fileURLToPath(new URL('./summarize.mjs', import.meta.url));
const run = (input, ...args) => spawnSync(process.execPath, [cli, ...args], { input, encoding: 'utf8' });
const line = changes => '[relay.timing] ' + JSON.stringify({
  outcome: 'ok', timeoutMs: 2800, connection: 'new', last: 'checked', reasonDropped: false,
  sentMs: 20, headersMs: 520, bodyMs: 523, checkedMs: 525, totalMs: 526, ...changes
});
const timeout = {
  outcome: 'timeout', last: 'sent', sentMs: 10, headersMs: null, bodyMs: null, checkedMs: null, totalMs: 2800
};

function summary(...lines) {
  const { status, stderr, stdout } = run(lines.join('\r\n'));
  assert.equal(status, 0, stderr);
  assert.equal(stderr, '');
  return stdout;
}

test('serial outcomes, streaks and stage deltas include only observed endpoints', () => {
  const output = summary(
    line({ reasonDropped: true, note: 'private-content' }),
    line(timeout), '[relay.upstream_timeout] private-content',
    line({ ...timeout, last: 'headers', headersMs: 210, connection: 'reused' }),
    line({ ...timeout, last: 'start', sentMs: null, connection: 'unknown', outcome: 'cancelled' }),
    line(timeout), line({ ...timeout, outcome: 'failed' })
  );
  assert.match(output, /ok 1\/6 .*timeout 3\/6 \(50.0%\).*failed 1\/6 .*cancelled 1\/6/);
  assert.match(output, /new 4\/6 .*reused 1\/6 .*unknown 1\/6/);
  assert.match(output, /各类连接超时率 new 2\/4 .*reused 1\/1 .*unknown 0\/1/);
  assert.match(output, /最长连续超时 2 次/);
  assert.match(output, /sent 2\/3 .*headers 1\/3/);
  assert.match(output, /start→sent n=5 p50=10 p95=20/);
  assert.match(output, /sent→headers n=2 p50=200 p95=500/);
  assert.match(output, /headers→body n=1 p50=3 p95=3/);
  assert.match(output, /body→checked n=1 p50=2 p95=2/);
  assert.match(output, /丢弃可选理由 1\/6/);
  assert.doesNotMatch(output, /private-content|note|relay\.upstream_timeout/);
});

test('different wait windows do not merge streaks and late successes require more than 3000 ms', () => {
  const output = summary(
    line(timeout),
    line({ timeoutMs: 5000, sentMs: null, checkedMs: 3000, totalMs: 3000 }),
    line({ timeoutMs: 5000, sentMs: null, checkedMs: 3001, totalMs: 3001 }),
    line({ ...timeout, timeoutMs: 5000, last: 'start', sentMs: null, totalMs: 5000 }),
    line(timeout)
  );
  const [short, long] = output.split('代理等待窗口 5000 ms');
  assert.match(short, /2800 ms，共 2 次/);
  assert.match(short, /最长连续超时 1 次/);
  assert.match(short, /占全部 0\/2 .*占 ok 0\/0/);
  assert.match(long, /占全部 1\/3 \(33.3%\).*占 ok 1\/2 \(50.0%\)/);
  assert.match(long, /sent→headers n=0/);
  assert.match(long, /headers→body n=2 p50=3 p95=3/);
  assert.match(long, /start 1\/1/);
});

test('nearest rank includes zero-length stages', () => {
  const output = summary(...Array.from({ length: 20 }, (_, sentMs) => line({ sentMs })));
  assert.match(output, /start→sent n=20 p50=9 p95=18/);
});

test('validated causes are counted once, legacy failures remain unclassified and first resets a streak', () => {
  const failure = { outcome: 'failed' };
  const duplicate = line({ ...failure, issue: 'plans', detail: 'duplicate' });
  const report = summary(line(timeout), line({ ...timeout, gap: 'first' }), duplicate, duplicate,
    line({ ...failure, issue: 'conditions', detail: 'movement_enum' }),
    line({ ...failure, issue: 'schema' }), line(failure), '[relay.plans] detail=duplicate');
  assert.match(report, /最长连续超时 1 次/);
  assert.match(report, /failed 5\/7/);
  assert.match(report, /代理拒绝 plans\.duplicate 2\/7/);
  assert.match(report, /代理拒绝 conditions\.movement_enum 1\/7/);
  assert.match(report, /代理拒绝 schema 1\/7/);
});

test('interval, actual socket reuse and header latency are measured independently', () => {
  const output = summary(
    line({ gap: 'first' }), line({ gap: 'short', connection: 'new' }),
    line({ gap: 'medium', connection: 'reused', headersMs: 420 }),
    line({ ...timeout, gap: 'medium' }), line({ ...timeout, gap: 'long' })
  );
  assert.match(output, /间隔 short .*连接复用 0\/1/);
  assert.match(output, /间隔 medium .*连接复用 1\/2 .*超时 1\/2/);
  assert.match(output, /间隔 long .*连接复用 0\/1 .*超时 1\/1/);
  assert.match(output, /new sent→headers \(ms\) n=2 p50=500/);
  assert.match(output, /reused sent→headers \(ms\) n=1 p50=400/);
  assert.doesNotMatch(summary(line({})), /间隔 /);
});

test('independent experiments follow the actual command, sample and window, never arbitrary labels', () => {
  const probe = (command, timeoutMs = 3000) => ({ timeoutMs, probe: { command, sentAt: '2026-12-26T11:01:00.000Z' } });
  const report = summary(line(probe('SEND A 3 R6')), line({ ...timeout, ...probe('SEND A 3 R6') }),
    line(probe('SEND E 3')), line({ ...probe('SEND A 3 RULES'), outcome: 'failed' }),
    line(probe('SEND A 5 EXAMPLE', 5000)));
  assert.match(report, /独立实验 A R6 ok 1\/2 .*timeout 1\/2 .*sent→headers \(ms\) n=1/);
  assert.match(report, /独立实验 E CURRENT ok 1\/1/);
  assert.match(report, /独立实验 A RULES ok 0\/1 .*failed 1\/1/);
  assert.match(report, /独立实验 A EXAMPLE ok 1\/1/);
  assert.doesNotMatch(report, /2026-12-26|SEND/);
  for (const invalid of [probe('SEND A 5'), probe('SEND A 3 private-content'), { ...probe('SEND A 3'), sentMs: null }]) {
    const result = run(line(invalid));
    assert.equal(result.status, 1);
    assert.doesNotMatch(result.stdout + result.stderr, /private-content/);
  }
});

test('App wait uses send as zero, with visible fallback separate from terminal and cancelled work', () => {
  const report = summary(
    '123.45 [Recess.timing] stage=send ms=0', '[Recess.timing] stage=analyze ms=2',
    '[Recess.timing] stage=send ms=0', '[Recess.timing] stage=analyze ms=1',
    '[Recess.ai] relayTimeout', '[Recess.timing] stage=terminal ms=2810',
    '[Recess.timing] stage=localVisible ms=3021',
    '[Recess.timing] stage=send ms=0', '[Recess.timing] stage=analyze ms=0',
    '[Recess.ai] acceptedCard', '[Recess.timing] stage=terminal ms=700'
  );
  assert.match(report, /点击发送 3 次，无终态 1 次/);
  assert.match(report, /send→terminal \(ms\) n=2 p50=700 p95=2810/);
  assert.match(report, /send→localVisible \(ms\) n=1 p50=3021/);
  assert.match(report, /terminal→localVisible \(ms\) n=1 p50=211/);
  assert.match(report, /超过 3 秒才可见.*1\/1/);
  const bad = run('[Recess.timing] stage=localVisible ms=3');
  assert.equal(bad.status, 1);
  assert.equal(bad.stdout, '');
});

test('empty, malformed or inconsistent input never yields a partial report or echoes data', () => {
  for (const invalid of [
    '[relay.timing] private-content', line({ outcome: 'private-content' }), line({ connection: 'private-content' }),
    line({ last: 'sent' }), line({ headersMs: -1 }), line({ headersMs: null }), line({ sentMs: 521 }),
    line({ totalMs: 523 }), line({ timeoutMs: 'private-content' }), line({ reasonDropped: null }),
    line({ gap: 'private-content' }), line({ outcome: 'failed', issue: 'private-content' }),
    line({ outcome: 'failed', issue: 'plans', detail: 'private-content' }),
    line({ outcome: 'failed', issue: 'conditions', detail: 'duplicate' }),
    line({ issue: 'plans', detail: 'empty' })
  ]) {
    const result = run(line({}) + '\n' + invalid);
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /第 2 行/);
    assert.doesNotMatch(result.stderr, /private-content/);
  }
  const empty = run('private-content');
  assert.equal(empty.status, 1);
  assert.match(empty.stderr, /未找到/);
  assert.doesNotMatch(empty.stderr, /private-content/);
});

const start = ['[Recess.timing] stage=send ms=0', '[Recess.timing] stage=analyze ms=5'];
test('direct iOS diagnostics only retain the fixed service failure codes', () => {
  const failures = ['keyUnavailable', 'authenticationFailed', 'accessDenied',
    'quotaExceeded', 'rateLimited', 'serviceFailure'];
  const log = failures.map(code => '[Recess.ai] ' + code).join('\n');
  const captured = run('unrelated private input\n' + log, '--app-events');
  assert.equal(captured.status, 0);
  assert.equal(captured.stdout.trim(), log);
  const invalid = run('[Recess.ai] authenticationFailed private input', '--app-events');
  assert.doesNotMatch(invalid.stdout + invalid.stderr, /private input/);
});
const arrived = [...start, '[Recess.ai] acceptedCard', '[Recess.timing] stage=terminal ms=824'];
const late = [...start, '[Recess.ai] relayTimeout', '[Recess.timing] stage=terminal ms=2848',
  '[Recess.timing] stage=localVisible ms=2871'];
const check = (clicks, ...lines) => run(lines.flat().join('\n'), '--verify', String(clicks));

test('simulator capture emits only fixed Debug review events and never raw console text', () => {
  const stream = ['private-content', '[Recess.ai] private-content', '[Recess.review] action.private-content',
    '2.34 ' + start[0], start[1], '[Recess.review] sound.missing', '[Recess.ai] rejected.soundMismatch',
    '[Recess.timing] stage=terminal ms=25', '[Recess.timing] stage=localVisible ms=585',
    '[Recess.timing] stage=terminal ms=20 private-content', line({ note: 'private-content' })];
  const captured = run(stream.join('\r\n'), '--app-events');
  assert.equal(captured.status, 0);
  assert.equal(captured.stdout, [...start, ...stream.slice(5, 9)].join('\n') + '\n');
  assert.doesNotMatch(captured.stdout + captured.stderr, /private-content|relay\.timing/);
  const result = check(1, captured.stdout, line({
    sentMs: 1, headersMs: 5, bodyMs: 7, checkedMs: 8, totalMs: 9
  }));
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /采纳 0 次，回退可见 1 次/);
});

test('R13 missing the entire second App event is detected without inventing its latency', () => {
  const relay = [line(timeout), line({ totalMs: 796 })];
  const missing = check(2, relay, late);
  assert.equal(missing.status, 1);
  assert.equal(missing.stdout, '');
  assert.match(missing.stderr, /实际点击 2 次，代理 2 次，App 发送 1 次，终态 1 次/);
  const full = check(2, relay, late, arrived);
  assert.equal(full.status, 0, full.stderr);
  assert.match(full.stdout, /采纳 1 次，回退可见 1 次/);
  assert.match(full.stdout, /send→terminal \(ms\) n=2 p50=824 p95=2848/);
  assert.match(full.stdout, /send→localVisible \(ms\) n=1 p50=2871/);
});

test('strict verification catches swapped successes when the relay outlasts its App response', () => {
  const slow = [...start, '[Recess.ai] acceptedCard', '[Recess.timing] stage=terminal ms=2610'];
  const quickRelay = line({ sentMs: 6, headersMs: 186, bodyMs: 188, checkedMs: 189, totalMs: 190 });
  const slowRelay = line({ headersMs: 2596, bodyMs: 2598, checkedMs: 2599, totalMs: 2600 });
  const quick = [...start, '[Recess.ai] acceptedCard', '[Recess.timing] stage=terminal ms=200'];
  assert.equal(check(2, quick, slow, quickRelay, slowRelay).status, 0);
  const swapped = check(2, quick, slow, slowRelay, quickRelay);
  assert.equal(swapped.status, 1);
  assert.equal(swapped.stdout, '');
  assert.match(swapped.stderr, /第 1 次.*耗时/);
});

test('strict verification checks the response window for refusals and relay errors', () => {
  for (const [code, row] of [
    ['rejected.invalidPlans', line({})],
    ['relayTimeout', line(timeout)],
    ['relayFailure', line({ outcome: 'failed' })],
    ['decodingFailure', line({})],
    ['noChanges', line({})]
  ]) {
    const result = check(1, start[0], '[Recess.timing] stage=analyze ms=400', '[Recess.ai] ' + code,
      '[Recess.timing] stage=terminal ms=600', '[Recess.timing] stage=localVisible ms=660', row);
    assert.equal(result.status, 1, code);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /耗时/);
  }
});

test('strict verification allows millisecond rounding and client-side termination before the relay', () => {
  // App truncates elapsed milliseconds, while the relay rounds its own interval.
  assert.equal(check(1, start, '[Recess.ai] acceptedCard',
    '[Recess.timing] stage=terminal ms=530', line({ totalMs: 526 })).status, 0);
  for (const code of ['clientDeadline', 'transportTimeout', 'transportFailure']) {
    const result = check(1, start, '[Recess.ai] ' + code, '[Recess.timing] stage=terminal ms=2900',
      '[Recess.timing] stage=localVisible ms=2940', line({ ...timeout, outcome: 'cancelled', totalMs: 3200 }));
    assert.equal(result.status, 0, result.stderr);
  }
});

test('strict foreground verification distinguishes consent dismissal, interrupted sends and mismatched logs', () => {
  assert.equal(check(0).status, 0);
  for (const result of [
    check(1), check(0, arrived), check(1, arrived), check(1, line({})),
    check(1, start, line(timeout)), check(1, line({}), arrived.slice(0, -1)),
    check(1, line({}), start, arrived.at(-1)), check(1, line({}), arrived, late.at(-1)),
    check(1, line(timeout), late.slice(0, -1)), check(1, line({}), late),
    check(1, line(timeout), arrived), check(2, line({}), line(timeout), late, arrived),
    check(1, line({}), arrived, '[Recess.ai] acceptedCard'),
    check(1, line({}), start, '[Recess.ai] private-content', arrived.at(-1)),
    check(1, line({}), start, '[Recess.review] sound.missing', arrived.slice(2)),
    check(1, line({}), start, '[Recess.ai] rejected.soundMismatch', late.slice(3)),
    check(1, line({ gap: 'overlap' }), arrived), check(-1, arrived),
    check(1, line({}), '[Recess.ai] acceptedCard', arrived)
  ]) {
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /private-content|TypeError|SyntaxError/);
  }
});
