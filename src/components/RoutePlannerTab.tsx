/**
 * @file RoutePlannerTab.tsx
 * @description Planificador de rutas Material Design 3 Offline-First con línea de tiempo
 * vertical limpia que resalta visualmente los transbordos gratuitos (Juan Pablo Duarte,
 * Eduardo Brito/Gualey y Los Alcarrizos), tiempo estimado y tarifa oficial exacta (RD$20 / RD$35).
 */

import React, { useMemo, useState } from 'react';
import {
  Accessibility,
  ChevronDown,
  LocateFixed,
  WalletCards,
  AlertCircle,
  ArrowRightLeft,
  Bookmark,
  Briefcase,
  Bus,
  Check,
  Clock,
  GraduationCap,
  Home,
  MapPin,
  Navigation2,
  SlidersHorizontal,
  Sparkles,
  Timer,
  Trash2,
} from 'lucide-react';
import {
  OfficialTransitNetworkDataset,
  TransitStation,
} from '../data/officialTransitData';
import {
  ComputedTransitRoute,
  computeOptimalRoute,
} from '../utils/transitEngine';
import { FrequentShortcutRoute } from '../utils/commuterUtils';
import { SavedRouteRecord } from '../lib/firebase';
import { ServiceData } from '../data/serviceData';
import { pendingNoteLine } from '../utils/pendingNote';
import { ServiceBanner } from './ServiceBanner';

interface RoutePlannerTabProps {
  dataset: OfficialTransitNetworkDataset;
  originId: string;
  destinationId: string;
  requireStepFree: boolean;
  includeBusCorridor: boolean;
  onChangeOrigin: (id: string) => void;
  onChangeDestination: (id: string) => void;
  onToggleStepFree: (val: boolean) => void;
  onToggleBusCorridor: (val: boolean) => void;
  onViewRouteOnMap: (route: ComputedTransitRoute) => void;
  onStart90MinTimer: () => void;
  onAskAiAboutRoute: (route: ComputedTransitRoute) => void;
  savedRoutes: SavedRouteRecord[];
  onSaveCurrentRoute: (label: string, route: ComputedTransitRoute) => void;
  onDeleteSavedRoute: (routeId: string) => void;
  frequentShortcuts: FrequentShortcutRoute[];
  onUpdateFrequentShortcut: (
    id: FrequentShortcutRoute['id'],
    originId: string,
    destinationId: string
  ) => void;
  lang: 'es' | 'en';
  /** «Desde aquí»: pone como origen la estación más cercana (pide la ubicación al tocar) */
  onUseNearestAsOrigin: () => void;
  isLocating: boolean;
  /** Saldo anotado de la tarjeta elegida en la Billetera (null si no hay tarjeta) */
  walletBalanceDOP: number | null;
  walletCardTitle?: string;
  serviceData: ServiceData | null;
  /** «Más grande y claro»: lo esencial primero, detalles plegados */
  largeClear: boolean;
}

function getTransferBadgeInfo(
  prevSt: TransitStation,
  nextSt: TransitStation,
  lang: 'es' | 'en'
): { title: string; subtitle: string; isFreeInternal: boolean } {
  const pair = `${prevSt.lineId}->${nextSt.lineId}`;
  if (
    pair === 'L1->L2' ||
    pair === 'L2->L1' ||
    prevSt.officialName.includes('Juan Pablo Duarte')
  ) {
    return {
      title:
        lang === 'es'
          ? 'Transbordo Gratuito · Juan Pablo Duarte'
          : 'Free Transfer · Juan Pablo Duarte',
      subtitle:
        lang === 'es'
          ? `Cambio interno ${prevSt.lineId} → ${nextSt.lineId} sin salir de torniquetes (RD$0 adicional)`
          : `Internal transfer ${prevSt.lineId} → ${nextSt.lineId} inside gates (RD$0 extra)`,
      isFreeInternal: true,
    };
  }
  if (
    pair === 'L2->T1' ||
    pair === 'T1->L2' ||
    prevSt.officialName.includes('Eduardo Brito') ||
    prevSt.officialName.includes('Gualey')
  ) {
    return {
      title:
        lang === 'es'
          ? 'Transbordo Gratuito · Eduardo Brito / Gualey'
          : 'Free Transfer · Eduardo Brito / Gualey',
      subtitle:
        lang === 'es'
          ? `Conexión integrada ${prevSt.lineId} ↔ ${nextSt.lineId} incluida en tu pasaje`
          : `Integrated transfer ${prevSt.lineId} ↔ ${nextSt.lineId} included in fare`,
      isFreeInternal: true,
    };
  }
  if (
    pair === 'T2->L2C' ||
    pair === 'L2C->T2' ||
    pair === 'L2C->L2' ||
    pair === 'L2->L2C' ||
    prevSt.officialName.includes('Alcarrizos') ||
    prevSt.officialName.includes('Pablo Adón')
  ) {
    return {
      title:
        lang === 'es'
          ? 'Transbordo Gratuito SIT · Los Alcarrizos'
          : 'Free SIT Transfer · Los Alcarrizos',
      subtitle:
        lang === 'es'
          ? `Enlace ${prevSt.lineId} → ${nextSt.lineId} cubierto dentro de la ventana integrada de 90 min`
          : `Link ${prevSt.lineId} → ${nextSt.lineId} covered within the 90-min integrated window`,
      isFreeInternal: true,
    };
  }
  return {
    title:
      lang === 'es'
        ? `Transbordo en ${prevSt.officialName}`
        : `Transfer at ${prevSt.officialName}`,
    subtitle:
      lang === 'es'
        ? `Cambia de ${prevSt.lineId} a ${nextSt.lineId}`
        : `Switch from ${prevSt.lineId} to ${nextSt.lineId}`,
    isFreeInternal: false,
  };
}

export const RoutePlannerTab: React.FC<RoutePlannerTabProps> = ({
  dataset,
  originId,
  destinationId,
  requireStepFree,
  includeBusCorridor,
  onChangeOrigin,
  onChangeDestination,
  onToggleStepFree,
  onToggleBusCorridor,
  onViewRouteOnMap,
  onStart90MinTimer,
  onAskAiAboutRoute,
  savedRoutes,
  onSaveCurrentRoute,
  onDeleteSavedRoute,
  frequentShortcuts,
  onUpdateFrequentShortcut,
  lang,
  onUseNearestAsOrigin,
  isLocating,
  walletBalanceDOP,
  walletCardTitle,
  serviceData,
  largeClear,
}) => {
  const [customRouteLabel, setCustomRouteLabel] = useState('');
  const [isEditingShortcuts, setIsEditingShortcuts] = useState(false);
  const [optionsOpen, setOptionsOpen] = useState(false);
  const [stopsOpen, setStopsOpen] = useState(false);
  const t = (es: string, en: string) => (lang === 'es' ? es : en);
  const activeOptionsCount = Number(requireStepFree) + Number(includeBusCorridor);
  const integratedMaxEntries = serviceData?.fares.integratedMaxEntries ?? 3;

  const primaryRoute = useMemo(() => {
    return computeOptimalRoute(
      originId,
      destinationId,
      {
        requireStepFree,
        includeBusCorridor,
        allowPhasedLines: true,
      },
      dataset
    );
  }, [originId, destinationId, requireStepFree, includeBusCorridor, dataset]);

  const alternativeComparisonRoute = useMemo(() => {
    return computeOptimalRoute(
      originId,
      destinationId,
      {
        requireStepFree,
        includeBusCorridor: !includeBusCorridor,
        allowPhasedLines: true,
      },
      dataset
    );
  }, [originId, destinationId, requireStepFree, includeBusCorridor, dataset]);

  const lineColorLookup = useMemo(() => {
    const rec: Record<string, string> = {};
    for (const l of dataset.lines) rec[l.id] = l.colorHex;
    return rec;
  }, [dataset.lines]);

  const handleSwapStations = () => {
    const prevOrigin = originId;
    onChangeOrigin(destinationId);
    onChangeDestination(prevOrigin);
  };

  const quickPresets = [
    {
      labelEs: 'Los Alcarrizos → UASD',
      labelEn: 'Los Alcarrizos → UASD',
      from: 'T2_LOS_ALCARRIZOS',
      to: 'L1_AMIN_ABEL',
      bus: false,
    },
    {
      labelEs: 'Villa Mella → La Feria (RD$20)',
      labelEn: 'Villa Mella → La Feria (RD$20)',
      from: 'L1_MAMA_TINGO',
      to: 'L1_CENTRO_DE_LOS_HEROES',
      bus: false,
    },
    {
      labelEs: 'Sabana Perdida → Megacentro',
      labelEn: 'Sabana Perdida → Megacentro',
      from: 'T1_SABANA_PERDIDA',
      to: 'L2_TRINA_DE_MOYA',
      bus: false,
    },
    {
      labelEs: 'Los Alcarrizos → Plaza Bandera',
      labelEn: 'Los Alcarrizos → Flag Square',
      from: 'T2_LOS_ALCARRIZOS',
      to: 'L2_MARIA_MONTEZ',
      bus: true,
    },
  ];

  const findStationById = (id: string): TransitStation | undefined =>
    dataset.stations.find((s) => s.id === id);

  const shortcutIconMap = {
    CASA: Home,
    TRABAJO: Briefcase,
    UNIVERSIDAD: GraduationCap,
  } as const;

  return (
    <div className="flex flex-col gap-3.5 m3-tab-enter pb-2">
      {/* Origen, destino y opciones plegadas */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 flex flex-col gap-3 shadow-sm">
        <div>
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white tracking-tight">
            {lang === 'es'
              ? 'Planificador de Rutas SIT'
              : 'SIT Multimodal Route Planner'}
          </h2>
          <div className="obsidian-heading-accent mt-1.5" />
          <p className="text-[11px] text-slate-600 dark:text-slate-400 mt-1" hidden={largeClear}>
            {lang === 'es'
              ? 'Offline-First · Transbordos gratuitos y tarifa oficial automática'
              : 'Offline-First · Free transfers & automatic official fare'}
          </p>
        </div>

        {/* Selectores Origen / Destino */}
        <div className="flex flex-col gap-2">
          <div className="flex flex-col gap-1 min-w-0">
            <div className="flex items-center justify-between gap-2">
              <label
                htmlFor="origin-station-select"
                className="text-[11px] font-bold text-slate-600 dark:text-slate-300 flex items-center gap-1.5"
              >
                <MapPin className="w-3.5 h-3.5 text-[#0055A5]" />
                {lang === 'es' ? 'Estación de Origen' : 'Origin Station'}
              </label>
              <button
                type="button"
                onClick={onUseNearestAsOrigin}
                disabled={isLocating}
                data-testid="use-nearest-origin-btn"
                className="min-h-[36px] px-3 py-1 rounded-full bg-[#0055A5]/10 dark:bg-sky-400/15 border border-[#0055A5]/30 dark:border-sky-400/30 text-[11px] font-bold text-[#0055A5] dark:text-sky-300 flex items-center gap-1.5 active:scale-95 m3-motion cursor-pointer disabled:opacity-60"
              >
                <LocateFixed className={`w-3.5 h-3.5 ${isLocating ? 'animate-pulse' : ''}`} />
                {isLocating
                  ? t('Buscando…', 'Locating…')
                  : t('Desde aquí · estación más cercana', 'From here · nearest station')}
              </button>
            </div>
            <select
              id="origin-station-select"
              value={originId}
              onChange={(e) => onChangeOrigin(e.target.value)}
              className="w-full min-w-0 max-w-full min-h-[44px] px-3 py-2 rounded-2xl bg-slate-100 dark:bg-[#171C28] border border-slate-200 dark:border-white/8 text-xs font-semibold text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-[#0055A5]"
            >
              {dataset.lines
                .filter((l) => l.operationalStatus !== 'PLANNED_FUTURE')
                .map((line) => (
                  <optgroup
                    key={line.id}
                    label={`${line.shortCode} — ${
                      lang === 'es' ? line.nameEs : line.nameEn
                    }`}
                  >
                    {dataset.stations
                      .filter((s) => s.lineId === line.id)
                      .sort((a, b) => a.order - b.order)
                      .map((st) => (
                        <option key={st.id} value={st.id}>
                          [{st.lineId}] {st.officialName}
                        </option>
                      ))}
                  </optgroup>
                ))}
            </select>
          </div>

          <div className="flex justify-center -my-1">
            <button
              type="button"
              onClick={handleSwapStations}
              aria-label={t('Invertir origen y destino', 'Swap origin and destination')}
              className="min-h-[34px] px-3 py-1 rounded-full bg-slate-100 dark:bg-[#171C28] border border-slate-200 dark:border-white/10 text-[11px] font-bold text-slate-700 dark:text-slate-200 flex items-center gap-1.5 active:scale-95 m3-motion cursor-pointer"
            >
              <ArrowRightLeft className="w-3.5 h-3.5 text-sky-400" />
              {lang === 'es' ? 'Invertir ruta' : 'Swap'}
            </button>
          </div>

          <div className="flex flex-col gap-1 min-w-0">
            <label
              htmlFor="destination-station-select"
              className="text-[11px] font-bold text-slate-600 dark:text-slate-300 flex items-center gap-1.5"
            >
              <Navigation2 className="w-3.5 h-3.5 text-emerald-500" />
              {lang === 'es' ? 'Estación de Destino' : 'Destination Station'}
            </label>
            <select
              id="destination-station-select"
              value={destinationId}
              onChange={(e) => onChangeDestination(e.target.value)}
              className="w-full min-w-0 max-w-full min-h-[44px] px-3 py-2 rounded-2xl bg-slate-100 dark:bg-[#171C28] border border-slate-200 dark:border-white/8 text-xs font-semibold text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-emerald-500"
            >
              {dataset.lines
                .filter((l) => l.operationalStatus !== 'PLANNED_FUTURE')
                .map((line) => (
                  <optgroup
                    key={line.id}
                    label={`${line.shortCode} — ${
                      lang === 'es' ? line.nameEs : line.nameEn
                    }`}
                  >
                    {dataset.stations
                      .filter((s) => s.lineId === line.id)
                      .sort((a, b) => a.order - b.order)
                      .map((st) => (
                        <option key={st.id} value={st.id}>
                          [{st.lineId}] {st.officialName}
                        </option>
                      ))}
                  </optgroup>
                ))}
            </select>
          </div>
        </div>

        {/* Material Design 3 Animated Switches (Ley 5-13 y Corredor SIT) */}
        <button
          type="button"
          onClick={() => setOptionsOpen((v) => !v)}
          aria-expanded={optionsOpen}
          aria-controls="route-options"
          data-testid="route-options-toggle"
          className="min-h-[44px] px-3 rounded-2xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 flex items-center justify-between gap-2 text-left cursor-pointer m3-motion"
        >
          <span className="flex items-center gap-2 text-xs font-bold text-slate-900 dark:text-white">
            <SlidersHorizontal className="w-3.5 h-3.5 text-sky-500" />
            {t('Opciones', 'Options')}
            <span className="text-[11px] font-semibold text-slate-600 dark:text-slate-400">
              {activeOptionsCount === 0
                ? t('· ninguna activa', '· none on')
                : [requireStepFree && t('Sin escalones', 'Step-free'), includeBusCorridor && t('Corredor SIT', 'SIT corridor')]
                    .filter(Boolean)
                    .map((x) => `· ${x}`)
                    .join(' ')}
            </span>
          </span>
          <ChevronDown className={`w-4 h-4 text-slate-500 transition-transform ${optionsOpen ? 'rotate-180' : ''}`} />
        </button>

        <div id="route-options" hidden={!optionsOpen} className="flex flex-col gap-2">
          <button
            type="button"
            role="switch"
            aria-checked={requireStepFree}
            data-testid="switch-step-free"
            onClick={() => onToggleStepFree(!requireStepFree)}
            className="flex items-center justify-between gap-2.5 p-3 rounded-2xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 cursor-pointer text-left m3-motion"
          >
            <div className="flex items-center gap-2.5 min-w-0">
              <div className="w-8 h-8 rounded-xl bg-sky-500/15 text-sky-500 dark:text-sky-400 flex items-center justify-center shrink-0">
                <Accessibility className="w-4 h-4" />
              </div>
              <div className="min-w-0">
                <div className="text-[11px] font-bold text-slate-900 dark:text-white truncate">
                  {lang === 'es'
                    ? 'Sin escalones (Ley 5-13)'
                    : 'Step-free route (Law 5-13)'}
                </div>
                <div className="text-[10px] text-slate-500 dark:text-slate-400 truncate">
                  {lang === 'es'
                    ? 'Prioriza ascensores y rampas'
                    : 'Prioritizes elevators & ramps'}
                </div>
              </div>
            </div>
            <span
              className={`relative inline-flex h-6 w-11 shrink-0 items-center rounded-full border transition-colors duration-200 ${
                requireStepFree
                  ? 'bg-[#0055A5] border-sky-400/50'
                  : 'bg-slate-300 dark:bg-[#0B0E15] border-slate-300 dark:border-white/15'
              }`}
            >
              <span
                className={`inline-block h-4 w-4 rounded-full bg-white shadow-sm transition-transform duration-200 ${
                  requireStepFree ? 'translate-x-5.5' : 'translate-x-1'
                }`}
              />
            </span>
          </button>

          <button
            type="button"
            role="switch"
            aria-checked={includeBusCorridor}
            data-testid="switch-bus-corridor"
            onClick={() => onToggleBusCorridor(!includeBusCorridor)}
            className="flex items-center justify-between gap-2.5 p-3 rounded-2xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 cursor-pointer text-left m3-motion"
          >
            <div className="flex items-center gap-2.5 min-w-0">
              <div className="w-8 h-8 rounded-xl bg-amber-500/15 text-amber-500 flex items-center justify-center shrink-0">
                <Bus className="w-4 h-4" />
              </div>
              <div className="min-w-0">
                <div className="text-[11px] font-bold text-slate-900 dark:text-white truncate">
                  {lang === 'es'
                    ? 'Corredor Autobús SIT / OMSA'
                    : 'SIT / OMSA Bus Corridor'}
                </div>
                <div className="text-[10px] text-slate-500 dark:text-slate-400 truncate">
                  {lang === 'es'
                    ? 'Tarifa Integrada: tope RD$35 (90 min)'
                    : 'Integrated Fare: RD$35 cap (90m)'}
                </div>
              </div>
            </div>
            <span
              className={`relative inline-flex h-6 w-11 shrink-0 items-center rounded-full border transition-colors duration-200 ${
                includeBusCorridor
                  ? 'bg-amber-500 border-amber-300/60'
                  : 'bg-slate-300 dark:bg-[#0B0E15] border-slate-300 dark:border-white/15'
              }`}
            >
              <span
                className={`inline-block h-4 w-4 rounded-full bg-white shadow-sm transition-transform duration-200 ${
                  includeBusCorridor ? 'translate-x-5.5' : 'translate-x-1'
                }`}
              />
            </span>
          </button>
        </div>
      </div>

      {/* Resultado: resumen y acciones primero; explicación y paradas después */}
      {primaryRoute ? (
        <div
          className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 flex flex-col gap-3.5 shadow-md"
          data-testid="route-result-card"
        >
          {/* Resumen Superior: Tarifa Oficial + Tiempo + Líneas */}
          <div className="flex items-center justify-between gap-3 pb-3 border-b border-slate-200/70 dark:border-white/8">
            <div className="min-w-0">
              <div className="text-[10px] font-bold text-slate-500 dark:text-slate-400 flex items-center gap-1.5">
                <span>{primaryRoute.linesUsed.join(' → ')}</span>
                <span>·</span>
                <span>
                  {primaryRoute.orderedStations.length} {t('paradas', 'stops')}
                </span>
              </div>
              <h3 className="text-base font-extrabold text-slate-900 dark:text-white leading-snug mt-0.5">
                {primaryRoute.origin.officialName} →{' '}
                {primaryRoute.destination.officialName}
              </h3>
            </div>

            <div className="rounded-2xl bg-[#07090E] border border-white/10 px-3 py-2 text-right shrink-0">
              <div
                className="text-2xl font-extrabold font-mono-tabular text-amber-400 leading-none"
                data-testid="computed-route-fare"
              >
                RD${primaryRoute.fareDOP}.00
              </div>
              <div className="text-[11px] font-mono-tabular font-semibold text-sky-300 flex items-center justify-end gap-1 mt-1">
                <Clock className="w-3 h-3" />
                {primaryRoute.totalMinutes} min
              </div>
            </div>
          </div>

          {walletBalanceDOP !== null && walletBalanceDOP < primaryRoute.fareDOP && (
            <div
              role="status"
              data-testid="low-balance-warning"
              className="rounded-2xl bg-amber-500/12 border border-amber-500/35 p-2.5 text-xs text-amber-900 dark:text-amber-200 flex items-start gap-2"
            >
              <WalletCards className="w-4 h-4 shrink-0 mt-0.5" />
              <span>
                {t(
                  `Tu saldo anotado${walletCardTitle ? ` en ${walletCardTitle}` : ''} (RD$${walletBalanceDOP.toFixed(2)}) no alcanza la tarifa de este viaje (RD$${primaryRoute.fareDOP}.00). Recarga antes del torniquete.`,
                  `Your noted balance${walletCardTitle ? ` on ${walletCardTitle}` : ''} (RD$${walletBalanceDOP.toFixed(2)}) doesn't cover this trip's fare (RD$${primaryRoute.fareDOP}.00). Top up before the turnstile.`
                )}
              </span>
            </div>
          )}

          <ServiceBanner
            lang={lang}
            service={serviceData}
            lines={primaryRoute.linesUsed}
            includeWeather
            largeText={largeClear}
          />

          {/* Acciones Principales de Ruta */}
          <div className="grid grid-cols-2 gap-2">
            <button
              type="button"
              onClick={() => onViewRouteOnMap(primaryRoute)}
              className="min-h-[48px] px-3 py-2 rounded-2xl bg-[#0055A5] hover:bg-[#0066C4] text-white text-sm font-bold flex items-center justify-center gap-1.5 shadow-sm active:scale-95 m3-motion cursor-pointer"
            >
              <MapPin className="w-3.5 h-3.5" />
              {lang === 'es' ? 'Ver en Mapa' : 'View Map'}
            </button>

            {primaryRoute.requires90MinTimer ? (
              <button
                type="button"
                onClick={onStart90MinTimer}
                className="min-h-[48px] px-3 py-2 rounded-2xl bg-amber-600 hover:bg-amber-500 text-white text-sm font-bold flex items-center justify-center gap-1.5 shadow-sm active:scale-95 m3-motion cursor-pointer"
              >
                <Timer className="w-3.5 h-3.5" />
                {lang === 'es' ? 'Reloj 90 Min' : '90-Min Timer'}
              </button>
            ) : (
              <button
                type="button"
                onClick={() => onAskAiAboutRoute(primaryRoute)}
                className="min-h-[48px] px-3 py-2 rounded-2xl bg-slate-100 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 text-slate-900 dark:text-white text-sm font-bold flex items-center justify-center gap-1.5 active:scale-95 m3-motion cursor-pointer"
              >
                <Sparkles className="w-3.5 h-3.5 text-emerald-400" />
                {lang === 'es' ? 'Explicar IA' : 'Ask AI'}
              </button>
            )}
          </div>

          {/* Regla Tarifaria Aplicada */}
          <div
            className={`rounded-2xl p-3 text-[11px] leading-relaxed border ${
              primaryRoute.requires90MinTimer
                ? 'bg-amber-500/12 border-amber-500/30 text-amber-950 dark:text-amber-100'
                : 'bg-sky-500/12 border-sky-500/30 text-sky-950 dark:text-sky-100'
            }`}
          >
            <div className="font-bold mb-0.5">
              {primaryRoute.requires90MinTimer
                ? t(
                    `Tarifa integrada SIT · tope RD$${dataset.fareRules.integratedSit.amountDOP}.00 en ${dataset.fareRules.integratedSit.transferWindowMinutes} min · hasta ${integratedMaxEntries} entradas (${integratedMaxEntries - 1} transbordos)`,
                    `SIT integrated fare · RD$${dataset.fareRules.integratedSit.amountDOP}.00 cap within ${dataset.fareRules.integratedSit.transferWindowMinutes} min · up to ${integratedMaxEntries} entries (${integratedMaxEntries - 1} transfers)`
                  )
                : lang === 'es'
                ? `Viaje Red Interna · RD$${primaryRoute.fareDOP.toFixed(2)}`
                : `Internal Network Fare · RD$${primaryRoute.fareDOP.toFixed(2)}`}
            </div>
            <p className="opacity-90">
              {pendingNoteLine(
                lang === 'es' ? primaryRoute.fareExplanationEs : primaryRoute.fareExplanationEn,
                lang
              )}
            </p>
          </div>

          {primaryRoute.hasPhasedOrTestingStations && (
            <div className="rounded-2xl bg-amber-500/10 border border-amber-500/25 p-2.5 text-[11px] text-amber-800 dark:text-amber-300 flex items-start gap-2">
              <AlertCircle className="w-4 h-4 shrink-0 mt-0.5" />
              <span>
                {t(
                  'Incluye estaciones en pruebas o en fases: confirma el servicio con OPRET antes de viajar.',
                  'Includes stations in testing or phased service: confirm with OPRET before you travel.'
                )}
              </span>
            </div>
          )}

          {/* Comparativa rápida RD$20 vs RD$35 */}
          {alternativeComparisonRoute && !largeClear && (
            <div className="rounded-2xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 px-3 py-2 text-[11px] flex items-center justify-between gap-2">
              <span className="text-slate-600 dark:text-slate-300 truncate">
                {includeBusCorridor
                  ? t(`Sin corredor bus: RD$${alternativeComparisonRoute.fareDOP}.00`, `Without bus corridor: RD$${alternativeComparisonRoute.fareDOP}.00`)
                  : t(`Con corredor SIT/OMSA: RD$${alternativeComparisonRoute.fareDOP}.00`, `With SIT/OMSA corridor: RD$${alternativeComparisonRoute.fareDOP}.00`)}
              </span>
              <button
                type="button"
                onClick={() => onToggleBusCorridor(!includeBusCorridor)}
                className="font-bold text-[#0055A5] dark:text-sky-400 shrink-0 cursor-pointer"
              >
                {lang === 'es' ? 'Alternar' : 'Switch'}
              </button>
            </div>
          )}

          {/* LÍNEA DE TIEMPO VERTICAL MATERIAL DESIGN 3 */}
          <div className="pt-1">
            <button
              type="button"
              onClick={() => setStopsOpen((v) => !v)}
              aria-expanded={!largeClear || stopsOpen}
              className="w-full min-h-[40px] text-left text-[11px] font-bold text-slate-600 dark:text-slate-400 mb-2 flex items-center justify-between cursor-pointer"
            >
              <span>
                {t('Línea de tiempo del recorrido', 'Step-by-step timeline')} ·{' '}
                {primaryRoute.orderedStations.length} {t('paradas', 'stops')}
              </span>
              {largeClear && (
                <ChevronDown className={`w-4 h-4 transition-transform ${stopsOpen ? 'rotate-180' : ''}`} />
              )}
            </button>

            <div className="relative flex flex-col" hidden={largeClear && !stopsOpen}>
              {primaryRoute.orderedStations.map((st, index) => {
                const isFirst = index === 0;
                const isLast =
                  index === primaryRoute.orderedStations.length - 1;
                const prevSt =
                  index > 0 ? primaryRoute.orderedStations[index - 1] : null;
                const isLineChange = Boolean(prevSt && prevSt.lineId !== st.lineId);
                const lineColor = lineColorLookup[st.lineId] || '#0055A5';
                const transferInfo =
                  isLineChange && prevSt
                    ? getTransferBadgeInfo(prevSt, st, lang)
                    : null;

                return (
                  <React.Fragment key={`${st.id}_${index}`}>
                    {/* Callout Destacado de Transbordo Gratuito */}
                    {transferInfo && (
                      <div className="relative pl-8 py-2">
                        <div
                          className="absolute left-[11px] top-0 bottom-0 w-[3px] border-l-[3px] border-dashed border-emerald-400/70"
                          aria-hidden="true"
                        />
                        <div className="rounded-2xl bg-emerald-500/15 border border-emerald-500/40 px-3 py-2 text-[11px]">
                          <div className="font-extrabold text-emerald-700 dark:text-emerald-300 flex items-center gap-1.5">
                            <ArrowRightLeft className="w-3.5 h-3.5 shrink-0" />
                            <span>{transferInfo.title}</span>
                          </div>
                          <p className="text-[10px] text-emerald-800/90 dark:text-emerald-200/85 mt-0.5 leading-snug">
                            {transferInfo.subtitle}
                          </p>
                        </div>
                      </div>
                    )}

                    {/* Nodo de Estación en el Timeline Vertical */}
                    <div className="relative pl-8 pb-3 last:pb-0">
                      {!isLast && (
                        <div
                          className="absolute left-[11px] top-5 bottom-0 w-[3px] rounded-full"
                          style={{ backgroundColor: lineColor }}
                          aria-hidden="true"
                        />
                      )}

                      <div
                        className="absolute left-[4px] top-1.5 w-[17px] h-[17px] rounded-full border-[3px] border-white dark:border-[#10141E] shadow-sm flex items-center justify-center"
                        style={{ backgroundColor: lineColor }}
                        aria-hidden="true"
                      >
                        {(isFirst || isLast) && (
                          <span className="w-1.5 h-1.5 rounded-full bg-white" />
                        )}
                      </div>

                      <div className="flex items-start justify-between gap-2">
                        <div className="min-w-0">
                          <div className="text-xs font-bold text-slate-900 dark:text-white leading-snug">
                            {st.officialName}
                            {isFirst && (
                              <span className="ml-1.5 text-[10px] font-bold text-sky-500">
                                ({lang === 'es' ? 'Abordaje' : 'Board'})
                              </span>
                            )}
                            {isLast && (
                              <span className="ml-1.5 text-[10px] font-bold text-emerald-500">
                                ({lang === 'es' ? 'Destino' : 'Arrival'})
                              </span>
                            )}
                          </div>
                          <div className="text-[10px] text-slate-500 dark:text-slate-400">
                            {st.lineId} · {st.sector} ·{' '}
                            {st.accessibility.hasElevator ? t('Ascensor', 'Elevator') : t('Rampa', 'Ramp')}
                          </div>
                        </div>
                        <span className="font-mono-tabular text-[10px] text-slate-400 shrink-0 mt-0.5">
                          #{index + 1}
                        </span>
                      </div>
                    </div>
                  </React.Fragment>
                );
              })}
            </div>
          </div>

          {/* Guardar Favorito */}
          <div className="flex items-center gap-2 pt-3 border-t border-slate-200/70 dark:border-white/8">
            <input
              type="text"
              value={customRouteLabel}
              onChange={(e) => setCustomRouteLabel(e.target.value)}
              placeholder={
                lang === 'es' ? 'Nombre (ej. Casa → UASD)' : 'Label (Home → UASD)'
              }
              aria-label="Etiqueta para guardar ruta favorita"
              className="flex-1 min-w-0 min-h-[40px] px-3 py-1.5 rounded-2xl bg-slate-100 dark:bg-[#171C28] border border-slate-200 dark:border-white/8 text-xs text-slate-900 dark:text-white"
            />
            <button
              type="button"
              onClick={() => {
                const defaultLabel = `${primaryRoute.origin.officialName} → ${primaryRoute.destination.officialName}`;
                onSaveCurrentRoute(
                  customRouteLabel.trim() || defaultLabel,
                  primaryRoute
                );
                setCustomRouteLabel('');
              }}
              className="min-h-[40px] px-3.5 py-2 rounded-2xl bg-slate-900 dark:bg-white text-white dark:text-slate-900 text-xs font-bold flex items-center gap-1.5 shrink-0 active:scale-95 m3-motion cursor-pointer"
            >
              <Bookmark className="w-3.5 h-3.5" />
              {lang === 'es' ? 'Guardar' : 'Save'}
            </button>
          </div>
        </div>
      ) : (
        <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 text-xs text-slate-700 dark:text-slate-300 flex items-start gap-2">
          <AlertCircle className="w-4 h-4 shrink-0 text-amber-500" />
          {requireStepFree
            ? t(
                'No hay una ruta sin escalones verificada entre estas estaciones. Desactiva «Sin escalones» en Opciones o elige otra estación.',
                'There is no verified step-free route between these stations. Turn off “Step-free” in Options or pick another station.'
              )
            : t('No se encontró una ruta entre estas estaciones.', 'No route found between these stations.')}
        </div>
      )}

      {/* Rutas Frecuentes Offline (Casa / Trabajo / Universidad) — 1 toque */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-3.5 flex flex-col gap-2.5 shadow-sm">
        <div className="flex items-center justify-between gap-2">
          <div>
            <div className="text-[11px] font-extrabold text-slate-900 dark:text-white tracking-tight">
              {lang === 'es' ? 'Mis Destinos Frecuentes' : 'Frequent Commutes'}
            </div>
            <p className="text-[10px] text-slate-500 dark:text-slate-400">
              {isEditingShortcuts
                ? lang === 'es'
                  ? 'Toca uno para guardar tu ruta actual'
                  : 'Tap one to save current route'
                : lang === 'es'
                ? 'Acceso offline instantáneo de 1 toque'
                : '1-tap instant offline access'}
            </p>
          </div>
          <button
            type="button"
            onClick={() => setIsEditingShortcuts((prev) => !prev)}
            className={`px-2.5 py-1 rounded-full text-[10px] font-bold border flex items-center gap-1 cursor-pointer active:scale-95 m3-motion ${
              isEditingShortcuts
                ? 'bg-emerald-500/20 border-emerald-400/40 text-emerald-600 dark:text-emerald-300'
                : 'bg-slate-100 dark:bg-[#171C28] border-slate-200/70 dark:border-white/8 text-slate-600 dark:text-slate-300'
            }`}
          >
            {isEditingShortcuts ? (
              <>
                <Check className="w-3 h-3" />
                {lang === 'es' ? 'Listo' : 'Done'}
              </>
            ) : (
              <>
                <SlidersHorizontal className="w-3 h-3" />
                {lang === 'es' ? 'Personalizar' : 'Edit'}
              </>
            )}
          </button>
        </div>

        {/* Presets horizontales deslizables con fade lateral */}
        <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar mask-fade-x pr-5 pb-0.5">
          {quickPresets.map((preset, idx) => (
            <button
              key={idx}
              type="button"
              onClick={() => {
                onChangeOrigin(preset.from);
                onChangeDestination(preset.to);
                onToggleBusCorridor(preset.bus);
              }}
              className="min-h-[34px] px-3 py-1 rounded-full bg-slate-100 dark:bg-[#171C28] hover:bg-sky-500/20 text-slate-700 dark:text-slate-200 text-[11px] font-semibold whitespace-nowrap shrink-0 active:scale-95 m3-motion cursor-pointer border border-slate-200/60 dark:border-white/8"
            >
              {lang === 'es' ? preset.labelEs : preset.labelEn}
            </button>
          ))}
        </div>

        <div className="grid grid-cols-3 gap-2">
          {frequentShortcuts.map((sc) => {
            const Icon = shortcutIconMap[sc.id];
            const isCurrent =
              sc.originId === originId && sc.destinationId === destinationId;
            const destSt = findStationById(sc.destinationId);

            return (
              <button
                key={sc.id}
                type="button"
                data-testid={`frequent-shortcut-${sc.id.toLowerCase()}`}
                onClick={() => {
                  if (isEditingShortcuts) {
                    onUpdateFrequentShortcut(sc.id, originId, destinationId);
                    setIsEditingShortcuts(false);
                  } else {
                    onChangeOrigin(sc.originId);
                    onChangeDestination(sc.destinationId);
                  }
                }}
                className={`p-2.5 rounded-2xl border text-left flex flex-col gap-1 active:scale-95 m3-motion cursor-pointer ${
                  isEditingShortcuts
                    ? 'bg-emerald-500/12 border-emerald-400/45 text-emerald-700 dark:text-emerald-200'
                    : isCurrent
                    ? 'bg-[#0055A5]/15 border-[#0055A5] text-slate-900 dark:text-white'
                    : 'bg-slate-50 dark:bg-[#171C28] border-slate-200/70 dark:border-white/8 text-slate-700 dark:text-slate-200'
                }`}
              >
                <div className="flex items-center justify-between gap-1">
                  <Icon className="w-3.5 h-3.5 text-sky-400 shrink-0" />
                  <span className="text-[9px] font-bold uppercase tracking-wider text-slate-400">
                    {isEditingShortcuts ? 'Fijar' : '1-tap'}
                  </span>
                </div>
                <div className="text-[11px] font-extrabold truncate">
                  {lang === 'es' ? sc.labelEs : sc.labelEn}
                </div>
                <div className="text-[9px] text-slate-500 dark:text-slate-400 truncate">
                  → {destSt?.officialName || sc.destinationId}
                </div>
              </button>
            );
          })}
        </div>
      </div>

      {/* Rutas Favoritas Guardadas */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 flex flex-col gap-2.5 shadow-sm">
        <div className="flex items-center justify-between">
          <h3 className="text-xs font-extrabold text-slate-900 dark:text-white flex items-center gap-1.5">
            <Bookmark className="w-3.5 h-3.5 text-[#0055A5]" />
            {lang === 'es'
              ? `Rutas Favoritas (${savedRoutes.length})`
              : `Favorites (${savedRoutes.length})`}
          </h3>
          <span className="text-[10px] text-slate-500">Offline + Nube</span>
        </div>

        {savedRoutes.length === 0 ? (
          <p className="text-[11px] text-slate-500 dark:text-slate-400">
            {lang === 'es'
              ? 'Guarda tus trayectos diarios para abrirlos con 1 toque sin internet.'
              : 'Save daily commutes for 1-tap offline access.'}
          </p>
        ) : (
          <div className="flex flex-col gap-2">
            {savedRoutes.map((fav) => {
              const orig = findStationById(fav.originStationId);
              const dest = findStationById(fav.destinationStationId);
              return (
                <div
                  key={fav.id}
                  className="flex items-center justify-between gap-2 p-2.5 rounded-2xl bg-slate-100/80 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8"
                >
                  <button
                    type="button"
                    onClick={() => {
                      onChangeOrigin(fav.originStationId);
                      onChangeDestination(fav.destinationStationId);
                      onToggleStepFree(fav.requireStepFree);
                      onToggleBusCorridor(fav.includeBusCorridor);
                    }}
                    className="text-left flex-1 min-w-0 cursor-pointer"
                  >
                    <div className="text-xs font-bold text-slate-900 dark:text-white truncate">
                      {fav.label}
                    </div>
                    <div className="text-[10px] text-slate-500 dark:text-slate-400 truncate">
                      {orig?.officialName || fav.originStationId} →{' '}
                      {dest?.officialName || fav.destinationStationId} ·{' '}
                      <span className="font-mono-tabular font-bold text-emerald-500">
                        RD${fav.estimatedFareDOP}.00
                      </span>
                    </div>
                  </button>
                  <button
                    type="button"
                    onClick={() => onDeleteSavedRoute(fav.id)}
                    aria-label={`Eliminar favorito ${fav.label}`}
                    className="w-8 h-8 rounded-xl text-slate-400 hover:text-rose-500 flex items-center justify-center cursor-pointer"
                  >
                    <Trash2 className="w-3.5 h-3.5" />
                  </button>
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
};
