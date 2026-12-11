/**
 * @file serviceData.ts
 * @description Lector web de servicio.json: el mismo archivo y formato (schema 1) que la app de iOS
 * descarga de la rama main (ios/MetroSD/Resources/servicio.json, ver ServiceSync.swift). Trae tarifas,
 * estaciones con pago bancario sin contacto, avisos y la fecha de verificación, y se puede cambiar sin
 * publicar la app. Sin red se usa la última copia buena guardada; si no hay ninguna, los datos
 * empaquetados en officialTransitData.ts.
 */

import { OfficialTransitNetworkDataset } from './officialTransitData';

export const SERVICE_DATA_URL =
  'https://raw.githubusercontent.com/Joypawbs/metro-santo-domingo/main/ios/MetroSD/Resources/servicio.json';

export const SERVICE_DATA_STORAGE_KEY = 'sd_transit_service_data_v1';

/** La versión de servicio.json que esta web sabe leer */
export const SUPPORTED_SERVICE_SCHEMA = 1;

export type DataStatus = 'OFFICIAL' | 'PRESS' | 'ESTIMATED';
export type ServiceDay = 'weekday' | 'saturday' | 'sunday';

export interface ServiceHours {
  days: ServiceDay[];
  open: string;
  close: string;
}

export interface LineService {
  lineId: string;
  hours: ServiceHours[];
  hoursStatus: DataStatus;
  continuous: boolean;
  noteEs?: string;
  noteEn?: string;
}

export interface FareTable {
  metroSingleDOP: number;
  integratedCapDOP: number;
  integratedWindowMinutes: number;
  integratedMaxEntries: number;
  cardDOP: number;
  multi10DOP: number;
  multi20DOP: number;
  status: DataStatus;
  noteEs: string;
  noteEn: string;
}

export interface ContactlessInfo {
  stationIds: string[];
  status: DataStatus;
  since: string;
  noteEs: string;
  noteEn: string;
}

export interface RemoteNotice {
  id: string;
  severity: 'info' | 'warning' | 'closure';
  /** Vacío = toda la red */
  lineIds: string[];
  stationIds?: string[];
  titleEs: string;
  titleEn: string;
  bodyEs: string;
  bodyEn: string;
  /** ISO 8601 con zona; sin fecha = desde ya / sin fin */
  startsAt?: string;
  endsAt?: string;
  sourceUrl?: string;
}

export interface ServiceData {
  schema: number;
  version: string;
  verifiedAt: string;
  staleAfterDays: number;
  lines: LineService[];
  fares: FareTable;
  contactless: ContactlessInfo;
  notices: RemoteNotice[];
}

const isObj = (v: unknown): v is Record<string, unknown> =>
  typeof v === 'object' && v !== null && !Array.isArray(v);

/**
 * Valida un servicio.json descargado con las mismas reglas que ServiceData.isUsable en iOS:
 * esquema conocido, líneas que existen en la red y tarifas coherentes. null si no sirve.
 */
export function parseServiceData(
  raw: unknown,
  dataset: Pick<OfficialTransitNetworkDataset, 'lines'>
): ServiceData | null {
  if (!isObj(raw)) return null;
  const { schema, version, verifiedAt, staleAfterDays, lines, fares, contactless, notices } = raw;
  if (typeof schema !== 'number' || schema > SUPPORTED_SERVICE_SCHEMA) return null;
  if (typeof version !== 'string' || typeof verifiedAt !== 'string') return null;
  if (!Array.isArray(lines) || lines.length === 0 || !isObj(fares) || !isObj(contactless)) return null;
  const known = new Set(dataset.lines.map((l) => l.id));
  if (!lines.every((l) => isObj(l) && typeof l.lineId === 'string' && known.has(l.lineId))) {
    return null;
  }
  const single = fares.metroSingleDOP;
  const cap = fares.integratedCapDOP;
  const window = fares.integratedWindowMinutes;
  if (typeof single !== 'number' || single <= 0) return null;
  if (typeof cap !== 'number' || cap < single) return null;
  if (typeof window !== 'number' || window <= 0) return null;
  if (!Array.isArray(contactless.stationIds)) return null;

  return {
    schema,
    version,
    verifiedAt,
    staleAfterDays: typeof staleAfterDays === 'number' ? staleAfterDays : 60,
    lines: lines as unknown as LineService[],
    fares: fares as unknown as FareTable,
    contactless: contactless as unknown as ContactlessInfo,
    notices: Array.isArray(notices)
      ? (notices.filter(
          (n) => isObj(n) && typeof n.id === 'string' && typeof n.titleEs === 'string'
        ) as unknown as RemoteNotice[])
      : [],
  };
}

/** "2026.12.11-2" es más nueva que "2026.12.11-1" (comparación numérica por tramos, como iOS) */
export function isNewerServiceVersion(candidate: string, current: string | null | undefined): boolean {
  if (!current) return true;
  const parts = (s: string) => s.split(/[^0-9]+/).filter(Boolean).map(Number);
  const a = parts(candidate);
  const b = parts(current);
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    const x = a[i] ?? 0;
    const y = b[i] ?? 0;
    if (x !== y) return x > y;
  }
  return false;
}

/**
 * Aplica las tarifas de servicio.json a la red: el motor de rutas sigue leyendo dataset.fareRules,
 * así que un cambio de tarifa publicado en main llega a la web sin desplegar.
 */
export function applyServiceFares(
  dataset: OfficialTransitNetworkDataset,
  service: ServiceData | null
): OfficialTransitNetworkDataset {
  if (!service) return dataset;
  const { metroSingle, integratedSit } = dataset.fareRules;
  const f = service.fares;
  if (
    metroSingle.amountDOP === f.metroSingleDOP &&
    integratedSit.amountDOP === f.integratedCapDOP &&
    integratedSit.transferWindowMinutes === f.integratedWindowMinutes &&
    dataset.lastVerifiedDate >= service.verifiedAt
  ) {
    return dataset;
  }
  return {
    ...dataset,
    lastVerifiedDate:
      service.verifiedAt > dataset.lastVerifiedDate ? service.verifiedAt : dataset.lastVerifiedDate,
    fareRules: {
      ...dataset.fareRules,
      metroSingle: { ...metroSingle, amountDOP: f.metroSingleDOP },
      integratedSit: {
        ...integratedSit,
        amountDOP: f.integratedCapDOP,
        transferWindowMinutes: f.integratedWindowMinutes,
      },
    },
  };
}

/** Días desde la fecha de verificación (YYYY-MM-DD), en días de calendario */
export function daysSinceVerified(verifiedAt: string, now: Date = new Date()): number {
  const t = Date.parse(`${verifiedAt}T12:00:00-04:00`);
  if (Number.isNaN(t)) return 0;
  return Math.max(0, Math.floor((now.getTime() - t) / 86_400_000));
}

export function isDataStale(verifiedAt: string, staleAfterDays = 60, now: Date = new Date()): boolean {
  return daysSinceVerified(verifiedAt, now) > staleAfterDays;
}

/** "2026-12-11" → "11 dic 2026" / "Dec 11, 2026" (formato fijo, sin depender del navegador) */
export function formatVerifiedDate(verifiedAt: string, lang: 'es' | 'en'): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(verifiedAt);
  if (!m) return verifiedAt;
  const month = Number(m[2]) - 1;
  const day = Number(m[3]);
  const es = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  const en = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return lang === 'es' ? `${day} ${es[month]} ${m[1]}` : `${en[month]} ${day}, ${m[1]}`;
}

export function isNoticeActive(notice: RemoteNotice, now: Date = new Date()): boolean {
  const start = notice.startsAt ? Date.parse(notice.startsAt) : NaN;
  const end = notice.endsAt ? Date.parse(notice.endsAt) : NaN;
  if (!Number.isNaN(start) && now.getTime() < start) return false;
  if (!Number.isNaN(end) && now.getTime() >= end) return false;
  return true;
}

/** Avisos vigentes que tocan estas líneas (vacío = toda la red) */
export function activeNotices(
  service: ServiceData | null,
  lines: string[] = [],
  now: Date = new Date()
): RemoteNotice[] {
  if (!service) return [];
  return service.notices.filter(
    (n) =>
      isNoticeActive(n, now) &&
      (n.lineIds.length === 0 || lines.length === 0 || n.lineIds.some((l) => lines.includes(l)))
  );
}

export function acceptsContactless(service: ServiceData | null, stationId: string): boolean {
  return Boolean(service?.contactless.stationIds.includes(stationId));
}

export function loadCachedServiceData(
  dataset: Pick<OfficialTransitNetworkDataset, 'lines'>,
  storage: Pick<Storage, 'getItem'> | undefined = globalThis.localStorage
): ServiceData | null {
  try {
    const raw = storage?.getItem(SERVICE_DATA_STORAGE_KEY);
    return raw ? parseServiceData(JSON.parse(raw), dataset) : null;
  } catch {
    return null;
  }
}

/**
 * Busca una versión más nueva en main. Devuelve la nueva copia (ya guardada) o null si no hay red,
 * el archivo no existe todavía, no pasa la validación o no es más nueva que la actual.
 */
export async function refreshServiceData(
  current: ServiceData | null,
  dataset: Pick<OfficialTransitNetworkDataset, 'lines'>,
  deps: {
    fetchImpl?: typeof fetch;
    storage?: Pick<Storage, 'setItem'>;
    url?: string;
  } = {}
): Promise<ServiceData | null> {
  const fetchImpl = deps.fetchImpl ?? globalThis.fetch;
  const storage = deps.storage ?? globalThis.localStorage;
  try {
    const res = await fetchImpl(deps.url ?? SERVICE_DATA_URL, {
      cache: 'no-cache',
      headers: { Accept: 'application/json' },
    });
    if (!res.ok) return null;
    const json = await res.json();
    const parsed = parseServiceData(json, dataset);
    if (!parsed || !isNewerServiceVersion(parsed.version, current?.version)) return null;
    try {
      storage?.setItem(SERVICE_DATA_STORAGE_KEY, JSON.stringify(json));
    } catch {
      // sin espacio: se usa en memoria
    }
    return parsed;
  } catch {
    return null;
  }
}
