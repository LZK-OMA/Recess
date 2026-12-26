import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const cli = fileURLToPath(new URL('./audit.mjs', import.meta.url));
const { scenarios } = JSON.parse(readFileSync(new URL('../samples/Recess-演示样本.json', import.meta.url), 'utf8'));
const secret = 'private-fixture';
const timing = value => '[relay.timing] ' + JSON.stringify(value);

// Only synthetic files are created for the tests. No historical package is required.
function replay(t, edit = () => {}) {
  const root = mkdtempSync(join(tmpdir(), 'recess-audit-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const write = (name, value) => writeFileSync(join(root, name), value);
  for (const dir of ['screenshots/real', 'logs/diagnostics', 'logs/probe', 'results']) {
    mkdirSync(join(root, dir), { recursive: true });
  }
  const raw = [], plan = [];
  for (const [sample, appCode, planName] of [
    ['A', 'acceptedCard', '原位静休'], ['B', 'relayTimeout', '原位静休'],
    ['C', 'acceptedCard', '附近走走'], ['C-1M', 'preservedManual', '原地舒展'],
    ['D', 'acceptedNoTask', '原位静休'], ['E', 'relayTimeout', '原位静休'],
    ['F', 'relayTimeout', '原位静休'], ['G', 'rejected.progressMismatch', '原位静休']
  ]) {
    const first = sample.length === 1 && sample !== 'G';
    const revision = sample === 'C-1M';
    const id = sample === 'G' ? 'EX-G' : 'B01-' + sample;
    const template = scenarios.find(x => x.id === sample[0]);
    const note = sample === 'G' ? secret : template.input;
    const item = { id, session: 'S1', group: first ? 'batch' : revision ? 'c1m' : 'EX',
      first, sample, batch: 'B01', note, scene: template.scene, minutes: revision ? 1 : template.minutes,
      manualCard: revision ? secret : null };
    plan.push(item);
    const fields = ['result', revision ? 'consent2' : 'consent', 'edit'];
    if (sample === 'B' || sample === 'F') fields.push('resting', 'end');
    const screenshots = {};
    for (const name of fields) {
      screenshots[name] = 'screenshots/real/' + id + '-' + name + '.png';
      write(screenshots[name], 'fixture');
    }
    const outcome = appCode === 'relayTimeout' ? 'timeout' : 'ok';
    raw.push({ ...item, appCode, plan: planName, sent: true, proxyLine: raw.length + 1,
      appTerminalAt: raw.length, timing: { outcome, totalMs: 100 }, screenshots, editOpened: true,
      cardNext: sample === 'A' ? '回来看看筛完剩几条' : sample === 'C' ? '接着看教材第42页图3下面那段' : secret,
      cardProgress: sample === 'A' ? '接口有10条' : null,
      resultLines: [planName, note], editLines: [revision ? secret : note], restingLines: ['timer'],
      endLines: sample === 'B' ? [note] : ['done'] });
  }
  const observed = structuredClone(raw);
  for (const row of observed) {
    row.adopted = !['relayTimeout', 'rejected.progressMismatch'].includes(row.appCode);
    row.semanticCorrect = row.adopted;
    row.fallback = !row.adopted;
  }
  const appLog = raw.map(x => x.appTerminalAt + ' [Recess.ai] ' + x.appCode);
  write('logs/diagnostics/S1-relay.log', raw.map(x => timing(x.timing)).join('\n'));
  write('logs/probe/S1-probe.log', timing({ outcome: 'ok', timeoutMs: 5000, totalMs: 3100 }));
  write('results/probe-observations.jsonl', JSON.stringify({ session: 'S1', timeoutSeconds: 3, lineNo: 1 }));
  edit(observed, raw, appLog);
  write('logs/diagnostics/S1-app.log', appLog.join('\n'));
  write('results/plan.json', JSON.stringify({ fixedAppAttempts: plan, sessions: { S1: {} }, probePlan: [{}] }));
  write('results/raw-attempts.jsonl', raw.map(x => JSON.stringify(x)).join('\n'));
  write('results/real-observations.jsonl', observed.map(x => JSON.stringify(x)).join('\n'));
  const result = spawnSync(process.execPath, [cli, root], { encoding: 'utf8' });
  assert.equal(result.status, 0, result.stderr);
  assert.doesNotMatch(result.stdout + result.stderr, /private-fixture|EX-G|B01/);
  return result.stdout;
}

test('fixed denominators, ordered timeout runs, separate fallback evidence and actual probe windows', t => {
  const report = replay(t);
  assert.match(report, /最长连续 2 次/);
  assert.match(report, /代理通过 5\/8，App 采纳 4\/8.*代理通过但未采纳 1/);
  assert.match(report, /首次有效 2\/50，前两批 2\/10，含 D 采纳 3\/60/);
  assert.match(report, /C 首次有效 1\/10，C 改口有效 1\/1/);
  assert.match(report, /回退确认页 4\/4，计时与结束页 2\/4，完整回退含结束页原话 1\/4/);
  assert.match(report, /窗口标签缺失或不符 1/);
  assert.match(report, /5000 ms 通过 1\/1.*3100\/3100 ms，超过 3 秒才成功 1/);
});

test('missing, duplicate, inconsistent or unverified attempts cannot earn credit', t => {
  const report = replay(t, (observed, raw) => {
    observed.push(observed[0]);
    observed[2].semanticCorrect = false;
    raw[4].appCode = 'relayTimeout';
    observed.splice(6, 1);
  });
  assert.match(report, /重复 ID 1/);
  assert.match(report, /首次有效 0\/50，前两批 0\/10，含 D 采纳 1\/60/);
  assert.match(report, /C 改口有效 0\/1/);
});

test('unavailable files and out-of-directory references cannot serve as screenshots', t => {
  const report = replay(t, (observed, raw) => {
    for (const rows of [observed, raw]) {
      rows[0].screenshots.edit = 'screenshots/real/B01-A-absent.png';
      rows[1].screenshots.end = '../../' + secret;
    }
  });
  assert.match(report, /截图引用缺失 2/);
  assert.match(report, /首次有效 1\/50/);
  assert.match(report, /计时与结束页 1\/4，完整回退含结束页原话 0\/4/);
});

test('a missing terminal cannot shift the next matches or give credit for a clipped reading action', t => {
  const report = replay(t, (observed, raw, appLog) => {
    appLog.splice(1, 1);
    for (const rows of [observed, raw]) rows[2].cardNext = '接着看教材第42页';
  });
  assert.match(report, /两端逐条吻合 7\/8/);
  assert.match(report, /首次有效 1\/50，前两批 1\/10，含 D 采纳 3\/60/);
  assert.match(report, /C 首次有效 0\/10，C 改口有效 0\/1/);
});
