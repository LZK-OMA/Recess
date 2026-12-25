// Explicit loopback fixture for the Swift integration test. No provider calls.
import { createRelay } from './relay.mjs';

const reply = {
  plans: ['quiet'], progress: '接口有 10 条', nextAction: '看看筛完剩几条',
  need: 'tired', movement: 'stay', wantsGuide: null, minutes: null, reasonQuote: '可电脑没人看'
};
const fetchImpl = async () => Response.json({
  choices: [{ finish_reason: 'stop', message: { content: JSON.stringify(reply) } }]
});

const server = createRelay({ apiKey: 'fixture-only', fetchImpl });
server.listen(18787, '127.0.0.1', () => {
  console.log('测试服务已监听 http://127.0.0.1:18787/v1/rest，仅返回虚构样本 A，不访问 DeepSeek。');
});
