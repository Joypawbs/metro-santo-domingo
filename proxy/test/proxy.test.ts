import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DEFAULT_LAT_LNG,
  LIMITS,
  MODELS,
  buildGeminiBody,
  isValidClientId,
  mapUpstreamStatus,
  parseRequest,
  summarizeGemini,
} from '../src/proxy.ts';

const ok = (raw: unknown) => {
  const r = parseRequest(raw);
  assert.ok(r.ok, r.ok ? '' : r.error);
  return r.value;
};
const rejects = (raw: unknown, match: RegExp) => {
  const r = parseRequest(raw);
  assert.equal(r.ok, false);
  if (!r.ok) assert.match(r.error, match);
};

test('chat defaults to the fast model without grounding', () => {
  const r = ok({ task: 'chat', prompt: 'hola' });
  assert.equal(r.model, MODELS.fast);
  assert.equal(r.grounding, 'none');
});

test('chat accepts the grounded model with search and maps grounding', () => {
  assert.equal(ok({ task: 'chat', model: MODELS.grounded, prompt: 'x', grounding: 'search' }).grounding, 'search');
  const maps = ok({ task: 'chat', model: MODELS.grounded, prompt: 'x', grounding: 'maps', latLng: { lat: 18.47, lng: -69.91 } });
  assert.deepEqual(maps.latLng, { lat: 18.47, lng: -69.91 });
});

test('rejects anything that would turn the proxy into an open Gemini relay', () => {
  rejects(null, /JSON object/);
  rejects([], /JSON object/);
  rejects({ task: 'embed', prompt: 'x' }, /task/);
  rejects({ task: 'chat', model: 'gemini-ultra-pro', prompt: 'x' }, /model not allowed/);
  rejects({ task: 'summary', model: MODELS.grounded, prompt: 'x' }, /model not allowed/);
  rejects({ task: 'tts', model: MODELS.fast, prompt: 'x' }, /model not allowed/);
  rejects({ task: 'chat', prompt: 'x', contents: [] }, /unknown field: contents/);
  rejects({ task: 'chat', prompt: 'x', tools: [{ codeExecution: {} }] }, /unknown field: tools/);
  rejects({ task: 'chat', prompt: 'x', grounding: 'codeExecution' }, /grounding/);
  rejects({ task: 'summary', prompt: 'x', grounding: 'search' }, /only allowed for chat/);
  rejects({ task: 'summary', prompt: 'x', system: 'y' }, /only allowed for chat/);
});

test('rejects empty, oversized and mistyped text', () => {
  rejects({ task: 'chat' }, /prompt is required/);
  rejects({ task: 'chat', prompt: '   ' }, /prompt is required/);
  rejects({ task: 'chat', prompt: 42 }, /prompt is required/);
  rejects({ task: 'chat', prompt: 'x'.repeat(LIMITS.prompt + 1) }, /longer than/);
  rejects({ task: 'tts', prompt: 'x'.repeat(LIMITS.ttsText + 1) }, /longer than/);
  rejects({ task: 'chat', prompt: 'x', system: 'y'.repeat(LIMITS.system + 1) }, /longer than/);
  rejects({ task: 'chat', prompt: 'x', system: 5 }, /system must be a string/);
});

test('validates coordinates and only accepts them with maps grounding', () => {
  rejects({ task: 'chat', prompt: 'x', latLng: { lat: 1, lng: 1 } }, /only allowed with maps/);
  rejects({ task: 'chat', prompt: 'x', grounding: 'maps', latLng: { lat: 91, lng: 0 } }, /valid coordinates/);
  rejects({ task: 'chat', prompt: 'x', grounding: 'maps', latLng: { lat: '18', lng: 0 } }, /valid coordinates/);
  rejects({ task: 'chat', prompt: 'x', grounding: 'maps', latLng: null }, /valid coordinates/);
});

test('builds the same Gemini body the app used to send directly', () => {
  const body = buildGeminiBody(ok({
    task: 'chat', model: MODELS.grounded, prompt: 'P', system: 'S', grounding: 'maps', latLng: { lat: 18.5, lng: -69.9 },
  }));
  assert.deepEqual(body, {
    contents: [{ role: 'user', parts: [{ text: 'P' }] }],
    systemInstruction: { parts: [{ text: 'S' }] },
    tools: [{ googleMaps: {} }],
    toolConfig: { retrievalConfig: { latLng: { latitude: 18.5, longitude: -69.9 } } },
  });
  assert.deepEqual(buildGeminiBody(ok({ task: 'chat', prompt: 'P', grounding: 'search' })).tools, [{ googleSearch: {} }]);
});

test('maps grounding without location falls back to Plaza de la Bandera', () => {
  const body = buildGeminiBody(ok({ task: 'chat', prompt: 'P', grounding: 'maps' }));
  assert.deepEqual(body.toolConfig, {
    retrievalConfig: { latLng: { latitude: DEFAULT_LAT_LNG.lat, longitude: DEFAULT_LAT_LNG.lng } },
  });
});

test('tts body asks for audio with the Kore voice', () => {
  const body = buildGeminiBody(ok({ task: 'tts', prompt: 'Próxima estación' })) as {
    contents: { parts: { text: string }[] }[];
    generationConfig: { responseModalities: string[] };
  };
  assert.equal(body.contents[0].parts[0].text, 'Locutor: Próxima estación');
  assert.deepEqual(body.generationConfig.responseModalities, ['AUDIO']);
});

test('summarizes text without thoughts and keeps Search and Maps sources', () => {
  const out = summarizeGemini({
    candidates: [{
      content: { parts: [{ text: 'pensando', thought: true }, { text: 'Toma la ' }, { text: 'L1.' }] },
      groundingMetadata: {
        groundingChunks: [
          { web: { uri: 'https://opret.gob.do', title: 'OPRET' } },
          { maps: { uri: 'https://maps.google.com/?cid=1' } },
          { web: {} },
        ],
      },
    }],
  });
  assert.equal(out.text, 'Toma la L1.');
  assert.deepEqual(out.links, [
    { title: 'OPRET', uri: 'https://opret.gob.do' },
    { title: 'Ubicación en Google Maps', uri: 'https://maps.google.com/?cid=1' },
  ]);
  assert.equal(out.audio, undefined);
});

test('summarizes audio and tolerates malformed responses', () => {
  const out = summarizeGemini({ candidates: [{ content: { parts: [{ inlineData: { data: 'AAA=', mimeType: 'audio/L16;rate=24000' } }] } }] });
  assert.deepEqual(out.audio, { data: 'AAA=', mimeType: 'audio/L16;rate=24000' });
  assert.deepEqual(summarizeGemini(null), { text: '', links: [], audio: undefined });
  assert.deepEqual(summarizeGemini({ candidates: [{ content: { parts: 'nope' } }] }), { text: '', links: [], audio: undefined });
});

test('maps Gemini HTTP errors to stable codes the app understands', () => {
  assert.deepEqual(mapUpstreamStatus(429), { status: 429, error: 'quota' });
  assert.deepEqual(mapUpstreamStatus(403), { status: 502, error: 'upstream_rejected' });
  assert.deepEqual(mapUpstreamStatus(503), { status: 503, error: 'upstream_busy' });
  assert.deepEqual(mapUpstreamStatus(400), { status: 502, error: 'upstream_error' });
  const invalidKey = '{"error":{"code":400,"status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}';
  assert.deepEqual(mapUpstreamStatus(400, invalidKey), { status: 502, error: 'upstream_rejected' });
});

test('client ids are opaque install UUIDs', () => {
  assert.ok(isValidClientId('5F1B7C2E-8D3A-4B6F-9E21-0A1B2C3D4E5F'));
  assert.ok(!isValidClientId(null));
  assert.ok(!isValidClientId('short'));
  assert.ok(!isValidClientId('has spaces in it!'));
  assert.ok(!isValidClientId('x'.repeat(65)));
});
