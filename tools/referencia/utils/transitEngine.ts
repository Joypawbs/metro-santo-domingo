/**
 * @file transitEngine.ts
 * @description Motor determinista offline-first de grafos (Dijkstra multimodal),
 * cálculo dinámico de tarifas (RD$20 vs RD$35 como datos), ventana de 90 minutos,
 * estación más cercana (Haversine) y asistente de respaldo local sin conexión.
 */

import {
  OFFICIAL_TRANSIT_DATASET,
  OfficialTransitNetworkDataset,
  TransitStation,
} from '../data/officialTransitData';

export interface RouteSegment {
  fromStation: TransitStation;
  toStation: TransitStation;
  lineId: string;
  isTransfer: boolean;
  transferType?: 'INTERNAL_FREE' | 'SIT_INTEGRATED_TURNSTILE' | 'CORREDOR_OMSA_SIT';
  corridorName?: string;
  minutes: number;
}

export interface ComputedTransitRoute {
  origin: TransitStation;
  destination: TransitStation;
  orderedStations: TransitStation[];
  segments: RouteSegment[];
  linesUsed: string[];
  internalTransfersCount: number;
  integratedTurnstileTransfersCount: number;
  externalBusCorridorUsed: boolean;
  corridorNames: string[];
  totalMinutes: number;
  fareDOP: number;
  fareRuleAppliedId: string;
  fareExplanationEs: string;
  fareExplanationEn: string;
  requires90MinTimer: boolean;
  isFullyStepFree: boolean;
  hasPhasedOrTestingStations: boolean;
}

export interface RouteSearchOptions {
  requireStepFree?: boolean;
  includeBusCorridor?: boolean;
  allowPhasedLines?: boolean;
}

/**
 * Calcula la distancia geodésica en metros entre dos coordenadas usando la fórmula de Haversine.
 */
export function calculateHaversineMeters(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number
): number {
  const R = 6371000; // Radio terrestre en metros
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return Math.round(R * c);
}

/**
 * Encuentra la estación más cercana a la ubicación del usuario.
 */
export function findNearestStation(
  lat: number,
  lng: number,
  dataset: OfficialTransitNetworkDataset = OFFICIAL_TRANSIT_DATASET,
  onlyStepFree = false
): { station: TransitStation; distanceMeters: number; walkingMinutes: number } | null {
  const candidates = dataset.stations.filter((st) =>
    onlyStepFree ? st.accessibility.stepFreeVerified : true
  );
  if (candidates.length === 0) return null;

  let bestStation = candidates[0];
  let bestDistance = calculateHaversineMeters(
    lat,
    lng,
    bestStation.coordinates.lat,
    bestStation.coordinates.lng
  );

  for (let i = 1; i < candidates.length; i++) {
    const st = candidates[i];
    const dist = calculateHaversineMeters(lat, lng, st.coordinates.lat, st.coordinates.lng);
    if (dist < bestDistance) {
      bestDistance = dist;
      bestStation = st;
    }
  }

  // Velocidad peatonal promedio: 75 metros por minuto
  const walkingMinutes = Math.max(1, Math.round(bestDistance / 75));
  return {
    station: bestStation,
    distanceMeters: bestDistance,
    walkingMinutes,
  };
}

/**
 * Determina la tarifa oficial basada en las reglas modeladas en el JSON (nunca constantes sueltas).
 */
export function evaluateRouteFare(
  linesUsed: string[],
  integratedTurnstileTransfersCount: number,
  externalBusCorridorUsed: boolean,
  dataset: OfficialTransitNetworkDataset = OFFICIAL_TRANSIT_DATASET
): {
  fareDOP: number;
  fareRuleAppliedId: string;
  requires90MinTimer: boolean;
  fareExplanationEs: string;
  fareExplanationEn: string;
} {
  const singleRule = dataset.fareRules.metroSingle;
  const integratedRule = dataset.fareRules.integratedSit;

  // La tarifa integrada (tope de RD$35) aplica cuando hay transbordo por torniquete SIT
  // (ej. Teleférico T2 Los Alcarrizos <-> Metro / alimentador OMSA) o cuando el usuario
  // activa combinación con un Corredor de Autobuses SIT / OMSA dentro de 90 minutos.
  const usesT2Multimodal = linesUsed.includes('T2') && linesUsed.length > 1;
  const triggersIntegrated =
    integratedTurnstileTransfersCount > 0 || externalBusCorridorUsed || usesT2Multimodal;

  if (triggersIntegrated) {
    return {
      fareDOP: integratedRule.amountDOP,
      fareRuleAppliedId: integratedRule.id,
      requires90MinTimer: true,
      fareExplanationEs: `Aplica ${integratedRule.nameEs} (RD$${integratedRule.amountDOP}.00) válida por ${integratedRule.transferWindowMinutes} minutos al combinar modos con validación en torniquetes del Sistema Integrado (SIT / Corredores / Teleférico L2).`,
      fareExplanationEn: `Applies ${integratedRule.nameEn} (RD$${integratedRule.amountDOP}.00) valid for ${integratedRule.transferWindowMinutes} minutes when combining modes across Integrated System (SIT) turnstiles.`,
    };
  }

  return {
    fareDOP: singleRule.amountDOP,
    fareRuleAppliedId: singleRule.id,
    requires90MinTimer: false,
    fareExplanationEs: `Aplica ${singleRule.nameEs} (RD$${singleRule.amountDOP}.00). Los transbordos internos por túnel o pasarela (L1↔L2 en Juan Pablo Duarte o L2↔T1 en Eduardo Brito/Gualey) no tienen costo adicional.`,
    fareExplanationEn: `Applies ${singleRule.nameEn} (RD$${singleRule.amountDOP}.00). Internal tunnel/walkway transfers (L1↔L2 at Juan Pablo Duarte or L2↔T1 at Eduardo Brito/Gualey) have no extra cost.`,
  };
}

/**
 * Calcula la ruta óptima entre dos estaciones utilizando Dijkstra sobre el grafo local offline-first.
 */
export function computeOptimalRoute(
  originId: string,
  destinationId: string,
  options: RouteSearchOptions = {},
  dataset: OfficialTransitNetworkDataset = OFFICIAL_TRANSIT_DATASET
): ComputedTransitRoute | null {
  const {
    requireStepFree = false,
    includeBusCorridor = false,
    allowPhasedLines = true,
  } = options;

  const stationMap: Record<string, TransitStation> = {};
  for (const st of dataset.stations) {
    if (!allowPhasedLines && st.operationalStatus !== 'OPERATIONAL') continue;
    if (requireStepFree && !st.accessibility.stepFreeVerified) continue;
    stationMap[st.id] = st;
  }

  const origin = stationMap[originId];
  const destination = stationMap[destinationId];
  if (!origin || !destination) return null;

  if (originId === destinationId) {
    const fareInfo = evaluateRouteFare([origin.lineId], 0, includeBusCorridor, dataset);
    return {
      origin,
      destination,
      orderedStations: [origin],
      segments: [],
      linesUsed: [origin.lineId],
      internalTransfersCount: 0,
      integratedTurnstileTransfersCount: 0,
      externalBusCorridorUsed: includeBusCorridor,
      corridorNames: [],
      totalMinutes: 0,
      fareDOP: fareInfo.fareDOP,
      fareRuleAppliedId: fareInfo.fareRuleAppliedId,
      fareExplanationEs: fareInfo.fareExplanationEs,
      fareExplanationEn: fareInfo.fareExplanationEn,
      requires90MinTimer: fareInfo.requires90MinTimer,
      isFullyStepFree: origin.accessibility.stepFreeVerified,
      hasPhasedOrTestingStations: origin.operationalStatus !== 'OPERATIONAL',
    };
  }

  // Construcción de lista de adyacencia
  interface Edge {
    toId: string;
    minutes: number;
    lineId: string;
    isTransfer: boolean;
    transferType?: 'INTERNAL_FREE' | 'SIT_INTEGRATED_TURNSTILE' | 'CORREDOR_OMSA_SIT';
    corridorName?: string;
  }

  const adj: Record<string, Edge[]> = {};
  for (const id of Object.keys(stationMap)) {
    adj[id] = [];
  }

  // 1. Aristas entre estaciones consecutivas de la misma línea
  const stationsByLine: Record<string, TransitStation[]> = {};
  for (const st of Object.values(stationMap)) {
    if (!stationsByLine[st.lineId]) stationsByLine[st.lineId] = [];
    stationsByLine[st.lineId].push(st);
  }

  for (const lineId of Object.keys(stationsByLine)) {
    const list = stationsByLine[lineId].sort((a, b) => a.order - b.order);
    for (let i = 0; i < list.length - 1; i++) {
      const a = list[i];
      const b = list[i + 1];
      // Solo conectar si son consecutivas en orden
      if (b.order - a.order === 1) {
        const travelMins = lineId.startsWith('T') ? 4 : 2.5;
        adj[a.id].push({
          toId: b.id,
          minutes: travelMins,
          lineId,
          isTransfer: false,
        });
        adj[b.id].push({
          toId: a.id,
          minutes: travelMins,
          lineId,
          isTransfer: false,
        });
      }
    }
  }

  // 2. Aristas de transferencia entre líneas
  for (const st of Object.values(stationMap)) {
    for (const conn of st.connections) {
      if (conn.targetStationId && stationMap[conn.targetStationId]) {
        adj[st.id].push({
          toId: conn.targetStationId,
          minutes: conn.walkingMinutes,
          lineId: conn.targetLineId,
          isTransfer: true,
          transferType: conn.transferType,
          corridorName: conn.corridorName,
        });
      }
    }
  }

  // Algoritmo de Dijkstra
  const dist: Record<string, number> = {};
  const prev: Record<string, { fromId: string; edge: Edge } | null> = {};
  const visited: Record<string, boolean> = {};

  for (const id of Object.keys(stationMap)) {
    dist[id] = Infinity;
    prev[id] = null;
    visited[id] = false;
  }
  dist[originId] = 0;

  while (true) {
    let u: string | null = null;
    let best = Infinity;
    for (const id of Object.keys(stationMap)) {
      if (!visited[id] && dist[id] < best) {
        best = dist[id];
        u = id;
      }
    }
    if (u === null || u === destinationId) break;
    visited[u] = true;

    for (const edge of adj[u]) {
      const alt = dist[u] + edge.minutes;
      if (alt < dist[edge.toId]) {
        dist[edge.toId] = alt;
        prev[edge.toId] = { fromId: u, edge };
      }
    }
  }

  if (dist[destinationId] === Infinity) return null;

  // Reconstrucción del camino
  const segments: RouteSegment[] = [];
  const orderedStations: TransitStation[] = [destination];
  let curr = destinationId;

  while (prev[curr] !== null) {
    const step = prev[curr]!;
    const fromSt = stationMap[step.fromId];
    const toSt = stationMap[curr];
    segments.unshift({
      fromStation: fromSt,
      toStation: toSt,
      lineId: step.edge.lineId,
      isTransfer: step.edge.isTransfer,
      transferType: step.edge.transferType,
      corridorName: step.edge.corridorName,
      minutes: step.edge.minutes,
    });
    orderedStations.unshift(fromSt);
    curr = step.fromId;
  }

  const linesUsed: string[] = [];
  let internalTransfersCount = 0;
  let integratedTurnstileTransfersCount = 0;
  let externalBusCorridorUsed = includeBusCorridor;
  const corridorNames: string[] = [];

  for (const st of orderedStations) {
    if (!linesUsed.includes(st.lineId)) {
      linesUsed.push(st.lineId);
    }
  }

  for (const seg of segments) {
    if (seg.isTransfer) {
      if (seg.transferType === 'INTERNAL_FREE') {
        internalTransfersCount++;
      } else if (seg.transferType === 'SIT_INTEGRATED_TURNSTILE') {
        integratedTurnstileTransfersCount++;
      } else if (seg.transferType === 'CORREDOR_OMSA_SIT') {
        integratedTurnstileTransfersCount++;
        externalBusCorridorUsed = true;
        if (seg.corridorName && !corridorNames.includes(seg.corridorName)) {
          corridorNames.push(seg.corridorName);
        }
      }
    }
  }

  // Si el usuario activó explícitamente conexión con Corredor SIT/OMSA en origen o destino
  if (includeBusCorridor) {
    for (const conn of [...origin.connections, ...destination.connections]) {
      if (conn.transferType === 'CORREDOR_OMSA_SIT' && conn.corridorName) {
        if (!corridorNames.includes(conn.corridorName)) {
          corridorNames.push(conn.corridorName);
        }
      }
    }
  }

  const fareInfo = evaluateRouteFare(
    linesUsed,
    integratedTurnstileTransfersCount,
    externalBusCorridorUsed,
    dataset
  );

  const isFullyStepFree = orderedStations.every((s) => s.accessibility.stepFreeVerified);
  const hasPhasedOrTestingStations = orderedStations.some(
    (s) => s.operationalStatus !== 'OPERATIONAL'
  );

  return {
    origin,
    destination,
    orderedStations,
    segments,
    linesUsed,
    internalTransfersCount,
    integratedTurnstileTransfersCount,
    externalBusCorridorUsed,
    corridorNames,
    totalMinutes: Math.ceil(dist[destinationId]),
    fareDOP: fareInfo.fareDOP,
    fareRuleAppliedId: fareInfo.fareRuleAppliedId,
    fareExplanationEs: fareInfo.fareExplanationEs,
    fareExplanationEn: fareInfo.fareExplanationEn,
    requires90MinTimer: fareInfo.requires90MinTimer,
    isFullyStepFree,
    hasPhasedOrTestingStations,
  };
}

/**
 * Calcula el estado restante de la ventana de transbordo de 90 minutos.
 */
export function calculateTransferWindowStatus(
  startedAtEpochMs: number | null,
  nowEpochMs: number = Date.now(),
  windowMinutes: number = OFFICIAL_TRANSIT_DATASET.fareRules.integratedSit.transferWindowMinutes
): {
  isActive: boolean;
  remainingSeconds: number;
  remainingFormatted: string;
  progressPercent: number;
  urgencyLevel: 'NORMAL' | 'WARNING_15M' | 'CRITICAL_5M' | 'EXPIRED';
} {
  if (!startedAtEpochMs) {
    return {
      isActive: false,
      remainingSeconds: windowMinutes * 60,
      remainingFormatted: `${windowMinutes}:00`,
      progressPercent: 100,
      urgencyLevel: 'NORMAL',
    };
  }

  const totalSeconds = windowMinutes * 60;
  const elapsedSeconds = Math.floor((nowEpochMs - startedAtEpochMs) / 1000);
  const remainingSeconds = Math.max(0, totalSeconds - elapsedSeconds);

  if (remainingSeconds <= 0) {
    return {
      isActive: false,
      remainingSeconds: 0,
      remainingFormatted: '00:00',
      progressPercent: 0,
      urgencyLevel: 'EXPIRED',
    };
  }

  const mins = Math.floor(remainingSeconds / 60);
  const secs = remainingSeconds % 60;
  const remainingFormatted = `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
  const progressPercent = Math.round((remainingSeconds / totalSeconds) * 100);

  let urgencyLevel: 'NORMAL' | 'WARNING_15M' | 'CRITICAL_5M' = 'NORMAL';
  if (remainingSeconds <= 300) {
    urgencyLevel = 'CRITICAL_5M';
  } else if (remainingSeconds <= 900) {
    urgencyLevel = 'WARNING_15M';
  }

  return {
    isActive: true,
    remainingSeconds,
    remainingFormatted,
    progressPercent,
    urgencyLevel,
  };
}

/**
 * Motor local de respaldo de IA (Offline Fallback RAG Engine) para cuando no hay internet o cuota.
 * Entiende consultas en español dominicano sobre cómo llegar, tarifas RD$20/RD$35, Plaza de la Bandera, UASD, etc.
 */
export function resolveOfflineAssistantQuery(
  rawQuery: string,
  dataset: OfficialTransitNetworkDataset = OFFICIAL_TRANSIT_DATASET
): {
  replyText: string;
  matchedRoute: ComputedTransitRoute | null;
  isOfflineFallback: boolean;
} {
  const q = rawQuery.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');

  // Caso emblemático: "¿cómo llego de Los Alcarrizos a la Plaza de la Bandera?"
  if (q.includes('alcarrizos') && (q.includes('plaza de la bandera') || q.includes('luperon'))) {
    const route = computeOptimalRoute(
      'T2_LOS_ALCARRIZOS',
      'L2_MARIA_MONTEZ',
      { includeBusCorridor: true },
      dataset
    );
    return {
      replyText:
        'Para ir desde **Los Alcarrizos hasta la Plaza de la Bandera**:\n\n' +
        '1. Aborda en **Los Alcarrizos (Teleférico Línea 2 / Terminal SIT)** hacia la estación **María Montez (Km 9 de la Autopista Duarte)** vía enlace integrado SIT / Extensión L2C.\n' +
        '2. En **María Montez (Km 9)**, toma el **Corredor Av. Gregorio Luperón (OMSA / SIT)** en dirección sur directo hasta la **Plaza de la Bandera**.\n\n' +
        '• **Tarifa**: hasta **RD$35.00** (Tarifa Integrada: hasta tres entradas en **90 minutos** con la misma tarjeta recargable Metro/SIT).\n' +
        '• **Tiempo estimado**: ~22 minutos en el tramo troncal + ~12 minutos por Av. Luperón.',
      matchedRoute: route,
      isOfflineFallback: true,
    };
  }

  // Detección automática de pares de estaciones mencionadas en la consulta
  const mentionedStations: TransitStation[] = [];
  for (const st of dataset.stations) {
    const cleanName = st.officialName
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/\(.*\)/g, '')
      .trim();
    if (cleanName.length >= 4 && q.includes(cleanName)) {
      mentionedStations.push(st);
    }
  }

  // Alias populares dominicanos
  if (q.includes('uasd') && !mentionedStations.some((s) => s.id === 'L1_AMIN_ABEL')) {
    const uasd = dataset.stations.find((s) => s.id === 'L1_AMIN_ABEL');
    if (uasd) mentionedStations.push(uasd);
  }
  if (q.includes('megacentro') && !mentionedStations.some((s) => s.id === 'L2_TRINA_DE_MOYA')) {
    const mega = dataset.stations.find((s) => s.id === 'L2_TRINA_DE_MOYA');
    if (mega) mentionedStations.push(mega);
  }
  if (q.includes('villa mella') && !mentionedStations.some((s) => s.id === 'L1_MAMA_TINGO')) {
    const vm = dataset.stations.find((s) => s.id === 'L1_MAMA_TINGO');
    if (vm) mentionedStations.push(vm);
  }
  if (q.includes('la feria') && !mentionedStations.some((s) => s.id === 'L1_CENTRO_DE_LOS_HEROES')) {
    const feria = dataset.stations.find((s) => s.id === 'L1_CENTRO_DE_LOS_HEROES');
    if (feria) mentionedStations.push(feria);
  }

  if (mentionedStations.length >= 2) {
    const origin = mentionedStations[0];
    const dest = mentionedStations[1];
    const includeBus = q.includes('corredor') || q.includes('omsa') || q.includes('integrada');
    const route = computeOptimalRoute(
      origin.id,
      dest.id,
      { includeBusCorridor: includeBus },
      dataset
    );
    if (route) {
      return {
        replyText:
          `Ruta oficial calculada desde **${route.origin.officialName}** (${route.origin.lineId}) hasta **${route.destination.officialName}** (${route.destination.lineId}):\n\n` +
          `• **Estaciones en ruta**: ${route.orderedStations.length} paradas (${route.linesUsed.join(' → ')})\n` +
          `• **Tiempo estimado**: ~${route.totalMinutes} minutos\n` +
          `• **Costo Oficial**: **RD$${route.fareDOP}.00** — ${route.fareExplanationEs}`,
        matchedRoute: route,
        isOfflineFallback: true,
      };
    }
  }

  // Consultas sobre tarifa (RD$20 Metro / tope integrado RD$35 en 90 minutos)
  if (
    q.includes('tarifa') ||
    q.includes('precio') ||
    q.includes('cuanto cuesta') ||
    q.includes('35') ||
    q.includes('20') ||
    q.includes('90 minuto')
  ) {
    return {
      replyText:
        `Según los datos oficiales configurados (OPRET / FITRAM, verificados el ${dataset.lastVerifiedDate}):\n\n` +
        `1. **Pasaje Metro / Teleférico**: **RD$${dataset.fareRules.metroSingle.amountDOP}.00** por viaje. Incluye transbordos internos gratuitos sin salir de los torniquetes (L1↔L2 en Juan Pablo Duarte y L2↔T1 en Eduardo Brito/Gualey).\n` +
        `2. **Tarifa Integrada SIT (90 Minutos)**: tope de **RD$${dataset.fareRules.integratedSit.amountDOP}.00** por trayecto durante **${dataset.fareRules.integratedSit.transferWindowMinutes} minutos** (hasta tres entradas con la misma tarjeta recargable), combinando Metro, Teleférico (L1 y L2 Los Alcarrizos), OMSA y corredores de autobuses incorporados. Los planes Multi 10 y Multi 20 no aplican.\n\n` +
        `*Nota importante*: ${dataset.fareRules.uiClarificationBannerEs}`,
      matchedRoute: null,
      isOfflineFallback: true,
    };
  }

  // Consultas sobre horarios o estado en vivo
  if (q.includes('horario') || q.includes('hora') || q.includes('abierto')) {
    return {
      replyText:
        'Horarios referenciales en el sistema oficial:\n' +
        '• **Metro L1 y L2**: Lunes a Viernes 6:00 AM – 10:30 PM | Fines de semana 6:00 AM – 10:00 PM.\n' +
        '• **Teleférico L1 y L2**: Lunes a Viernes 6:00 AM – 10:30 PM | Domingos sujeto a mantenimiento programado.\n' +
        '• *Aviso de transparencia*: Los horarios en días feriados están marcados como `TODO_VERIFICAR`. Para avisos de último minuto consulta los canales oficiales de **OPRET (`opret.gob.do`)** y **FITRAM (`fitram.gob.do`)**.',
      matchedRoute: null,
      isOfflineFallback: true,
    };
  }

  return {
    replyText:
      'Soy un asistente independiente (no oficial) para el Metro y Teleférico de Santo Domingo. Solo respondo con base en los datos publicados por OPRET y FITRAM.\n\n' +
      'Puedes preguntarme:\n' +
      '• *"¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?"*\n' +
      '• *"¿Cuánto cuesta ir de Mamá Tingó a la UASD?"*\n' +
      '• *"¿Cuánto cuesta el Metro y cómo funciona la tarifa integrada de 90 minutos?"*\n' +
      '• Si necesitas un dato que no figure en el registro oficial verificado, te remitiré directamente a `opret.gob.do`.',
    matchedRoute: null,
    isOfflineFallback: true,
  };
}
