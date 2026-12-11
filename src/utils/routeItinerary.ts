/**
 * @file routeItinerary.ts
 * @description Tramos de una ruta planificada para leerla en el mapa (misma lógica que
 * RouteItinerary.swift en iOS). Sale de route.segments: no hay posición de trenes ni horarios
 * de paso, solo el orden del viaje.
 */

import { TransitStation } from '../data/officialTransitData';
import { ComputedTransitRoute, RouteSegment } from './transitEngine';

export type RouteLegKind = 'ride' | 'bus' | 'transfer';

export interface RouteLeg {
  kind: RouteLegKind;
  lineId: string;
  from: TransitStation;
  to: TransitStation;
  /** Paradas recorridas (solo en tramos 'ride') */
  stops: number;
  /** Nombre del corredor (solo en tramos 'bus') */
  corridorName?: string;
}

export type PinRole = 'origin' | 'destination' | 'transfer';

/** Trazo del mapa: cada tramo con su propio estilo para no dibujar un bus o una caminata como vía */
export interface RouteMapStroke {
  kind: RouteLegKind;
  lineId: string;
  points: { lat: number; lng: number }[];
}

const isBus = (seg: RouteSegment) => seg.isTransfer && seg.transferType === 'CORREDOR_OMSA_SIT';

/**
 * Pasos del viaje en orden: tramos por la misma línea unidos, y cada transbordo (bus de corredor
 * o cambio de línea) como paso propio, para que "Primero" sea el primer paso real.
 */
export function buildRouteLegs(route: ComputedTransitRoute): RouteLeg[] {
  const out: RouteLeg[] = [];
  for (const seg of route.segments) {
    if (seg.isTransfer) {
      out.push({
        kind: isBus(seg) ? 'bus' : 'transfer',
        lineId: seg.lineId,
        from: seg.fromStation,
        to: seg.toStation,
        stops: 0,
        corridorName: isBus(seg) ? seg.corridorName || 'OMSA / SIT' : undefined,
      });
      continue;
    }
    const last = out[out.length - 1];
    if (last && last.kind === 'ride' && last.lineId === seg.lineId) {
      out[out.length - 1] = { ...last, to: seg.toStation, stops: last.stops + 1 };
    } else {
      out.push({ kind: 'ride', lineId: seg.lineId, from: seg.fromStation, to: seg.toStation, stops: 1 });
    }
  }
  return out;
}

export function pinRoleFor(route: ComputedTransitRoute, stationId: string): PinRole | null {
  if (stationId === route.origin.id) return 'origin';
  if (stationId === route.destination.id) return 'destination';
  if (
    route.segments.some(
      (s) => s.isTransfer && (s.fromStation.id === stationId || s.toStation.id === stationId)
    )
  ) {
    return 'transfer';
  }
  return null;
}

export function buildRouteMapStrokes(route: ComputedTransitRoute): RouteMapStroke[] {
  const pt = (s: TransitStation) => ({ lat: s.coordinates.lat, lng: s.coordinates.lng });
  const strokes: RouteMapStroke[] = [];
  for (const seg of route.segments) {
    const kind: RouteLegKind = seg.isTransfer ? (isBus(seg) ? 'bus' : 'transfer') : 'ride';
    const last = strokes[strokes.length - 1];
    if (kind === 'ride' && last && last.kind === 'ride' && last.lineId === seg.lineId) {
      last.points.push(pt(seg.toStation));
    } else {
      strokes.push({ kind, lineId: seg.lineId, points: [pt(seg.fromStation), pt(seg.toStation)] });
    }
  }
  return strokes;
}

const pick = (lang: 'es' | 'en', es: string, en: string) => (lang === 'es' ? es : en);

/** Nombre del cambio de línea, el mismo que usa la pantalla Ruta */
export function transferTitle(from: TransitStation, to: TransitStation, lang: 'es' | 'en'): string {
  const pair = new Set([from.lineId, to.lineId]);
  if (pair.has('L1') && pair.has('L2')) {
    return pick(lang, 'Transbordo gratis · Juan Pablo Duarte', 'Free transfer · Juan Pablo Duarte');
  }
  if (pair.has('L2') && pair.has('T1')) {
    return pick(lang, 'Transbordo gratis · Eduardo Brito / Gualey', 'Free transfer · Eduardo Brito / Gualey');
  }
  return pick(lang, `Cambio a ${to.lineId} en ${from.officialName}`, `Transfer to ${to.lineId} at ${from.officialName}`);
}

/** Texto de un paso. detailed = "Primero" (paradas o nombre del cambio); si no, la versión corta */
export function describeLeg(leg: RouteLeg, lang: 'es' | 'en', detailed: boolean): string {
  switch (leg.kind) {
    case 'ride':
      return detailed
        ? pick(
            lang,
            `${leg.lineId} hasta ${leg.to.officialName} · ${leg.stops} ${leg.stops === 1 ? 'parada' : 'paradas'}`,
            `${leg.lineId} to ${leg.to.officialName} · ${leg.stops} ${leg.stops === 1 ? 'stop' : 'stops'}`
          )
        : `${leg.lineId} · ${leg.to.officialName}`;
    case 'bus':
      return detailed
        ? pick(lang, `${leg.corridorName} hasta ${leg.to.officialName}`, `${leg.corridorName} to ${leg.to.officialName}`)
        : pick(lang, `Bus a ${leg.to.officialName}`, `Bus to ${leg.to.officialName}`);
    case 'transfer':
      return detailed
        ? transferTitle(leg.from, leg.to, lang)
        : pick(lang, `Cambio a ${leg.lineId}`, `Transfer to ${leg.lineId}`);
  }
}

export function pinRoleLabel(role: PinRole, lang: 'es' | 'en'): string {
  switch (role) {
    case 'origin':
      return pick(lang, 'Origen', 'Start');
    case 'destination':
      return pick(lang, 'Destino', 'End');
    case 'transfer':
      return pick(lang, 'Cambio', 'Transfer');
  }
}

/** Tonos oscuros: texto blanco legible (4.5:1 o más), los mismos de iOS */
export const PIN_ROLE_COLORS: Record<PinRole, string> = {
  origin: '#1B7A3A',
  destination: '#B3261E',
  transfer: '#9A4A00',
};
