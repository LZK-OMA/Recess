import { createRelay, listen } from './relay.mjs';
import { checkModel, providerFor, validateKey } from './provider.mjs';

try {
  const args = process.argv.slice(2);
  const check = args.at(-1) === '--check';
  if (check) args.pop();
  if (args.length > 1) throw new Error('用法 bash server/start.sh [tongji|deepseek] [--check]');
  const provider = providerFor(args[0]);
  const apiKey = process.env[provider.keyVariable]?.trim();
  console.log(provider.label + ' · ' + provider.baseURL + ' · ' + provider.model);
  validateKey(provider, apiKey);
  if (check) {
    console.log('正在查询模型列表，不发送留言。');
    await checkModel(provider, apiKey);
    console.log('校验通过，当前 Key 的模型列表包含 ' + provider.model + '。');
  }
  listen(createRelay({
    apiKey, providerName: provider.name,
    onFailure: message => console.error(provider.label + ' · ' + message)
  }));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
