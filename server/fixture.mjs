// Explicit loopback fixture for Swift integration tests. No provider calls.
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

// Select by the exact fictional input, never by request order. Restarting a
// test or cancelling an earlier request cannot change the next case.
function delayedCase({ note, minutes, correction }) {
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
const fetchImpl = async (_, { body, signal }) => {
  const [ms, reply] = delays
    ? delayedCase(JSON.parse(JSON.parse(body).messages[1].content))
    : [0, sampleA];
  if (delays) console.log(`[fixture] delayMs=${ms}`);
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
  onTiming: delays ? ({ outcome, headersMs, checkedMs, totalMs }) => {
    console.log(`[fixture.timing] outcome=${outcome} headersMs=${headersMs} checkedMs=${checkedMs} totalMs=${totalMs}`);
  } : undefined
});
server.listen(18787, '127.0.0.1', () => {
  const mode = delays ? 'A/C 延迟测试' : '样本 A';
  console.log(`测试服务已监听 http://127.0.0.1:18787/v1/rest，${mode}，不访问 DeepSeek。`);
});
