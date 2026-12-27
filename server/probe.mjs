import { readFile } from 'node:fs/promises';
import { createInterface } from 'node:readline/promises';
import { createCompletion } from './relay.mjs';

// One exact command authorizes one fictional sample. Never copy free text
// into a receipt, and never infer which variant ran from a prewritten plan.
export function parseProbeCommand(command) {
  if (typeof command !== 'string') return null;
  const match = /^SEND ([A-F]) ([358])(?: (R6|R7|RULES|EXAMPLE))?$/.exec(command);
  if (!match) return null;
  const [, id, seconds, variant] = match;
  return { id, timeoutMs: Number(seconds) * 1000, variant, command };
}

// Historical logs had no command receipts. Check a new receipt against
// the actual window and send event before using it to label a measurement.
export function probeFromTiming({ probe, timeoutMs, sentMs }) {
  if (probe === undefined) return null;
  const experiment = parseProbeCommand(probe?.command);
  const sentAt = probe?.sentAt;
  if (!experiment || experiment.timeoutMs !== timeoutMs || !Number.isSafeInteger(sentMs) || sentMs < 0 ||
      typeof sentAt !== 'string' || new Date(sentAt).toISOString() !== sentAt) throw new Error();
  return experiment;
}

export async function probeOnce(command, run, signal) {
  const experiment = parseProbeCommand(command);
  if (!experiment || signal.aborted) return false;
  const file = new URL('../samples/Recess-演示样本.json', import.meta.url);
  const { scenarios } = JSON.parse(await readFile(file, 'utf8'));
  const sample = scenarios.find(item => item.id === experiment.id);
  if (!sample || sample.network === 'offline') return false;
  const scene = { 图书馆: 'library', 课间: 'classroom', 宿舍: 'dorm' }[sample.scene];
  if (!scene) return false;
  const result = await run({
    note: sample.input, minutes: sample.minutes, scene, movement: 'unspecified', sound: 'unspecified'
  }, signal, experiment);
  return result !== undefined && result.status !== 400;
}

export async function probe(options) {
  if (!process.stdin.isTTY) throw new Error('独立实验需在终端逐次确认。');
  const run = createCompletion(options);
  console.error('独立实验会真实调用模型，消耗额度。仅发送虚构样本 A–F 的原话、时间、场景及未手选的离座和声音。');
  console.error('输入 SEND A 5 并回车，表示同意仅本次发送 A，最多等 5 秒。可选 3、5、8 秒。空行退出。');
  console.error('默认使用生产版九字段提示。八字段历史对照可加 R6（原版）、RULES（只改规则）、EXAMPLE（只改示例）或 R7（两者均改）。实验日志记录实发命令及 UTC 时刻。');
  const terminal = createInterface({ input: process.stdin, output: process.stderr });
  const client = new AbortController();
  terminal.once('close', () => client.abort());
  try {
    while (!client.signal.aborted) {
      const command = await terminal.question('本次发送 > ', { signal: client.signal });
      if (!command) break;
      const sent = await probeOnce(command, run, client.signal);
      if (!sent && !client.signal.aborted) console.error('未发送，请核对命令与样本。');
    }
  } catch {
    if (!client.signal.aborted) throw new Error('独立实验未完成，请检查样本文件和终端。');
  } finally {
    terminal.close();
  }
}
