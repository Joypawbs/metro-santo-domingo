/**
 * @file server.ts
 * @description Servidor proxy Express seguro para el Asistente de IA Multimodal (Gemini API),
 * síntesis de voz TTS (`gemini-3.8-flash-tts`), conversación de voz en tiempo real (`gemini-3.8-live`),
 * respuestas de baja latencia (`gemini-3.1-flash-lite`), Search & Maps Grounding (`gemini-4-hydrogen`),
 * límite de uso por dispositivo, caché en memoria y entrega de configuración remota JSON oficial.
 *
 * REGLA DE SEGURIDAD OWASP MASVS: Ninguna clave de IA se expone jamás al cliente.
 */

import express from 'express';
import http from 'http';
import path from 'path';
import { fileURLToPath } from 'url';
import dotenv from 'dotenv';
import { GoogleGenAI, LiveServerMessage, Modality } from '@google/genai';
import { WebSocketServer } from 'ws';
import { createServer as createViteServer } from 'vite';
import { OFFICIAL_TRANSIT_DATASET } from './src/data/officialTransitData.ts';
import { resolveOfflineAssistantQuery } from './src/utils/transitEngine.ts';

dotenv.config();

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = 3000;

function getAiClient(): GoogleGenAI | null {
  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey || apiKey === 'MY_GEMINI_API_KEY') {
    return null;
  }
  return new GoogleGenAI({
    apiKey,
    httpOptions: {
      headers: {
        'User-Agent': 'aistudio-build',
      },
    },
  });
}

// Caché de respuestas frecuentes y rate limiting por dispositivo
const responseCache = new Map<string, { reply: string; groundingLinks: { title: string; uri: string }[]; timestamp: number }>();
const deviceRateLimits = new Map<string, { count: number; windowStart: number }>();
const MAX_REQ_PER_WINDOW = 25;
const WINDOW_MS = 60 * 1000; // 1 minuto

function checkRateLimit(deviceId: string): boolean {
  const now = Date.now();
  const entry = deviceRateLimits.get(deviceId);
  if (!entry || now - entry.windowStart > WINDOW_MS) {
    deviceRateLimits.set(deviceId, { count: 1, windowStart: now });
    return true;
  }
  if (entry.count >= MAX_REQ_PER_WINDOW) {
    return false;
  }
  entry.count++;
  return true;
}

const SYSTEM_INSTRUCTION_RAG = `Eres el Asistente Oficial Inteligente de Movilidad del Metro de Santo Domingo y Teleférico de Santo Domingo (OPRET / FITRAM / SIT), hablando en español dominicano claro, respetuoso, cercano y preciso.

REGLAS ESTRICTAS DE VERACIDAD Y CERO ALUCINACIÓN:
1. SOLO responde con base en los DATOS OFICIALES JSON cargados a continuación y el cálculo determinista del grafo de estaciones.
2. Tarifa oficial vigente:
   - Metro y Teleférico / Red interna (incluye transferencias internas gratuitas L1<->L2 en Juan Pablo Duarte y L2<->T1 en Eduardo Brito/Gualey): RD$20.00 por viaje (tarifa vigente desde el 13 de julio de 2026).
   - Tarifa Integrada SIT: tope de RD$35.00 durante 90 minutos (hasta tres entradas con la misma tarjeta recargable) combinando Metro, Teleférico (incluyendo Línea 2 Los Alcarrizos), OMSA y corredores de autobuses incorporados (Winston Churchill, Núñez de Cáceres, Charles de Gaulle, Luperón, 27 de Febrero, Kennedy) usando la tarjeta recargable Metro/SIT. Los planes Multi 10 y Multi 20 no aplican a la tarifa integrada.
   - Aclara siempre que el pasaje sencillo de Metro o Teleférico es RD$20.00, que RD$35.00 es el tope al combinar con autobuses, y que la ventana de transbordo multimodal de 90 minutos aplica en estaciones y corredores con lectores del Sistema Integrado usando pago electrónico.
3. Si un dato está marcado como TODO_VERIFICAR o no existe en el JSON oficial (por ejemplo, frecuencia en vivo al segundo, estado de un ascensor específico en este minuto o horarios de días feriados no publicados), DILO EXPLÍCITAMENTE y remite a los canales oficiales: https://www.opret.gob.do o https://fitram.gob.do. NUNCA inventes horarios, estados de servicio en tiempo real ni cifras.

RESUMEN DEL JSON OFICIAL CARGADO:
- Versión: ${OFFICIAL_TRANSIT_DATASET.schemaVersion} (Verificado: ${OFFICIAL_TRANSIT_DATASET.lastVerifiedDate})
- Líneas: ${OFFICIAL_TRANSIT_DATASET.lines.map((l) => `${l.shortCode}: ${l.nameEs} (${l.corridorDescriptionEs}) [${l.operationalStatus}]`).join(' | ')}
- Estaciones totales: ${OFFICIAL_TRANSIT_DATASET.stations.length} estaciones georreferenciadas.
`;

async function startServer() {
  const app = express();
  const server = http.createServer(app);

  app.use(express.json({ limit: '2mb' }));

  // 1. Endpoint de Configuración Remota Oficial (Tarifas, Líneas, Estaciones y Avisos)
  app.get('/api/config', (_req, res) => {
    res.json({
      status: 'ok',
      dataset: OFFICIAL_TRANSIT_DATASET,
    });
  });

  // 2. Endpoint de Resumen Rápido de Baja Latencia (gemini-3.1-flash-lite)
  app.post('/api/ai/quick-summary', async (req, res) => {
    const { textToSummarize, lang = 'es' } = req.body || {};
    if (!textToSummarize || typeof textToSummarize !== 'string') {
      return res.status(400).json({ error: 'Texto requerido para resumir.' });
    }

    const cacheKey = `summary:${lang}:${textToSummarize.slice(0, 100)}`;
    const cached = responseCache.get(cacheKey);
    if (cached && Date.now() - cached.timestamp < 10 * 60 * 1000) {
      return res.json({ summary: cached.reply, modelUsed: 'gemini-3.1-flash-lite (cached)' });
    }

    const ai = getAiClient();
    if (!ai) {
      return res.json({
        summary:
          lang === 'es'
            ? `Resumen claro: ${textToSummarize.slice(0, 220)}...`
            : `Plain summary: ${textToSummarize.slice(0, 220)}...`,
        modelUsed: 'local-fallback',
      });
    }

    try {
      const response = await ai.models.generateContent({
        model: 'gemini-3.1-flash-lite',
        contents:
          lang === 'es'
            ? `Resume este aviso oficial de transporte de Santo Domingo en 2 puntos breves y muy fáciles de entender para cualquier ciudadano, sin agregar datos que no estén en el texto:\n\n${textToSummarize}`
            : `Summarize this official Santo Domingo transit notice into 2 short, easy-to-understand bullet points without adding any unstated facts:\n\n${textToSummarize}`,
      });
      const reply = response.text || textToSummarize;
      responseCache.set(cacheKey, { reply, groundingLinks: [], timestamp: Date.now() });
      return res.json({ summary: reply, modelUsed: 'gemini-3.1-flash-lite' });
    } catch (error: unknown) {
      console.error('Error in /api/ai/quick-summary:', error);
      return res.json({
        summary: textToSummarize,
        modelUsed: 'local-fallback',
      });
    }
  });

  // 3. Endpoint Principal de Chat Multimodal RAG + Search/Maps Grounding
  app.post('/api/ai/chat', async (req, res) => {
    const {
      message,
      history = [],
      mode = 'fast', // 'fast' (gemini-3.1-flash-lite) | 'search' (gemini-4-hydrogen + googleSearch) | 'maps' (gemini-4-hydrogen + googleMaps)
      userLocation = null,
      deviceId = 'anonymous-device',
    } = req.body || {};

    if (!message || typeof message !== 'string') {
      return res.status(400).json({ error: 'Mensaje requerido.' });
    }

    if (!checkRateLimit(String(deviceId))) {
      const localFallback = resolveOfflineAssistantQuery(message, OFFICIAL_TRANSIT_DATASET);
      return res.json({
        reply: `${localFallback.replyText}\n\n*(Nota: Límite de consultas por minuto alcanzado; respuesta servida por el motor determinista local).*`,
        matchedRoute: localFallback.matchedRoute,
        groundingLinks: [],
        modelUsed: 'local-rate-limit-fallback',
      });
    }

    // Calculamos primero con el motor determinista local para inyectar la ruta oficial exacta al RAG
    const localResult = resolveOfflineAssistantQuery(message, OFFICIAL_TRANSIT_DATASET);
    const cacheKey = `chat:${mode}:${message.trim().toLowerCase()}`;
    const cached = responseCache.get(cacheKey);
    if (cached && Date.now() - cached.timestamp < 5 * 60 * 1000) {
      return res.json({
        reply: cached.reply,
        matchedRoute: localResult.matchedRoute,
        groundingLinks: cached.groundingLinks,
        modelUsed: `${mode} (cached)`,
      });
    }

    const ai = getAiClient();
    if (!ai) {
      return res.json({
        reply: localResult.replyText,
        matchedRoute: localResult.matchedRoute,
        groundingLinks: [],
        modelUsed: 'local-rag-engine',
      });
    }

    try {
      const routeContext = localResult.matchedRoute
        ? `\nCÁLCULO DETERMINISTA DEL GRAFO OFICIAL PARA ESTA CONSULTA:\n- Origen: ${localResult.matchedRoute.origin.officialName} (${localResult.matchedRoute.origin.lineId})\n- Destino: ${localResult.matchedRoute.destination.officialName} (${localResult.matchedRoute.destination.lineId})\n- Paradas: ${localResult.matchedRoute.orderedStations.map((s) => s.officialName).join(' -> ')}\n- Tiempo estimado: ${localResult.matchedRoute.totalMinutes} min\n- Tarifa exacta aplicable: RD$${localResult.matchedRoute.fareDOP}.00 (${localResult.matchedRoute.fareExplanationEs})`
        : `\nRESPUESTA BASE DEL MOTOR OFICIAL LOCAL:\n${localResult.replyText}`;

      const fullPrompt = `${SYSTEM_INSTRUCTION_RAG}\n${routeContext}\n\nHISTORIAL RECIENTE:\n${Array.isArray(history) ? history.slice(-4).map((h: { role: string; text: string }) => `${h.role}: ${h.text}`).join('\n') : ''}\n\nCONSULTA DEL USUARIO: ${message}`;

      let modelName = 'gemini-3.1-flash-lite';
      const config: Record<string, unknown> = {
        systemInstruction: SYSTEM_INSTRUCTION_RAG,
      };

      if (mode === 'search') {
        modelName = 'gemini-4-hydrogen';
        config.tools = [{ googleSearch: {} }];
      } else if (mode === 'maps') {
        modelName = 'gemini-4-hydrogen';
        config.tools = [{ googleMaps: {} }];
        const lat = userLocation?.lat ?? 18.48028;
        const lng = userLocation?.lng ?? -69.91167;
        config.toolConfig = {
          retrievalConfig: {
            latLng: {
              latitude: lat,
              longitude: lng,
            },
          },
        };
      } else if (mode === 'general') {
        modelName = 'gemini-4-hydrogen';
      }

      const response = await ai.models.generateContent({
        model: modelName,
        contents: fullPrompt,
        config,
      });

      const replyText = response.text || localResult.replyText;
      const groundingLinks: { title: string; uri: string }[] = [];

      const chunks = response.candidates?.[0]?.groundingMetadata?.groundingChunks;
      if (Array.isArray(chunks)) {
        for (const chunk of chunks) {
          const c = chunk as {
            web?: { uri?: string; title?: string };
            maps?: { uri?: string; title?: string };
          };
          if (c.web?.uri) {
            groundingLinks.push({
              title: c.web.title || 'Fuente Web Google Search',
              uri: c.web.uri,
            });
          }
          if (c.maps?.uri) {
            groundingLinks.push({
              title: c.maps.title || 'Ubicación en Google Maps',
              uri: c.maps.uri,
            });
          }
        }
      }

      responseCache.set(cacheKey, {
        reply: replyText,
        groundingLinks,
        timestamp: Date.now(),
      });

      return res.json({
        reply: replyText,
        matchedRoute: localResult.matchedRoute,
        groundingLinks,
        modelUsed: modelName,
      });
    } catch (error: unknown) {
      console.error('Gemini chat error, falling back gracefully to local RAG engine:', error);
      return res.json({
        reply: localResult.replyText,
        matchedRoute: localResult.matchedRoute,
        groundingLinks: [],
        modelUsed: 'local-rag-fallback',
      });
    }
  });

  // 4. Endpoint de Text-to-Speech con gemini-3.8-flash-tts
  app.post('/api/ai/tts', async (req, res) => {
    const { text } = req.body || {};
    if (!text || typeof text !== 'string') {
      return res.status(400).json({ error: 'Texto requerido para síntesis de voz.' });
    }

    const ai = getAiClient();
    if (!ai) {
      return res.status(503).json({
        error: 'Servicio TTS en la nube no disponible; usar síntesis de voz nativa del dispositivo.',
      });
    }

    try {
      const cleanText = text.replace(/[*#_`]/g, '').slice(0, 650);
      const response = await ai.models.generateContent({
        model: 'gemini-3.8-flash-tts',
        contents: [
          {
            role: 'user',
            parts: [
              {
                text: `Locutor: ${cleanText}`,
                speechMetadata: {
                  speaker: 'Locutor',
                  style: 'Warm, clear, helpful Dominican Spanish public transit announcer',
                },
              },
            ],
          },
        ],
        config: {
          responseModalities: ['AUDIO'],
          speechConfig: {
            voiceConfig: {
              prebuiltVoiceConfig: { voiceName: 'Kore' },
            },
          },
        },
      });

      const base64Audio =
        response.candidates?.[0]?.content?.parts?.[0]?.inlineData?.data;
      if (!base64Audio) {
        return res.status(500).json({ error: 'No se recibió audio del modelo TTS.' });
      }

      return res.json({
        audioBase64: base64Audio,
        mimeType: 'audio/wav',
        modelUsed: 'gemini-3.8-flash-tts',
      });
    } catch (error: unknown) {
      console.error('Error in /api/ai/tts:', error);
      return res.status(500).json({
        error: error instanceof Error ? error.message : 'Error generando voz con Gemini TTS.',
      });
    }
  });

  // 5. WebSocket Bridge para Conversación de Voz en Tiempo Real (gemini-3.8-live)
  const wss = new WebSocketServer({ noServer: true });

  server.on('upgrade', (request, socket, head) => {
    const url = request.url || '';
    if (url.startsWith('/ws/live')) {
      wss.handleUpgrade(request, socket, head, (ws) => {
        wss.emit('connection', ws, request);
      });
    }
  });

  wss.on('connection', async (clientWs) => {
    const ai = getAiClient();
    if (!ai) {
      clientWs.send(
        JSON.stringify({
          error: 'Clave GEMINI_API_KEY no configurada en el servidor para Live API.',
        })
      );
      clientWs.close();
      return;
    }

    let liveSession: Awaited<ReturnType<typeof ai.live.connect>> | null = null;

    try {
      liveSession = await ai.live.connect({
        model: 'gemini-3.8-live',
        config: {
          responseModalities: [Modality.AUDIO],
          speechConfig: {
            voiceConfig: { prebuiltVoiceConfig: { voiceName: 'Aoede' } },
          },
          systemInstruction: SYSTEM_INSTRUCTION_RAG,
          inputAudioTranscription: {},
          outputAudioTranscription: {},
        },
        callbacks: {
          onmessage: (message: LiveServerMessage) => {
            const content = message.serverContent;
            if (content?.inputTranscription?.text) {
              clientWs.send(
                JSON.stringify({ inputTranscript: content.inputTranscription.text })
              );
            }
            if (content?.outputTranscription?.text) {
              clientWs.send(
                JSON.stringify({ outputTranscript: content.outputTranscription.text })
              );
            }
            for (const part of content?.modelTurn?.parts ?? []) {
              if (part.inlineData?.data) {
                clientWs.send(JSON.stringify({ audio: part.inlineData.data }));
              }
            }
            if (content?.interrupted) {
              clientWs.send(JSON.stringify({ interrupted: true }));
            }
          },
          onerror: (err: unknown) => {
            console.error('Gemini Live session error:', err);
          },
        },
      });

      clientWs.send(JSON.stringify({ status: 'connected', model: 'gemini-3.8-live' }));
    } catch (err: unknown) {
      console.error('Failed to connect to gemini-3.8-live:', err);
      clientWs.send(
        JSON.stringify({
          error: err instanceof Error ? err.message : 'Error conectando con Gemini Live API.',
        })
      );
      clientWs.close();
      return;
    }

    clientWs.on('message', (raw) => {
      try {
        const parsed = JSON.parse(raw.toString());
        if (parsed.audio && liveSession) {
          liveSession.sendRealtimeInput({
            audio: {
              data: parsed.audio,
              mimeType: 'audio/pcm;rate=16000',
            },
          });
        } else if (parsed.text && liveSession) {
          liveSession.sendRealtimeInput({
            text: parsed.text,
          });
        }
      } catch (e) {
        console.error('Error parsing Live WS message:', e);
      }
    });

    clientWs.on('close', () => {
      if (liveSession) {
        try {
          liveSession.close();
        } catch {
          // ignore close errors
        }
      }
    });
  });

  // Montar Vite middleware en desarrollo o archivos estáticos en producción
  if (process.env.NODE_ENV !== 'production') {
    const vite = await createViteServer({
      server: {
        middlewareMode: true,
        ws: { server },
        watch: null,
      },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distPath = path.resolve(__dirname, 'dist');
    app.use(express.static(distPath));
    app.get('*', (_req, res) => {
      res.sendFile(path.join(distPath, 'index.html'));
    });
  }

  server.listen(PORT, '0.0.0.0', () => {
    console.log(`Metro & Teleférico SD Server running on http://0.0.0.0:${PORT}`);
  });
}

startServer();
