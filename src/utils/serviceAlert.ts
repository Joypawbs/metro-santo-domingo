/**
 * @file serviceAlert.ts
 * @description Aviso de servicio para Mapa y Ruta (misma regla que ServiceBanner.swift en iOS):
 * aviso publicado en servicio.json, sistema cerrado, cierre en menos de una hora o clima del
 * Teleférico. Solo lee horarios y avisos publicados; no hay datos en vivo.
 */

import { activeNotices, ServiceData } from '../data/serviceData';
import { getSantoDomingoServiceStatus } from './commuterUtils';

export type ServiceAlertKind = 'notice' | 'closed' | 'closingSoon' | 'weather';

export interface ServiceAlert {
  kind: ServiceAlertKind;
  title: string;
  detail: string;
  sourceUrl?: string;
}

/** Minutos antes del cierre en que se avisa */
export const SERVICE_ALERT_WARN_MINUTES = 60;

const lowerFirst = (s: string) => s.charAt(0).toLowerCase() + s.slice(1);

/**
 * @param lines líneas del viaje (Ruta). Vacío = toda la red (Mapa).
 * @param includeWeather el aviso de clima solo tiene sentido si el viaje usa el Teleférico.
 */
export function makeServiceAlert(opts: {
  now: Date;
  lang: 'es' | 'en';
  lines?: string[];
  includeWeather?: boolean;
  service?: ServiceData | null;
}): ServiceAlert | null {
  const { now, lang, lines = [], includeWeather = false, service = null } = opts;
  const pick = (es: string, en: string) => (lang === 'es' ? es : en);

  const notice = activeNotices(service, lines, now).sort((a, b) => {
    const rank = { closure: 0, warning: 1, info: 2 } as const;
    return rank[a.severity] - rank[b.severity];
  })[0];
  if (notice && notice.severity !== 'info') {
    return {
      kind: 'notice',
      title: pick(notice.titleEs, notice.titleEn),
      detail: pick(notice.bodyEs, notice.bodyEn),
      sourceUrl: notice.sourceUrl,
    };
  }

  const usesMetro = lines.length === 0 || lines.some((l) => l.startsWith('L'));
  const usesCable = lines.length === 0 || lines.some((l) => l.startsWith('T'));
  const s = getSantoDomingoServiceStatus(now, lang);
  const later = getSantoDomingoServiceStatus(
    new Date(now.getTime() + SERVICE_ALERT_WARN_MINUTES * 60_000),
    lang
  );

  const closed: string[] = [];
  const closing: string[] = [];
  const metro = 'Metro';
  const cable = pick('Teleférico', 'Cable car');
  if (usesMetro) {
    if (!s.metroOpen) closed.push(`${metro}: ${lowerFirst(s.metroRemainingText)}`);
    else if (!later.metroOpen) closing.push(`${metro}: ${lowerFirst(s.metroRemainingText)}`);
  }
  if (usesCable) {
    if (!s.telefericoOpen) closed.push(`${cable}: ${lowerFirst(s.telefericoRemainingText)}`);
    else if (!later.telefericoOpen) closing.push(`${cable}: ${lowerFirst(s.telefericoRemainingText)}`);
  }

  if (closed.length > 0) {
    const all = closed.length === (usesMetro ? 1 : 0) + (usesCable ? 1 : 0);
    return {
      kind: 'closed',
      title: all
        ? pick('Servicio cerrado ahora', 'Service closed now')
        : pick('Parte del servicio está cerrada', 'Part of the service is closed'),
      detail: [...closed, ...closing].join(' · '),
    };
  }
  if (closing.length > 0) {
    return { kind: 'closingSoon', title: pick('Cierra pronto', 'Closing soon'), detail: closing.join(' · ') };
  }
  if (notice) {
    return {
      kind: 'notice',
      title: pick(notice.titleEs, notice.titleEn),
      detail: pick(notice.bodyEs, notice.bodyEn),
      sourceUrl: notice.sourceUrl,
    };
  }
  if (includeWeather && usesCable && lines.length > 0) {
    return {
      kind: 'weather',
      title: pick('Teleférico: aviso por clima', 'Cable car: weather advisory'),
      detail: pick(s.telefericoWeatherNoticeEs, s.telefericoWeatherNoticeEn),
    };
  }
  return null;
}
