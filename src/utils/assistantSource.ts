/**
 * @file assistantSource.ts
 * @description Quién respondió en el asistente y por qué (como Gemini.swift / AsistenteView.swift en
 * iOS): cada burbuja dice si vino de Gemini o del motor local, con el motivo. Reintenta una vez los
 * errores pasajeros antes de caer al motor local. Solo habla con el endpoint del servidor
 * (/api/ai/chat); la clave y los modelos viven allí.
 */

export type AssistantMode = 'fast' | 'search' | 'maps';

export type FallbackReason =
  | 'offline'
  | 'network'
  | 'busy'
  | 'rateLimit'
  | 'rejected'
  | 'noKey'
  | 'error';

export interface AssistantSource {
  source: 'gemini' | 'local';
  reason?: FallbackReason;
  /** Modelo que dijo el servidor (solo informativo) */
  model?: string;
  cached?: boolean;
  /** Respuesta local hecha a propósito con tu ubicación ("desde donde estoy") */
  usedLocation?: boolean;
}

const pick = (lang: 'es' | 'en', es: string, en: string) => (lang === 'es' ? es : en);

export function fallbackReasonLabel(reason: FallbackReason, lang: 'es' | 'en'): string {
  switch (reason) {
    case 'offline':
      return pick(lang, 'sin conexión a internet', 'no internet connection');
    case 'network':
      return pick(lang, 'no se pudo contactar al servidor', "couldn't reach the server");
    case 'busy':
      return pick(lang, 'Gemini está saturado ahora', 'Gemini is overloaded right now');
    case 'rateLimit':
      return pick(lang, 'límite de consultas por minuto', 'per-minute query limit');
    case 'rejected':
      return pick(lang, 'el servidor rechazó la consulta', 'the server rejected the request');
    case 'noKey':
      return pick(lang, 'Gemini no está configurado en el servidor', 'Gemini is not configured on the server');
    case 'error':
      return pick(lang, 'Gemini no respondió', "Gemini didn't answer");
  }
}

/** Etiqueta corta de la burbuja: "Gemini" o "Motor local · motivo" */
export function sourceLabel(src: AssistantSource | undefined, lang: 'es' | 'en'): string {
  if (!src) return pick(lang, 'Motor local', 'Local engine');
  if (src.source === 'gemini') {
    return src.cached ? pick(lang, 'Gemini · respuesta reciente', 'Gemini · recent answer') : 'Gemini';
  }
  const base = pick(lang, 'Motor local', 'Local engine');
  if (src.usedLocation) return `${base} · ${pick(lang, 'con tu ubicación', 'using your location')}`;
  return src.reason ? `${base} · ${fallbackReasonLabel(src.reason, lang)}` : base;
}

/**
 * Lee la respuesta del servidor. Acepta campos explícitos (source / fallbackReason) si el servidor
 * los manda; si no, deduce la fuente del modelUsed que devuelve hoy server.ts.
 */
export function classifyServerReply(data: {
  modelUsed?: unknown;
  source?: unknown;
  fallbackReason?: unknown;
}): AssistantSource {
  const model = typeof data.modelUsed === 'string' ? data.modelUsed : undefined;
  const explicitReason =
    typeof data.fallbackReason === 'string' ? (data.fallbackReason as FallbackReason) : undefined;
  if (data.source === 'local' || data.source === 'gemini') {
    return { source: data.source, reason: data.source === 'local' ? explicitReason ?? 'error' : undefined, model };
  }
  if (!model) return { source: 'local', reason: 'error' };
  const m = model.toLowerCase();
  if (m.startsWith('local')) {
    if (m.includes('rate-limit')) return { source: 'local', reason: 'rateLimit', model };
    if (m === 'local-rag-engine') return { source: 'local', reason: 'noKey', model };
    return { source: 'local', reason: 'error', model };
  }
  return { source: 'gemini', model, cached: m.includes('(cached)') };
}

export function isTransientStatus(status: number): boolean {
  return status === 408 || status === 429 || status === 500 || status === 502 || status === 503 || status === 504;
}

function reasonForStatus(status: number): FallbackReason {
  if (status === 429) return 'rateLimit';
  if (status === 401 || status === 403) return 'rejected';
  if (status >= 500 || status === 408) return 'busy';
  return 'error';
}

export interface AssistantServerReply {
  reply?: string;
  groundingLinks?: { title: string; uri: string }[];
  modelUsed?: string;
  source?: string;
  fallbackReason?: string;
}

export type AskResult =
  | { ok: true; data: AssistantServerReply; source: AssistantSource; attempts: number }
  | { ok: false; reason: FallbackReason; attempts: number };

/**
 * Pregunta al servidor con un reintento ante errores pasajeros (red, 429, 5xx, tiempo agotado o
 * respuesta local por fallo de Gemini). Sin conexión no se intenta.
 */
export async function askAssistantServer(
  payload: { message: string; mode: AssistantMode; userLocation: { lat: number; lng: number } | null },
  deps: {
    fetchImpl?: typeof fetch;
    isOnline?: () => boolean;
    sleep?: (ms: number) => Promise<void>;
    maxAttempts?: number;
    backoffMs?: number;
    timeoutMs?: number;
  } = {}
): Promise<AskResult> {
  const fetchImpl = deps.fetchImpl ?? globalThis.fetch;
  const isOnline = deps.isOnline ?? (() => (typeof navigator === 'undefined' ? true : navigator.onLine));
  const sleep = deps.sleep ?? ((ms: number) => new Promise<void>((r) => setTimeout(r, ms)));
  const maxAttempts = deps.maxAttempts ?? 2;
  const backoffMs = deps.backoffMs ?? 800;
  const timeoutMs = deps.timeoutMs ?? 25_000;

  if (!isOnline()) return { ok: false, reason: 'offline', attempts: 0 };

  let lastReason: FallbackReason = 'error';
  let lastLocal: { data: AssistantServerReply; source: AssistantSource } | null = null;
  let attempts = 0;

  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    attempts = attempt;
    const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
    const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null;
    let transient = false;
    try {
      const res = await fetchImpl('/api/ai/chat', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
        signal: controller?.signal,
      });
      if (!res.ok) {
        lastReason = reasonForStatus(res.status);
        transient = isTransientStatus(res.status);
      } else {
        const data = (await res.json()) as AssistantServerReply;
        const source = classifyServerReply(data);
        if (source.source === 'gemini') return { ok: true, data, source, attempts: attempt };
        lastLocal = { data, source };
        // Solo vale la pena repetir si Gemini falló en el servidor (no si falta la clave o hay límite)
        transient = source.reason === 'error';
      }
    } catch (err) {
      const aborted = (err as { name?: string })?.name === 'AbortError';
      lastReason = aborted ? 'busy' : isOnline() ? 'network' : 'offline';
      transient = lastReason !== 'offline';
    } finally {
      if (timer) clearTimeout(timer);
    }
    if (!transient || attempt === maxAttempts) break;
    await sleep(backoffMs * attempt);
  }

  if (lastLocal) return { ok: true, ...lastLocal, attempts };
  return { ok: false, reason: lastReason, attempts };
}
