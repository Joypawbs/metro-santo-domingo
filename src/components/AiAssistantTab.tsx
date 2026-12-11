/**
 * @file AiAssistantTab.tsx
 * @description Asistente Multimodal de IA en Español Dominicano (Texto + Dictado de Voz + TTS `gemini-3.8-flash-tts`
 * + Conversación en Tiempo Real con `gemini-3.8-live` Live API + Grounding con Google Search y Google Maps
 * en `gemini-4-hydrogen` + Respuestas ultrarrápidas con `gemini-3.1-flash-lite` + RAG estricto sobre el JSON oficial
 * con degradación elegante local sin conexión).
 */

import React, { useEffect, useRef, useState } from 'react';
import {
  ExternalLink,
  Globe,
  HardDrive,
  LocateFixed,
  MapPin,
  Mic,
  MicOff,
  Radio,
  Send,
  Sparkles,
  Volume2,
  Zap,
} from 'lucide-react';
import { OfficialTransitNetworkDataset } from '../data/officialTransitData';
import { ComputedTransitRoute } from '../utils/transitEngine';
import { parseChatMarkdown } from '../utils/commuterUtils';
import { AssistantSource, classifyServerReply, sourceLabel } from '../utils/assistantSource';
import { humanizePending } from '../utils/pendingNote';

export interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  text: string;
  timestamp: string;
  modelUsed?: string;
  /** Quién respondió (Gemini o motor local) y por qué */
  source?: AssistantSource;
  matchedRoute?: ComputedTransitRoute | null;
  groundingLinks?: { title: string; uri: string }[];
}

/** Historial guardado antes de que existiera `source`: se deduce de modelUsed */
export function messageSource(msg: ChatMessage): AssistantSource | undefined {
  if (msg.source) return msg.source;
  if (msg.id === 'welcome_msg') return undefined;
  if (!msg.modelUsed) return undefined;
  if (/offline|local/i.test(msg.modelUsed)) return { source: 'local', reason: msg.id.includes('offline') ? 'offline' : undefined };
  return classifyServerReply({ modelUsed: msg.modelUsed });
}

interface AiAssistantTabProps {
  dataset: OfficialTransitNetworkDataset;
  messages: ChatMessage[];
  onSendMessage: (
    text: string,
    mode: 'fast' | 'search' | 'maps'
  ) => Promise<void>;
  isSending: boolean;
  onViewRouteOnMap: (route: ComputedTransitRoute) => void;
  onSpeakText: (text: string) => void;
  isSpeakingTts: boolean;
  lang: 'es' | 'en';
}

const FormattedChatBody: React.FC<{ text: string; isUser: boolean }> = ({
  text,
  isUser,
}) => {
  const paragraphs = parseChatMarkdown(text);

  return (
    <div className="space-y-1.5 break-words">
      {paragraphs.map((para, pIdx) => (
        <p key={pIdx} className="leading-relaxed">
          {para.tokens.map((tok, tIdx) => {
            if (tok.type === 'bold') {
              return (
                <strong
                  key={tIdx}
                  className={
                    isUser
                      ? 'font-extrabold text-white'
                      : 'font-extrabold text-slate-950 dark:text-white'
                  }
                >
                  {tok.value}
                </strong>
              );
            }
            if (tok.type === 'link') {
              return (
                <a
                  key={tIdx}
                  href={tok.url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className={`inline-flex items-center gap-1 mx-0.5 px-2 py-0.5 rounded-full text-[10px] font-bold align-baseline transition-opacity hover:opacity-85 ${
                    isUser
                      ? 'bg-white/20 text-white'
                      : 'bg-sky-500/15 border border-sky-400/35 text-[#0055A5] dark:text-sky-300'
                  }`}
                >
                  <ExternalLink className="w-2.5 h-2.5 shrink-0" />
                  <span className="truncate max-w-[170px]">{tok.label}</span>
                </a>
              );
            }
            return <React.Fragment key={tIdx}>{tok.value}</React.Fragment>;
          })}
        </p>
      ))}
    </div>
  );
};

export const AiAssistantTab: React.FC<AiAssistantTabProps> = ({
  dataset,
  messages,
  onSendMessage,
  isSending,
  onViewRouteOnMap,
  onSpeakText,
  isSpeakingTts,
  lang,
}) => {
  const [inputText, setInputText] = useState('');
  const [aiMode, setAiMode] = useState<'fast' | 'search' | 'maps'>('fast');
  const [isListeningDictation, setIsListeningDictation] = useState(false);

  // Estado para Gemini Live API (gemini-3.8-live) vía WebSocket
  const [isLiveVoiceActive, setIsLiveVoiceActive] = useState(false);
  const [liveStatusText, setLiveStatusText] = useState<string>('');
  const [liveTranscriptLog, setLiveTranscriptLog] = useState<string[]>([]);

  const wsRef = useRef<WebSocket | null>(null);
  const inputAudioCtxRef = useRef<AudioContext | null>(null);
  const outputAudioCtxRef = useRef<AudioContext | null>(null);
  const mediaStreamRef = useRef<MediaStream | null>(null);
  const nextStartTimeRef = useRef<number>(0);
  const threadContainerRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (threadContainerRef.current) {
      threadContainerRef.current.scrollTop = threadContainerRef.current.scrollHeight;
    }
  }, [messages, isSending]);

  // Limpiar recursos de Live API al desmontar
  useEffect(() => {
    return () => {
      stopLiveVoiceSession();
    };
  }, []);

  const handleFormSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!inputText.trim() || isSending) return;
    const msg = inputText.trim();
    setInputText('');
    await onSendMessage(msg, aiMode);
  };

  // Dictado de voz local (Web Speech API)
  const toggleVoiceDictation = () => {
    const SpeechRec =
      (window as any).SpeechRecognition ||
      (window as any).webkitSpeechRecognition;
    if (!SpeechRec) {
      onSendMessage(
        '¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?',
        aiMode
      );
      return;
    }

    if (isListeningDictation) {
      setIsListeningDictation(false);
      return;
    }

    const recognition = new SpeechRec();
    recognition.lang = lang === 'es' ? 'es-DO' : 'en-US';
    recognition.interimResults = false;
    recognition.maxAlternatives = 1;

    recognition.onstart = () => setIsListeningDictation(true);
    recognition.onresult = (event: any) => {
      const transcript = event.results?.[0]?.[0]?.transcript;
      if (transcript) {
        setInputText(transcript);
      }
      setIsListeningDictation(false);
    };
    recognition.onerror = () => setIsListeningDictation(false);
    recognition.onend = () => setIsListeningDictation(false);
    recognition.start();
  };

  // Conversión Float32 -> Base64 PCM 16-bit 16kHz para Gemini Live API
  const float32ToBase64PCM = (float32Array: Float32Array): string => {
    const int16 = new Int16Array(float32Array.length);
    for (let i = 0; i < float32Array.length; i++) {
      const s = Math.max(-1, Math.min(1, float32Array[i]));
      int16[i] = s < 0 ? s * 0x8000 : s * 0x7fff;
    }
    const bytes = new Uint8Array(int16.buffer);
    let binary = '';
    for (let i = 0; i < bytes.byteLength; i++) {
      binary += String.fromCharCode(bytes[i]);
    }
    return window.btoa(binary);
  };

  // Reproducción sin cortes (gapless) de chunks PCM 24kHz de Gemini Live API
  const playPcm24kChunk = (base64Pcm: string) => {
    const ctx = outputAudioCtxRef.current;
    if (!ctx) return;

    const binary = window.atob(base64Pcm);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) {
      bytes[i] = binary.charCodeAt(i);
    }
    const int16 = new Int16Array(bytes.buffer);
    const float32 = new Float32Array(int16.length);
    for (let i = 0; i < int16.length; i++) {
      float32[i] = int16[i] / 32768;
    }

    const audioBuffer = ctx.createBuffer(1, float32.length, 24000);
    audioBuffer.getChannelData(0).set(float32);

    const source = ctx.createBufferSource();
    source.buffer = audioBuffer;
    source.connect(ctx.destination);

    const now = ctx.currentTime;
    const startAt = Math.max(now, nextStartTimeRef.current);
    source.start(startAt);
    nextStartTimeRef.current = startAt + audioBuffer.duration;
  };

  const startLiveVoiceSession = async () => {
    try {
      setLiveStatusText(
        lang === 'es'
          ? 'Conectando con Gemini Live API (gemini-3.8-live)...'
          : 'Connecting to Gemini Live API (gemini-3.8-live)...'
      );
      setIsLiveVoiceActive(true);

      const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
      const ws = new WebSocket(`${protocol}//${window.location.host}/ws/live`);
      wsRef.current = ws;

      const outCtx = new AudioContext({ sampleRate: 24000 });
      outputAudioCtxRef.current = outCtx;
      nextStartTimeRef.current = outCtx.currentTime;

      ws.onmessage = (event) => {
        try {
          const msg = JSON.parse(event.data);
          if (msg.status === 'connected') {
            setLiveStatusText(
              lang === 'es'
                ? 'Sesión de voz en vivo activa (gemini-3.8-live). Habla con el asistente...'
                : 'Live voice session active (gemini-3.8-live). Speak now...'
            );
          } else if (msg.audio) {
            playPcm24kChunk(msg.audio);
          } else if (msg.inputTranscript) {
            setLiveTranscriptLog((prev) => [
              ...prev.slice(-5),
              `Tú: ${msg.inputTranscript}`,
            ]);
          } else if (msg.outputTranscript) {
            setLiveTranscriptLog((prev) => [
              ...prev.slice(-5),
              `Asistente: ${msg.outputTranscript}`,
            ]);
          } else if (msg.error) {
            setLiveStatusText(msg.error);
          }
        } catch {
          // ignore
        }
      };

      ws.onerror = () => {
        setLiveStatusText(
          lang === 'es'
            ? 'Conexión Live finalizada. Puedes usar el chat o dictado por voz.'
            : 'Live connection closed. You can use chat or voice dictation.'
        );
      };

      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      mediaStreamRef.current = stream;

      const inCtx = new AudioContext({ sampleRate: 16000 });
      inputAudioCtxRef.current = inCtx;
      const source = inCtx.createMediaStreamSource(stream);
      const processor = inCtx.createScriptProcessor(4096, 1, 1);

      processor.onaudioprocess = (e) => {
        if (wsRef.current && wsRef.current.readyState === WebSocket.OPEN) {
          const base64Audio = float32ToBase64PCM(
            e.inputBuffer.getChannelData(0)
          );
          wsRef.current.send(JSON.stringify({ audio: base64Audio }));
        }
      };

      source.connect(processor);
      processor.connect(inCtx.destination);
    } catch {
      setLiveStatusText(
        lang === 'es'
          ? 'Permiso de micrófono no concedido o no disponible en este navegador. Usa los botones de consulta rápida abajo.'
          : 'Microphone permission not granted or unavailable. Use the quick prompt buttons below.'
      );
    }
  };

  const stopLiveVoiceSession = () => {
    setIsLiveVoiceActive(false);
    setLiveStatusText('');
    if (wsRef.current) {
      try {
        wsRef.current.close();
      } catch {
        // ignore
      }
      wsRef.current = null;
    }
    if (mediaStreamRef.current) {
      mediaStreamRef.current.getTracks().forEach((t) => t.stop());
      mediaStreamRef.current = null;
    }
    if (inputAudioCtxRef.current) {
      inputAudioCtxRef.current.close().catch(() => {});
      inputAudioCtxRef.current = null;
    }
    if (outputAudioCtxRef.current) {
      outputAudioCtxRef.current.close().catch(() => {});
      outputAudioCtxRef.current = null;
    }
  };

  const samplePrompts =
    lang === 'es'
      ? [
          'Desde donde estoy, ¿cómo llego a la UASD?',
          '¿Cuánto cuesta el pasaje integrado?',
          '¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?',
          '¿A qué hora cierra el Metro?',
          '¿Qué tarjetas bancarias sin contacto funcionan en los torniquetes?',
        ]
      : [
          'From where I am, how do I get to UASD?',
          'How much is the integrated fare?',
          'How do I get from Los Alcarrizos to Plaza de la Bandera?',
          'When does the Metro close?',
          'Which contactless bank cards work at the turnstiles?',
        ];

  return (
    <div className="flex flex-col gap-3 pb-2 m3-tab-enter">
      {/* Cabecera Compacta Obsidian Glass: Modos Gemini + Voz Live */}
      <div className="rounded-[24px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-3.5 shadow-sm flex flex-col gap-2.5">
        <div className="flex items-center justify-between gap-2">
          <div className="min-w-0">
            <span className="text-[10px] font-bold text-[#0055A5] dark:text-sky-400 flex items-center gap-1 uppercase tracking-wider">
              <Sparkles className="w-3 h-3" />
              RAG Oficial es-DO
            </span>
            <h2 className="text-sm font-extrabold text-slate-900 dark:text-white truncate">
              {lang === 'es' ? 'Asistente independiente' : 'Independent assistant'}
            </h2>
            <p className="text-[11px] text-slate-600 dark:text-slate-400 leading-snug" data-testid="assistant-promise">
              {lang === 'es'
                ? 'Gemini con datos de OPRET y FITRAM · si no responde, contesta el motor local y la burbuja lo dice'
                : "Gemini with OPRET and FITRAM data · if it doesn't answer, the local engine does and the bubble says so"}
            </p>
          </div>

          <button
            type="button"
            onClick={isLiveVoiceActive ? stopLiveVoiceSession : startLiveVoiceSession}
            className={`min-h-[38px] px-3 py-1.5 rounded-2xl text-[11px] font-bold flex items-center gap-1.5 shrink-0 m3-motion active:scale-95 cursor-pointer ${
              isLiveVoiceActive
                ? 'bg-rose-600 text-white animate-pulse'
                : 'bg-gradient-to-r from-[#0055A5] to-[#1E9E5A] text-white shadow-sm'
            }`}
          >
            {isLiveVoiceActive ? <MicOff className="w-3.5 h-3.5" /> : <Radio className="w-3.5 h-3.5" />}
            <span>{isLiveVoiceActive ? 'Detener Voz' : 'Voz Live'}</span>
          </button>
        </div>

        <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar mask-fade-x pr-5">
          {(
            [
              { id: 'fast', label: 'Rápido RAG', icon: Zap },
              { id: 'search', label: 'Search OPRET', icon: Globe },
              { id: 'maps', label: 'Maps SD', icon: MapPin },
            ] as const
          ).map((m) => {
            const Icon = m.icon;
            return (
              <button
                key={m.id}
                type="button"
                onClick={() => setAiMode(m.id)}
                className={`min-h-[34px] px-3 py-1 rounded-full border text-[11px] font-bold whitespace-nowrap shrink-0 flex items-center gap-1.5 m3-motion active:scale-95 cursor-pointer ${
                  aiMode === m.id
                    ? 'bg-[#0055A5] border-sky-400/50 text-white shadow-sm'
                    : 'bg-slate-100 dark:bg-[#171C28] border-slate-200/70 dark:border-white/8 text-slate-700 dark:text-slate-300'
                }`}
              >
                <Icon className="w-3 h-3" />
                {m.label}
              </button>
            );
          })}
        </div>

        {liveStatusText && (
          <div className="text-[11px] text-amber-800 dark:text-amber-300 bg-amber-50 dark:bg-[#171C28] px-3 py-2 rounded-xl border border-amber-300/50 dark:border-amber-500/25 leading-snug">
            {liveStatusText}
          </div>
        )}

        {liveTranscriptLog.length > 0 && (
          <div className="text-[11px] text-slate-700 dark:text-slate-200 bg-slate-100 dark:bg-[#07090E] px-3 py-2 rounded-xl border border-slate-200/70 dark:border-white/8 flex flex-col gap-1 max-h-24 overflow-y-auto">
            {liveTranscriptLog.map((line, i) => (
              <div key={i}>{line}</div>
            ))}
          </div>
        )}
      </div>

      {/* Hilo de Conversación Multi-Turno y Consultas Rápidas */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-3.5 shadow-sm flex flex-col justify-between min-h-[495px]">
        {/* Botones de Preguntas Frecuentes (Deslizables con máscara fade) */}
        <div className="pb-2.5 border-b border-slate-200/70 dark:border-white/8">
          <div className="text-[10px] font-bold text-slate-500 dark:text-slate-400 uppercase tracking-wider mb-1.5">
            {lang === 'es' ? 'Consultas rápidas verificadas' : 'Verified quick queries'}
          </div>
          <div className="flex flex-nowrap overflow-x-auto gap-1.5 no-scrollbar mask-fade-x pr-5 pb-0.5">
            {samplePrompts.map((prompt, idx) => (
              <button
                key={idx}
                type="button"
                onClick={() => onSendMessage(prompt, aiMode)}
                disabled={isSending}
                className="min-h-[40px] px-3 py-1.5 rounded-full bg-slate-100 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 hover:bg-[#0055A5]/15 hover:text-[#0055A5] dark:hover:text-sky-300 text-[11px] font-semibold text-slate-700 dark:text-slate-200 whitespace-nowrap shrink-0 m3-motion active:scale-95 cursor-pointer"
              >
                {idx === 0 && <LocateFixed className="inline w-3 h-3 mr-1 -mt-0.5 text-[#0055A5] dark:text-sky-300" />}
                {prompt}
              </button>
            ))}
          </div>
        </div>

        {/* Hilo Scrollable de Mensajes */}
        <div
          ref={threadContainerRef}
          className="flex-1 overflow-y-auto py-3 flex flex-col gap-3 max-h-[360px]"
          data-testid="ai-chat-thread"
          role="log"
          aria-live="polite"
          aria-label={lang === 'es' ? 'Conversación con el asistente' : 'Assistant conversation'}
        >
          {messages.map((msg) => {
            const isUser = msg.role === 'user';
            // Deduplicate grounding links by URI
            const uniqueGrounding = msg.groundingLinks
              ? Array.from(
                  new Map(msg.groundingLinks.map((l) => [l.uri, l])).values()
                )
              : [];

            return (
              <div
                key={msg.id}
                className={`flex flex-col ${isUser ? 'items-end' : 'items-start'}`}
              >
                <div
                  className={`max-w-[92%] rounded-[20px] p-3.5 text-xs overflow-hidden ${
                    isUser
                      ? 'bg-[#0055A5] text-white rounded-br-md shadow-sm'
                      : 'bg-slate-100 dark:bg-[#171C28] text-slate-900 dark:text-slate-100 border border-slate-200/70 dark:border-white/8 rounded-bl-md'
                  }`}
                >
                  <FormattedChatBody text={isUser ? msg.text : humanizePending(msg.text, lang)} isUser={isUser} />

                  {/* Tarjeta de Ruta Calculada Adjunta */}
                  {msg.matchedRoute && (
                    <div className="mt-2.5 p-2.5 rounded-2xl bg-white dark:bg-[#10141E] border border-slate-200 dark:border-white/10 flex flex-col gap-2">
                      <div>
                        <div className="text-[11px] font-bold text-slate-900 dark:text-white">
                          {msg.matchedRoute.origin.officialName} →{' '}
                          {msg.matchedRoute.destination.officialName}
                        </div>
                        <div className="text-[10px] font-mono-tabular text-slate-500 dark:text-slate-400">
                          RD${msg.matchedRoute.fareDOP}.00 · ~{msg.matchedRoute.totalMinutes} min ·{' '}
                          {msg.matchedRoute.orderedStations.length} paradas
                        </div>
                      </div>
                      <button
                        type="button"
                        onClick={() => onViewRouteOnMap(msg.matchedRoute!)}
                        className="w-full min-h-[34px] px-3 py-1.5 rounded-xl bg-[#0055A5] text-white text-[11px] font-bold flex items-center justify-center gap-1 m3-motion active:scale-95 cursor-pointer"
                      >
                        <MapPin className="w-3.5 h-3.5" />
                        {lang === 'es' ? 'Ver ruta en el mapa' : 'View route on map'}
                      </button>
                    </div>
                  )}

                  {/* Enlaces de Grounding en chips limpios */}
                  {uniqueGrounding.length > 0 && (
                    <div className="mt-2.5 pt-2 border-t border-slate-200/70 dark:border-white/8 flex flex-col gap-1.5">
                      <span className="text-[9px] font-bold text-slate-500 uppercase tracking-wider">
                        Fuentes Verificadas:
                      </span>
                      <div className="flex flex-wrap gap-1.5">
                        {uniqueGrounding.map((link, idx) => (
                          <a
                            key={idx}
                            href={link.uri}
                            target="_blank"
                            rel="noopener noreferrer"
                            className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-sky-500/15 border border-sky-400/30 text-[10px] font-bold text-[#0055A5] dark:text-sky-300 hover:bg-sky-500/25 m3-motion max-w-full"
                          >
                            <ExternalLink className="w-2.5 h-2.5 shrink-0" />
                            <span className="truncate max-w-[190px]">{link.title}</span>
                          </a>
                        ))}
                      </div>
                    </div>
                  )}

                  {/* Pie con botón TTS */}
                  {!isUser && (
                    <div className="mt-2 pt-2 border-t border-slate-200/60 dark:border-white/8 flex items-center justify-between gap-2 text-[10px] text-slate-500 dark:text-slate-400">
                      {(() => {
                        const src = messageSource(msg);
                        const Icon = src?.source === 'gemini' ? Sparkles : HardDrive;
                        return (
                          <span
                            className="flex items-center gap-1 min-w-0 text-slate-600 dark:text-slate-400"
                            data-testid="assistant-source-label"
                            title={src?.model ? `${src.model} · ${dataset.schemaVersion}` : dataset.schemaVersion}
                          >
                            <Icon className="w-3 h-3 shrink-0" />
                            <span className="truncate">{sourceLabel(src, lang)}</span>
                          </span>
                        );
                      })()}
                      <button
                        type="button"
                        onClick={() => onSpeakText(humanizePending(msg.text, lang).replace(/\*\*/g, ''))}
                        disabled={isSpeakingTts}
                        aria-label={lang === 'es' ? 'Escuchar respuesta' : 'Listen to answer'}
                        className="min-h-[36px] px-2.5 py-1 rounded-xl bg-slate-200/80 dark:bg-white/10 text-slate-800 dark:text-slate-200 font-bold flex items-center gap-1 shrink-0 active:scale-95 m3-motion cursor-pointer"
                      >
                        <Volume2 className="w-3 h-3" />
                        {lang === 'es' ? 'Voz' : 'TTS'}
                      </button>
                    </div>
                  )}
                </div>
              </div>
            );
          })}

          {isSending && (
            <div className="flex items-center gap-2 text-xs text-slate-500 dark:text-slate-400 px-2">
              <Sparkles className="w-4 h-4 animate-spin text-[#0055A5] dark:text-sky-400" />
              <span>
                {lang === 'es'
                  ? 'Consultando… (si Gemini tarda, se reintenta una vez)'
                  : 'Thinking… (if Gemini is slow, it retries once)'}
              </span>
            </div>
          )}
        </div>

        {/* Barra de Entrada de Texto y Dictado por Voz */}
        <form
          onSubmit={handleFormSubmit}
          className="pt-2.5 border-t border-slate-200/70 dark:border-white/8 flex items-center gap-2"
        >
          <button
            type="button"
            onClick={toggleVoiceDictation}
            aria-label={lang === 'es' ? 'Dictar pregunta por voz' : 'Voice dictation'}
            className={`min-h-[44px] min-w-[44px] rounded-2xl flex items-center justify-center m3-motion active:scale-95 cursor-pointer shrink-0 border ${
              isListeningDictation
                ? 'bg-rose-600 border-rose-400 text-white'
                : 'bg-slate-100 dark:bg-[#171C28] border-slate-200/70 dark:border-white/8 text-slate-700 dark:text-slate-200'
            }`}
          >
            <Mic className="w-4 h-4" />
          </button>

          <input
            type="text"
            value={inputText}
            onChange={(e) => setInputText(e.target.value)}
            placeholder={
              lang === 'es'
                ? 'Pregunta una ruta, tarifa o estación...'
                : 'Ask a route, fare, or station...'
            }
            aria-label={lang === 'es' ? 'Escribe tu consulta para el asistente' : 'Type your question for the assistant'}
            className="flex-1 min-w-0 min-h-[44px] px-3.5 py-2 rounded-2xl bg-slate-100 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 text-xs text-slate-900 dark:text-white placeholder:text-slate-400 focus:outline-none focus:ring-2 focus:ring-[#0055A5]"
          />

          <button
            type="submit"
            disabled={!inputText.trim() || isSending}
            aria-label={lang === 'es' ? 'Enviar mensaje' : 'Send message'}
            className="min-h-[44px] min-w-[44px] px-3 rounded-2xl bg-[#0055A5] hover:bg-[#004488] disabled:opacity-45 text-white text-xs font-bold flex items-center justify-center m3-motion active:scale-95 cursor-pointer shrink-0"
          >
            <Send className="w-4 h-4" />
          </button>
        </form>
      </div>
    </div>
  );
};
