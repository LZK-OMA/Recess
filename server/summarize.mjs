// One serial relay or Debug App session on stdin. Keep only counts and timings.
import { createInterface } from 'node:readline';
import { isRelayRejection } from './contract.mjs';
import { probeFromTiming } from './probe.mjs';

const prefix = '[relay.timing]';
const outcomes = ['ok', 'timeout', 'failed', 'cancelled'];
const connections = ['new', 'reused', 'unknown'];
const gaps = ['first', 'short', 'medium', 'long', 'overlap'];
const stages = ['start', 'sent', 'headers', 'body', 'checked'];
const counts = keys => Object.fromEntries(keys.map(key => [key, 0]));
const millis = value => Number.isSafeInteger(value) && value >= 0;

function parseTiming(text) {
  const row = JSON.parse(text);
  const last = stages.indexOf(row.last);
  if (!outcomes.includes(row.outcome) || !connections.includes(row.connection) ||
      (row.gap !== undefined && !gaps.includes(row.gap)) ||
      !millis(row.timeoutMs) || !row.timeoutMs || !millis(row.totalMs) ||
      typeof row.reasonDropped !== 'boolean' || last < 0 ||
      (row.outcome === 'ok' && row.last !== 'checked')) throw new Error();
  if (row.issue !== undefined || row.detail !== undefined) {
    if (row.outcome !== 'failed' || !isRelayRejection(row.issue, row.detail) ||
        (row.detail !== undefined && row.last !== 'checked')) throw new Error();
  }

  const times = [0, row.sentMs, row.headersMs, row.bodyMs, row.checkedMs];
  let previous = 0;
  for (let i = 1; i < times.length; i++) {
    const time = times[i];
    // A fetch implementation may expose headers without a send event.
    if (i === 1 && last > 1 && time === null) continue;
    if (i > last) {
      if (time !== null) throw new Error();
    } else {
      if (!millis(time) || time < previous || time > row.totalMs) throw new Error();
      previous = time;
    }
  }
  const experiment = probeFromTiming(row);
  const control = experiment && experiment.id + ' ' + (experiment.variant ?? 'CURRENT');
  return { row, times, control };
}

function newGroup() {
  return {
    n: 0, longest: 0, late: 0, dropped: 0,
    outcomes: counts(outcomes), connections: counts(connections),
    timeoutAt: counts(stages), timeoutByConnection: counts(connections),
    headersByConnection: Object.fromEntries(connections.map(key => [key, []])),
    gaps: new Map(), rejections: new Map(), controls: new Map(),
    deltas: stages.slice(1).map(() => []), totals: [], okTotals: []
  };
}

function percentiles(values) {
  if (!values.length) return 'n=0 p50=— p95=—';
  values.sort((a, b) => a - b);
  const rank = p => values[Math.ceil(values.length * p) - 1];
  return `n=${values.length} p50=${rank(0.50)} p95=${rank(0.95)}`;
}

const share = (n, total) => total ? `${n}/${total} (${(100 * n / total).toFixed(1)}%)` : '0/0 (—)';
const breakdown = (counts, total) =>
  Object.entries(counts).map(([name, n]) => `${name} ${share(n, total)}`).join('  ');

function report(timeoutMs, g) {
  console.log(`\n代理等待窗口 ${timeoutMs} ms，共 ${g.n} 次`);
  console.log('结果', breakdown(g.outcomes, g.n));
  for (const [code, n] of g.rejections) console.log('代理拒绝', code, share(n, g.n));
  for (const [label, c] of g.controls) {
    console.log('独立实验', label, breakdown(c.outcomes, c.n), 'sent→headers (ms)', percentiles(c.headers));
  }
  console.log('连接', breakdown(g.connections, g.n));
  console.log(`最长连续超时 ${g.longest} 次`);
  if (g.outcomes.timeout) {
    console.log('超时前最后完成阶段', breakdown(g.timeoutAt, g.outcomes.timeout));
    console.log('各类连接超时率', connections.filter(key => g.connections[key])
      .map(key => `${key} ${share(g.timeoutByConnection[key], g.connections[key])}`).join('  '));
  }
  for (const [gap, row] of g.gaps) {
    console.log(`间隔 ${gap}  连接复用 ${share(row.reused, row.n)}  超时 ${share(row.timeout, row.n)}`);
  }
  for (const connection of connections) {
    if (g.connections[connection]) {
      console.log(`${connection} sent→headers (ms)`, percentiles(g.headersByConnection[connection]));
    }
  }
  console.log(`超过 3 秒才 ok，占全部 ${share(g.late, g.n)}，占 ok ${share(g.late, g.outcomes.ok)}`);
  console.log('丢弃可选理由', share(g.dropped, g.n));
  console.log('分段耗时（ms，最近秩，仅计起止均可测的阶段）');
  g.deltas.forEach((values, i) => console.log(`${stages[i]}→${stages[i + 1]}`, percentiles(values)));
  console.log('总耗时（全部）', percentiles(g.totals));
  console.log('总耗时（ok）', percentiles(g.okTotals));
}

function fail(message) {
  console.error(message);
  process.exitCode = 1;
}

async function main() {
  if (process.argv.length > 2 || process.stdin.isTTY) {
    return fail('用法 node server/summarize.mjs < session.log');
  }
  const groups = new Map();
  const app = { analyze: [], terminal: [], localVisible: [] };
  const visibilityDelays = [];
  let sends = 0, lastStage, lastMs;
  let line = 0, streak = 0, previous;
  for await (const raw of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
    line++;
    const text = raw.trimStart();
    // App logs can have a timestamp from the test driver. A cancelled request
    // may end without a terminal marker. Never impute its missing duration.
    const event = text.match(/^(?:[\d.]+ )?\[Recess\.timing\] (.*)$/);
    if (event) {
      const [, stage, elapsed] = event[1].match(/^stage=(send|analyze|terminal|localVisible) ms=(\d+)$/) ?? [];
      const ms = Number(elapsed);
      const next = { send: 'analyze', analyze: 'terminal', terminal: 'localVisible' };
      if (!millis(ms) || (stage === 'send' ? ms !== 0 : next[lastStage] !== stage || ms < lastMs)) {
        return fail(`第 ${line} 行 App 阶段或时间无效，未生成统计。`);
      }
      if (stage === 'send') sends++;
      else app[stage].push(ms);
      if (stage === 'localVisible') visibilityDelays.push(ms - lastMs);
      lastStage = stage;
      lastMs = ms;
      continue;
    }
    if (!text.startsWith(prefix)) continue;
    let sample;
    try {
      sample = parseTiming(text.slice(prefix.length));
    } catch {
      return fail(`第 ${line} 行 [relay.timing] 格式或阶段时间无效，未生成统计。`);
    }
    const { row, times, control } = sample;
    if (!groups.has(row.timeoutMs)) groups.set(row.timeoutMs, newGroup());
    const g = groups.get(row.timeoutMs);
    g.n++;
    g.outcomes[row.outcome]++;
    if (row.issue) {
      const code = row.detail ? row.issue + '.' + row.detail : row.issue;
      g.rejections.set(code, (g.rejections.get(code) ?? 0) + 1);
    }
    if (control) {
      if (!g.controls.has(control)) g.controls.set(control, { n: 0, outcomes: counts(outcomes), headers: [] });
      const c = g.controls.get(control);
      c.n++;
      c.outcomes[row.outcome]++;
      if (row.headersMs !== null) c.headers.push(row.headersMs - row.sentMs);
    }
    g.connections[row.connection]++;
    if (row.gap !== undefined) {
      if (!g.gaps.has(row.gap)) g.gaps.set(row.gap, { n: 0, reused: 0, timeout: 0 });
      const bucket = g.gaps.get(row.gap);
      bucket.n++;
      if (row.connection === 'reused') bucket.reused++;
      if (row.outcome === 'timeout') bucket.timeout++;
    }
    if (row.sentMs !== null && row.headersMs !== null) {
      g.headersByConnection[row.connection].push(row.headersMs - row.sentMs);
    }
    if (row.reasonDropped) g.dropped++;
    g.totals.push(row.totalMs);
    g.deltas.forEach((values, i) => {
      if (times[i] !== null && times[i + 1] !== null) values.push(times[i + 1] - times[i]);
    });
    if (row.outcome === 'ok') {
      g.okTotals.push(row.totalMs);
      if (row.totalMs > 3000) g.late++;
    }
    // The first request of a new process also starts a new run.
    if (row.gap === 'first' || row.timeoutMs !== previous || row.outcome !== 'timeout') streak = 0;
    previous = row.timeoutMs;
    if (row.outcome === 'timeout') {
      g.timeoutAt[row.last]++;
      g.timeoutByConnection[row.connection]++;
      g.longest = Math.max(g.longest, ++streak);
    }
  }
  if (!groups.size && !sends) return fail('未找到 [relay.timing] 或 [Recess.timing] 记录，未生成统计。');
  if (sends) {
    console.log(`App 点击发送 ${sends} 次，无终态 ${sends - app.terminal.length} 次`);
    for (const [stage, values] of Object.entries(app)) {
      console.log(`send→${stage} (ms)`, percentiles(values));
    }
    console.log('terminal→localVisible (ms)', percentiles(visibilityDelays));
    console.log('本地方案超过 3 秒才可见（仅已观测）',
      share(app.localVisible.filter(ms => ms > 3000).length, app.localVisible.length));
  }
  if (groups.size) console.log('仅统计代理请求，ok 仍须由 App 校验。');
  for (const [timeoutMs, group] of groups) report(timeoutMs, group);
}

await main();
