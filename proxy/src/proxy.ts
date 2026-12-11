/**
 * Lógica pura del proxy de Gemini (sin red ni Cloudflare): valida la petición de la app,
 * arma el cuerpo de generateContent y resume la respuesta. La prueban test/proxy.test.ts.
 *
 * El proxy no es un Gemini abierto: solo acepta tres tareas, modelos de una lista fija,
 * herramientas de grounding elegidas por nombre y textos con tope de largo.
 */

export const MODELS = {
  fast: 'gemini-3.1-flash-lite',
  grounded: 'gemini-4-hydrogen',
  tts: 'gemini-3.8-flash-tts',
} as const;

export const LIMITS = {
  /** Bytes del cuerpo JSON */
  body: 64_000,
  prompt: 16_000,
  system: 8_000,
  ttsText: 700,
} as const;

/** Plaza de la Bandera aproximada: el mismo punto que usan la web y la app sin ubicación */
export const DEFAULT_LAT_LNG = { lat: 18.48028, lng: -69.91167 } as const;

export type Task = 'chat' | 'summary' | 'tts';
export type Grounding = 'none' | 'search' | 'maps';

export interface ProxyRequest {
  task: Task;
  model: string;
  prompt: string;
  system?: string;
  grounding: Grounding;
  latLng?: { lat: number; lng: number };
}

const MODELS_BY_TASK: Record<Task, readonly string[]> = {
  chat: [MODELS.fast, MODELS.grounded],
  summary: [MODELS.fast],
  tts: [MODELS.tts],
};

const ALLOWED_KEYS = new Set(['task', 'model', 'prompt', 'system', 'grounding', 'latLng']);

export type Parsed<T> = { ok: true; value: T } | { ok: false; error: string };

const fail = (error: string): Parsed<never> => ({ ok: false, error });

export function parseRequest(raw: unknown): Parsed<ProxyRequest> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return fail('body must be a JSON object');
  const o = raw as Record<string, unknown>;
  const unknown = Object.keys(o).filter((k) => !ALLOWED_KEYS.has(k));
  if (unknown.length) return fail(`unknown field: ${unknown[0]}`);

  const task = o.task;
  if (task !== 'chat' && task !== 'summary' && task !== 'tts') return fail('task must be chat, summary or tts');

  const allowed = MODELS_BY_TASK[task];
  const model = o.model ?? allowed[0];
  if (typeof model !== 'string' || !allowed.includes(model)) return fail(`model not allowed for ${task}`);

  const maxPrompt = task === 'tts' ? LIMITS.ttsText : LIMITS.prompt;
  if (typeof o.prompt !== 'string' || !o.prompt.trim()) return fail('prompt is required');
  if (o.prompt.length > maxPrompt) return fail(`prompt longer than ${maxPrompt} characters`);

  let system: string | undefined;
  if (o.system !== undefined) {
    if (task !== 'chat') return fail('system is only allowed for chat');
    if (typeof o.system !== 'string') return fail('system must be a string');
    if (o.system.length > LIMITS.system) return fail(`system longer than ${LIMITS.system} characters`);
    system = o.system;
  }

  const grounding = o.grounding ?? 'none';
  if (grounding !== 'none' && grounding !== 'search' && grounding !== 'maps') {
    return fail('grounding must be none, search or maps');
  }
  if (grounding !== 'none' && task !== 'chat') return fail('grounding is only allowed for chat');

  let latLng: ProxyRequest['latLng'];
  if (o.latLng !== undefined) {
    if (grounding !== 'maps') return fail('latLng is only allowed with maps grounding');
    const p = o.latLng as Record<string, unknown> | null;
    const lat = p?.lat;
    const lng = p?.lng;
    if (typeof lat !== 'number' || typeof lng !== 'number' || !Number.isFinite(lat) || !Number.isFinite(lng)
      || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
      return fail('latLng must be {lat, lng} with valid coordinates');
    }
    latLng = { lat, lng };
  }

  return { ok: true, value: { task, model, prompt: o.prompt, system, grounding, latLng } };
}

/** Cuerpo de generateContent, igual al que armaba la app cuando llamaba a Gemini directo */
export function buildGeminiBody(req: ProxyRequest): Record<string, unknown> {
  if (req.task === 'tts') {
    return {
      contents: [{ role: 'user', parts: [{ text: `Locutor: ${req.prompt}` }] }],
      generationConfig: {
        responseModalities: ['AUDIO'],
        speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: 'Kore' } } },
      },
    };
  }
  const body: Record<string, unknown> = {
    contents: [{ role: 'user', parts: [{ text: req.prompt }] }],
  };
  if (req.system) body.systemInstruction = { parts: [{ text: req.system }] };
  if (req.grounding === 'search') {
    body.tools = [{ googleSearch: {} }];
  } else if (req.grounding === 'maps') {
    const { lat, lng } = req.latLng ?? DEFAULT_LAT_LNG;
    body.tools = [{ googleMaps: {} }];
    body.toolConfig = { retrievalConfig: { latLng: { latitude: lat, longitude: lng } } };
  }
  return body;
}

export interface GroundingLink {
  title: string;
  uri: string;
}

export interface GeminiSummary {
  text: string;
  links: GroundingLink[];
  audio?: { data: string; mimeType: string };
}

interface GeminiPart {
  text?: string;
  thought?: boolean;
  inlineData?: { data?: string; mimeType?: string };
}

interface GeminiChunk {
  web?: { uri?: string; title?: string };
  maps?: { uri?: string; title?: string };
}

interface GeminiResponse {
  candidates?: {
    content?: { parts?: GeminiPart[] };
    groundingMetadata?: { groundingChunks?: GeminiChunk[] };
  }[];
}

/** Texto sin los "pensamientos" del modelo, enlaces de grounding (Search y Maps) y audio si hay */
export function summarizeGemini(root: unknown): GeminiSummary {
  const candidate = (root as GeminiResponse | null)?.candidates?.[0];
  const parts = Array.isArray(candidate?.content?.parts) ? candidate.content.parts : [];
  const text = parts
    .filter((p) => p.thought !== true && typeof p.text === 'string')
    .map((p) => p.text)
    .join('');

  const links: GroundingLink[] = [];
  const chunks = candidate?.groundingMetadata?.groundingChunks;
  for (const c of Array.isArray(chunks) ? chunks : []) {
    if (c.web?.uri) links.push({ title: c.web.title || 'Fuente Web Google Search', uri: c.web.uri });
    if (c.maps?.uri) links.push({ title: c.maps.title || 'Ubicación en Google Maps', uri: c.maps.uri });
  }

  const inline = parts.find((p) => p.inlineData?.data)?.inlineData;
  const audio = inline?.data ? { data: inline.data, mimeType: inline.mimeType ?? '' } : undefined;
  return { text, links, audio };
}

/**
 * Código de error estable para la app (ios/MetroSD/Adapters/Gemini.swift → FallbackReason).
 * El cuerpo de Google no se reenvía: puede traer detalles del proyecto.
 */
export type ProxyErrorCode =
  | 'bad_request'
  | 'rate_limited'
  | 'not_configured'
  | 'quota'
  | 'upstream_rejected'
  | 'upstream_busy'
  | 'upstream_error'
  | 'empty';

export function mapUpstreamStatus(code: number, body = ''): { status: number; error: ProxyErrorCode } {
  if (code === 429) return { status: 429, error: 'quota' };
  // Una clave inválida llega como 400 INVALID_ARGUMENT con el motivo API_KEY_INVALID
  if (code === 401 || code === 403 || (code === 400 && body.includes('API_KEY_INVALID'))) {
    return { status: 502, error: 'upstream_rejected' };
  }
  if (code === 500 || code === 502 || code === 503 || code === 504) return { status: 503, error: 'upstream_busy' };
  return { status: 502, error: 'upstream_error' };
}

const CLIENT_ID = /^[A-Za-z0-9-]{8,64}$/;

export function isValidClientId(id: string | null): id is string {
  return !!id && CLIENT_ID.test(id);
}
