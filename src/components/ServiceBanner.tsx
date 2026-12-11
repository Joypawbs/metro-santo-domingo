/**
 * @file ServiceBanner.tsx
 * @description Franja de aviso reutilizable (Mapa y Ruta), como ServiceBanner.swift en iOS.
 * Se recalcula cada minuto y desaparece sola. El aviso de clima se abre completo al tocarlo.
 */

import React, { useEffect, useState } from 'react';
import { AlertOctagon, CloudLightning, ExternalLink, Megaphone, MoonStar, TimerReset } from 'lucide-react';
import { ServiceData } from '../data/serviceData';
import { makeServiceAlert, ServiceAlertKind } from '../utils/serviceAlert';

const STYLE: Record<ServiceAlertKind, { icon: React.ComponentType<{ className?: string }>; tone: string }> = {
  notice: { icon: Megaphone, tone: 'text-amber-600 dark:text-amber-300' },
  closed: { icon: MoonStar, tone: 'text-rose-600 dark:text-rose-300' },
  closingSoon: { icon: TimerReset, tone: 'text-amber-600 dark:text-amber-300' },
  weather: { icon: CloudLightning, tone: 'text-sky-600 dark:text-sky-300' },
};

export const ServiceBanner: React.FC<{
  lang: 'es' | 'en';
  lines?: string[];
  includeWeather?: boolean;
  service: ServiceData | null;
  /** Con letra grande el aviso de clima se muestra siempre completo */
  largeText?: boolean;
  className?: string;
}> = ({ lang, lines = [], includeWeather = false, service, largeText = false, className = '' }) => {
  const [now, setNow] = useState(() => new Date());
  const [expanded, setExpanded] = useState(false);

  useEffect(() => {
    const id = setInterval(() => setNow(new Date()), 60_000);
    return () => clearInterval(id);
  }, []);

  const alert = makeServiceAlert({ now, lang, lines, includeWeather, service });
  if (!alert) return null;

  const { icon: Icon, tone } = alert.kind === 'notice' && /cerrad|closed/i.test(alert.title)
    ? { icon: AlertOctagon, tone: 'text-rose-600 dark:text-rose-300' }
    : STYLE[alert.kind];
  const clipped = alert.kind === 'weather' && !expanded && !largeText;

  return (
    <div
      role="status"
      aria-label={`${alert.title}. ${alert.detail}`}
      data-testid="service-banner"
      onClick={() => alert.kind === 'weather' && setExpanded((v) => !v)}
      className={`rounded-2xl m3-glass bg-white/95 dark:bg-[#10141E]/95 border border-slate-200/80 dark:border-white/10 px-3 py-2 shadow-md flex items-start gap-2.5 ${
        alert.kind === 'weather' ? 'cursor-pointer' : ''
      } ${className}`}
    >
      <Icon className={`w-4 h-4 mt-0.5 shrink-0 ${tone}`} />
      <div className="min-w-0 flex-1" aria-hidden="true">
        <div className="text-xs font-bold text-slate-900 dark:text-white leading-snug">{alert.title}</div>
        <p className={`text-[11px] text-slate-600 dark:text-slate-300 leading-snug ${clipped ? 'line-clamp-2' : ''}`}>
          {alert.detail}
        </p>
        {clipped && (
          <span className="text-[10px] font-bold text-[#0055A5] dark:text-sky-300">
            {lang === 'es' ? 'Toca para leer completo' : 'Tap to read it all'}
          </span>
        )}
      </div>
      {alert.sourceUrl && (
        <a
          href={alert.sourceUrl}
          target="_blank"
          rel="noopener noreferrer"
          onClick={(e) => e.stopPropagation()}
          aria-label={lang === 'es' ? 'Abrir fuente del aviso' : 'Open notice source'}
          className="shrink-0 w-8 h-8 rounded-full flex items-center justify-center text-[#0055A5] dark:text-sky-300 hover:bg-slate-100 dark:hover:bg-white/10"
        >
          <ExternalLink className="w-3.5 h-3.5" />
        </a>
      )}
    </div>
  );
};
