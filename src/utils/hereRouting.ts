/**
 * @file hereRouting.ts
 * @description "Desde donde estoy, ¿cómo llego a…?" (misma lógica que HereRouting.swift en iOS):
 * detecta la frase y el destino, y calcula la ruta desde la estación más cercana con el motor local.
 */

import {
  OFFICIAL_TRANSIT_DATASET,
  OfficialTransitNetworkDataset,
  TransitStation,
} from '../data/officialTransitData';
import { ComputedTransitRoute, computeOptimalRoute } from './transitEngine';

export interface NearestStationInfo {
  station: TransitStation;
  distanceMeters: number;
  walkingMinutes: number;
}

const fold = (s: string) =>
  s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\s+/g, ' ').trim();

/** Frases (sin tildes ni mayúsculas) que piden salir desde la ubicación actual */
const HERE_PHRASES = [
  'desde donde estoy',
  'desde aqui',
  'desde aca',
  'desde mi ubicacion',
  'cerca de mi',
  'donde estoy',
  'estoy aqui',
  'from here',
  'where i am',
  'my location',
  'near me',
];

const ALIASES: [string, string][] = [
  ['uasd', 'L1_AMIN_ABEL'],
  ['megacentro', 'L2_TRINA_DE_MOYA'],
  ['villa mella', 'L1_MAMA_TINGO'],
  ['la feria', 'L1_CENTRO_DE_LOS_HEROES'],
];

export function mentionsHere(query: string): boolean {
  const q = fold(query);
  return HERE_PHRASES.some((p) => q.includes(p));
}

/** Destino nombrado en la consulta: alias o el nombre de estación más largo que aparezca */
export function destinationInQuery(
  query: string,
  dataset: OfficialTransitNetworkDataset = OFFICIAL_TRANSIT_DATASET,
  excludingId?: string
): TransitStation | null {
  const q = fold(query);
  for (const [alias, id] of ALIASES) {
    if (q.includes(alias) && id !== excludingId) {
      const st = dataset.stations.find((s) => s.id === id);
      if (st) return st;
    }
  }
  let best: TransitStation | null = null;
  let bestLen = 0;
  for (const st of dataset.stations) {
    if (st.id === excludingId) continue;
    const name = fold(st.officialName.replace(/\(.*\)/g, ''));
    if (name.length >= 4 && q.includes(name) && name.length > bestLen) {
      best = st;
      bestLen = name.length;
    }
  }
  return best;
}

/**
 * Respuesta local cuando la consulta pide salir "desde aquí". null si la consulta no lo pide.
 * requireStepFree: «Ruta sin escalones (Ley 5-13)»; la estación cercana ya viene filtrada así.
 */
export function answerFromHere(opts: {
  query: string;
  nearest: NearestStationInfo | null;
  dataset?: OfficialTransitNetworkDataset;
  lang: 'es' | 'en';
  requireStepFree?: boolean;
}): { replyText: string; matchedRoute: ComputedTransitRoute | null } | null {
  const { query, nearest, dataset = OFFICIAL_TRANSIT_DATASET, lang, requireStepFree = false } = opts;
  const pick = (es: string, en: string) => (lang === 'es' ? es : en);
  if (!mentionsHere(query)) return null;
  if (!nearest) {
    return {
      replyText: pick(
        'Para calcular la ruta **desde donde estás** necesito tu ubicación, y no está disponible (permiso desactivado o sin señal). Actívala en los permisos del navegador, o dime desde qué estación sales.',
        "To plan **from where you are** I need your location, and it isn't available (permission off or no signal). Allow it in your browser settings, or tell me which station you're leaving from."
      ),
      matchedRoute: null,
    };
  }
  const near = nearest.station;
  const walk = pick(
    `La estación más cercana es **${near.officialName}** (${near.lineId}), a ~${nearest.distanceMeters} m (${nearest.walkingMinutes} min a pie).`,
    `Your nearest station is **${near.officialName}** (${near.lineId}), ~${nearest.distanceMeters} m away (${nearest.walkingMinutes} min walk).`
  );
  const dest = destinationInQuery(query, dataset, near.id);
  if (!dest) {
    return {
      replyText:
        walk +
        pick(
          '\n\n¿A qué estación vas? Por ejemplo: «desde aquí a la UASD».',
          '\n\nWhich station are you going to? For example: “from here to UASD”.'
        ),
      matchedRoute: null,
    };
  }
  const q = fold(query);
  const includeBusCorridor = q.includes('corredor') || q.includes('omsa') || q.includes('integrada');
  const r = computeOptimalRoute(near.id, dest.id, { requireStepFree, includeBusCorridor }, dataset);
  if (!r) {
    return {
      replyText:
        walk +
        pick(
          `\n\nNo encontré una ruta hasta **${dest.officialName}** en la red${requireStepFree ? ' sin escalones' : ''}.`,
          `\n\nI couldn't find a${requireStepFree ? ' step-free' : ''} route to **${dest.officialName}** in the network.`
        ),
      matchedRoute: null,
    };
  }
  const body = pick(
    `\n\nRuta desde ahí hasta **${r.destination.officialName}** (${r.destination.lineId}):\n\n• **Líneas**: ${r.linesUsed.join(' → ')} · ${r.orderedStations.length} paradas\n• **Tiempo estimado**: ~${r.totalMinutes} min (más la caminata)\n• **Tarifa**: **RD$${r.fareDOP}.00** — ${r.fareExplanationEs}`,
    `\n\nRoute from there to **${r.destination.officialName}** (${r.destination.lineId}):\n\n• **Lines**: ${r.linesUsed.join(' → ')} · ${r.orderedStations.length} stops\n• **Estimated time**: ~${r.totalMinutes} min (plus the walk)\n• **Fare**: **RD$${r.fareDOP}.00** — ${r.fareExplanationEn}`
  );
  return { replyText: walk + body, matchedRoute: r };
}
