// The Mac operator selects the destination. Neither the iOS request nor the
// model output may choose a URL, a credential or a second provider to retry.
const tongji = Object.freeze({
  name: 'tongji', label: '同济大学人工智能服务平台',
  baseURL: 'https://agi.tongji.edu.cn/v1', model: 'DeepSeek-V4.1-Flash',
  keyVariable: 'TONGJI_API_KEY'
});
const deepseek = Object.freeze({
  name: 'deepseek', label: 'DeepSeek 官方',
  baseURL: 'https://api.deepseek.com', model: 'deepseek-flash',
  keyVariable: 'DEEPSEEK_API_KEY'
});

export function providerFor(name = 'tongji') {
  if (name === 'tongji') return tongji;
  if (name === 'deepseek') return deepseek;
  throw new Error('平台只能选 tongji 或 deepseek。');
}

export function validateKey(provider, key) {
  if (provider !== tongji && provider !== deepseek) throw new Error('未识别的平台。');
  if (typeof key !== 'string' || !key.trim()) throw new Error('缺少 ' + provider.keyVariable);
  if (!/^[!-~]+$/.test(key)) throw new Error('请只粘贴 Key 本身，不要附带空格、Bearer 或换行。');
}

// Only fixed messages and numeric status codes may reach the terminal.
export class ProviderError extends Error {}

export function statusError(status) {
  const hints = {
    400: '请求参数不被接受，请检查所选模型的接口格式。',
    401: '认证失败，请检查 Key 是否由当前平台签发、是否已失效。',
    402: '额度或余额不足，请检查当前平台的套餐。',
    403: '访问被拒绝，请检查模型权限及平台的网络要求。',
    404: '未找到接口或模型，请核对平台和模型 ID。',
    422: '模型不支持当前请求参数。',
    429: '请求受限，请检查调用频率和额度。'
  };
  return new ProviderError('HTTP ' + status + ' · ' + (hints[status] ?? '上游请求失败。'));
}

export async function readJSON(stream, limit) {
  const chunks = [];
  let size = 0;
  for await (const chunk of stream) {
    size += chunk.byteLength;
    if (size > limit) throw new TooLarge();
    chunks.push(chunk);
  }
  const bytes = Buffer.concat(chunks, size);
  return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
}

export class TooLarge extends Error {}

// Opt-in diagnostic: check the exact advertised model ID without generating
// text or using a student's note. This does not prove a completion will work.
export async function checkModel(provider, apiKey, fetchImpl = fetch) {
  validateKey(provider, apiKey);
  const signal = AbortSignal.timeout(8000);
  try {
    const response = await fetchImpl(provider.baseURL + '/models', {
      method: 'GET', redirect: 'error', signal,
      headers: { Authorization: 'Bearer ' + apiKey, Accept: 'application/json' }
    });
    if (!response.ok) {
      await response.body?.cancel();
      throw statusError(response.status);
    }
    const list = await readJSON(response.body, 256 * 1024);
    if (!Array.isArray(list?.data)) throw new ProviderError('平台未返回有效的模型列表。');
    if (!list.data.some(entry => entry?.id === provider.model)) {
      throw new ProviderError('模型列表里没有 ' + provider.model + '，请核对套餐权限和模型 ID。');
    }
  } catch (error) {
    if (error instanceof ProviderError) throw error;
    throw new ProviderError(signal.aborted ? '查询模型列表超时。' : '无法读取模型列表，请检查平台连接和网络环境。');
  }
}
