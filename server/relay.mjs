import { createServer } from 'node:http';
import { instructionFor, replyIssue, validInput } from './contract.mjs';
import { idleLimitMs, providerFor, ProviderError, readJSON, requestUpstream, statusError, TooLarge, validateKey } from './provider.mjs';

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

function rejected(code) {
  return new ProviderError('[relay.' + code + '] 模型回复未通过代理校验。');
}

async function complete(input, provider, apiKey, fetchImpl, signal, mark) {
  const options = provider.name === 'tongji'
    ? { reasoning_effort: 'none' }
    : { thinking: { type: 'disabled' }, response_format: { type: 'json_object' } };
  const response = await fetchImpl(provider.baseURL + '/chat/completions', {
    method: 'POST',
    redirect: 'error',
    signal,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + apiKey },
    body: JSON.stringify({
      model: provider.model,
      ...options,
      stream: false,
      max_tokens: 512,
      messages: [
        { role: 'system', content: instructionFor(input) },
        { role: 'user', content: JSON.stringify(input) }
      ]
    })
  }, reused => mark('sent', reused));
  signal.throwIfAborted();
  mark('headers');
  if (!response.ok) {
    await response.body?.cancel();
    throw statusError(response.status);
  }
  // Both JSON layers may contain private content, including in parser errors.
  let envelope;
  try {
    envelope = await readJSON(response.body, responseLimit, () => mark('body'));
  } catch (error) {
    throw rejected(error instanceof TooLarge ? 'response_size' : 'envelope_json');
  }
  const choice = envelope?.choices?.[0];
  if (typeof choice?.finish_reason !== 'string') throw rejected('envelope');
  if (choice.finish_reason === 'length') throw rejected('truncated');
  if (choice.finish_reason !== 'stop') throw rejected('incomplete');
  if (typeof choice.message?.content !== 'string') throw rejected('envelope');

  let reply;
  try {
    reply = JSON.parse(choice.message.content);
  } catch {
    throw rejected('content_json');
  }
  let issue = replyIssue(reply, input);
  const reasonDropped = issue === 'reason_excerpt';
  if (reasonDropped) {
    reply = { ...reply, reasonQuote: null };
    issue = replyIssue(reply, input);
  }
  mark('checked');
  if (issue) throw rejected(issue);
  return { reply, reasonDropped };
}

export function createCompletion({ apiKey, providerName = 'tongji', fetchImpl = requestUpstream,
                                   timeoutMs: defaultTimeoutMs = 2800, onFailure = () => {}, onTiming = () => {} }) {
  const provider = providerFor(providerName);
  validateKey(provider, apiKey);
  let previousEnd;
  let active = 0;
  // Only the terminal probe supplies a different window. HTTP input cannot set it.
  return async (input, client, timeoutMs = defaultTimeoutMs) => {
    if (!validInput(input) || Buffer.byteLength(JSON.stringify(input)) > requestLimit) {
      return { status: 400, body: { error: 'invalid_request' } };
    }
    if (client.aborted) return;
    const start = performance.now();
    const gap = active ? 'overlap' : intervalGroup(start, previousEnd);
    active++;
    const deadline = AbortSignal.timeout(timeoutMs);
    const signal = AbortSignal.any([client, deadline]);
    const timing = {
      outcome: 'failed', timeoutMs, connection: 'unknown', gap, last: 'start',
      sentMs: null, headersMs: null, bodyMs: null, checkedMs: null, reasonDropped: false
    };
    function mark(stage, reused) {
      if (signal.aborted || (stage === 'sent' && timing.last !== 'start')) return;
      if (stage === 'sent') timing.connection = reused ? 'reused' : 'new';
      timing.last = stage;
      timing[stage + 'Ms'] = Math.round(performance.now() - start);
    }
    // A stalled transport must not hold the client open even if it ignores
    // cancellation. No part of an incomplete or late reply is forwarded.
    const stopped = Promise.withResolvers();
    const abort = () => stopped.reject(signal.reason);
    signal.addEventListener('abort', abort, { once: true });
    try {
      const { reply, reasonDropped } = await Promise.race([
        complete(input, provider, apiKey, fetchImpl, signal, mark), stopped.promise
      ]);
      signal.throwIfAborted();
      if (performance.now() - start >= timeoutMs) throw new Error('deadline');
      timing.outcome = 'ok';
      timing.reasonDropped = reasonDropped;
      return { status: 200, body: reply };
    } catch (error) {
      // Never log or forward a provider exception, the request body or a key.
      if (client.aborted) {
        timing.outcome = 'cancelled';
        return;
      }
      if (deadline.aborted || performance.now() - start >= timeoutMs) {
        timing.outcome = 'timeout';
        onFailure('[relay.upstream_timeout] 等待模型回复超时，已取消本次请求。');
        return { status: 504, body: { error: 'timeout' } };
      }
      onFailure(error instanceof ProviderError ? error.message : '无法连接模型服务，请检查网络和平台状态。');
      return { status: 502, body: { error: 'upstream_failed' } };
    } finally {
      signal.removeEventListener('abort', abort);
      active--;
      previousEnd = performance.now();
      onTiming({ ...timing, totalMs: Math.round(previousEnd - start) });
    }
  };
}

// Elapsed between serial calls, not the age of a specific socket. Do not log
// wall times, exact idle durations, socket IDs or any identifying information.
export function intervalGroup(start, previousEnd) {
  if (previousEnd === undefined) return 'first';
  const interval = start - previousEnd;
  if (interval <= 25_000) return 'short';
  return interval <= idleLimitMs ? 'medium' : 'long';
}

export function createRelay(options) {
  const run = createCompletion(options);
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
    if (res.destroyed) return;

    const client = new AbortController();
    res.once('close', () => client.abort());
    const response = await run(input, client.signal);
    if (response) send(res, response.status, response.body);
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
