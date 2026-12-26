import { readFile } from 'node:fs/promises';
import { createInterface } from 'node:readline/promises';
import { createCompletion } from './relay.mjs';

// The experiment has no HTTP listener. One deliberate command authorizes one
// fictional sample. No history, expected answers, follow-ups or free text.
export async function probeOnce(command, options, signal) {
  const match = /^SEND ([A-F]) ([358])$/.exec(command);
  if (!match || signal.aborted) return false;
  const [, id, seconds] = match;
  const file = new URL('../samples/Recess-演示样本.json', import.meta.url);
  const { scenarios } = JSON.parse(await readFile(file, 'utf8'));
  const sample = scenarios.find(item => item.id === id);
  if (!sample || sample.network === 'offline') return false;
  const scene = { 图书馆: 'library', 课间: 'classroom', 宿舍: 'dorm' }[sample.scene];
  if (!scene) return false;
  const run = createCompletion({ ...options, timeoutMs: Number(seconds) * 1000 });
  const result = await run({
    note: sample.input, minutes: sample.minutes, scene, movement: 'unspecified', sound: 'unspecified'
  }, signal);
  return result !== undefined && result.status !== 400;
}

export async function probe(options) {
  if (!process.stdin.isTTY) throw new Error('独立实验需在终端逐次确认。');
  console.error('独立实验会真实调用模型，消耗额度。仅发送虚构样本 A–F 的原话、时间、场景及未手选的离座和声音。');
  console.error('输入 SEND A 5 并回车，表示同意仅本次发送 A，最多等 5 秒。可选 3、5、8 秒。空行退出。');
  const terminal = createInterface({ input: process.stdin, output: process.stderr });
  const client = new AbortController();
  terminal.once('close', () => client.abort());
  try {
    while (!client.signal.aborted) {
      const command = await terminal.question('本次发送 > ', { signal: client.signal });
      if (!command) break;
      const sent = await probeOnce(command, options, client.signal);
      if (!sent && !client.signal.aborted) console.error('未发送，请核对命令与样本。');
    }
  } catch {
    if (!client.signal.aborted) throw new Error('独立实验未完成，请检查样本文件和终端。');
  } finally {
    terminal.close();
  }
}
