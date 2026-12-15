/**
 * @file commuterUtils.ts
 * @description Pure domain utilities for Santo Domingo Metro & Teleférico commuters:
 * - Live Last-Train & Operating Schedule monitor (AST / America/Santo_Domingo)
 * - Peak-Hour Crowd Thermometer ("¿Cómo está la fila?") + community reports
 * - Urban Landmarks & Multimodal Exits (UASD, Sambil, Ágora Mall, Megacentro, Corredores)
 * - WhatsApp Arrival Share message builder
 * - SIT Wallet pure state helpers (NFC tap, balance deduction, quick top-up, linked cards)
 * - Safe Chat Markdown tokenizer (**bold**, [label](url), deduplicated links, paragraphs)
 */

import { TransitStation } from '../data/officialTransitData';
import { ComputedTransitRoute } from './transitEngine';

// ============================================================================
// 1. LIVE "ÚLTIMO TREN" & SCHEDULE MONITOR (SANTO DOMINGO AST / UTC-4)
// ============================================================================

export interface ServiceScheduleStatus {
  astTimeFormatted: string;
  dayType: 'WEEKDAY' | 'SATURDAY' | 'SUNDAY';
  metroOpen: boolean;
  metroClosingLabel: string;
  metroRemainingText: string;
  telefericoOpen: boolean;
  telefericoClosingLabel: string;
  telefericoRemainingText: string;
  telefericoWeatherNoticeEs: string;
  telefericoWeatherNoticeEn: string;
}

function getSantoDomingoParts(now: Date): {
  hour: number;
  minute: number;
  dayOfWeek: number; // 0 = Sun, 1 = Mon ... 6 = Sat
  formatted: string;
} {
  try {
    const formatter = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Santo_Domingo',
      weekday: 'short',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    });
    const parts = formatter.formatToParts(now);
    const weekdayStr = parts.find((p) => p.type === 'weekday')?.value || 'Mon';
    const hourVal = Number(parts.find((p) => p.type === 'hour')?.value || '0') % 24;
    const minVal = Number(parts.find((p) => p.type === 'minute')?.value || '0');
    const dayMap: Record<string, number> = {
      Sun: 0,
      Mon: 1,
      Tue: 2,
      Wed: 3,
      Thu: 4,
      Fri: 5,
      Sat: 6,
    };
    return {
      hour: hourVal,
      minute: minVal,
      dayOfWeek: dayMap[weekdayStr] ?? 1,
      formatted: `${String(hourVal).padStart(2, '0')}:${String(minVal).padStart(2, '0')}`,
    };
  } catch {
    // Fallback to UTC-4 calculation
    const utcMs = now.getTime() + now.getTimezoneOffset() * 60000;
    const ast = new Date(utcMs - 4 * 3600000);
    return {
      hour: ast.getHours(),
      minute: ast.getMinutes(),
      dayOfWeek: ast.getDay(),
      formatted: `${String(ast.getHours()).padStart(2, '0')}:${String(ast.getMinutes()).padStart(2, '0')}`,
    };
  }
}

function formatDurationMinutes(totalMins: number): string {
  const safe = Math.max(0, Math.round(totalMins));
  const h = Math.floor(safe / 60);
  const m = safe % 60;
  if (h <= 0) return `${m}m`;
  return `${h}h ${String(m).padStart(2, '0')}m`;
}

export function getSantoDomingoServiceStatus(
  now: Date = new Date(),
  lang: 'es' | 'en' = 'es'
): ServiceScheduleStatus {
  const { hour, minute, dayOfWeek, formatted } = getSantoDomingoParts(now);
  const currentMin = hour * 60 + minute;

  const isSunday = dayOfWeek === 0;
  const isSaturday = dayOfWeek === 6;
  const dayType: 'WEEKDAY' | 'SATURDAY' | 'SUNDAY' = isSunday
    ? 'SUNDAY'
    : isSaturday
    ? 'SATURDAY'
    : 'WEEKDAY';

  // Metro SD: L-V 6:00 AM - 10:30 PM (1350 min), S-D 6:00 AM - 10:00 PM (1320 min)
  const metroOpenMin = 6 * 60;
  const metroCloseMin = dayType === 'WEEKDAY' ? 22 * 60 + 30 : 22 * 60;
  const metroOpen = currentMin >= metroOpenMin && currentMin < metroCloseMin;

  let metroRemainingText: string;
  if (metroOpen) {
    const left = metroCloseMin - currentMin;
    metroRemainingText =
      lang === 'es'
        ? `Cierra en ${formatDurationMinutes(left)}`
        : `Closes in ${formatDurationMinutes(left)}`;
  } else {
    const minsUntilOpen =
      currentMin < metroOpenMin
        ? metroOpenMin - currentMin
        : 24 * 60 - currentMin + metroOpenMin;
    metroRemainingText =
      lang === 'es'
        ? `Abre en ${formatDurationMinutes(minsUntilOpen)}`
        : `Opens in ${formatDurationMinutes(minsUntilOpen)}`;
  }

  // Teleférico SD: L-S 6:00 AM - 9:00 PM (1260 min), Dom 8:00 AM - 9:00 PM
  const teleOpenMin = isSunday ? 8 * 60 : 6 * 60;
  const teleCloseMin = 21 * 60;
  const telefericoOpen = currentMin >= teleOpenMin && currentMin < teleCloseMin;

  let telefericoRemainingText: string;
  if (telefericoOpen) {
    const left = teleCloseMin - currentMin;
    telefericoRemainingText =
      lang === 'es'
        ? `Cierra en ${formatDurationMinutes(left)}`
        : `Closes in ${formatDurationMinutes(left)}`;
  } else {
    const minsUntilOpen =
      currentMin < teleOpenMin
        ? teleOpenMin - currentMin
        : 24 * 60 - currentMin + teleOpenMin;
    telefericoRemainingText =
      lang === 'es'
        ? `Abre en ${formatDurationMinutes(minsUntilOpen)}`
        : `Opens in ${formatDurationMinutes(minsUntilOpen)}`;
  }

  return {
    astTimeFormatted: formatted,
    dayType,
    metroOpen,
    metroClosingLabel: dayType === 'WEEKDAY' ? '10:30 PM' : '10:00 PM',
    metroRemainingText,
    telefericoOpen,
    telefericoClosingLabel: '9:00 PM',
    telefericoRemainingText,
    telefericoWeatherNoticeEs:
      'Aviso preventivo: el Teleférico suspende temporalmente cabinas ante descargas eléctricas o vientos > 60 km/h.',
    telefericoWeatherNoticeEn:
      'Weather advisory: Teleférico temporarily pauses cabins during lightning storms or winds > 60 km/h.',
  };
}

// ============================================================================
// 2. CROWD THERMOMETER ("¿CÓMO ESTÁ LA FILA?") & COMMUNITY REPORTS
// ============================================================================

export type CrowdLevel = 'FLUIDO' | 'MODERADO' | 'HORA_PICO';

export interface StationCommunityReport {
  stationId: string;
  crowdOverride?: CrowdLevel;
  elevatorIssue?: boolean;
  reportedAt: string;
  note?: string;
}

export interface StationCrowdInfo {
  level: CrowdLevel;
  labelEs: string;
  labelEn: string;
  waitMinutesEst: string;
  isCommunityReported: boolean;
  elevatorIssue: boolean;
}

const HIGH_DEMAND_HUB_IDS = new Set([
  'L1_MAMA_TINGO',
  'L1_JUAN_PABLO_DUARTE',
  'L2_JUAN_PABLO_DUARTE',
  'L2_MARIA_MONTEZ',
  'L1_CENTRO_DE_LOS_HEROES',
  'L2_EDUARDO_BRITO',
  'T1_GUALEY',
  'T2_LOS_ALCARRIZOS',
  'L2_CONCEPCION_BONA',
]);

export function estimateStationCrowdLevel(
  station: TransitStation,
  now: Date = new Date(),
  communityReport?: StationCommunityReport
): StationCrowdInfo {
  const { hour, dayOfWeek } = getSantoDomingoParts(now);
  const isWeekday = dayOfWeek >= 1 && dayOfWeek <= 5;
  const isCriticalHub = HIGH_DEMAND_HUB_IDS.has(station.id);

  const isPeakWindow =
    isWeekday && ((hour >= 7 && hour < 9) || (hour >= 17 && hour < 20));
  const isShoulderWindow =
    (isWeekday && ((hour >= 6 && hour < 7) || (hour >= 12 && hour < 14) || (hour >= 16 && hour < 17))) ||
    (!isWeekday && hour >= 10 && hour < 18);

  let level: CrowdLevel = 'FLUIDO';
  if (communityReport?.crowdOverride) {
    level = communityReport.crowdOverride;
  } else if (isPeakWindow && isCriticalHub) {
    level = 'HORA_PICO';
  } else if (isPeakWindow || (isShoulderWindow && isCriticalHub)) {
    level = 'MODERADO';
  }

  const labels: Record<CrowdLevel, { es: string; en: string; wait: string }> = {
    FLUIDO: { es: 'Fluido', en: 'Smooth', wait: '1–3 min' },
    MODERADO: { es: 'Moderado', en: 'Moderate', wait: '4–8 min' },
    HORA_PICO: { es: 'Fila Larga · Hora Pico', en: 'Long Queue · Peak', wait: '10–18 min' },
  };

  return {
    level,
    labelEs: labels[level].es,
    labelEn: labels[level].en,
    waitMinutesEst: labels[level].wait,
    isCommunityReported: Boolean(communityReport?.crowdOverride),
    elevatorIssue: Boolean(communityReport?.elevatorIssue),
  };
}

// ============================================================================
// 3. REAL SANTO DOMINGO LANDMARKS & MULTIMODAL URBAN EXITS
// ============================================================================

export interface StationUrbanContext {
  landmarks: string[];
  corridors: string[];
}

const URBAN_CONTEXT_BY_STATION: Record<string, StationUrbanContext> = {
  L1_MAMA_TINGO: {
    landmarks: ['Villa Mella', 'Av. Hermanas Mirabal', 'Parque Mirador Norte'],
    corridors: ['Corredor Charles de Gaulle', 'Rutas alimentadoras SDN'],
  },
  L1_JUAN_PABLO_DUARTE: {
    landmarks: ['Centro Olímpico Juan Pablo Duarte', 'Sambil Santo Domingo', 'Av. John F. Kennedy'],
    corridors: ['Transbordo Gratis L1 ↔ L2', 'Corredor Kennedy / OMSA'],
  },
  L2_JUAN_PABLO_DUARTE: {
    landmarks: ['Centro Olímpico', 'Sambil Santo Domingo', 'Av. Máximo Gómez'],
    corridors: ['Transbordo Gratis L2 ↔ L1', 'Corredor Kennedy / OMSA'],
  },
  L1_AMIN_ABEL: {
    landmarks: ['UASD (Universidad Autónoma de Santo Domingo)', 'Av. Correa y Cidrón'],
    corridors: ['OMSA Corredor Independencia / Correa y Cidrón'],
  },
  L1_CENTRO_DE_LOS_HEROES: {
    landmarks: ['La Feria', 'Congreso Nacional', 'Suprema Corte', 'Malecón'],
    corridors: ['Corredor Independencia', 'OMSA Churchill / Jiménez Moya'],
  },
  L1_CASANDRA_DAMIRON: {
    landmarks: ['Teatro Nacional', 'Plaza de la Cultura', 'Museo de Arte Moderno'],
    corridors: ['Av. Máximo Gómez · Rutas OMSA'],
  },
  L2_PEDRO_MIR: {
    landmarks: ['Ágora Mall', 'Galería 360', 'Av. Abraham Lincoln / Kennedy'],
    corridors: ['Corredor Churchill', 'Corredor Lincoln'],
  },
  L2_FRANCISCO_ALBERTO_CAAMANO: {
    landmarks: ['Av. Winston Churchill', 'BlueMall (conexión)', 'Ágora Mall'],
    corridors: ['Corredor Winston Churchill (SIT)', 'OMSA Kennedy'],
  },
  L2_ULISES_FRANCISCO_ESPAILLAT: {
    landmarks: ['Av. Núñez de Cáceres', 'Ensanche Quisqueya'],
    corridors: ['Corredor Núñez de Cáceres (SIT)'],
  },
  L2_MARIA_MONTEZ: {
    landmarks: ['Km 9 Autopista Duarte', 'Terminal Cibao'],
    corridors: ['Corredor Núñez de Cáceres', 'Enlace L2C hacia Los Alcarrizos'],
  },
  L2_EDUARDO_BRITO: {
    landmarks: ['Puente Francisco del Rosario Sánchez (La 17)', 'Gualey'],
    corridors: ['Transbordo Gratis Metro L2 ↔ Teleférico T1'],
  },
  T1_GUALEY: {
    landmarks: ['Gualey', 'Río Ozama', 'Puente de la 17'],
    corridors: ['Transbordo Gratis Teleférico T1 ↔ Metro L2'],
  },
  L2_TRINA_DE_MOYA: {
    landmarks: ['Megacentro', 'Av. San Vicente de Paúl', 'Santo Domingo Este'],
    corridors: ['Corredor Charles de Gaulle', 'OMSA San Vicente'],
  },
  L2_CONCEPCION_BONA: {
    landmarks: ['Carretera Mella', 'Megacentro (1 parada)', 'Santo Domingo Este'],
    corridors: ['Corredor Charles de Gaulle', 'Rutas SDE'],
  },
  T1_CHARLES_DE_GAULLE: {
    landmarks: ['Av. Charles de Gaulle', 'Sabana Perdida'],
    corridors: ['Corredor Charles de Gaulle (SIT)'],
  },
  T2_LOS_ALCARRIZOS: {
    landmarks: ['Los Alcarrizos', 'Av. Duarte', 'Hospital Dr. Vinicio Calventi'],
    corridors: ['Enlace SIT con Metro L2C (Pablo Adón Guzmán)', 'OMSA Duarte'],
  },
  OMSA_EBUS_ALCAZAR: {
    landmarks: ['Alcázar de Colón', 'Plaza España', 'Ciudad Colonial'],
    corridors: ['OMSA EBus Cultural Eléctrico'],
  },
  OMSA_EBUS_CULTURA: {
    landmarks: ['Plaza de la Cultura', 'Teatro Nacional', 'Gazcue'],
    corridors: ['OMSA EBus Cultural Eléctrico', 'Metro L1 Casandra Damirón'],
  },
  OMSA_27_PLAZA_BANDERA: {
    landmarks: ['Plaza de la Bandera', 'Junta Central Electoral', 'Av. 27 de Febrero esq. Luperón'],
    corridors: ['OMSA Corredor 27 de Febrero', 'OMSA Corredor Gregorio Luperón'],
  },
  OMSA_LUP_PLAZA_BANDERA: {
    landmarks: ['Plaza de la Bandera', 'Av. Gregorio Luperón', 'Ministerio de Defensa'],
    corridors: ['OMSA Corredor Gregorio Luperón', 'OMSA 27 de Febrero'],
  },
  OMSA_CJB_PARQUE: {
    landmarks: ['Ciudad Juan Bosch', 'Parque Central', 'Santo Domingo Este'],
    corridors: ['OMSA Corredor Ciudad Juan Bosch'],
  },
  SIT_WC_BLUEMALL: {
    landmarks: ['BlueMall Santo Domingo', 'Piantini', 'Av. Winston Churchill'],
    corridors: ['Corredor Winston Churchill (SIT)', 'OMSA 27 de Febrero'],
  },
  SIT_NC_DOWNTOWN: {
    landmarks: ['Downtown Center', 'Bella Vista', 'Av. Rómulo Betancourt'],
    corridors: ['Corredor Núñez de Cáceres (SIT)'],
  },
  OMSA_LIN_BOTANICO: {
    landmarks: ['Jardín Botánico Nacional', 'Arroyo Hondo', 'INTEC'],
    corridors: ['OMSA Corredor Abraham Lincoln', 'Corredor Núñez de Cáceres'],
  },
  OMSA_NB_BARQUITA: {
    landmarks: ['La Nueva Barquita', 'Teleférico T1 Sabana Perdida'],
    corridors: ['OMSA Corredor La Nueva Barquita', 'Enlace Teleférico T1'],
  },
  OMSA_DS_PASEO_RIO: {
    landmarks: ['Nuevo Domingo Savio', 'Paseo del Río', 'Los Guandules'],
    corridors: ['OMSA Corredor Domingo Savio', 'Enlace Teleférico T1'],
  },
};

export function getStationUrbanContext(station: TransitStation): StationUrbanContext {
  const exact = URBAN_CONTEXT_BY_STATION[station.id];
  if (exact) return exact;

  const corridors = station.connections
    .map((c) => c.corridorName || `Conexión Línea ${c.targetLineId}`)
    .slice(0, 2);
  const isBusStop = station.lineId.startsWith('SIT_') || station.lineId.startsWith('OMSA_');

  return {
    landmarks: [station.sector, `${isBusStop ? 'Parada' : 'Estación'} #${station.order} · ${station.lineId}`],
    corridors:
      corridors.length > 0
        ? corridors
        : ['Rutas urbanas alimentadoras OMSA / SIT'],
  };
}

// ============================================================================
// 4. WHATSAPP ARRIVAL SHARE MESSAGE BUILDER
// ============================================================================

export function buildWhatsAppArrivalMessage(
  station: TransitStation,
  activeRoute: ComputedTransitRoute | null,
  lang: 'es' | 'en' = 'es'
): { text: string; url: string } {
  const isTeleferico = station.lineId.startsWith('T');
  const isOmsa = station.lineId.startsWith('OMSA_');
  const isSit = station.lineId.startsWith('SIT_');
  const isBus = isOmsa || isSit;

  const vehicle = isOmsa
    ? lang === 'es'
      ? 'el autobús OMSA'
      : 'the OMSA bus'
    : isSit
    ? lang === 'es'
      ? 'el Corredor SIT'
      : 'the SIT Bus Corridor'
    : isTeleferico
    ? lang === 'es'
      ? 'el Teleférico'
      : 'the Cable Car'
    : lang === 'es'
    ? 'el Metro'
    : 'the Metro';

  const stopWordEs = isBus ? 'la parada' : 'la estación';
  const stopWordEn = isBus ? 'stop' : 'station';

  let text: string;
  if (activeRoute && activeRoute.destination.id !== station.id) {
    const estMins = Math.max(4, Math.round(activeRoute.totalMinutes * 0.65));
    text =
      lang === 'es'
        ? `Voy en ${vehicle} por ${stopWordEs} ${station.officialName} rumbo a ${activeRoute.destination.officialName}, llego en aprox. ${estMins} min.`
        : `I'm on ${vehicle} passing ${station.officialName} ${stopWordEn} heading to ${activeRoute.destination.officialName}, arriving in approx. ${estMins} min.`;
  } else {
    text =
      lang === 'es'
        ? `Estoy en ${vehicle}, ${isBus ? 'parada' : 'estación'} ${station.officialName} (${station.lineId} · ${station.sector}). Te aviso al salir.`
        : `I'm at ${vehicle} ${stopWordEn} ${station.officialName} (${station.lineId} · ${station.sector}). I'll message when exiting.`;
  }

  return {
    text,
    url: `https://wa.me/?text=${encodeURIComponent(text)}`,
  };
}

// ============================================================================
// 5. WALLET SIT PURE LOGIC (CARDS, NFC TAP, TOP-UP, LINK CARD, ACTIVITY)
// ============================================================================

export type WalletCardType = 'METRO_OPRET' | 'SIT_INTEGRADA' | 'BANK_CONTACTLESS';

export interface WalletCard {
  id: string;
  type: WalletCardType;
  title: string;
  subtitle: string;
  maskedSerial: string;
  balanceDOP: number;
  gradientFrom: string;
  gradientTo: string;
  accentHex: string;
  networkLabel: string;
}

export interface WalletActivityItem {
  id: string;
  cardId: string;
  cardTitle: string;
  title: string;
  subtitle: string;
  amountDOP: number; // negative for trip, positive for top-up
  timestampLabel: string;
  kind: 'TRIP_METRO' | 'TRIP_SIT' | 'TRANSFER_FREE' | 'TOP_UP';
}

export type NfcScenarioId = 'METRO_20' | 'FREE_TRANSFER_0' | 'SIT_35';

export const INITIAL_WALLET_CARDS: WalletCard[] = [
  {
    id: 'card_metro_opret',
    type: 'METRO_OPRET',
    title: 'Tarjeta Metro SDGO',
    subtitle: 'OPRET · Metro y Teleférico',
    maskedSerial: '•••• 4821',
    balanceDOP: 140,
    gradientFrom: '#004B97',
    gradientTo: '#0B2347',
    accentHex: '#38BDF8',
    networkLabel: 'OPRET',
  },
  {
    id: 'card_sit_bono',
    type: 'SIT_INTEGRADA',
    title: 'Tarjeta SIT Integrada',
    subtitle: 'Bono Transporte · Ventana 90 min',
    maskedSerial: '•••• 9035',
    balanceDOP: 175,
    gradientFrom: '#0F766E',
    gradientTo: '#092B33',
    accentHex: '#34D399',
    networkLabel: 'SIT RD',
  },
  {
    id: 'card_bank_visa',
    type: 'BANK_CONTACTLESS',
    title: 'Visa Débito RD',
    subtitle: 'Contactless · Torniquetes Habilitados',
    maskedSerial: '•••• 7419',
    balanceDOP: 1250,
    gradientFrom: '#1E2433',
    gradientTo: '#0B0E17',
    accentHex: '#F59E0B',
    networkLabel: 'VISA',
  },
];

export const INITIAL_WALLET_ACTIVITY: WalletActivityItem[] = [
  {
    id: 'act_seed_1',
    cardId: 'card_metro_opret',
    cardTitle: 'Tarjeta Metro SDGO',
    title: 'Estación Juan Pablo Duarte (L1)',
    subtitle: 'Validación torniquete Metro · RD$20',
    amountDOP: -20,
    timestampLabel: 'Hoy · 08:14',
    kind: 'TRIP_METRO',
  },
  {
    id: 'act_seed_2',
    cardId: 'card_sit_bono',
    cardTitle: 'Tarjeta SIT Integrada',
    title: 'Corredor SIT + Teleférico T2',
    subtitle: 'Tarifa Integrada 90 min activada',
    amountDOP: -35,
    timestampLabel: 'Ayer · 17:42',
    kind: 'TRIP_SIT',
  },
];

export function processNfcTap(
  cards: WalletCard[],
  selectedCardId: string,
  scenario: NfcScenarioId,
  stationName: string = 'Juan Pablo Duarte'
): {
  success: boolean;
  errorEs?: string;
  updatedCards: WalletCard[];
  activity?: WalletActivityItem;
  shouldStart90MinTimer: boolean;
  chargedDOP: number;
} {
  const card = cards.find((c) => c.id === selectedCardId);
  if (!card) {
    return {
      success: false,
      errorEs: 'Tarjeta no encontrada.',
      updatedCards: cards,
      shouldStart90MinTimer: false,
      chargedDOP: 0,
    };
  }

  const costMap: Record<NfcScenarioId, number> = {
    METRO_20: 20,
    FREE_TRANSFER_0: 0,
    SIT_35: 35,
  };
  const cost = costMap[scenario];

  if (card.balanceDOP < cost) {
    return {
      success: false,
      errorEs: `Saldo insuficiente en ${card.title} (RD$${card.balanceDOP.toFixed(2)}). Realiza una recarga rápida.`,
      updatedCards: cards,
      shouldStart90MinTimer: false,
      chargedDOP: 0,
    };
  }

  const updatedCards = cards.map((c) =>
    c.id === selectedCardId ? { ...c, balanceDOP: Number((c.balanceDOP - cost).toFixed(2)) } : c
  );

  const timeLabel = getSantoDomingoParts(new Date()).formatted;
  const titleMap: Record<NfcScenarioId, string> = {
    METRO_20: `Torniquete Metro · ${stationName}`,
    FREE_TRANSFER_0: `Transbordo Gratuito · ${stationName}`,
    SIT_35: `Corredor SIT Integrado · ${stationName}`,
  };
  const subtitleMap: Record<NfcScenarioId, string> = {
    METRO_20: 'Pago NFC contactless validado · RD$20',
    FREE_TRANSFER_0: 'Transferencia sin costo adicional (RD$0)',
    SIT_35: 'Ventana integrada de 90 min activada',
  };
  const kindMap: Record<NfcScenarioId, WalletActivityItem['kind']> = {
    METRO_20: 'TRIP_METRO',
    FREE_TRANSFER_0: 'TRANSFER_FREE',
    SIT_35: 'TRIP_SIT',
  };

  return {
    success: true,
    updatedCards,
    activity: {
      id: `act_${Date.now()}`,
      cardId: card.id,
      cardTitle: card.title,
      title: titleMap[scenario],
      subtitle: subtitleMap[scenario],
      amountDOP: -cost,
      timestampLabel: `Hoy · ${timeLabel}`,
      kind: kindMap[scenario],
    },
    shouldStart90MinTimer: scenario === 'SIT_35',
    chargedDOP: cost,
  };
}

export interface TopUpOption {
  id: string;
  label: string;
  paidDOP: number;
  creditedDOP: number;
  badge: string;
}

export const WALLET_TOPUP_OPTIONS: TopUpOption[] = [
  // Precios OPRET (diciembre 2026): viaje Metro/Teleférico RD$20, Multi 10 RD$185, Multi 20 RD$360
  { id: 'TOP_100', label: 'RD$100', paidDOP: 100, creditedDOP: 100, badge: '5 viajes · RD$20 c/u' },
  { id: 'TOP_200', label: 'RD$200', paidDOP: 200, creditedDOP: 200, badge: '10 viajes · RD$20 c/u' },
  { id: 'MULTI_10', label: 'Multi 10 · RD$185', paidDOP: 185, creditedDOP: 200, badge: '10 viajes · Ahorras RD$15' },
  { id: 'MULTI_20', label: 'Multi 20 · RD$360', paidDOP: 360, creditedDOP: 400, badge: '20 viajes · Ahorras RD$40' },
];

export function applyWalletTopUp(
  cards: WalletCard[],
  selectedCardId: string,
  option: TopUpOption
): { updatedCards: WalletCard[]; activity: WalletActivityItem | null } {
  const card = cards.find((c) => c.id === selectedCardId);
  if (!card) return { updatedCards: cards, activity: null };

  const updatedCards = cards.map((c) =>
    c.id === selectedCardId
      ? { ...c, balanceDOP: Number((c.balanceDOP + option.creditedDOP).toFixed(2)) }
      : c
  );

  const timeLabel = getSantoDomingoParts(new Date()).formatted;
  return {
    updatedCards,
    activity: {
      id: `topup_${Date.now()}`,
      cardId: card.id,
      cardTitle: card.title,
      title: `Recarga ${option.label}`,
      subtitle: `Acreditado RD$${option.creditedDOP}.00 · Recibo digital`,
      amountDOP: option.creditedDOP,
      timestampLabel: `Hoy · ${timeLabel}`,
      kind: 'TOP_UP',
    },
  };
}

export function createLinkedCard(input: {
  title: string;
  last4: string;
  type: WalletCardType;
  themeColor: 'BLUE' | 'EMERALD' | 'OBSIDIAN' | 'CRIMSON';
  initialBalanceDOP?: number;
}): WalletCard {
  const palettes: Record<
    'BLUE' | 'EMERALD' | 'OBSIDIAN' | 'CRIMSON',
    { from: string; to: string; accent: string }
  > = {
    BLUE: { from: '#0055A5', to: '#0A1E3D', accent: '#38BDF8' },
    EMERALD: { from: '#0D9488', to: '#082F2E', accent: '#34D399' },
    OBSIDIAN: { from: '#272C3D', to: '#0A0D14', accent: '#F59E0B' },
    CRIMSON: { from: '#B91C1C', to: '#3B0A12', accent: '#FB7185' },
  };
  const palette = palettes[input.themeColor];
  const cleanDigits = input.last4.replace(/\D/g, '').slice(-4).padStart(4, '0');

  const subtitleByType: Record<WalletCardType, string> = {
    METRO_OPRET: 'OPRET · Metro y Teleférico',
    SIT_INTEGRADA: 'SIT Integrada · Ventana 90 min',
    BANK_CONTACTLESS: 'Contactless · Visa / Mastercard',
  };
  const networkByType: Record<WalletCardType, string> = {
    METRO_OPRET: 'OPRET',
    SIT_INTEGRADA: 'SIT RD',
    BANK_CONTACTLESS: 'CARD',
  };

  return {
    id: `card_custom_${Date.now()}`,
    type: input.type,
    title: input.title.trim() || 'Mi Tarjeta SIT',
    subtitle: subtitleByType[input.type],
    maskedSerial: `•••• ${cleanDigits}`,
    balanceDOP: input.initialBalanceDOP ?? 100,
    gradientFrom: palette.from,
    gradientTo: palette.to,
    accentHex: palette.accent,
    networkLabel: networkByType[input.type],
  };
}

// ============================================================================
// 6. SAFE CHAT MARKDOWN TOKENIZER (NO RAW ** ASTERISKS OR DUPLICATE URLS)
// ============================================================================

export type MarkdownInlineToken =
  | { type: 'text'; value: string }
  | { type: 'bold'; value: string }
  | { type: 'link'; label: string; url: string };

export interface ParsedMarkdownParagraph {
  tokens: MarkdownInlineToken[];
}

export function parseChatMarkdown(rawText: string): ParsedMarkdownParagraph[] {
  if (!rawText) return [];

  // Normalize line breaks and split into paragraphs
  const normalized = rawText.replace(/\r\n/g, '\n').trim();
  const blocks = normalized.split(/\n+/).filter((line) => line.trim().length > 0);
  const seenUrls = new Set<string>();

  return blocks.map((line) => {
    const cleanLine = line.replace(/^[-*•]\s+/, '• ');
    const tokens: MarkdownInlineToken[] = [];
    // Matches **bold**, [label](https://...), or standalone https://...
    const pattern = /(\*\*([^*]+)\*\*)|(\[([^\]]+)\]\((https?:\/\/[^\s)]+)\))|(https?:\/\/[^\s)<>]+)/g;

    let lastIndex = 0;
    let match: RegExpExecArray | null;

    while ((match = pattern.exec(cleanLine)) !== null) {
      if (match.index > lastIndex) {
        const plain = cleanLine.slice(lastIndex, match.index).replace(/\*\*/g, '');
        if (plain) tokens.push({ type: 'text', value: plain });
      }

      if (match[1] && match[2]) {
        tokens.push({ type: 'bold', value: match[2].trim() });
      } else if (match[3] && match[4] && match[5]) {
        const url = match[5].replace(/[.,;]+$/, '');
        if (!seenUrls.has(url)) {
          seenUrls.add(url);
          tokens.push({ type: 'link', label: match[4].trim(), url });
        } else {
          tokens.push({ type: 'text', value: match[4].trim() });
        }
      } else if (match[6]) {
        const url = match[6].replace(/[.,;]+$/, '');
        if (!seenUrls.has(url)) {
          seenUrls.add(url);
          let label = 'Enlace oficial';
          try {
            const parsed = new URL(url);
            label = parsed.hostname.replace(/^www\./, '');
          } catch {
            label = 'Ver enlace';
          }
          tokens.push({ type: 'link', label, url });
        }
      }

      lastIndex = pattern.lastIndex;
    }

    if (lastIndex < cleanLine.length) {
      const rest = cleanLine.slice(lastIndex).replace(/\*\*/g, '');
      if (rest) tokens.push({ type: 'text', value: rest });
    }

    return { tokens };
  });
}

// ============================================================================
// 7. OFFLINE FREQUENT ROUTES (CASA / TRABAJO / UNIVERSIDAD)
// ============================================================================

export interface FrequentShortcutRoute {
  id: 'CASA' | 'TRABAJO' | 'UNIVERSIDAD';
  labelEs: string;
  labelEn: string;
  originId: string;
  destinationId: string;
}

export const DEFAULT_FREQUENT_SHORTCUTS: FrequentShortcutRoute[] = [
  {
    id: 'CASA',
    labelEs: 'Casa',
    labelEn: 'Home',
    originId: 'L1_JUAN_PABLO_DUARTE',
    destinationId: 'L1_MAMA_TINGO',
  },
  {
    id: 'TRABAJO',
    labelEs: 'Trabajo',
    labelEn: 'Work',
    originId: 'T2_LOS_ALCARRIZOS',
    destinationId: 'L1_CENTRO_DE_LOS_HEROES',
  },
  {
    id: 'UNIVERSIDAD',
    labelEs: 'Universidad',
    labelEn: 'University',
    originId: 'T2_LOS_ALCARRIZOS',
    destinationId: 'L1_AMIN_ABEL',
  },
];
