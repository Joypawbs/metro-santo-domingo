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
export function isBusLine(lineId: string): boolean {
  return lineId.startsWith('SIT_') || lineId.startsWith('OMSA_');
}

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
  const busRule = dataset.fareRules.busSingle;
  const integratedRule = dataset.fareRules.integratedSit;

  // La tarifa integrada (RD$35 / 90 min) aplica en líneas cuya regla en el dataset es integrada
  // (Corredores SIT, EBus Cultural, OMSA 27 de Febrero) o al combinar modos (bus + Metro/Teleférico, o T2 multimodal).
  const usedLines = linesUsed
    .map((id) => dataset.lines.find((l) => l.id === id))
    .filter((l): l is NonNullable<typeof l> => Boolean(l));
  const usesBus = linesUsed.some(isBusLine);
  const usesRailOrCable = linesUsed.some((l) => !isBusLine(l));
  const usesT2Multimodal = linesUsed.includes('T2') && linesUsed.length > 1;
  const usesIntegratedBusLine = usedLines.some(
    (line) =>
      line.fareRuleId === integratedRule.id ||
      (isBusLine(line.id) && !busRule.appliesToModes.includes(line.mode))
  );
  const triggersIntegrated =
    usesIntegratedBusLine ||
    (usesBus && usesRailOrCable) ||
    usesT2Multimodal ||
    (usesRailOrCable && (externalBusCorridorUsed || integratedTurnstileTransfersCount > 0));

  if (triggersIntegrated) {
    return {
      fareDOP: integratedRule.amountDOP,
      fareRuleAppliedId: integratedRule.id,
      requires90MinTimer: true,
      fareExplanationEs: `Aplica ${integratedRule.nameEs} (RD$${integratedRule.amountDOP}.00) válida por ${integratedRule.transferWindowMinutes} minutos al combinar Metro, Teleférico, OMSA o Corredores SIT con tu tarjeta recargable.`,
      fareExplanationEn: `Applies ${integratedRule.nameEn} (RD$${integratedRule.amountDOP}.00) valid for ${integratedRule.transferWindowMinutes} minutes when combining Metro, Cable Car, OMSA, or SIT Corridors with your reloadable card.`,
    };
  }

  if (usesBus) {
    return {
      fareDOP: busRule.amountDOP,
      fareRuleAppliedId: busRule.id,
      requires90MinTimer: false,
      fareExplanationEs: `Aplica ${busRule.nameEs} (RD$${busRule.amountDOP}.00). La tarifa integrada de RD$${integratedRule.amountDOP}.00 aplica en Corredores SIT, EBus Cultural, Corredor 27 de Febrero y al combinar autobús con Metro o Teleférico.`,
      fareExplanationEn: `Applies ${busRule.nameEn} (RD$${busRule.amountDOP}.00). The RD$${integratedRule.amountDOP}.00 integrated fare applies on SIT Corridors, the Cultural EBus, the 27 de Febrero Corridor, and when combining bus with Metro or Cable Car.`,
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

  const originRaw = dataset.stations.find((s) => s.id === originId);
  const destRaw = dataset.stations.find((s) => s.id === destinationId);
  const allowBusNodes =
    includeBusCorridor ||
    (originRaw ? isBusLine(originRaw.lineId) : false) ||
    (destRaw ? isBusLine(destRaw.lineId) : false);

  const stationMap: Record<string, TransitStation> = {};
  for (const st of dataset.stations) {
    if (!allowPhasedLines && st.operationalStatus !== 'OPERATIONAL') continue;
    if (requireStepFree && !st.accessibility.stepFreeVerified) continue;
    if (!allowBusNodes && isBusLine(st.lineId)) continue;
    stationMap[st.id] = st;
  }

  const origin = stationMap[originId];
  const destination = stationMap[destinationId];
  if (!origin || !destination) return null;

  if (originId === destinationId) {
    return {
      origin,
      destination,
      orderedStations: [origin],
      segments: [],
      linesUsed: [origin.lineId],
      internalTransfersCount: 0,
      integratedTurnstileTransfersCount: 0,
      externalBusCorridorUsed: false,
      corridorNames: [],
      totalMinutes: 0,
      fareDOP: 0,
      fareRuleAppliedId: 'NO_TRIP',
      fareExplanationEs: 'Sin desplazamiento.',
      fareExplanationEn: 'No travel.',
      requires90MinTimer: false,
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
        const travelMins = lineId.startsWith('T') ? 4 : isBusLine(lineId) ? 5 : 2.5;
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
  let externalBusCorridorUsed = includeBusCorridor || linesUsed.some(isBusLine);
  const corridorNames: string[] = [];

  for (const st of orderedStations) {
    if (!linesUsed.includes(st.lineId)) {
      linesUsed.push(st.lineId);
    }
  }
  externalBusCorridorUsed = includeBusCorridor || linesUsed.some(isBusLine);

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

  if (corridorNames.length === 0) {
    for (const lineId of linesUsed) {
      if (isBusLine(lineId)) {
        const lineName = dataset.lines.find((l) => l.id === lineId)?.nameEs;
        if (lineName && !corridorNames.includes(lineName)) {
          corridorNames.push(lineName);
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

  const feeder = segments.some(s => s.transferType === 'CORREDOR_OMSA_SIT'
    && !isBusLine(s.fromStation.lineId) && !isBusLine(s.toStation.lineId));
  if (integratedTurnstileTransfersCount + Number(feeder) > 2) {
    fareInfo.fareRuleAppliedId = 'SIT_PARTIAL';
    fareInfo.fareExplanationEs = `El viaje puede superar las tres entradas en 90 minutos. ${fareInfo.fareDOP} pesos cubren solo la primera ventana. Confirma el total al validar.`;
    fareInfo.fareExplanationEn = `This trip may exceed three entries in 90 minutes. ${fareInfo.fareDOP} pesos cover only the first window. Confirm the total when validating.`;
  }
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

function lineDisplayName(lineId: string, dataset: OfficialTransitNetworkDataset): string {
  return dataset.lines.find((l) => l.id === lineId)?.nameEs ?? `Línea ${lineId}`;
}

export function formatRouteStepsEs(
  route: ComputedTransitRoute,
  dataset: OfficialTransitNetworkDataset = OFFICIAL_TRANSIT_DATASET
): string {
  if (route.segments.length === 0) {
    return `1. **Ya te encuentras en ${route.origin.officialName}**: no necesitas abordar otra unidad.`;
  }

  const steps: string[] = [];
  let stepNum = 1;
  let legFrom: TransitStation | null = null;
  let legTo: TransitStation | null = null;
  let legLine = '';
  let legStops = 0;
  let legMinutes = 0;

  const flushLeg = (isContinuation: boolean) => {
    if (!legFrom || !legTo || legStops === 0) return;
    const mins = Math.max(1, Math.ceil(legMinutes));
    const verb = isContinuation ? 'Continúa' : 'Aborda';
    const stopsText = `${legStops} ${legStops === 1 ? 'parada' : 'paradas'}`;
    steps.push(
      `${stepNum}. **${verb} en ${legFrom.officialName} (${lineDisplayName(legLine, dataset)})**: recorre ${stopsText} hasta **${legTo.officialName}** (~${mins} min).`
    );
    stepNum++;
    legFrom = null;
    legTo = null;
    legLine = '';
    legStops = 0;
    legMinutes = 0;
  };

  let hadTransfer = false;
  for (const seg of route.segments) {
    if (seg.isTransfer) {
      flushLeg(hadTransfer);
      hadTransfer = true;
      const walkMins = Math.max(1, Math.round(seg.minutes));
      if (seg.transferType === 'INTERNAL_FREE') {
        steps.push(
          `${stepNum}. **Transbordo interno gratuito en ${seg.fromStation.officialName}**: camina ~${walkMins} min hacia el andén de **${lineDisplayName(seg.toStation.lineId, dataset)}** sin pagar pasaje adicional.`
        );
      } else if (seg.transferType === 'CORREDOR_OMSA_SIT') {
        const target = seg.corridorName || lineDisplayName(seg.toStation.lineId, dataset);
        steps.push(
          `${stepNum}. **Conexión integrada hacia ${target}**: camina ~${walkMins} min hasta la parada **${seg.toStation.officialName}** y valida tu tarjeta dentro de la ventana de 90 minutos.`
        );
      } else {
        steps.push(
          `${stepNum}. **Conexión integrada en ${seg.toStation.officialName}**: camina ~${walkMins} min hacia **${lineDisplayName(seg.toStation.lineId, dataset)}** y valida en el torniquete SIT.`
        );
      }
      stepNum++;
    } else {
      if (!legFrom) legFrom = seg.fromStation;
      legTo = seg.toStation;
      legLine = seg.lineId;
      legStops += 1;
      legMinutes += seg.minutes;
    }
  }
  flushLeg(hadTransfer);

  steps.push(
    `${stepNum}. **Llegada a ${route.destination.officialName}**: descenso en el sector **${route.destination.sector}**.`
  );
  return steps.join('\n');
}

/**
 * Motor local de respaldo de IA (Offline Fallback RAG Engine) para cuando no hay internet o cuota.
 * Entiende consultas en español dominicano sobre cómo llegar, tarifas RD$20/RD$35, OMSA, SIT, UASD, etc.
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
    const reverse = q.indexOf(q.includes('plaza de la bandera') ? 'plaza de la bandera' : 'luperon') < q.indexOf('alcarrizos');
    const a = 'T2_LOS_ALCARRIZOS', b = 'OMSA_LUP_PLAZA_BANDERA';
    const route = computeOptimalRoute(
      reverse ? b : a,
      reverse ? a : b,
      { includeBusCorridor: true },
      dataset
    );
    if (route) {
      return {
        replyText:
          `Con mucho gusto. Aquí tienes cómo llegar desde **${route.origin.officialName}** hasta **${route.destination.officialName}** (~${route.totalMinutes} min · **${route.fareRuleAppliedId === 'SIT_PARTIAL' ? '≥' : ''}RD$${route.fareDOP}.00**):\n\n` +
          `${formatRouteStepsEs(route, dataset)}\n\n` +
          `• **Tarifa integrada**: ${route.fareExplanationEs}\n` +
          `• **Resumen**: ${route.orderedStations.length} paradas (${route.linesUsed.join(' → ')}).`,
        matchedRoute: route,
        isOfflineFallback: true,
      };
    }
  }

  // Detección automática de pares de estaciones mencionadas en la consulta (ordenadas por aparición)
  const cleanNameOf = (name: string) =>
    name
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/\(.*\)/g, '')
      .trim();

  const matches: Array<{ station: TransitStation; pos: number; clean: string }> = [];
  for (const st of dataset.stations) {
    const clean = cleanNameOf(st.officialName);
    if (clean.length < 4) continue;
    const pos = q.indexOf(clean);
    if (pos >= 0 && !matches.some((m) => m.clean === clean)) {
      matches.push({ station: st, pos, clean });
    }
  }

  // Alias populares dominicanos
  const aliases: Array<[string, string]> = [
    ['uasd', 'L1_AMIN_ABEL'],
    ['megacentro', 'L2_TRINA_DE_MOYA'],
    ['villa mella', 'L1_MAMA_TINGO'],
    ['la feria', 'L1_CENTRO_DE_LOS_HEROES'],
    ['ciudad juan bosch', 'OMSA_CJB_PARQUE'],
    ['zona colonial', 'OMSA_EBUS_COLON'],
    ['ciudad colonial', 'OMSA_EBUS_COLON'],
    ['el conde', 'OMSA_EBUS_COLON'],
    ['alcazar', 'OMSA_EBUS_ALCAZAR'],
    ['palacio nacional', 'OMSA_EBUS_PALACIO'],
    ['plaza de la cultura', 'OMSA_EBUS_CULTURA'],
    ['bluemall', 'SIT_WC_BLUEMALL'],
    ['blue mall', 'SIT_WC_BLUEMALL'],
    ['downtown', 'SIT_NC_DOWNTOWN'],
    ['intec', 'SIT_NC_LOS_RIOS'],
    ['jardin botanico', 'OMSA_LIN_BOTANICO'],
    ['botanico', 'OMSA_LIN_BOTANICO'],
    ['agora', 'L2_PEDRO_MIR'],
    ['sambil', 'L1_JUAN_PABLO_DUARTE'],
    ['nueva barquita', 'OMSA_NB_BARQUITA'],
    ['domingo savio', 'OMSA_DS_PASEO_RIO'],
    ['los tres ojos', 'OMSA_27_TRES_OJOS'],
    ['km 9', 'L2_MARIA_MONTEZ'],
    ['kilometro 9', 'L2_MARIA_MONTEZ'],
  ];

  for (const [alias, id] of aliases) {
    const pos = q.indexOf(alias);
    if (pos >= 0 && !matches.some((m) => m.station.id === id)) {
      const st = dataset.stations.find((s) => s.id === id);
      if (st) matches.push({ station: st, pos, clean: cleanNameOf(st.officialName) });
    }
  }

  matches.sort((a, b) => a.pos - b.pos);

  if (matches.length >= 2) {
    const origin = matches[0].station;
    const dest = matches[1].station;
    const includeBus = /\b(corredor|omsa|sit|integrada|autobus|guagua)\b/.test(q);
    const route = computeOptimalRoute(
      origin.id,
      dest.id,
      { includeBusCorridor: includeBus },
      dataset
    );
    if (route) {
      return {
        replyText:
          `Con mucho gusto. Aquí tienes tu ruta recomendada desde **${route.origin.officialName}** hasta **${route.destination.officialName}** (~${route.totalMinutes} min · **${route.fareRuleAppliedId === 'SIT_PARTIAL' ? '≥' : ''}RD$${route.fareDOP}.00**):\n\n` +
          `${formatRouteStepsEs(route, dataset)}\n\n` +
          `• **Resumen del viaje**: ${route.orderedStations.length} paradas (${route.linesUsed.join(' → ')})\n` +
          `• **Tarifa aplicada**: **${route.fareRuleAppliedId === 'SIT_PARTIAL' ? '≥' : ''}RD$${route.fareDOP}.00** — ${route.fareExplanationEs}`,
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
    const single = dataset.fareRules.metroSingle.amountDOP;
    const busSingle = dataset.fareRules.busSingle.amountDOP;
    const sit = dataset.fareRules.integratedSit.amountDOP;
    const windowMin = dataset.fareRules.integratedSit.transferWindowMinutes;
    return {
      replyText:
        `Con gusto te detallo las tarifas vigentes del sistema integrado de transporte (datos verificados al ${dataset.lastVerifiedDate}):\n\n` +
        `1. **Viaje sencillo en Metro y Teleférico (RD$${single}.00)**: válido por trayecto, con transbordos internos gratuitos sin salir de torniquetes (L1↔L2 en Juan Pablo Duarte y L2↔T1 en Eduardo Brito/Gualey).\n` +
        `2. **Viaje sencillo en autobús OMSA estándar (RD$${busSingle}.00)**: aplica cuando tu recorrido usa corredores estándar de OMSA sin combinar con Metro ni Teleférico.\n` +
        `3. **Tarifa Integrada SIT (RD$${sit}.00 en ${windowMin} minutos)**: aplica en Corredores SIT, OMSA EBus Cultural, OMSA 27 de Febrero y hasta tres validaciones consecutivas con la misma tarjeta recargable al combinar autobús con Metro o Teleférico (o Teleférico L2 con el Metro).\n` +
        `4. **Tarjeta bancaria sin contacto**: puedes pagar directamente en torniquetes habilitados del Metro con tarjeta Visa o Mastercard contactless (RD$${single}.00 en trayectos ferroviarios).\n\n` +
        `*Recordatorio*: ${dataset.fareRules.uiClarificationBannerEs}`,
      matchedRoute: null,
      isOfflineFallback: true,
    };
  }

  // Consultas sobre horarios o estado en vivo
  if (q.includes('horario') || q.includes('hora') || q.includes('abierto')) {
    return {
      replyText:
        'Con gusto te comparto los horarios habituales de operación en Santo Domingo:\n\n' +
        '1. **Metro de Santo Domingo (L1, L2 y L2C)**: lunes a viernes de 6:00 AM a 10:30 PM; sábados, domingos y feriados sujetos a cierre general a las 10:00 PM.\n' +
        '2. **Teleférico de Santo Domingo (T1 y T2)**: lunes a viernes de 6:00 AM a 10:30 PM; sábados de 6:00 AM a 9:00 PM; domingos de 8:00 AM a 9:00 PM (sujeto a mantenimiento preventivo).\n' +
        '3. **Corredores de Autobuses SIT**: operación habitual de 5:30 AM a 10:30 PM u 11:00 PM según el corredor (desde las 5:00 AM en Charles de Gaulle).\n' +
        '4. **Corredores OMSA y EBus Cultural**: rutas troncales OMSA de 5:30 AM a 10:00 PM; **EBus Cultural** en Zona Colonial de 7:00 AM a 9:00 PM (domingos desde las 8:00 AM).\n\n' +
        'Para avisos especiales o días feriados, consulta siempre las fuentes oficiales en [opret.gob.do](https://www.opret.gob.do), [fitram.gob.do](https://fitram.gob.do) y [omsa.gob.do](https://omsa.gob.do).',
      matchedRoute: null,
      isOfflineFallback: true,
    };
  }

  return {
    replyText:
      '¡Hola! Con mucho gusto te ayudo a planificar tu traslado por Santo Domingo. Puedo orientarte con **rutas, tarifas y horarios** del **Metro, Teleférico, Corredores SIT y OMSA** usando nuestra guía local verificada.\n\n' +
      'Por ejemplo, puedes preguntarme:\n' +
      '1. **Rutas multimodales**: *"¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?"*\n' +
      '2. **Autobuses SIT y OMSA**: *"¿Cómo voy de BlueMall a la Zona Colonial?"*\n' +
      '3. **Tarifas y transbordos**: *"¿Cómo funciona la tarifa integrada de RD$35 en 90 minutos?"*\n' +
      '4. **Horarios de servicio**: *"¿A qué hora abren y cierran las líneas y corredores?"*',
    matchedRoute: null,
    isOfflineFallback: true,
  };
}
