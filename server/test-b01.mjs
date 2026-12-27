// Mac, ordinary Debug only. The operator controls Home and Notification Center.
// simctl captures the named simulator only. Never clear notices or stop an app.
import { execFile } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { appendFile, mkdir, mkdtemp, readFile, stat } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';
import { promisify } from 'node:util';

const bundle = 'com.lzkoma.Recess';
const run = promisify(execFile);
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const check = (condition, message) => { if (!condition) throw new Error(message); };

// Only copy known fields to the evidence directory. "removeRequested" records
// an API call, not a guarantee that the OS cancelled or delivered a notice.
function parse(text) {
  const lines = text.trimEnd().split('\n');
  check(lines.shift() === 'ready', '未收到普通 Debug 启动标记。');
  return lines.map(line => {
    const m = /^(scheduled silent=true generic=true once=true|background|active|removeRequested) remainingMs=(-?\d{1,9})$/.exec(line);
    check(m, '通知内容、静音、单次发送配置或诊断格式异常。');
    return { kind: m[1].split(' ')[0], left: Number(m[2]) };
  });
}

function verify(events, early) {
  const scheduled = events.filter(e => e.kind === 'scheduled');
  check(scheduled.length === 1, '发生了额外调度，请核对旧会话或重复启动。');
  const phases = events.filter(e => e.kind !== 'removeRequested' && e.kind !== 'scheduled');
  const removed = events.find(e => e.kind === 'removeRequested');
  if (early) {
    check(removed && removed.left > 0 && removed.left >= phases[0]?.left,
      '未记录到切后台前的提前结束撤销请求。');
  } else {
    check(!removed || removed.left <= 0, '自然到点前出现撤销请求。');
    check(phases[0]?.kind === 'background' && phases[0].left > 60000 &&
      phases[1]?.kind === 'active' && Math.abs(phases[1].left - 50000) <= 5000,
    '未在首段进入后台并于约第 70 秒恢复。');
  }
  const tail = phases.slice(early ? 0 : 2);
  check(tail.length === 2 && tail[0].kind === 'background' && tail[0].left > 0 &&
    tail[1].kind === 'active' && tail[1].left <= -10000,
  '未保持后台跨过原截止时刻，或在取证完成前返回了 App。');
}

// Inject the simulator and clock so the exact workflow can be tested offline.
export async function measure(mode, { launch, trace, shot, log, now, wait }) {
  const early = mode === 'early';
  const duration = early ? 60 : 120;
  const pid = await launch(true);
  const started = now();
  const poll = async (read, limit, message) => {
    while (now() - started < limit) {
      const value = await read();
      if (value) return value;
      await wait(150);
    }
    throw new Error(message);
  };
  await poll(trace, 15000, '未收到启动标记。请手动退出旧进程，确认使用普通 Debug。');
  await log('仅用虚构便签。开启到点提醒并允许通知，保持 App 在前台。请在五分钟内开始。');
  await log(early ? '选 1 分钟，开始后先等提前结束提示。' :
    '选图书馆、2 分钟、眼睛酸和坐久了。开始后先等切后台提示。');
  const first = await poll(async () => parse(await trace())[0], 300000, '等待实际通知调度超时。');
  const elapsed = duration * 1000 - first.left;
  check(first.kind === 'scheduled' && elapsed >= 0 && elapsed <= 4000,
    '发现旧会话、时长不符或调度过迟。');
  const origin = now() - elapsed;
  const stamp = () => Math.round(now() - origin);
  const at = async sec => {
    await wait(Math.max(0, sec * 1000 - stamp()));
    check(Math.abs(stamp() - sec * 1000) <= 2500, '时间窗口已错过，请核对模拟器与 Mac 休眠状态。');
  };
  const picture = async (sec, label) => {
    await at(sec);
    const t = stamp();
    await shot(label);
    await log(`+${t} ms → +${stamp()} ms  ${label}.png`);
  };
  const resume = async sec => {
    await at(sec);
    check(await launch(false) === pid, '检测到进程重启，无法证明原会话恢复。');
    await log(`+${stamp()} ms  已请求激活同一进程`);
  };
  await picture(4, '01-start');
  if (early) {
    await log('请立即点「提前结束」，停在结束页，先不要退出。');
    await picture(17, '02-early');
  } else {
    await log('请打开任务切换器，保持 Recess 卡片可见，等下一条提示。');
    await picture(18, '02-switcher');
    await log('请回到 iOS 主屏并等待，第 70 秒脚本会激活原 App。');
    await resume(70);
    await picture(72, '03-second-step');
  }
  await log('立即回到 iOS 主屏。不要点通知，保持解锁，等提示后再展开通知中心。');
  await picture(duration - 10, '04-before-deadline');
  await picture(duration + 2, '05-after-deadline');
  await log('现在从屏幕顶部偏左下拉通知中心，保持展开。不要清除或点通知。');
  await picture(duration + 10, '06-notifications');
  await log('请收起通知中心并停在主屏，脚本将激活原 App。');
  await resume(duration + 17);
  await picture(duration + 20, '07-result');
  const data = (await trace()).trimEnd();
  const events = parse(data);
  await log(data);
  verify(events, early);
  await log('待人工核对。检查 06 是否为通知中心，并对照连续录屏、原截止时间与结束页。' +
    (early ? '应无新提醒。' : '应只有一条「休息时间到了」，无留言。') + '缺少证据记未测。');
}

async function main([udid, mode, out, ...extra]) {
  check(uuid.test(udid) && ['natural', 'early'].includes(mode) && out && !extra.length,
    '用法：node server/test-b01.mjs <专用模拟器完整 UDID> natural|early <输出目录>');
  check(process.platform === 'darwin', '需要已启动专用模拟器的 Mac。');
  const root = resolve(out);
  await mkdir(root, { recursive: true });
  const dir = await mkdtemp(join(root, 'B01-' + mode + '-'));
  console.log(dir);
  const token = randomUUID().toUpperCase();
  const log = async message => {
    console.log(message);
    await appendFile(join(dir, 'events.log'), message + '\n');
  };
  const sim = async (args, start = false) => {
    const env = { ...process.env };
    if (start) env.SIMCTL_CHILD_RECESS_B01 = token;
    const { stdout } = await run('xcrun', ['simctl', ...args], { env, timeout: 10000 });
    return stdout.trim();
  };
  let marker;
  const launch = async start => {
    const info = await sim(['launch', udid, bundle], start);
    const pid = /^com\.lzkoma\.Recess: (\d+)$/m.exec(info)?.[1];
    check(pid, '未读到模拟器进程号。');
    if (start) {
      const container = await sim(['get_app_container', udid, bundle, 'data']);
      check(container.startsWith('/'), '找不到 App 数据目录。');
      marker = join(container, 'Library', 'Caches', `recess-b01-${token}.log`);
    }
    return pid;
  };
  const trace = () => readFile(marker, 'utf8').catch(error => {
    if (error.code === 'ENOENT') return '';
    throw error;
  });
  try {
    await measure(mode, {
      launch, trace, log, now: () => performance.now(), wait: sleep,
      shot: async name => {
        const path = join(dir, name + '.png');
        await sim(['io', udid, 'screenshot', path]);
        check((await stat(path)).size > 0, '截图为空。');
      }
    });
  } catch (error) {
    const reason = error.code ? '请检查 Xcode、模拟器、普通 Debug 安装及输出目录。' : error.message;
    await log('未完成。' + reason);
    throw new Error('已保留已有证据。');
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href &&
    !(process.env.NODE_TEST_CONTEXT && process.argv.length === 2)) {
  main(process.argv.slice(2)).catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
