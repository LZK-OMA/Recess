import { createRelay, listen } from './relay.mjs';

const apiKey = process.env.DEEPSEEK_API_KEY?.trim();
if (!apiKey) {
  console.error('未设置 DEEPSEEK_API_KEY。请运行 bash server/start.sh。');
  process.exitCode = 1;
} else {
  listen(createRelay({ apiKey }));
}
