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
function replay(t, edit = () => {}, setup = () => {}) {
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
  setup(raw, plan, write);
  const observed = structuredClone(raw);
  for (const row of observed) {
    row.adopted = ['acceptedCard', 'acceptedNoTask', 'preservedManual'].includes(row.appCode);
    row.semanticCorrect = row.adopted;
    row.fallback = !row.adopted;
  }
  const appLog = raw.map(x => x.appTerminalAt + ' [Recess.ai] ' + x.appCode);
  write('logs/diagnostics/S1-relay.log', raw.map(x => timing(x.timing)).join('\n'));
  write('logs/probe/S1-probe.log', timing({ outcome: 'ok', timeoutMs: 5000, totalMs: 3100 }));
  write('results/probe-observations.jsonl', JSON.stringify({ session: 'S1', timeoutSeconds: 3, lineNo: 1 }));
  edit(observed, raw, appLog, write);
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
  assert.match(report, /实发命令与时刻有记录 0\/1/);
  assert.match(report, /5000 ms 通过 1\/1.*3100\/3100 ms，超过 3 秒才成功 1/);
});

test('new plan titles score like archived ones only with matching on-screen wording', t => {
  const update = rows => {
    for (const row of rows) {
      row.plan = row.resultLines[0] = row.sample === 'C' ? '起身走走'
        : row.sample === 'C-1M' ? '简单拉伸' : '安静休息';
    }
  };
  const current = replay(t, undefined, update);
  assert.match(current, /主组首次有效 2\/50/);
  assert.match(current, /C 首次有效 1\/10，C 改口有效 1\/1/);
  assert.match(current, /回退确认页 4\/4/);
  const mismatch = replay(t, undefined, rows => {
    update(rows);
    rows[0].resultLines[0] = '原位静休';
    rows[1].plan = rows[1].resultLines[0] = '起身走走';
  });
  assert.match(mismatch, /主组首次有效 1\/50/);
  assert.match(mismatch, /回退确认页 3\/4/);
});

test('a prewritten probe label cannot replace the actual sample or prompt control', t => {
  const report = replay(t, (_, raw, app, write) => {
    write('logs/probe/S1-probe.log', timing({ outcome: 'ok', timeoutMs: 3000, totalMs: 800, sentMs: 6,
      probe: { command: 'SEND A 3 EXAMPLE', sentAt: '2026-12-26T11:01:00.000Z' } }));
    write('results/probe-observations.jsonl', JSON.stringify({
      session: 'S1', lineNo: 1, timeoutSeconds: 3, sample: 'A', actualCommand: 'SEND A 3 R6'
    }));
  });
  assert.match(report, /窗口标签缺失或不符 0/);
  assert.match(report, /实发命令与时刻有记录 1\/1，.*命令或样本标签缺失或不符 1/);
  assert.doesNotMatch(report, /2026-12|SEND A/);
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

test('sound and movement must agree across the plan, raw attempt and observation', t => {
  const report = replay(t, (observed, raw) => {
    // D appears unselected in the observation, but the raw log says otherwise.
    raw[4].movement = 'stay';
  }, (raw, plan) => {
    plan[0].sound = 'unspecified';
    raw[0].sound = 'silent';
    plan[2].movement = 'unspecified';
    raw[2].movement = 'walk';
  });
  assert.match(report, /计划内两端逐条吻合 5\/8/);
  assert.match(report, /主组首次有效 0\/50，前两批 0\/10，含 D 采纳 0\/60/);
});

test('even matching manual selections cannot earn first-attempt credit', t => {
  const report = replay(t, undefined, (raw, plan) => {
    for (const rows of [raw, plan]) {
      rows[0].sound = '静音';
      rows[2].movement = 'walk';
      rows[4].movement = '不离座';
    }
  });
  assert.match(report, /主组首次有效 0\/50，前两批 0\/10，含 D 采纳 0\/60/);
  assert.match(report, /C 首次有效 0\/10，C 改口有效 0\/1/);
});

test('legacy omissions and explicit unspecified values represent the same defaults', t => {
  const report = replay(t, observed => {
    observed[0].sound = '未指定';
    observed[2].movement = 'unspecified';
  }, (raw, plan) => {
    plan[0].movement = '未指定';
    raw[0].sound = null;
    raw[2].sound = 'unspecified';
    raw[2].movement = null;
  });
  assert.match(report, /计划内两端逐条吻合 8\/8/);
  assert.match(report, /主组首次有效 2\/50，前两批 2\/10，含 D 采纳 3\/60/);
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

test('standard A/E, controls and unplanned retries stay separate even for identical input', t => {
  const report = replay(t, undefined, (raw, plan, write) => {
    for (const [id, group] of [['AX01', 'AX'], ['REP-A1', 'REP-A'], ['REP-E1', 'REP-E'],
      ['GAP-S1-0', 'GAP'], [secret, 'AX']]) {
      const sample = group === 'REP-E' ? 'E' : 'A';
      const item = { ...plan[0], id, sample, group, first: false, batch: null,
        need: group === 'REP-E' ? '有点累' : group === 'REP-A' ? '脑子累' : null };
      if (id !== secret) plan.push(item);
      const row = { ...structuredClone(raw[0]), ...item, proxyLine: raw.length + 1, appTerminalAt: raw.length };
      for (const key of Object.keys(row.screenshots)) {
        row.screenshots[key] = 'screenshots/real/' + id + '-' + key + '.png';
        write(row.screenshots[key], 'fixture');
      }
      if (sample === 'E') row.plan = row.resultLines[0] = '远眺放松';
      raw.push(row);
    }
  });
  assert.match(report, /计划内两端逐条吻合 12\/12/);
  assert.match(report, /计划外两端逐条吻合 1\/1，App 采纳 1.*不补分/);
  assert.match(report, /主组首次有效 2\/50/);
  assert.match(report, /主组 A\/E 有效 1\/20/);
  for (const group of ['AX', 'REP-A', 'REP-E', 'GAP']) assert.ok(report.includes(group + ' 有效 1/1'));
  assert.match(report, /同原话含对照 有效 5\/24/);
});

test('only validated rejection codes are printed and App rejection is separate from relay failure', t => {
  const report = replay(t, undefined, raw => {
    for (const [i, issue, detail] of [[0, 'plans', 'duplicate'], [5, 'conditions', 'need_enum'],
      [2, 'plans', secret], [6, secret, 'unknown']]) {
      raw[i].appCode = 'relayFailure';
      Object.assign(raw[i].timing, { outcome: 'failed', last: 'checked', issue, detail });
    }
    raw[1].appCode = 'rejected.noFeasiblePlan';
    raw[1].timing.outcome = 'ok';
  });
  assert.match(report, /主组 A\/E 有效 0\/20.*失败 2（plans 1，conditions 1），子码 plans\.duplicate 1，conditions\.need_enum 1/);
  assert.match(report, /主组 B 有效 0\/10.*代理通过 1，失败 0.*无可行方案 1/);
  assert.match(report, /主组 C 有效 0\/10.*失败 1，超时 0/);
});

test('legacy logs require corroborated top-level evidence and never imply a subtype or a gap', t => {
  const report = replay(t, observed => {
    observed[3].need = null;
    observed[3].proxyError = null;
  }, (raw, plan, write) => {
    const message = '[relay.plans] ' + secret;
    for (const index of [0, 5]) {
      Object.assign(raw[index], { appCode: 'relayFailure', proxyError: message, relayErrorLines: [message] });
      Object.assign(raw[index].timing, { outcome: 'failed', last: 'checked' });
    }
    write('logs/diagnostics/S1-errors.log', message + '\n[relay.conditions]');
  });
  assert.match(report, /计划内两端逐条吻合 8\/8/);
  assert.match(report, /主组 A 有效 0\/10.*失败 1（plans 1）/);
  assert.match(report, /主组 E 有效 0\/10.*失败 1，超时 0/);
  assert.doesNotMatch(report, /plans\.|conditions\.|间隔 (short|medium|long)/);
});

test('actual gap tags drive reuse counts and only observed response headers supply durations', t => {
  const report = replay(t, undefined, raw => {
    Object.assign(raw[0].timing, { gap: 'medium', connection: 'reused', sentMs: 12, headersMs: 97 });
    Object.assign(raw[1].timing, { gap: 'medium', connection: 'new', sentMs: 25, headersMs: null, last: 'sent' });
    Object.assign(raw[2].timing, { gap: 'long', connection: 'unknown' });
  });
  assert.match(report, /主组 间隔 medium，复用 1\/2，连接未知 0，超时 1\/2，sent→headers n=1 p50\/p95 85\/85 ms/);
  assert.match(report, /主组 间隔 long，复用 0\/0，连接未知 1.*n=0 p50\/p95 —\/—/);
  assert.match(report, /超时阶段 sent 1/);
});
