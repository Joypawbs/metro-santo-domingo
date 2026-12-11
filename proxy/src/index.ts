/**
 * Proxy de Gemini para la app de iOS (Cloudflare Worker). La clave GEMINI_API_KEY vive solo
 * aquí, como secreto del Worker; la app nunca la ve.
 *
 *   GET  /health       → { ok, gemini } (si el secreto está puesto; nunca la clave)
 *   POST /v1/generate  → { text, links, model } o, para tts, { audioBase64, mimeType, model }
 *
 * Cada POST pasa por dos límites por minuto: por IP y por instalación (cabecera X-Client-Id,
 * un UUID aleatorio que guarda la app).
 */
import {
  LIMITS,
  type ProxyErrorCode,
  buildGeminiBody,
  isValidClientId,
  mapUpstreamStatus,
  parseRequest,
  summarizeGemini,
} from './proxy.ts';

/** La forma del binding de Rate Limiting de Workers ([[ratelimits]] en wrangler.toml) */
export interface Limiter {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
  GEMINI_API_KEY?: string;
  IP_LIMITER?: Limiter;
  CLIENT_LIMITER?: Limiter;
}

export interface Deps {
  fetch: typeof fetch;
  /** Si falta un binding (p. ej. en pruebas), un límite en memoria del isolate */
  fallbackIpLimiter: Limiter;
  fallbackClientLimiter: Limiter;
}

const GEMINI_BASE = 'https://generativelanguage.googleapis.com/v1beta/models';
const UPSTREAM_TIMEOUT_MS = 25_000;

export function memoryLimiter(limit: number, periodMs = 60_000, now = () => Date.now()): Limiter {
  const windows = new Map<string, { start: number; count: number }>();
  return {
    async limit({ key }) {
      const t = now();
      const w = windows.get(key);
      if (!w || t - w.start >= periodMs) {
        if (windows.size > 10_000) windows.clear();
        windows.set(key, { start: t, count: 1 });
        return { success: true };
      }
      w.count++;
      return { success: w.count <= limit };
    },
  };
}

const defaultDeps: Deps = {
  fetch: (...args) => fetch(...args),
  fallbackIpLimiter: memoryLimiter(40),
  fallbackClientLimiter: memoryLimiter(20),
};

const json = (status: number, data: unknown, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', ...headers },
  });

const error = (status: number, code: ProxyErrorCode, detail?: string, headers?: Record<string, string>) =>
  json(status, detail ? { error: code, detail } : { error: code }, headers);

export async function handle(request: Request, env: Env, deps: Deps = defaultDeps): Promise<Response> {
  const url = new URL(request.url);

  if (url.pathname === '/health') {
    if (request.method !== 'GET') return json(405, { error: 'method_not_allowed' }, { Allow: 'GET' });
    return json(200, { ok: true, gemini: !!env.GEMINI_API_KEY });
  }
  if (url.pathname !== '/v1/generate') return json(404, { error: 'not_found' });
  if (request.method !== 'POST') return json(405, { error: 'method_not_allowed' }, { Allow: 'POST' });

  const clientId = request.headers.get('X-Client-Id');
  if (!isValidClientId(clientId)) return error(400, 'bad_request', 'X-Client-Id header is required');

  const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
  const ipOk = await (env.IP_LIMITER ?? deps.fallbackIpLimiter).limit({ key: `ip:${ip}` });
  const clientOk = ipOk.success
    && (await (env.CLIENT_LIMITER ?? deps.fallbackClientLimiter).limit({ key: `client:${clientId}` })).success;
  if (!ipOk.success || !clientOk) return error(429, 'rate_limited', undefined, { 'Retry-After': '60' });

  if (!(request.headers.get('Content-Type') ?? '').toLowerCase().startsWith('application/json')) {
    return error(415, 'bad_request', 'Content-Type must be application/json');
  }
  const declared = Number(request.headers.get('Content-Length') ?? '0');
  if (declared > LIMITS.body) return error(413, 'bad_request', 'body too large');
  const raw = await request.text();
  if (raw.length > LIMITS.body) return error(413, 'bad_request', 'body too large');

  let body: unknown;
  try {
    body = JSON.parse(raw);
  } catch {
    return error(400, 'bad_request', 'invalid JSON');
  }
  const parsed = parseRequest(body);
  if (!parsed.ok) return error(400, 'bad_request', parsed.error);
  const req = parsed.value;

  const key = env.GEMINI_API_KEY;
  if (!key) return error(503, 'not_configured');

  let upstream: Response;
  try {
    upstream = await deps.fetch(`${GEMINI_BASE}/${req.model}:generateContent`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
      body: JSON.stringify(buildGeminiBody(req)),
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
    });
  } catch {
    return error(503, 'upstream_busy');
  }
  if (!upstream.ok) {
    const mapped = mapUpstreamStatus(upstream.status, await upstream.text().catch(() => ''));
    console.log(`gemini model=${req.model} task=${req.task} status=${upstream.status}`);
    return error(mapped.status, mapped.error);
  }

  let root: unknown;
  try {
    root = await upstream.json();
  } catch {
    return error(502, 'upstream_error');
  }
  const out = summarizeGemini(root);

  if (req.task === 'tts') {
    if (!out.audio) return error(502, 'empty');
    return json(200, { audioBase64: out.audio.data, mimeType: out.audio.mimeType, model: req.model });
  }
  return json(200, { text: out.text, links: out.links, model: req.model });
}

export default {
  fetch(request: Request, env: Env): Promise<Response> {
    return handle(request, env);
  },
};
