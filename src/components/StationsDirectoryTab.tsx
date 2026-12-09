/**
 * @file StationsDirectoryTab.tsx
 * @description Directorio completo Material Design 3 de las 47 estaciones oficiales
 * del Metro (L1, L2, L2C) y Teleférico (T1, T2) de Santo Domingo con búsqueda
 * instantánea, filtros por línea, etiquetas de transbordo gratuito y salto
 * directo al Bottom Sheet de la estación sobre el mapa.
 */

import React, { useMemo, useState } from 'react';
import {
  Accessibility,
  AlertTriangle,
  ArrowRightLeft,
  MapPin,
  Search,
  Sparkles,
  Users,
  X,
} from 'lucide-react';
import {
  OfficialTransitNetworkDataset,
  TransitLineId,
  TransitStation,
} from '../data/officialTransitData';
import {
  estimateStationCrowdLevel,
  StationCommunityReport,
} from '../utils/commuterUtils';

interface StationsDirectoryTabProps {
  dataset: OfficialTransitNetworkDataset;
  selectedLineFilter: TransitLineId | 'ALL';
  onChangeLineFilter: (line: TransitLineId | 'ALL') => void;
  onSelectStationForMap: (station: TransitStation) => void;
  onAskAiAboutStation: (station: TransitStation) => void;
  communityReports?: Record<string, StationCommunityReport>;
  lang: 'es' | 'en';
}

const FREE_TRANSFER_STATION_IDS = new Set([
  'L1_JUAN_PABLO_DUARTE',
  'L2_JUAN_PABLO_DUARTE',
  'L2_EDUARDO_BRITO',
  'T1_GUALEY',
  'L2C_PABLO_ADON_GUZMAN',
  'T2_LOS_ALCARRIZOS',
]);

export const StationsDirectoryTab: React.FC<StationsDirectoryTabProps> = ({
  dataset,
  selectedLineFilter,
  onChangeLineFilter,
  onSelectStationForMap,
  onAskAiAboutStation,
  communityReports = {},
  lang,
}) => {
  const [query, setQuery] = useState('');

  const lineColorLookup = useMemo(() => {
    const map: Record<string, string> = {};
    for (const l of dataset.lines) map[l.id] = l.colorHex;
    return map;
  }, [dataset.lines]);

  const filteredStations = useMemo(() => {
    const q = query.trim().toLowerCase();
    return dataset.stations.filter((st) => {
      const matchLine =
        selectedLineFilter === 'ALL' || st.lineId === selectedLineFilter;
      if (!matchLine) return false;
      if (!q) return true;
      return (
        st.officialName.toLowerCase().includes(q) ||
        st.sector.toLowerCase().includes(q) ||
        st.lineId.toLowerCase().includes(q)
      );
    });
  }, [dataset.stations, selectedLineFilter, query]);

  const lineTabs: { id: TransitLineId | 'ALL'; label: string; color: string }[] = [
    {
      id: 'ALL',
      label:
        lang === 'es'
          ? `Todas (${dataset.stations.length})`
          : `All (${dataset.stations.length})`,
      color: '#0055A5',
    },
    { id: 'L1', label: 'Metro L1', color: '#0055A5' },
    { id: 'L2', label: 'Metro L2', color: '#16A34A' },
    { id: 'L2C', label: 'Metro L2C', color: '#F59E0B' },
    { id: 'T1', label: 'Teleférico T1', color: '#DC2626' },
    { id: 'T2', label: 'Teleférico T2', color: '#7C3AED' },
  ];

  return (
    <div className="flex flex-col gap-3 m3-tab-enter pb-2">
      {/* Encabezado y Buscador Obsidian Glass */}
      <div className="rounded-[26px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-4 flex flex-col gap-3 shadow-sm">
        <div>
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white tracking-tight">
            {lang === 'es'
              ? 'Red Oficial de Estaciones'
              : 'Official Station Directory'}
          </h2>
          <div className="obsidian-heading-accent mt-1.5" />
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-1">
            {lang === 'es'
              ? `${dataset.stations.length} estaciones georreferenciadas · Metro y Teleférico SD`
              : `${dataset.stations.length} georeferenced stations · Metro & Teleférico SD`}
          </p>
        </div>

        {/* Campo de búsqueda M3 Pill */}
        <div className="relative flex items-center">
          <Search className="w-4 h-4 text-slate-400 absolute left-3.5 pointer-events-none" />
          <input
            type="text"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder={
              lang === 'es'
                ? 'Buscar estación o sector (ej. Duarte, Gualey, UASD)...'
                : 'Search station or district...'
            }
            aria-label="Buscar estaciones"
            className="w-full min-h-[44px] pl-10 pr-9 rounded-full bg-slate-100 dark:bg-[#171C28] border border-slate-200/70 dark:border-white/8 text-xs text-slate-900 dark:text-white placeholder:text-slate-400 focus:outline-none focus:ring-2 focus:ring-[#0055A5]"
          />
          {query && (
            <button
              type="button"
              onClick={() => setQuery('')}
              aria-label="Limpiar búsqueda"
              className="absolute right-2.5 w-7 h-7 rounded-full flex items-center justify-center text-slate-400 hover:text-white cursor-pointer"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          )}
        </div>

        {/* Chips de filtro de líneas con máscara fade lateral */}
        <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar mask-fade-x pr-5">
          {lineTabs.map((tab) => {
            const active = selectedLineFilter === tab.id;
            return (
              <button
                key={tab.id}
                type="button"
                onClick={() => onChangeLineFilter(tab.id)}
                className={`min-h-[36px] px-3 py-1 rounded-full text-[11px] font-bold whitespace-nowrap shrink-0 flex items-center gap-1.5 m3-motion active:scale-95 cursor-pointer ${
                  active
                    ? 'text-white shadow-sm'
                    : 'bg-slate-100 dark:bg-[#171C28] text-slate-700 dark:text-slate-300 border border-slate-200/70 dark:border-white/8'
                }`}
                style={active ? { backgroundColor: tab.color } : undefined}
              >
                <span
                  className="w-2 h-2 rounded-full shrink-0"
                  style={{ backgroundColor: active ? '#ffffff' : tab.color }}
                />
                {tab.label}
              </button>
            );
          })}
        </div>
      </div>

      {/* Lista Interactiva de Estaciones — cero recortes de badges */}
      <div className="flex flex-col gap-2">
        {filteredStations.length === 0 ? (
          <div className="rounded-[24px] bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-6 text-center text-xs text-slate-500 dark:text-slate-400">
            {lang === 'es'
              ? 'No se encontraron estaciones con ese criterio.'
              : 'No stations matched your search.'}
          </div>
        ) : (
          filteredStations.map((st) => {
            const lineColor = lineColorLookup[st.lineId] || '#0055A5';
            const isFreeTransferHub = FREE_TRANSFER_STATION_IDS.has(st.id);
            const crowd = estimateStationCrowdLevel(
              st,
              new Date(),
              communityReports[st.id]
            );

            const crowdTone =
              crowd.level === 'HORA_PICO'
                ? 'bg-rose-500/15 text-rose-600 dark:text-rose-300 border-rose-500/30'
                : crowd.level === 'MODERADO'
                ? 'bg-amber-500/15 text-amber-700 dark:text-amber-300 border-amber-500/30'
                : 'bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border-emerald-500/30';

            return (
              <div
                key={st.id}
                className="rounded-2xl bg-white dark:bg-[#10141E] border border-slate-200/80 dark:border-white/8 p-3 flex items-start justify-between gap-2.5 m3-motion"
                data-testid={`station-card-${st.id}`}
              >
                <button
                  type="button"
                  onClick={() => onSelectStationForMap(st)}
                  className="flex items-start gap-3 flex-1 min-w-0 text-left active:scale-[0.98] m3-motion cursor-pointer"
                >
                  <span
                    className="w-10 h-10 rounded-2xl text-white text-xs font-extrabold flex flex-col items-center justify-center shrink-0 shadow-sm mt-0.5"
                    style={{ backgroundColor: lineColor }}
                  >
                    <span>{st.lineId}</span>
                    <span className="text-[9px] opacity-85 font-mono-tabular">
                      #{st.order}
                    </span>
                  </span>

                  <div className="min-w-0 flex-1">
                    <div className="text-xs font-bold text-slate-900 dark:text-white truncate">
                      {st.officialName}
                    </div>
                    <div className="text-[11px] text-slate-500 dark:text-slate-400 truncate mt-0.5">
                      {st.sector}
                    </div>

                    {/* Fila dedicada con flex-wrap para etiquetas sin recortes ni solapamientos */}
                    <div className="mt-1.5 flex flex-wrap items-center gap-1.5">
                      {st.accessibility.hasElevator && (
                        <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-md bg-sky-500/12 border border-sky-400/25 text-[9px] font-bold text-sky-700 dark:text-sky-300 whitespace-nowrap">
                          <Accessibility className="w-2.5 h-2.5 shrink-0" />
                          Ley 5-13
                        </span>
                      )}

                      <span
                        className={`inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-md border text-[9px] font-bold whitespace-nowrap ${crowdTone}`}
                      >
                        <Users className="w-2.5 h-2.5 shrink-0" />
                        {lang === 'es' ? crowd.labelEs : crowd.labelEn}
                      </span>

                      {isFreeTransferHub && (
                        <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-md bg-emerald-500/12 border border-emerald-500/25 text-[9px] font-bold text-emerald-700 dark:text-emerald-300 whitespace-nowrap">
                          <ArrowRightLeft className="w-2.5 h-2.5 shrink-0" />
                          {lang === 'es' ? 'Transbordo Gratis' : 'Free Transfer'}
                        </span>
                      )}

                      {crowd.elevatorIssue && (
                        <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-md bg-rose-500/15 border border-rose-500/35 text-[9px] font-bold text-rose-600 dark:text-rose-300 whitespace-nowrap">
                          <AlertTriangle className="w-2.5 h-2.5 shrink-0" />
                          {lang === 'es' ? 'Ascensor reportado' : 'Elevator alert'}
                        </span>
                      )}
                    </div>
                  </div>
                </button>

                <div className="flex items-center gap-1 shrink-0 pt-0.5">
                  <button
                    type="button"
                    onClick={() => onAskAiAboutStation(st)}
                    aria-label={`Preguntar IA sobre ${st.officialName}`}
                    className="w-9 h-9 rounded-xl bg-slate-100 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 hover:bg-sky-500/20 text-sky-600 dark:text-sky-400 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
                  >
                    <Sparkles className="w-3.5 h-3.5" />
                  </button>
                  <button
                    type="button"
                    onClick={() => onSelectStationForMap(st)}
                    aria-label={`Ver ${st.officialName} en el mapa`}
                    className="w-9 h-9 rounded-xl bg-slate-100 dark:bg-[#171C28] border border-slate-200/60 dark:border-white/8 hover:bg-slate-200 dark:hover:bg-white/10 text-slate-600 dark:text-slate-300 flex items-center justify-center active:scale-95 m3-motion cursor-pointer"
                  >
                    <MapPin className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>
            );
          })
        )}
      </div>
    </div>
  );
};
