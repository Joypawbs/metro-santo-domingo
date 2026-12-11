/**
 * @file RouteItineraryPanel.tsx
 * @description Panel del itinerario en el mapa (como RouteItineraryPanel en iOS): primer tramo
 * destacado, los siguientes en fila, y la aclaración de que es un plan y no posiciones en vivo.
 */

import React from 'react';
import { Bus, CalendarClock, ChevronRight, Footprints, TrainFront, X } from 'lucide-react';
import { ComputedTransitRoute } from '../utils/transitEngine';
import { buildRouteLegs, describeLeg, RouteLeg } from '../utils/routeItinerary';
import { formatVerifiedDate } from '../data/serviceData';

const LegIcon: React.FC<{ leg: RouteLeg; color: string }> = ({ leg, color }) => {
  if (leg.kind === 'bus') return <Bus className="w-3.5 h-3.5 text-amber-600 dark:text-amber-400 shrink-0" />;
  if (leg.kind === 'transfer') return <Footprints className="w-3.5 h-3.5 text-slate-500 dark:text-slate-400 shrink-0" />;
  return (
    <span
      className="px-1.5 py-px rounded-md text-[10px] font-extrabold text-white shrink-0 inline-flex items-center gap-0.5"
      style={{ backgroundColor: color }}
    >
      <TrainFront className="w-3 h-3" />
      {leg.lineId}
    </span>
  );
};

export const RouteItineraryPanel: React.FC<{
  route: ComputedTransitRoute;
  lineColors: Record<string, string>;
  verifiedAt: string;
  lang: 'es' | 'en';
  onClose: () => void;
}> = ({ route, lineColors, verifiedAt, lang, onClose }) => {
  const legs = buildRouteLegs(route);
  const [first, ...rest] = legs;
  const t = (es: string, en: string) => (lang === 'es' ? es : en);

  return (
    <section
      className="m3-glass m3-glass-surface rounded-[24px] px-3.5 py-3 shadow-2xl flex flex-col gap-2"
      aria-label={t('Itinerario planificado', 'Planned itinerary')}
      data-testid="route-itinerary-panel"
    >
      <div className="flex items-start justify-between gap-2">
        <div className="min-w-0">
          <h2 className="text-[13px] font-extrabold text-slate-900 dark:text-white leading-snug line-clamp-2">
            {route.origin.officialName} → {route.destination.officialName}
          </h2>
          <p className="text-[11px] text-slate-600 dark:text-slate-300 font-mono-tabular">
            RD${route.fareDOP}.00 · ~{route.totalMinutes} min · {route.orderedStations.length}{' '}
            {t('paradas', 'stops')}
          </p>
        </div>
        <button
          type="button"
          onClick={onClose}
          aria-label={t('Quitar ruta del mapa', 'Clear route from map')}
          data-testid="clear-route-from-map"
          className="w-9 h-9 rounded-full bg-slate-100 dark:bg-white/10 text-slate-700 dark:text-slate-200 flex items-center justify-center shrink-0 active:scale-95 m3-motion cursor-pointer"
        >
          <X className="w-4 h-4" />
        </button>
      </div>

      {first && (
        <div className="flex items-center gap-1.5 text-xs font-semibold text-slate-900 dark:text-white">
          <span className="text-[11px] font-bold text-slate-500 dark:text-slate-400 shrink-0">
            {t('Primero', 'First')}
          </span>
          <LegIcon leg={first} color={lineColors[first.lineId] || '#0055A5'} />
          <span className="line-clamp-2">{describeLeg(first, lang, true)}</span>
        </div>
      )}

      {rest.length > 0 && (
        <div
          className="flex items-center gap-1 overflow-x-auto no-scrollbar mask-fade-x pr-5"
          aria-label={`${t('Luego', 'Then')}: ${rest.map((l) => describeLeg(l, lang, true)).join(', ')}`}
        >
          {rest.map((leg, i) => (
            <React.Fragment key={i}>
              <ChevronRight className="w-3 h-3 text-slate-400 shrink-0" aria-hidden="true" />
              <span className="flex items-center gap-1 text-[11px] text-slate-700 dark:text-slate-200 whitespace-nowrap shrink-0" aria-hidden="true">
                <LegIcon leg={leg} color={lineColors[leg.lineId] || '#0055A5'} />
                {describeLeg(leg, lang, false)}
              </span>
            </React.Fragment>
          ))}
        </div>
      )}

      <p className="flex items-center gap-1.5 text-[10px] text-slate-600 dark:text-slate-400">
        <CalendarClock className="w-3 h-3 shrink-0" />
        {t(
          `Planificado · no es posición en vivo · red verificada el ${formatVerifiedDate(verifiedAt, 'es')}`,
          `Planned · not live positions · network verified ${formatVerifiedDate(verifiedAt, 'en')}`
        )}
      </p>
    </section>
  );
};
