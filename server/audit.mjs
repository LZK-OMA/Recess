// Read-only replay of a serial Mac run. Never print a path, ID, excerpt or parser error.
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { isDeepStrictEqual as equal } from 'node:util';

const count = (rows, match) => rows.filter(match).length;
const accepted = code => ['acceptedCard', 'acceptedNoTask', 'preservedManual'].includes(code);
const normalize = text => (text ?? '').replace(/\s/g, '');
const visible = (lines, text) => !!normalize(text) && normalize(lines?.join('')).includes(normalize(text));
const batches = Array.from({ length: 10 }, (_, i) => 'B' + String(i + 1).padStart(2, '0'));
const standard = batches.flatMap((batch, i) =>
  [...(i % 2 ? 'FEDCBA' : 'ABCDEF')].map(sample => batch + '-' + sample));
const tasks = standard.filter(id => !id.endsWith('-D'));
const expectedPlan = { A: '原位静休', B: '原位静休', C: '附近走走', D: '原位静休',
  E: '看向远处', F: '听引导放松', 'C-1M': '原地舒展' };

// The UI capture joins split labels and removes spaces. Compare the entire
// task clauses, not the paraphrases in the sample's design-stage "expected".
function correctCard(row) {
  const clauses = normalize(row.note).split(/[，。]/u).filter(Boolean);
  const action = row.sample === 'F' ? '' : clauses.pop();
  const progress = row.sample === 'C' ? '' : clauses.pop();
  return normalize(row.cardProgress) === progress &&
    [action, action.replace(/^回来/u, '')].includes(normalize(row.cardNext)) &&
    [row.cardProgress, row.cardNext].filter(Boolean).every(value => visible(row.editLines, value));
}

// A duplicate cannot replace a failed or missing first attempt.
function index(rows, key = row => row.id) {
  const map = new Map();
  for (const row of rows) {
    const id = key(row);
    if (typeof id !== 'string' || !id) throw new Error();
    map.set(id, map.has(id) ? null : row);
  }
  return map;
}

function timings(lines) {
  let streak = 0, longest = 0;
  const records = [];
  lines.forEach((line, i) => {
    if (!line.startsWith('[relay.timing] ')) return;
    const timing = JSON.parse(line.slice('[relay.timing] '.length));
    if (!['ok', 'timeout', 'cancelled', 'failed'].includes(timing.outcome) ||
        !Number.isSafeInteger(timing.totalMs) || timing.totalMs < 0) throw new Error();
    streak = timing.outcome === 'timeout' ? streak + 1 : 0;
    longest = Math.max(longest, streak);
    records.push({ timing, line: i + 1 });
  });
  return { records, longest };
}

function audit(root) {
  const samples = index(JSON.parse(readFileSync(
    new URL('../samples/Recess-演示样本.json', import.meta.url), 'utf8')).scenarios);
  const read = path => readFileSync(join(root, path), 'utf8');
  const lines = path => read(path).split(/\r?\n/);
  const rows = name => lines('results/' + name + '.jsonl').filter(line => line.trim()).map(line => JSON.parse(line));
  const plan = JSON.parse(read('results/plan.json'));
  const expected = index(plan.fixedAppAttempts);
  const observations = rows('real-observations');
  const observed = index(observations);
  const attempts = rows('raw-attempts');
  const raw = index(attempts);
  const key = row => row.session + '/' + row.proxyLine;
  const sends = index(attempts.filter(row => row.sent === true), key);
  const probeLabels = index(rows('probe-observations'), row => row.session + '/' + row.lineNo);
  const sessions = Object.keys(plan.sessions);
  if (!sessions.length || sessions.some(s => !/^S[1-9]\d?$/.test(s))) throw new Error();

  // Test membership against a local directory listing. Never open a file path from a log.
  const shots = new Set(readdirSync(join(root, 'screenshots/real'), { withFileTypes: true })
    .filter(f => f.isFile() && statSync(join(root, 'screenshots/real', f.name)).size)
    .map(f => 'screenshots/real/' + f.name));
  const exists = (row, path) => typeof path === 'string' &&
    path.startsWith('screenshots/real/' + row.id + '-') && shots.has(path);
  const shot = (row, field) => exists(row, row.screenshots?.[field]);
  const missingShots = observations.reduce((total, row) => total +
    count([...Object.values(row.screenshots ?? {}), ...row.swapShots ?? []], p => p && !exists(row, p)), 0);
  const report = ['按逐条语义标记及页面记录核对，截图仅检查文件存在且非空。'];
  const verified = new Map(), probes = [], all = [];
  let appCount = 0, appAccepted = 0, labelErrors = 0;
  for (const session of sessions) {
    const { records, longest } = timings(lines('logs/diagnostics/' + session + '-relay.log'));
    const terminals = lines('logs/diagnostics/' + session + '-app.log')
      .map(line => line.match(/^([\d.]+) \[Recess\.ai\] ([a-zA-Z.]+)$/)).filter(Boolean);
    // Cancellation or a client-side deadline can leave a marker on just
    // one side. Do not shift the matches for every subsequent attempt.
    const byTime = index(terminals, match => String(Number(match[1])));
    appCount += terminals.length;
    appAccepted += count(terminals, match => accepted(match[2]));
    all.push(...records);
    for (const { timing, line } of records) {
      const source = sends.get(session + '/' + line);
      const row = observed.get(source?.id), planned = expected.get(source?.id);
      const terminal = byTime.get(String(row?.appTerminalAt));
      if (!source || !planned || !row || raw.get(row.id) !== source || !terminal ||
          Number(terminal[1]) !== row.appTerminalAt || terminal[2] !== row.appCode ||
          !equal(row.timing, timing) || row.adopted !== accepted(row.appCode) ||
          (row.adopted && timing.outcome !== 'ok') ||
          ['sample', 'session', 'group', 'batch', 'first', 'minutes', 'scene', 'note', 'manualCard', 'correction']
            .some(k => (planned[k] ?? null) !== (row[k] ?? null)) ||
          ['session', 'sample', 'group', 'first', 'batch', 'note', 'minutes', 'scene', 'sent',
            'appCode', 'appTerminalAt', 'proxyLine', 'timing', 'plan', 'screenshots', 'resultLines',
            'cardProgress', 'cardNext', 'editOpened', 'editLines', 'endLines', 'restingLines', 'originalLines']
            .some(k => !equal(source[k], row[k]))) continue;
      verified.set(row.id, row);
    }
    const main = tasks.map(id => verified.get(id)).filter(row => row?.session === session);
    report.push(`${session} 主组超时 ${count(main, x => x.timing.outcome === 'timeout')}/${main.length}，` +
      `全部超时 ${count(records, x => x.timing.outcome === 'timeout')}/${records.length}，最长连续 ${longest} 次`);
    for (const { timing, line } of timings(lines('logs/probe/' + session + '-probe.log')).records) {
      if (![3000, 5000, 8000].includes(timing.timeoutMs)) throw new Error();
      if (probeLabels.get(session + '/' + line)?.timeoutSeconds * 1000 !== timing.timeoutMs) labelErrors++;
      probes.push(timing);
    }
  }

  const correctionIDs = batches.map(b => b + '-C-1M');
  const ids = new Set([...standard, ...correctionIDs, ...expected.keys()]);
  const missing = count([...ids], id => !expected.has(id) || !observed.has(id) || !raw.has(id));
  const duplicates = count([...ids], id => [expected, observed, raw].some(map => map.get(id) === null));
  const extras = count([...new Set([...observed.keys(), ...raw.keys()])], id => !ids.has(id));
  const order = [...verified.keys()].filter(id => standard.includes(id));
  const matched = [...verified.values()];
  const ok = count(all, x => x.timing.outcome === 'ok');
  report.push(`计划与记录缺项 ${missing}，重复 ID ${duplicates}，计划外 ID ${extras}，十批顺序${equal(order, standard) ? '相符' : '未核实'}`);
  report.push(`代理通过 ${ok}/${all.length}，App 采纳 ${appAccepted}/${appCount}，两端逐条吻合 ${verified.size}/${sends.size}，` +
    `代理通过但未采纳 ${count(matched, x => x.timing.outcome === 'ok' && !x.adopted)}`);

  function first(id) {
    const row = verified.get(id);
    const sample = samples.get(row?.sample);
    return sample && row.first === true && row.group === 'batch' && id === row.batch + '-' + row.sample &&
      row.note === sample.input && row.minutes === sample.minutes && row.scene === sample.scene ? row : null;
  }
  function effective(row) {
    if (!row?.adopted || row.semanticCorrect !== true || row.plan !== expectedPlan[row.sample] ||
        !shot(row, 'result') || !visible(row.resultLines, row.plan) ||
        !shot(row, 'edit') || row.editOpened !== true) return false;
    if (row.group === 'c1m') return row.appCode === 'preservedManual' && shot(row, 'consent2') &&
      normalize(row.cardNext) === normalize(row.manualCard) && visible(row.editLines, row.manualCard);
    return row.appCode === 'acceptedCard' && shot(row, 'consent') && correctCard(row);
  }
  const valid = id => effective(first(id));
  const changes = count(correctionIDs, id => raw.get(id)?.sent === true || observed.get(id)?.sent === true);
  const revised = count(correctionIDs, id => {
    const row = verified.get(id);
    return row?.group === 'c1m' && id === row.batch + '-C-1M' && effective(row) && valid(row.batch + '-C');
  });
  report.push(`主组首次有效 ${count(tasks, valid)}/${tasks.length}，前两批 ${count(tasks.slice(0, 10), valid)}/10，` +
    `含 D 采纳 ${count(standard, id => first(id)?.adopted)}/${standard.length}`);
  report.push('每批有效数 ' + batches.map(b => count(tasks, id => id.startsWith(b) && valid(id))).join('、'));
  report.push(`C 首次有效 ${count(batches, b => valid(b + '-C'))}/10，C 改口有效 ${revised}/${changes}，` +
    `明确未发送 ${count(correctionIDs, id => observed.get(id)?.sent === false && raw.get(id)?.sent === false)}`);
  report.push(`采纳后语义错误标记 ${count(matched, x => x.adopted && x.semanticCorrect === false)}，截图引用缺失 ${missingShots}`);

  const fallback = matched.filter(x => !x.adopted && x.fallback === true && x.plan === '原位静休' &&
    shot(x, 'result') && visible(x.resultLines, x.plan) && visible(x.resultLines, x.note) &&
    (!x.manualCard || visible(x.resultLines, x.manualCard)));
  const ended = fallback.filter(x => shot(x, 'resting') && shot(x, 'end') && x.restingLines?.length &&
    x.endLines?.length && (!x.manualCard || visible(x.endLines, x.manualCard)));
  const full = count(ended, x => visible(x.endLines, x.note) ||
    (shot(x, 'original') && visible(x.originalLines, x.note)));
  const failures = appCount - appAccepted;
  report.push(`回退确认页 ${fallback.length}/${failures}，计时与结束页 ${ended.length}/${failures}，` +
    `完整回退含结束页原话 ${full}/${failures}（页面文字忽略空白）`);

  report.push(`独立实验实测 ${probes.length}/${plan.probePlan.length}，窗口标签缺失或不符 ${labelErrors}`);
  for (const ms of [3000, 5000, 8000]) {
    const group = probes.filter(x => x.timeoutMs === ms);
    const times = group.filter(x => x.outcome === 'ok').map(x => x.totalMs).sort((a, b) => a - b);
    const rank = p => times[Math.ceil(p * times.length) - 1] ?? '—';
    report.push(`${ms} ms 通过 ${times.length}/${group.length}，成功耗时 p50/p95 ${rank(.5)}/${rank(.95)} ms，` +
      `超过 3 秒才成功 ${count(times, t => t > 3000)}`);
  }
  return report.join('\n');
}

try {
  if (process.argv.length !== 3) throw new Error();
  console.log(audit(process.argv[2]));
} catch {
  console.error('无法核对。请检查测试包目录、计划、逐条记录及分时段日志。用法 node server/audit.mjs 测试包目录');
  process.exitCode = 1;
}
