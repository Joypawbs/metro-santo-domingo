import test from 'node:test';
import assert from 'node:assert/strict';
import { askAssistantServer, classifyServerReply, sourceLabel } from './assistantSource';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const payload = { message: '¿Cuánto cuesta el Metro?', mode: 'fast' as const, userLocation: null };
const noSleep = async () => {};

test('Classifies what server.ts returns today into Gemini or local engine with a reason', () => {
  assert.deepEqual(classifyServerReply({ modelUsed: 'gemini-3.1-flash-lite' }), {
    source: 'gemini',
    model: 'gemini-3.1-flash-lite',
    cached: false,
  });
  assert.equal(classifyServerReply({ modelUsed: 'fast (cached)' }).cached, true);
  assert.equal(classifyServerReply({ modelUsed: 'local-rag-engine' }).reason, 'noKey');
  assert.equal(classifyServerReply({ modelUsed: 'local-rate-limit-fallback' }).reason, 'rateLimit');
  assert.equal(classifyServerReply({ modelUsed: 'local-rag-fallback' }).reason, 'error');
  assert.deepEqual(classifyServerReply({ source: 'local', fallbackReason: 'busy' }).reason, 'busy');
});

test('Bubble labels say who answered and why', () => {
  assert.equal(sourceLabel({ source: 'gemini' }, 'es'), 'Gemini');
  assert.equal(
    sourceLabel({ source: 'local', reason: 'offline' }, 'es'),
    'Motor local · sin conexión a internet'
  );
  assert.equal(
    sourceLabel({ source: 'local', usedLocation: true }, 'en'),
    'Local engine · using your location'
  );
});

test('Retries once on a transient 503 and then reports Gemini', async () => {
  let calls = 0;
  const result = await askAssistantServer(payload, {
    fetchImpl: async () => {
      calls++;
      return calls === 1 ? json({ error: 'busy' }, 503) : json({ reply: 'ok', modelUsed: 'gemini-3.1-flash-lite' });
    },
    isOnline: () => true,
    sleep: noSleep,
  });
  assert.equal(calls, 2);
  assert.ok(result.ok);
  assert.equal(result.source.source, 'gemini');
  assert.equal(result.attempts, 2);
});

test('Retries once when Gemini failed on the server, then keeps the honest local answer', async () => {
  let calls = 0;
  const result = await askAssistantServer(payload, {
    fetchImpl: async () => {
      calls++;
      return json({ reply: 'local', modelUsed: 'local-rag-fallback' });
    },
    isOnline: () => true,
    sleep: noSleep,
  });
  assert.equal(calls, 2);
  assert.ok(result.ok);
  assert.deepEqual([result.source.source, result.source.reason], ['local', 'error']);
});

test('Does not retry when Gemini is not configured, nor when offline', async () => {
  let calls = 0;
  const noKey = await askAssistantServer(payload, {
    fetchImpl: async () => {
      calls++;
      return json({ reply: 'local', modelUsed: 'local-rag-engine' });
    },
    isOnline: () => true,
    sleep: noSleep,
  });
  assert.equal(calls, 1);
  assert.ok(noKey.ok && noKey.source.reason === 'noKey');

  const offline = await askAssistantServer(payload, {
    fetchImpl: async () => {
      calls++;
      return json({});
    },
    isOnline: () => false,
    sleep: noSleep,
  });
  assert.equal(calls, 1);
  assert.deepEqual(offline, { ok: false, reason: 'offline', attempts: 0 });
});

test('Network failures retry and end as a network fallback, 401 does not retry', async () => {
  let calls = 0;
  const net = await askAssistantServer(payload, {
    fetchImpl: async () => {
      calls++;
      throw new TypeError('Failed to fetch');
    },
    isOnline: () => true,
    sleep: noSleep,
  });
  assert.equal(calls, 2);
  assert.deepEqual(net, { ok: false, reason: 'network', attempts: 2 });

  calls = 0;
  const rejected = await askAssistantServer(payload, {
    fetchImpl: async () => {
      calls++;
      return json({}, 401);
    },
    isOnline: () => true,
    sleep: noSleep,
  });
  assert.equal(calls, 1);
  assert.deepEqual(rejected, { ok: false, reason: 'rejected', attempts: 1 });
});
