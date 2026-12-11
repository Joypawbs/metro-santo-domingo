/**
 * @file FaresAndTimerTab.tsx
 * @description Calculadora oficial de tarifas (RD$20 Metro solo vs RD$35 Tarifa Integrada SIT),
 * temporizador visible de ventana de transbordo de 90 minutos, medios de pago, exenciones,
 * avisos oficiales verificados (sin simular telemetría en vivo) con resumen rápido de IA
 * (`gemini-3.1-flash-lite`) y lectura por voz (`gemini-3.8-flash-tts`).
 */

import React, { useEffect, useState } from 'react';
import {
  AlertTriangle,
  Calculator,
  ChevronDown,
  CreditCard,
  ExternalLink,
  Play,
  RotateCcw,
  ShieldCheck,
  Sparkles,
  Timer,
  Volume2,
} from 'lucide-react';
import {
  OfficialServiceNotice,
  OfficialTransitNetworkDataset,
} from '../data/officialTransitData';
import { calculateTransferWindowStatus } from '../utils/transitEngine';
import { DataFreshnessNote } from './DataFreshnessNote';

interface FaresAndTimerTabProps {
  dataset: OfficialTransitNetworkDataset;
  timerStartedAtMs: number | null;
  onStartTimer: () => void;
  onResetTimer: () => void;
  onSpeakText: (text: string) => void;
  isSpeakingTts: boolean;
  lang: 'es' | 'en';
  verifiedStaleAfterDays?: number;
}

export const FaresAndTimerTab: React.FC<FaresAndTimerTabProps> = ({
  dataset,
  timerStartedAtMs,
  onStartTimer,
  onResetTimer,
  onSpeakText,
  isSpeakingTts,
  lang,
  verifiedStaleAfterDays = 60,
}) => {
  const [nowMs, setNowMs] = useState<number>(Date.now());
  const [tripsPerDay, setTripsPerDay] = useState<number>(2);
  const [daysPerMonth, setDaysPerMonth] = useState<number>(22);
  const [tripModeType, setTripModeType] = useState<'METRO_ONLY' | 'INTEGRATED_SIT'>('INTEGRATED_SIT');
  const [needNewCard, setNeedNewCard] = useState<boolean>(false);
  const [isClarificationOpen, setIsClarificationOpen] = useState<boolean>(false);

  const [noticeSummaries, setNoticeSummaries] = useState<Record<string, string>>({});
  const [summarizingId, setSummarizingId] = useState<string | null>(null);

  useEffect(() => {
    const interval = setInterval(() => {
      setNowMs(Date.now());
    }, 1000);
    return () => clearInterval(interval);
  }, []);

  const windowStatus = calculateTransferWindowStatus(
    timerStartedAtMs,
    nowMs,
    dataset.fareRules.integratedSit.transferWindowMinutes
  );

  // Cálculo del presupuesto usando estrictamente las reglas como datos del JSON oficial
  const unitFareDOP =
    tripModeType === 'METRO_ONLY'
      ? dataset.fareRules.metroSingle.amountDOP
      : dataset.fareRules.integratedSit.amountDOP;

  // Antes de la tarifa integrada (13 jul 2026) un viaje combinado costaba en promedio RD$55 (El Caribe, 13 jul 2026)
  const unintegratedMultimodalCost = 55;
  const cardCost = needNewCard
    ? dataset.paymentMethods.find((p) => p.id === 'PAY_CARD_SIT_METRO')?.issuanceCostDOP || 60
    : 0;

  const dailyTotalDOP = tripsPerDay * unitFareDOP;
  const monthlyTotalDOP = dailyTotalDOP * daysPerMonth + cardCost;
  const monthlySavingsWithSitDOP =
    tripModeType === 'INTEGRATED_SIT'
      ? tripsPerDay * daysPerMonth * (unintegratedMultimodalCost - unitFareDOP)
      : 0;

  const handleSummarizeNotice = async (notice: OfficialServiceNotice) => {
    setSummarizingId(notice.id);
    try {
      const res = await fetch('/api/ai/quick-summary', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          textToSummarize: lang === 'es' ? notice.bodyEs : notice.bodyEn,
          lang,
        }),
      });
      const data = await res.json();
      if (data.summary) {
        setNoticeSummaries((prev) => ({ ...prev, [notice.id]: data.summary }));
      }
    } catch {
      setNoticeSummaries((prev) => ({
        ...prev,
        [notice.id]: lang === 'es' ? notice.bodyEs : notice.bodyEn,
      }));
    } finally {
      setSummarizingId(null);
    }
  };

  const clarificationText =
    lang === 'es'
      ? dataset.fareRules.uiClarificationBannerEs
      : dataset.fareRules.uiClarificationBannerEn;

  return (
    <div className="flex flex-col gap-3.5 pb-2 m3-tab-enter">
      <DataFreshnessNote
        verifiedAt={dataset.lastVerifiedDate}
        staleAfterDays={verifiedStaleAfterDays}
        lang={lang}
        className="px-1"
      />

      {/* Acordeón Compacto de Aclaración Oficial (RD$20 vs RD$35) + Botón de Audio en 1 sola fila */}
      <div
        className="rounded-2xl bg-amber-50 dark:bg-amber-950/25 border border-amber-300/70 dark:border-amber-500/25 overflow-hidden shadow-xs"
        data-testid="fare-clarification-accordion"
      >
        <div className="px-3 py-2 flex items-center justify-between gap-2">
          <button
            type="button"
            onClick={() => setIsClarificationOpen((prev) => !prev)}
            aria-expanded={isClarificationOpen}
            className="flex-1 min-w-0 flex items-center gap-2 text-left cursor-pointer py-0.5"
          >
            <AlertTriangle className="w-4 h-4 text-amber-600 dark:text-amber-400 shrink-0" />
            <div className="min-w-0 flex-1">
              <div className="text-[11px] font-extrabold text-amber-950 dark:text-amber-200 truncate">
                {lang === 'es'
                  ? 'Aclaración Oficial · Metro RD$20 / tope SIT RD$35'
                  : 'Official Note · Metro RD$20 / SIT cap RD$35'}
              </div>
              <div className="text-[10px] text-amber-800/80 dark:text-amber-300/75 truncate">
                {isClarificationOpen
                  ? lang === 'es'
                    ? 'Toca para contraer'
                    : 'Tap to collapse'
                  : lang === 'es'
                  ? 'Toca para ver cuándo aplica cada tarifa'
                  : 'Tap to see when each fare applies'}
              </div>
            </div>
            <ChevronDown
              className={`w-4 h-4 text-amber-600 dark:text-amber-400 shrink-0 transition-transform duration-200 ${
                isClarificationOpen ? 'rotate-180' : ''
              }`}
            />
          </button>

          <button
            type="button"
            onClick={(e) => {
              e.stopPropagation();
              onSpeakText(clarificationText);
            }}
            disabled={isSpeakingTts}
            aria-label={lang === 'es' ? 'Escuchar aclaración oficial' : 'Listen to official note'}
            title={lang === 'es' ? 'Escuchar aclaración' : 'Listen'}
            className="h-8 px-2.5 rounded-xl bg-amber-500/20 hover:bg-amber-500/30 border border-amber-500/35 text-amber-800 dark:text-amber-200 text-[10px] font-bold flex items-center gap-1 shrink-0 active:scale-95 m3-motion cursor-pointer"
          >
            <Volume2 className="w-3.5 h-3.5" />
            <span>{lang === 'es' ? 'Audio' : 'Audio'}</span>
          </button>
        </div>

        {isClarificationOpen && (
          <div className="px-3.5 pb-3 pt-1 border-t border-amber-300/40 dark:border-amber-500/20 text-[11px] text-amber-950 dark:text-amber-100 leading-relaxed m3-tab-enter">
            {clarificationText}
          </div>
        )}
      </div>

      {/* Temporizador Visible de Ventana de Transbordo de 90 Minutos (Protagonista inmediato) */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 shadow-sm flex flex-col gap-3.5">
        <div>
          <div className="flex items-center justify-between gap-2 mb-1">
            <span className="text-[11px] font-bold text-[#0055A5] dark:text-sky-400 flex items-center gap-1.5 uppercase tracking-wider">
              <Timer className="w-3.5 h-3.5" />
              {lang === 'es'
                ? 'Ventana Transbordo SIT (90 Min)'
                : 'SIT Transfer Window (90 Min)'}
            </span>
            <span className="text-xs font-mono-tabular font-bold text-emerald-600 dark:text-emerald-400">
              RD${dataset.fareRules.integratedSit.amountDOP}.00
            </span>
          </div>
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white tracking-tight">
            {lang === 'es'
              ? 'Cronómetro de Validación en Torniquete'
              : 'Turnstile Validation Countdown'}
          </h2>
          <div className="obsidian-heading-accent mt-1.5" />
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-1.5 leading-relaxed">
            {lang === 'es'
              ? 'Se inicia automáticamente al pagar Corredor SIT por NFC o al pulsar Activar 90 Min.'
              : 'Starts automatically on SIT NFC tap or when pressing Start 90 Min.'}
          </p>
        </div>

        {/* Reloj Digital Tabular */}
        <div className="bg-[#07090E] text-white rounded-[22px] p-5 text-center border border-white/8 flex flex-col items-center gap-2.5 shadow-inner">
          <div className="text-[10px] text-slate-400 uppercase tracking-widest font-semibold">
            {windowStatus.isActive
              ? lang === 'es'
                ? 'Tiempo Restante de Transbordo Integrado'
                : 'Remaining Integrated Transfer Time'
              : lang === 'es'
              ? 'Ventana Lista para Iniciar (90:00)'
              : 'Window Ready to Start (90:00)'}
          </div>
          <div
            className={`text-4xl font-extrabold font-mono-tabular tracking-tight ${
              windowStatus.urgencyLevel === 'CRITICAL_5M'
                ? 'text-rose-400'
                : windowStatus.urgencyLevel === 'WARNING_15M'
                ? 'text-amber-400'
                : 'text-emerald-400'
            }`}
            data-testid="transfer-window-clock"
          >
            {windowStatus.remainingFormatted}
          </div>

          <div className="w-full h-2 bg-white/10 rounded-full overflow-hidden">
            <div
              className="h-full bg-gradient-to-r from-[#0055A5] to-[#1E9E5A] transition-all duration-500"
              style={{ width: `${windowStatus.progressPercent}%` }}
            />
          </div>

          <div className="text-[11px] text-slate-300 leading-snug">
            {windowStatus.isActive
              ? lang === 'es'
                ? 'Transbordo activo entre Metro, Teleférico L1/L2, OMSA y Corredores SIT cubiertos por el tope de RD$35.00.'
                : 'Active transfer across Metro, Cable Car L1/L2, OMSA, and SIT Corridors covered by the RD$35.00 cap.'
              : lang === 'es'
              ? 'Presiona "Activar 90 Min" al iniciar tu viaje multimodal.'
              : 'Press "Start 90 Min" when starting your multimodal ride.'}
          </div>
        </div>

        <div className="grid grid-cols-2 gap-2.5">
          <button
            type="button"
            onClick={onStartTimer}
            className="min-h-[44px] px-3 py-2.5 rounded-2xl bg-gradient-to-r from-[#0055A5] to-[#1E9E5A] text-white text-xs font-bold flex items-center justify-center gap-1.5 shadow-sm m3-motion active:scale-95 cursor-pointer"
          >
            <Play className="w-4 h-4 shrink-0" />
            <span>{lang === 'es' ? 'Activar 90 Min' : 'Start 90 Min'}</span>
          </button>
          <button
            type="button"
            onClick={onResetTimer}
            className="min-h-[44px] px-3 py-2.5 rounded-2xl bg-slate-100 dark:bg-[#171C28] hover:bg-slate-200 dark:hover:bg-[#1F2636] border border-slate-200/70 dark:border-white/8 text-slate-800 dark:text-slate-200 text-xs font-semibold flex items-center justify-center gap-1.5 m3-motion active:scale-95 cursor-pointer"
          >
            <RotateCcw className="w-4 h-4 shrink-0" />
            <span>{lang === 'es' ? 'Reiniciar' : 'Reset'}</span>
          </button>
        </div>
      </div>

      {/* Calculadora Interactiva de Tarifa y Presupuesto Mensual */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 shadow-sm flex flex-col gap-3.5">
        <div>
          <div className="flex items-center justify-between gap-2 mb-1">
            <span className="text-[11px] font-bold text-emerald-600 dark:text-emerald-400 flex items-center gap-1.5 uppercase tracking-wider">
              <Calculator className="w-3.5 h-3.5" />
              {lang === 'es' ? 'Calculadora SIT' : 'SIT Calculator'}
            </span>
            <span className="text-[10px] font-mono-tabular text-slate-500 dark:text-slate-400">
              {dataset.lastVerifiedDate}
            </span>
          </div>
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white tracking-tight">
            {lang === 'es'
              ? 'Tarifa Oficial: Metro RD$20 · Integrada RD$35'
              : 'Official Fare: Metro RD$20 · Integrated RD$35'}
          </h2>
          <div className="obsidian-heading-accent mt-1.5" />
        </div>

        {/* Selector de Modalidad de Viaje */}
        <div className="grid grid-cols-2 gap-2.5">
          <button
            type="button"
            onClick={() => setTripModeType('METRO_ONLY')}
            className={`p-3 rounded-2xl border text-left m3-motion active:scale-95 cursor-pointer ${
              tripModeType === 'METRO_ONLY'
                ? 'bg-[#0055A5]/15 border-[#0055A5] text-slate-900 dark:text-white'
                : 'bg-slate-50 dark:bg-[#171C28] border-slate-200/70 dark:border-white/8 text-slate-600 dark:text-slate-300'
            }`}
          >
            <div className="text-lg font-extrabold font-mono-tabular text-[#0055A5] dark:text-sky-400 leading-none">
              RD${dataset.fareRules.metroSingle.amountDOP}
            </div>
            <div className="text-[11px] font-bold mt-1.5 leading-tight">
              {lang === 'es' ? 'Solo Metro' : 'Metro Only'}
            </div>
            <p className="text-[10px] text-slate-500 dark:text-slate-400 mt-1 leading-snug">
              {lang === 'es' ? 'L1↔L2 y L2↔T1 gratis' : 'Free L1↔L2 & L2↔T1'}
            </p>
          </button>

          <button
            type="button"
            onClick={() => setTripModeType('INTEGRATED_SIT')}
            className={`p-3 rounded-2xl border text-left m3-motion active:scale-95 cursor-pointer ${
              tripModeType === 'INTEGRATED_SIT'
                ? 'bg-amber-500/15 border-amber-500 text-slate-900 dark:text-white'
                : 'bg-slate-50 dark:bg-[#171C28] border-slate-200/70 dark:border-white/8 text-slate-600 dark:text-slate-300'
            }`}
          >
            <div className="text-lg font-extrabold font-mono-tabular text-amber-600 dark:text-amber-400 leading-none">
              RD${dataset.fareRules.integratedSit.amountDOP}
            </div>
            <div className="text-[11px] font-bold mt-1.5 leading-tight">
              {lang === 'es' ? 'Integrada SIT' : 'SIT Integrated'}
            </div>
            <p className="text-[10px] text-slate-500 dark:text-slate-400 mt-1 leading-snug">
              {lang === 'es' ? 'Metro + T2 + Bus (90m)' : 'Metro + T2 + Bus (90m)'}
            </p>
          </button>
        </div>

        {/* Controles Deslizantes */}
        <div className="grid grid-cols-2 gap-2.5">
          <div className="p-3 rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8">
            <div className="flex items-center justify-between text-[11px] font-semibold mb-1.5">
              <span>{lang === 'es' ? 'Viajes/día' : 'Trips/day'}</span>
              <span className="font-mono-tabular font-bold text-[#0055A5] dark:text-sky-400">
                {tripsPerDay}
              </span>
            </div>
            <input
              type="range"
              min={1}
              max={6}
              value={tripsPerDay}
              onChange={(e) => setTripsPerDay(Number(e.target.value))}
              aria-label="Viajes por día"
              className="w-full accent-[#0055A5]"
            />
          </div>

          <div className="p-3 rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8">
            <div className="flex items-center justify-between text-[11px] font-semibold mb-1.5">
              <span>{lang === 'es' ? 'Días/mes' : 'Days/mo'}</span>
              <span className="font-mono-tabular font-bold text-emerald-600 dark:text-emerald-400">
                {daysPerMonth}
              </span>
            </div>
            <input
              type="range"
              min={1}
              max={30}
              value={daysPerMonth}
              onChange={(e) => setDaysPerMonth(Number(e.target.value))}
              aria-label="Días de viaje al mes"
              className="w-full accent-emerald-600"
            />
          </div>
        </div>

        {/* Material 3 Switch para nueva Tarjeta SIT */}
        <button
          type="button"
          role="switch"
          aria-checked={needNewCard}
          onClick={() => setNeedNewCard((prev) => !prev)}
          className="flex items-center justify-between gap-3 px-3.5 py-2.5 rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 cursor-pointer text-[11px] leading-snug text-left m3-motion"
        >
          <span className="text-slate-700 dark:text-slate-200 font-medium">
            {lang === 'es'
              ? 'Incluir nueva Tarjeta Recargable SIT/Metro (RD$60, incluye recarga mínima de RD$40)'
              : 'Include new Reloadable SIT/Metro Card (RD$60, includes RD$40 minimum top-up)'}
          </span>
          <span
            className={`relative inline-flex h-6 w-11 shrink-0 items-center rounded-full border transition-colors duration-200 ${
              needNewCard
                ? 'bg-[#0055A5] border-sky-400/50'
                : 'bg-slate-300 dark:bg-[#0D1119] border-slate-300 dark:border-white/15'
            }`}
          >
            <span
              className={`inline-block h-4 w-4 rounded-full bg-white shadow-sm transition-transform duration-200 ${
                needNewCard ? 'translate-x-5.5' : 'translate-x-1'
              }`}
            />
          </span>
        </button>

        {/* Resumen de Costo Diario, Mensual y Ahorro */}
        <div className="grid grid-cols-3 gap-2 p-3.5 rounded-[20px] bg-[#07090E] text-white border border-white/8">
          <div>
            <div className="text-[9px] text-slate-400 uppercase font-semibold">
              {lang === 'es' ? 'Diario' : 'Daily'}
            </div>
            <div className="text-base font-extrabold font-mono-tabular text-white mt-0.5">
              RD${dailyTotalDOP}
            </div>
          </div>
          <div>
            <div className="text-[9px] text-slate-400 uppercase font-semibold">
              {lang === 'es' ? 'Mensual' : 'Monthly'}
            </div>
            <div className="text-base font-extrabold font-mono-tabular text-amber-400 mt-0.5">
              RD${monthlyTotalDOP}
            </div>
          </div>
          <div>
            <div className="text-[9px] text-slate-400 uppercase font-semibold">
              {lang === 'es' ? 'Ahorro SIT' : 'SIT Saved'}
            </div>
            <div className="text-base font-extrabold font-mono-tabular text-emerald-400 mt-0.5">
              RD${monthlySavingsWithSitDOP}
            </div>
          </div>
        </div>
      </div>

      {/* Medios de Pago Habilitados */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 shadow-sm flex flex-col gap-2.5">
        <h3 className="text-sm font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
          <CreditCard className="w-4 h-4 text-[#0055A5] dark:text-sky-400" />
          {lang === 'es' ? 'Medios de Pago Habilitados' : 'Accepted Payment Methods'}
        </h3>
        <div className="flex flex-col gap-2">
          {dataset.paymentMethods.map((pm) => (
            <div
              key={pm.id}
              className="p-3 rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 text-xs flex flex-col gap-1"
            >
              <div className="flex items-center justify-between gap-2">
                <span className="font-bold text-slate-900 dark:text-white">
                  {lang === 'es' ? pm.nameEs : pm.nameEn}
                </span>
                <span className="font-mono-tabular text-[10px] font-semibold text-emerald-600 dark:text-emerald-400 shrink-0">
                  {pm.supportsIntegratedWindow ? '✓ 90 min' : '1 viaje'}
                </span>
              </div>
              <p className="text-[11px] text-slate-600 dark:text-slate-300 leading-relaxed">
                {lang === 'es' ? pm.notesEs : pm.notesEn}
              </p>
            </div>
          ))}
        </div>
      </div>

      {/* Exenciones Oficiales */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 shadow-sm flex flex-col gap-2.5">
        <h3 className="text-sm font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
          <ShieldCheck className="w-4 h-4 text-emerald-500" />
          {lang === 'es' ? 'Exenciones Oficiales' : 'Official Exemptions'}
        </h3>
        <div className="flex flex-col gap-2">
          {dataset.exemptions.map((ex) => (
            <div
              key={ex.id}
              className="p-3 rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 text-xs flex flex-col gap-1"
            >
              <div className="flex items-center justify-between gap-2">
                <span className="font-bold text-slate-900 dark:text-white">
                  {lang === 'es' ? ex.beneficiaryEs : ex.beneficiaryEn}
                </span>
                <span className="font-mono-tabular font-bold text-[11px] text-emerald-600 dark:text-emerald-400 shrink-0">
                  {ex.discountPercent}% Exento
                </span>
              </div>
              <p className="text-[11px] text-slate-600 dark:text-slate-300 leading-relaxed">
                {lang === 'es' ? ex.conditionEs : ex.conditionEn}
              </p>
            </div>
          ))}
        </div>
      </div>

      {/* Avisos Oficiales Verificados (OPRET / FITRAM) con Resumen IA */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 shadow-sm flex flex-col gap-3">
        <div>
          <h3 className="text-sm font-extrabold text-slate-900 dark:text-white">
            {lang === 'es'
              ? 'Avisos Oficiales (OPRET / FITRAM)'
              : 'Official Advisories (OPRET / FITRAM)'}
          </h3>
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5">
            {lang === 'es'
              ? 'Fuentes oficiales verificables. Sin telemetría simulada.'
              : 'Verifiable official sources. Zero simulated telemetry.'}
          </p>
        </div>

        <div className="flex flex-col gap-2.5">
          {dataset.officialNotices.map((notice) => {
            const summary = noticeSummaries[notice.id];
            return (
              <div
                key={notice.id}
                className="p-3.5 rounded-2xl bg-slate-50 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 flex flex-col gap-2.5"
              >
                <div className="flex items-center justify-between text-[10px] text-slate-500 dark:text-slate-400">
                  <span className="font-bold text-[#0055A5] dark:text-sky-400">
                    {notice.sourceEntity}
                  </span>
                  <span className="font-mono-tabular">{notice.publishedDate}</span>
                </div>
                <h4 className="text-xs font-bold text-slate-900 dark:text-white leading-snug">
                  {lang === 'es' ? notice.titleEs : notice.titleEn}
                </h4>
                <p className="text-[11px] text-slate-600 dark:text-slate-300 leading-relaxed">
                  {lang === 'es' ? notice.bodyEs : notice.bodyEn}
                </p>

                {summary && (
                  <div className="p-2.5 rounded-xl bg-emerald-500/10 border border-emerald-500/30 text-[11px] text-emerald-950 dark:text-emerald-200">
                    <div className="font-bold mb-1 flex items-center gap-1">
                      <Sparkles className="w-3 h-3" />
                      {lang === 'es' ? 'Resumen IA:' : 'AI Summary:'}
                    </div>
                    <p className="whitespace-pre-line">{summary}</p>
                  </div>
                )}

                <div className="flex items-center justify-between gap-2 pt-2 border-t border-slate-200/60 dark:border-white/8">
                  <button
                    type="button"
                    onClick={() => handleSummarizeNotice(notice)}
                    disabled={summarizingId === notice.id}
                    className="min-h-[34px] px-2.5 py-1 rounded-xl bg-[#0055A5]/15 text-[#0055A5] dark:text-sky-300 text-[11px] font-bold flex items-center gap-1 m3-motion active:scale-95 cursor-pointer"
                  >
                    <Sparkles className="w-3 h-3" />
                    {summarizingId === notice.id
                      ? lang === 'es'
                        ? 'Resumiendo...'
                        : 'Summarizing...'
                      : lang === 'es'
                      ? 'Resumir con IA'
                      : 'AI Summary'}
                  </button>

                  <div className="flex items-center gap-1.5">
                    <button
                      type="button"
                      onClick={() =>
                        onSpeakText(
                          summary || (lang === 'es' ? notice.bodyEs : notice.bodyEn)
                        )
                      }
                      aria-label={`Leer en voz alta aviso ${notice.titleEs}`}
                      className="min-h-[34px] min-w-[34px] rounded-xl bg-slate-200/80 dark:bg-white/10 text-slate-700 dark:text-slate-200 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
                    >
                      <Volume2 className="w-3.5 h-3.5" />
                    </button>
                    <a
                      href={notice.sourceUrl}
                      target="_blank"
                      rel="noopener noreferrer"
                      aria-label={`Fuente oficial ${notice.sourceEntity}`}
                      className="min-h-[34px] min-w-[34px] rounded-xl bg-slate-200/80 dark:bg-white/10 text-slate-700 dark:text-slate-200 flex items-center justify-center active:scale-95 m3-motion"
                    >
                      <ExternalLink className="w-3.5 h-3.5" />
                    </a>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
};
