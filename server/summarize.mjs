// One serial relay session on stdin. Keep only anonymous counts and timings.
import { createInterface } from 'node:readline';

const prefix = '[relay.timing]';
const outcomes = ['ok', 'timeout', 'failed', 'cancelled'];
const connections = ['new', 'reused', 'unknown'];
const stages = ['start', 'sent', 'headers', 'body', 'checked'];
const counts = keys => Object.fromEntries(keys.map(key => [key, 0]));
const millis = value => Number.isSafeInteger(value) && value >= 0;

function parseTiming(text) {
  const row = JSON.parse(text);
  const last = stages.indexOf(row.last);
  if (!outcomes.includes(row.outcome) || !connections.includes(row.connection) ||
      !millis(row.timeoutMs) || !row.timeoutMs || !millis(row.totalMs) ||
      typeof row.reasonDropped !== 'boolean' || last < 0 ||
      (row.outcome === 'ok' && row.last !== 'checked')) throw new Error();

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
  return { row, times };
}

function newGroup() {
  return {
    n: 0, longest: 0, late: 0, dropped: 0,
    outcomes: counts(outcomes), connections: counts(connections),
    timeoutAt: counts(stages), timeoutByConnection: counts(connections),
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
  console.log('连接', breakdown(g.connections, g.n));
  console.log(`最长连续超时 ${g.longest} 次`);
  if (g.outcomes.timeout) {
    console.log('超时前最后完成阶段', breakdown(g.timeoutAt, g.outcomes.timeout));
    console.log('各类连接超时率', connections.filter(key => g.connections[key])
      .map(key => `${key} ${share(g.timeoutByConnection[key], g.connections[key])}`).join('  '));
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
  let line = 0, streak = 0, previous;
  for await (const raw of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
    line++;
    const text = raw.trimStart();
    if (!text.startsWith(prefix)) continue;
    let sample;
    try {
      sample = parseTiming(text.slice(prefix.length));
    } catch {
      return fail(`第 ${line} 行 [relay.timing] 格式或阶段时间无效，未生成统计。`);
    }
    const { row, times } = sample;
    if (!groups.has(row.timeoutMs)) groups.set(row.timeoutMs, newGroup());
    const g = groups.get(row.timeoutMs);
    g.n++;
    g.outcomes[row.outcome]++;
    g.connections[row.connection]++;
    if (row.reasonDropped) g.dropped++;
    g.totals.push(row.totalMs);
    g.deltas.forEach((values, i) => {
      if (times[i] !== null && times[i + 1] !== null) values.push(times[i + 1] - times[i]);
    });
    if (row.outcome === 'ok') {
      g.okTotals.push(row.totalMs);
      if (row.totalMs > 3000) g.late++;
    }
    // Switching the wait window interrupts a run of consecutive timeouts.
    if (row.timeoutMs !== previous || row.outcome !== 'timeout') streak = 0;
    previous = row.timeoutMs;
    if (row.outcome === 'timeout') {
      g.timeoutAt[row.last]++;
      g.timeoutByConnection[row.connection]++;
      g.longest = Math.max(g.longest, ++streak);
    }
  }
  if (!groups.size) return fail('未找到 [relay.timing] 记录，未生成统计。');
  console.log('仅统计代理请求，ok 仍须由 App 校验。');
  for (const [timeoutMs, group] of groups) report(timeoutMs, group);
}

await main();
