import { createRelay, listen } from './relay.mjs';
import { checkModel, providerFor, validateKey } from './provider.mjs';
import { probe } from './probe.mjs';

try {
  const args = process.argv.slice(2);
  const mode = ['--check', '--probe'].includes(args.at(-1)) ? args.pop() : undefined;
  if (args.length > 1) throw new Error('用法 bash server/start.sh [tongji|deepseek] [--check|--probe]');
  const provider = providerFor(args[0]);
  const apiKey = process.env[provider.keyVariable]?.trim();
  console.log(provider.label + ' · ' + provider.baseURL + ' · ' + provider.model);
  validateKey(provider, apiKey);
  if (mode === '--check') {
    console.log('正在查询模型列表，不发送留言。');
    await checkModel(provider, apiKey);
    console.log('校验通过，当前 Key 的模型列表包含 ' + provider.model + '。');
  }
  const options = {
    apiKey, providerName: provider.name,
    onFailure: message => console.error(provider.label + ' · ' + message),
    onTiming: timing => console.log('[relay.timing] ' + JSON.stringify(timing))
  };
  if (mode === '--probe') await probe(options);
  else listen(createRelay(options));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
