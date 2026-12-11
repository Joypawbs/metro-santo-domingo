import test from 'node:test';
import assert from 'node:assert/strict';
import { type Deps, type Env, type Limiter, handle, memoryLimiter } from '../src/index.ts';
import { MODELS } from '../src/proxy.ts';

const KEY = 'AIzaTEST-not-a-real-key-000000000000000';
const CLIENT = '5F1B7C2E-8D3A-4B6F-9E21-0A1B2C3D4E5F';

interface Call {
  url: string;
  headers: Headers;
  body: Record<string, unknown>;
}

function setup(upstream: (call: Call) => Response | Promise<Response>, env: Env = { GEMINI_API_KEY: KEY }) {
  const calls: Call[] = [];
  const deps: Deps = {
    fetch: (async (input: RequestInfo | URL, init?: RequestInit) => {
      const call = { url: String(input), headers: new Headers(init?.headers), body: JSON.parse(String(init?.body)) };
      calls.push(call);
      return upstream(call);
    }) as typeof fetch,
    fallbackIpLimiter: memoryLimiter(100),
    fallbackClientLimiter: memoryLimiter(100),
  };
  return { calls, deps, env };
}

const geminiOk = (parts: unknown[], extra: Record<string, unknown> = {}) =>
  Response.json({ candidates: [{ content: { parts }, ...extra }] });

function post(body: unknown, headers: Record<string, string> = {}) {
  return new Request('https://proxy.example/v1/generate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Client-Id': CLIENT, 'CF-Connecting-IP': '203.0.113.7', ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

test('chat goes to Gemini with the server key and returns text, sources and model', async () => {
  const { calls, deps, env } = setup(() =>
    geminiOk([{ text: 'Toma la L2.' }], {
      groundingMetadata: { groundingChunks: [{ web: { uri: 'https://opret.gob.do', title: 'OPRET' } }] },
    }));
  const res = await handle(post({ task: 'chat', model: MODELS.grounded, prompt: 'P', system: 'S', grounding: 'search' }), env, deps);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), {
    text: 'Toma la L2.',
    links: [{ title: 'OPRET', uri: 'https://opret.gob.do' }],
    model: MODELS.grounded,
  });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, `https://generativelanguage.googleapis.com/v1beta/models/${MODELS.grounded}:generateContent`);
  assert.equal(calls[0].headers.get('x-goog-api-key'), KEY);
  assert.deepEqual(calls[0].body.tools, [{ googleSearch: {} }]);
});

test('the key never appears in any response', async () => {
  const { deps, env } = setup(() => new Response(JSON.stringify({ error: { message: `bad key ${KEY}` } }), { status: 403 }));
  const responses = [
    await handle(post({ task: 'chat', prompt: 'P' }), env, deps),
    await handle(new Request('https://proxy.example/health'), env, deps),
    await handle(post({ task: 'chat', prompt: 'P', extra: 1 }), env, deps),
  ];
  for (const r of responses) assert.ok(!(await r.text()).includes(KEY));
});

test('tts returns base64 audio and its mime type', async () => {
  const { deps, env } = setup(() => geminiOk([{ inlineData: { data: 'UklGRg==', mimeType: 'audio/L16;rate=24000' } }]));
  const res = await handle(post({ task: 'tts', prompt: 'Próxima estación' }), env, deps);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { audioBase64: 'UklGRg==', mimeType: 'audio/L16;rate=24000', model: MODELS.tts });
});

test('tts without audio is an error, not an empty success', async () => {
  const { deps, env } = setup(() => geminiOk([{ text: 'no audio' }]));
  const res = await handle(post({ task: 'tts', prompt: 'x' }), env, deps);
  assert.equal(res.status, 502);
  assert.deepEqual(await res.json(), { error: 'empty' });
});

test('maps Gemini failures to codes and never forwards Google error bodies', async () => {
  for (const [status, expected, code] of [[429, 429, 'quota'], [401, 502, 'upstream_rejected'], [503, 503, 'upstream_busy']] as const) {
    const { deps, env } = setup(() => new Response('{"error":{"message":"project 123 details"}}', { status }));
    const res = await handle(post({ task: 'chat', prompt: 'P' }), env, deps);
    assert.equal(res.status, expected);
    assert.deepEqual(await res.json(), { error: code });
  }
});

test('network failures and timeouts to Gemini read as busy', async () => {
  const { deps, env } = setup(() => { throw new DOMException('timed out', 'TimeoutError'); });
  const res = await handle(post({ task: 'chat', prompt: 'P' }), env, deps);
  assert.equal(res.status, 503);
  assert.deepEqual(await res.json(), { error: 'upstream_busy' });
});

test('without the secret it answers not_configured and does not call Gemini', async () => {
  const { calls, deps } = setup(() => geminiOk([]));
  const res = await handle(post({ task: 'chat', prompt: 'P' }), {}, deps);
  assert.equal(res.status, 503);
  assert.deepEqual(await res.json(), { error: 'not_configured' });
  assert.equal(calls.length, 0);
});

test('rejects malformed requests before calling Gemini', async () => {
  const { calls, deps, env } = setup(() => geminiOk([]));
  const cases: [Request, number][] = [
    [post({ task: 'chat', prompt: 'P' }, { 'X-Client-Id': '' }), 400],
    [post({ task: 'chat', prompt: 'P' }, { 'Content-Type': 'text/plain' }), 415],
    [post('{not json'), 400],
    [post({ task: 'chat', prompt: 'P', model: 'gemini-ultra' }), 400],
    [post({ task: 'chat', prompt: 'x'.repeat(70_000) }), 413],
    [new Request('https://proxy.example/v1/generate', { headers: { 'X-Client-Id': CLIENT } }), 405],
    [new Request('https://proxy.example/v1beta/models/x:generateContent', { method: 'POST' }), 404],
  ];
  for (const [req, status] of cases) assert.equal((await handle(req, env, deps)).status, status, req.url);
  assert.equal(calls.length, 0);
});

test('health reports whether the secret is set', async () => {
  const { deps } = setup(() => geminiOk([]));
  assert.deepEqual(await (await handle(new Request('https://proxy.example/health'), { GEMINI_API_KEY: KEY }, deps)).json(),
    { ok: true, gemini: true });
  assert.deepEqual(await (await handle(new Request('https://proxy.example/health'), {}, deps)).json(), { ok: true, gemini: false });
});

test('rate limits per install and per IP with Retry-After', async () => {
  const { calls, deps, env } = setup(() => geminiOk([{ text: 'ok' }]));
  deps.fallbackClientLimiter = memoryLimiter(2);
  deps.fallbackIpLimiter = memoryLimiter(3);
  const statuses: number[] = [];
  for (let i = 0; i < 3; i++) statuses.push((await handle(post({ task: 'chat', prompt: 'P' }), env, deps)).status);
  assert.deepEqual(statuses, [200, 200, 429]);

  // Otra instalación desde la misma IP: le queda 0 del límite por IP (3 ya usadas)
  const other = await handle(post({ task: 'chat', prompt: 'P' }, { 'X-Client-Id': 'another-install-0001' }), env, deps);
  assert.equal(other.status, 429);
  assert.equal(other.headers.get('Retry-After'), '60');
  assert.deepEqual(await other.json(), { error: 'rate_limited' });

  // Otra IP y otra instalación pasan
  const fresh = await handle(post({ task: 'chat', prompt: 'P' }, { 'X-Client-Id': 'another-install-0002', 'CF-Connecting-IP': '198.51.100.1' }), env, deps);
  assert.equal(fresh.status, 200);
  assert.equal(calls.length, 3);
});

test('prefers the Cloudflare rate limit bindings when present', async () => {
  const keys: string[] = [];
  const binding = (success: boolean): Limiter => ({ async limit({ key }) { keys.push(key); return { success }; } });
  const { deps } = setup(() => geminiOk([{ text: 'ok' }]));
  const res = await handle(post({ task: 'chat', prompt: 'P' }),
    { GEMINI_API_KEY: KEY, IP_LIMITER: binding(true), CLIENT_LIMITER: binding(false) }, deps);
  assert.equal(res.status, 429);
  assert.deepEqual(keys, ['ip:203.0.113.7', `client:${CLIENT}`]);
});

test('memory limiter resets after the window', async () => {
  let now = 0;
  const l = memoryLimiter(1, 60_000, () => now);
  assert.equal((await l.limit({ key: 'a' })).success, true);
  assert.equal((await l.limit({ key: 'a' })).success, false);
  now = 60_000;
  assert.equal((await l.limit({ key: 'a' })).success, true);
});
