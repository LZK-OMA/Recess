import { createServer } from 'node:http';
import { instruction, validInput, validReply } from './contract.mjs';

const endpoint = 'https://api.deepseek.com/chat/completions';
const requestLimit = 8192;
const responseLimit = 65536;

function send(res, status, value) {
  if (res.destroyed || res.writableEnded) return;
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Connection': 'close'
  });
  res.end(JSON.stringify(value));
}

class TooLarge extends Error {}

async function readJSON(stream, limit) {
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

async function complete(input, apiKey, fetchImpl, signal) {
  const response = await fetchImpl(endpoint, {
    method: 'POST',
    redirect: 'error',
    signal,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + apiKey },
    body: JSON.stringify({
      model: 'deepseek-flash',
      thinking: { type: 'disabled' },
      response_format: { type: 'json_object' },
      stream: false,
      max_tokens: 512,
      messages: [
        { role: 'system', content: instruction },
        { role: 'user', content: JSON.stringify(input) }
      ]
    })
  });
  if (!response.ok) {
    await response.body?.cancel();
    return null;
  }
  const envelope = await readJSON(response.body, responseLimit);
  const choice = envelope.choices?.[0];
  if (choice?.finish_reason !== 'stop' || typeof choice.message?.content !== 'string') return null;
  const reply = JSON.parse(choice.message.content);
  return validReply(reply, input) ? reply : null;
}

export function createRelay({ apiKey, fetchImpl = fetch, timeoutMs = 2800 }) {
  if (!apiKey?.trim()) throw new Error('缺少 DEEPSEEK_API_KEY');
  const server = createServer({
    headersTimeout: 3000, requestTimeout: 5000, connectionsCheckingInterval: 1000
  }, async (req, res) => {
    const headers = req.headers;
    if (headers.host !== '127.0.0.1:' + req.socket.localPort ||
        headers.origin !== undefined || headers['sec-fetch-site'] !== undefined) {
      return send(res, 403, { error: 'forbidden' });
    }
    if (req.url !== '/v1/rest') return send(res, 404, { error: 'not_found' });
    if (req.method !== 'POST') return send(res, 405, { error: 'method_not_allowed' });
    if (!/^application\/json(?:\s*;\s*charset\s*=\s*utf-8)?$/i.test(headers['content-type']) ||
        headers['content-encoding'] !== undefined) {
      return send(res, 415, { error: 'unsupported_media_type' });
    }

    let input;
    try {
      if (Number(headers['content-length']) > requestLimit) throw new TooLarge();
      // Leave the socket intact long enough to return a 413 for chunked bodies.
      input = await readJSON(req.iterator({ destroyOnReturn: false }), requestLimit);
    } catch (error) {
      return send(res, error instanceof TooLarge ? 413 : 400, { error: 'invalid_request' });
    }
    if (!validInput(input)) return send(res, 400, { error: 'invalid_request' });
    if (res.destroyed) return;

    const client = new AbortController();
    res.once('close', () => client.abort());
    const deadline = AbortSignal.timeout(timeoutMs);
    const signal = AbortSignal.any([client.signal, deadline]);
    try {
      const reply = await complete(input, apiKey, fetchImpl, signal);
      signal.throwIfAborted();
      if (reply) return send(res, 200, reply);
    } catch {
      // Never log or forward a provider exception, the request body or a key.
      if (client.signal.aborted) return;
      if (deadline.aborted) return send(res, 504, { error: 'timeout' });
    }
    send(res, 502, { error: 'upstream_failed' });
  });
  server.maxConnections = 8;
  return server;
}

export function listen(server) {
  server.on('error', () => {
    console.error('无法在本机启动 Recess 服务，请检查端口 8787 是否可用。');
    process.exitCode = 1;
  });
  server.listen(8787, '127.0.0.1', () => {
    console.log('Recess 已监听 http://127.0.0.1:8787/v1/rest');
  });
}
