// Explicit loopback fixture for Swift integration tests. No provider calls.
import { AsyncLocalStorage } from 'node:async_hooks';
import { setTimeout as delay } from 'node:timers/promises';
import { createRelay } from './relay.mjs';

const sampleA = {
  plans: ['quiet'], progress: '接口有 10 条', nextAction: '看看筛完剩几条',
  need: 'tired', movement: 'stay', wantsGuide: null, minutes: null, reasonQuote: '可电脑没人看'
};
const sampleC = {
  plans: ['walk'], progress: null, nextAction: '接着看教材第 42 页图 3 下面那段',
  need: 'stiff', movement: 'walk', wantsGuide: null, minutes: null, reasonQuote: null
};
const studyNote = '盯着屏幕坐了两个小时，眼睛酸，肩膀也有点僵。想走走，可电脑没人看。在座位上活动一下也行。登录页面写好了，回来继续调试登录接口。';
const sampleV06 = {
  plans: ['ease', 'quiet'], progress: '登录页面写好了', nextAction: '继续调试登录接口',
  need: 'stiff', movement: 'stay', wantsGuide: null, minutes: null, reasonQuote: null,
  schedule: [{ plan: 'ease', minutes: 1 }, { plan: 'view', minutes: 2 }, { plan: 'quiet', minutes: 2 }]
};

function instantCase({ note, minutes, correction }) {
  if (note === '脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。' &&
      minutes === 3 && correction === undefined) return sampleA; // legacy, no schedule
  if (note === '只想安静。回来核对目录。' && correction === undefined) {
    return {
      plans: ['quiet'], progress: null, nextAction: '核对目录', need: 'quiet',
      movement: null, wantsGuide: false, minutes: null, reasonQuote: null,
      schedule: [{ plan: 'quiet', minutes }]
    };
  }
  if (note === '坐久了，眼睛酸，想原地舒展。刚写好摘要，回来核对目录。' && minutes === 10 &&
      (correction === undefined || correction === '只剩两分钟，不能离座。')) {
    return {
      plans: ['ease', 'quiet'], progress: '刚写好摘要', nextAction: '核对目录',
      need: correction ? null : 'stiff', movement: 'stay', wantsGuide: null,
      minutes: correction ? 2 : null, reasonQuote: null,
      schedule: correction
        ? [{ plan: 'ease', minutes: 1 }, { plan: 'view', minutes: 1 }]
        : [{ plan: 'ease', minutes: 1 }, { plan: 'view', minutes: 2 }, { plan: 'quiet', minutes: 7 }]
    };
  }
  throw new Error('Unknown fixture input');
}

// Select by the exact fictional input, never by request order. Restarting a
// test or cancelling an earlier request cannot change the next case.
function delayedCase({ note, minutes, correction, scene }) {
  // Synthetic failures: Swift must reject the missing sound veto, while
  // the relay itself must reject an unknown candidate before it reaches Swift.
  if (note === studyNote && minutes === 5) {
    if (correction === undefined) return [0, sampleV06, 'v06-initial'];
    if (correction === '我不想动了，只想安静坐着') {
      return [0, { ...sampleV06, plans: ['quiet'], need: 'quiet', wantsGuide: null,
        schedule: [{ plan: 'quiet', minutes: 5 }] }, 'v06-correction'];
    }
  }
  if (note === '眼睛酸，肩膀有点僵。想走走，可电脑没人看。刚写好报告，回来检查图表。' &&
      scene === 'study' && minutes === 15 && correction === undefined) {
    return [0, {
      plans: ['ease', 'stay'], progress: '刚写好报告', nextAction: '检查图表',
      need: 'stiff', movement: 'stay', wantsGuide: null, minutes: null, reasonQuote: null,
      schedule: [{ plan: 'ease', minutes: 2 }, { plan: 'view', minutes: 3 }, { plan: 'quiet', minutes: 10 }]
    }, 's15-invalid'];
  }
  if (note === '脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。' &&
      minutes === 3 && correction === undefined) return [5000, sampleA];
  if (note === '坐久了有点僵，能出去走两步。回来接着看教材第 42 页图 3 下面那段。') {
    if (minutes === 5 && correction === undefined) return [2800, sampleC];
    if (minutes === 5 && correction === '只剩三分钟。') {
      return [0, { ...sampleC, need: null, movement: null, minutes: 3 }];
    }
    if (minutes === 3 && correction === '只剩一分钟，也不能出去了。') {
      return [8000, { ...sampleC, plans: ['ease'], need: null, movement: 'stay', minutes: 1 }];
    }
  }
  throw new Error('Unknown fixture input');
}

const delays = process.argv[2] === '--delays';
if (process.argv.length !== (delays ? 3 : 2)) throw new Error('Usage: node server/fixture.mjs [--delays]');
const fixtureRequest = new AsyncLocalStorage();
const fetchImpl = async (_, { body, signal }) => {
  const input = JSON.parse(JSON.parse(body).messages[1].content);
  const [ms, reply, review] = delays ? delayedCase(input) : [0, instantCase(input)];
  if (review) fixtureRequest.getStore().review = review;
  else if (delays) console.log(`[fixture] delayMs=${ms}`);
  // Constructing Node's first Response lazily loads the Fetch implementation.
  // Prepare it during the simulated wait. Always wait the full configured delay
  // before handing anything to the relay for its normal validation.
  const wait = ms ? delay(ms, undefined, { signal }) : null;
  const response = Response.json({
    choices: [{ finish_reason: 'stop', message: { content: JSON.stringify(reply) } }]
  });
  if (wait) await wait;
  return response;
};

// Only this mock outlives the App deadline. Production retains its 2.8 s cap.
const server = createRelay({
  apiKey: 'fixture-only', fetchImpl, timeoutMs: delays ? 10000 : undefined,
  onTiming: delays ? ({ outcome, issue, detail, headersMs, checkedMs, totalMs }) => {
    const { review } = fixtureRequest.getStore();
    if (review) {
      // Only count the case once the real relay validator has delivered
      // the expected outcome. An unrelated HTTP 502 must fail the test.
      const matched = review === 's15-invalid'
        ? outcome === 'failed' && issue === 'plans' && detail === 'unknown'
        : outcome === 'ok';
      if (matched) console.log(`[fixture] review=${review}`);
      return;
    }
    console.log(`[fixture.timing] outcome=${outcome} headersMs=${headersMs} checkedMs=${checkedMs} totalMs=${totalMs}`);
  } : undefined
});
// A cancelled delay can finish while the next request is being reviewed.
// Associate only its fixed case label with each request, never its text.
if (delays) server.prependListener('request', () => fixtureRequest.enterWith({}));
server.listen(18787, '127.0.0.1', () => {
  const mode = delays ? 'A/C 延迟与 V06/S15 校验测试' : '样本 A 与 1～30 分钟分段测试';
  console.log(`测试服务已监听 http://127.0.0.1:18787/v1/rest，${mode}，不访问 DeepSeek。`);
});
