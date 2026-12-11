/**
 * @file DataFreshnessNote.tsx
 * @description Fecha de verificación de tarifas y horarios, con aviso cuando pasan más días de los
 * que servicio.json permite (staleAfterDays, 60 por defecto).
 */

import React from 'react';
import { CalendarCheck2, CalendarX2 } from 'lucide-react';
import { daysSinceVerified, formatVerifiedDate, isDataStale } from '../data/serviceData';

export const DataFreshnessNote: React.FC<{
  verifiedAt: string;
  staleAfterDays?: number;
  lang: 'es' | 'en';
  className?: string;
}> = ({ verifiedAt, staleAfterDays = 60, lang, className = '' }) => {
  const stale = isDataStale(verifiedAt, staleAfterDays);
  const date = formatVerifiedDate(verifiedAt, lang);
  const days = daysSinceVerified(verifiedAt);
  return (
    <div
      data-testid="data-freshness-note"
      className={`flex items-start gap-1.5 text-[11px] leading-snug ${
        stale ? 'text-amber-800 dark:text-amber-300' : 'text-slate-600 dark:text-slate-400'
      } ${className}`}
    >
      {stale ? (
        <CalendarX2 className="w-3.5 h-3.5 shrink-0 mt-px" />
      ) : (
        <CalendarCheck2 className="w-3.5 h-3.5 shrink-0 mt-px" />
      )}
      <span>
        {lang === 'es' ? `Tarifas y horarios verificados el ${date}` : `Fares and hours verified ${date}`}
        {stale &&
          (lang === 'es'
            ? ` · hace ${days} días: confirma en opret.gob.do antes de viajar`
            : ` · ${days} days ago: check opret.gob.do before you travel`)}
      </span>
    </div>
  );
};
