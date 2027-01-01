/**
 * Exporta la red oficial (tools/referencia/data/officialTransitData.ts) a JSON para la app de iOS
 * y genera los casos de referencia ("golden") con el motor TypeScript de referencia
 * (tools/referencia/utils). Los tests de Swift comparan su motor contra estos resultados: así el
 * port no puede desviarse en silencio.
 *
 * Uso: npm run datos
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { OFFICIAL_TRANSIT_DATASET as red } from './referencia/data/officialTransitData';
import {
  calculateTransferWindowStatus,
  computeOptimalRoute,
  findNearestStation,
  resolveOfflineAssistantQuery,
} from './referencia/utils/transitEngine';
import {
  estimateStationCrowdLevel,
  getSantoDomingoServiceStatus,
  getStationUrbanContext,
  parseChatMarkdown,
} from './referencia/utils/commuterUtils';

const raiz = fileURLToPath(new URL('..', import.meta.url));
const recursos = `${raiz}ios/MetroSD/Resources`;
const pruebas = `${raiz}ios/MetroSDTests`;
mkdirSync(recursos, { recursive: true });
mkdirSync(pruebas, { recursive: true });

writeFileSync(`${recursos}/red.json`, JSON.stringify(red, null, 1) + '\n');

// --- Rutas: exhaustivo rail/teleférico + cobertura completa de corredores SIT y OMSA ---
const opciones = [
  { requireStepFree: false, includeBusCorridor: false },
  { requireStepFree: false, includeBusCorridor: true },
  { requireStepFree: true, includeBusCorridor: false },
];
const isBus = (lineId: string) => lineId.startsWith('SIT_') || lineId.startsWith('OMSA_');
const hubIds = new Set([
  'L1_MAMA_TINGO', 'L1_JUAN_PABLO_DUARTE', 'L1_CASANDRA_DAMIRON', 'L1_AMIN_ABEL', 'L1_CENTRO_DE_LOS_HEROES',
  'L2_MARIA_MONTEZ', 'L2_ULISES_FRANCISCO_ESPAILLAT', 'L2_PEDRO_MIR', 'L2_FRANCISCO_ALBERTO_CAAMANO',
  'L2_EDUARDO_BRITO', 'L2_TRINA_DE_MOYA', 'L2_CONCEPCION_BONA',
  'T1_GUALEY', 'T1_SABANA_PERDIDA', 'T1_CHARLES_DE_GAULLE', 'T2_LOS_ALCARRIZOS',
  'SIT_NC_LOS_RIOS', 'SIT_NC_27_FEBRERO', 'SIT_NC_DOWNTOWN', 'SIT_NC_MIRADOR_SUR',
  'SIT_WC_KENNEDY', 'SIT_WC_BLUEMALL', 'SIT_WC_FERIA',
  'SIT_CG_VILLA_MELLA', 'SIT_CG_CARRETERA_MELLA', 'SIT_CG_LAS_AMERICAS',
  'SIT_IN_PARQUE', 'SIT_IN_FERIA', 'SIT_IN_KM12',
  'OMSA_27_LAS_CAOBAS', 'OMSA_27_PLAZA_BANDERA', 'OMSA_27_MAXIMO_GOMEZ', 'OMSA_27_TRES_OJOS',
  'OMSA_JFK_KM9', 'OMSA_JFK_DUARTE', 'OMSA_JFK_LOS_MINA',
  'OMSA_LUP_KM9', 'OMSA_LUP_PLAZA_BANDERA', 'OMSA_LUP_KM12',
  'OMSA_LIN_BOTANICO', 'OMSA_LIN_AGORA', 'OMSA_LIN_FERIA',
  'OMSA_CJB_PARQUE', 'OMSA_CJB_CONCEPCION',
  'OMSA_NB_BARQUITA', 'OMSA_NB_VILLA_MELLA',
  'OMSA_DS_PASEO_RIO', 'OMSA_DS_GUALEY',
  'OMSA_EBUS_CULTURA', 'OMSA_EBUS_COLON', 'OMSA_EBUS_ALCAZAR',
]);
const idx = new Map(red.stations.map((s, i) => [s.id, i]));
const rutas: unknown[] = [];
for (const o of red.stations) {
  for (const d of red.stations) {
    const oBus = isBus(o.lineId);
    const dBus = isBus(d.lineId);
    if (oBus || dBus) {
      const sameBusLine = o.lineId === d.lineId;
      const bothHubs = hubIds.has(o.id) && hubIds.has(d.id);
      const sampled = ((idx.get(o.id)! * 11 + idx.get(d.id)!) % 23 === 0);
      if (!sameBusLine && !bothHubs && !sampled) continue;
    }
    for (const [i, op] of opciones.entries()) {
      // Con step-free basta una muestra (las estaciones sin acceso a nivel son pocas)
      if (i === 2 && (o.order + d.order) % 3 !== 0) continue;
      if ((oBus || dBus) && i === 1 && !bothHubsOrSample(o.id, d.id, idx)) continue;
      const r = computeOptimalRoute(o.id, d.id, op);
      rutas.push({
        o: idx.get(o.id), d: idx.get(d.id), op: i,
        r: r && {
          paradas: r.orderedStations.map((s) => idx.get(s.id)),
          tramos: r.segments.map((s) => [s.lineId, s.isTransfer, s.transferType ?? null, s.corridorName ?? null, s.minutes]),
          lineas: r.linesUsed,
          internos: r.internalTransfersCount,
          integrados: r.integratedTurnstileTransfersCount,
          corredor: r.externalBusCorridorUsed,
          corredores: r.corridorNames,
          minutos: r.totalMinutes,
          tarifa: r.fareDOP,
          regla: r.fareRuleAppliedId,
          temporizador: r.requires90MinTimer,
          aNivel: r.isFullyStepFree,
          enPruebas: r.hasPhasedOrTestingStations,
        },
      });
    }
  }
}

function bothHubsOrSample(oId: string, dId: string, map: Map<string, number>): boolean {
  return ((map.get(oId)! + map.get(dId)!) % 5) === 0;
}

// --- Estación más cercana ---
const puntos = [
  [18.4861, -69.9312], [18.5541, -69.9044], [18.5125, -70.0258], [18.47, -69.88],
  [18.6, -69.95], [18.45, -70.1], [18.5, -69.85], [18.4730, -69.8840], [18.4945, -69.7540],
];
const cercanas = puntos.flatMap(([lat, lng]) =>
  [false, true].map((soloANivel) => {
    const r = findNearestStation(lat, lng, red, soloANivel);
    return { lat, lng, soloANivel, id: r?.station.id ?? null, metros: r?.distanceMeters ?? null, minutos: r?.walkingMinutes ?? null };
  })
);

// --- Ventana de 90 minutos ---
const inicio = 1_800_000_000_000;
const ventana = [null, 0, 1, 59, 60, 4499, 4500, 4501, 4800, 5100, 5101, 5399, 5400, 5401, 9000].map((seg) => {
  const s = calculateTransferWindowStatus(seg === null ? null : inicio, inicio + (seg ?? 0) * 1000, 90);
  return { seg, ...s };
});

// --- Asistente sin conexión ---
const consultas = [
  '¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?',
  "De Plaza de la Bandera a Los Alcarrizos",
  "Necesito ir de Mamá Tingó a Gregorio Urbano Gilbert",
  '¿Cuánto cuesta ir de Mamá Tingó a la UASD?',
  'De Villa Mella a la Feria por corredor',
  'Gualey a Megacentro',
  '¿Cómo funciona la tarifa de RD$35 y los 90 minutos?',
  '¿Cuál es el horario del metro?',
  'hola',
  'Juan Pablo Duarte a Concepción Bona',
  '¿Cómo voy de BlueMall a la Zona Colonial?',
  '¿Cómo llego de Parque Independencia a Ciudad Juan Bosch en OMSA?',
];
const asistente = consultas.map((q) => {
  const r = resolveOfflineAssistantQuery(q);
  return { q, texto: r.replyText, ruta: r.matchedRoute ? r.matchedRoute.orderedStations.map((s) => s.id) : null };
});

// --- Horario, afluencia y contexto urbano (fechas fijas en UTC) ---
const fechas = [
  '2026-12-07T10:30:00Z', // lunes 6:30 AST
  '2026-12-07T12:15:00Z', // lunes 8:15 (pico)
  '2026-12-07T17:00:00Z', // lunes 13:00
  '2026-12-07T22:10:00Z', // lunes 18:10 (pico)
  '2026-12-08T02:20:00Z', // lunes 22:20
  '2026-12-08T03:00:00Z', // lunes 23:00
  '2026-12-12T15:00:00Z', // sábado 11:00
  '2026-12-13T11:30:00Z', // domingo 7:30
  '2026-12-13T01:45:00Z', // sábado 21:45
  '2026-12-09T09:59:00Z', // miércoles 5:59
];
const horario = fechas.flatMap((f) =>
  (['es', 'en'] as const).map((lang) => ({ f, lang, ...getSantoDomingoServiceStatus(new Date(f), lang) }))
);
const afluencia = fechas.flatMap((f) =>
  red.stations.map((s) => {
    const c = estimateStationCrowdLevel(s, new Date(f));
    return { f, id: s.id, nivel: c.level, espera: c.waitMinutesEst };
  })
);
const contexto = red.stations.map((s) => ({ id: s.id, ...getStationUrbanContext(s) }));

// --- Markdown del chat ---
const textos = [
  'Hola **mundo** y [OPRET](https://www.opret.gob.do).\n- uno\n* dos https://fitram.gob.do, fin',
  'Repetido [a](https://x.do/p) y https://x.do/p otra vez **negrita sin cerrar',
  '',
  '\r\n\r\nSolo texto\r\nSegunda línea **b** https://bad url',
];
const markdown = textos.map((t) => ({ t, p: parseChatMarkdown(t) }));

// --- Las tres explicaciones de tarifa (Metro sencillo, Autobús sencillo e Integrada, ES y EN) ---
const explicaciones = [
  computeOptimalRoute("L1_MAMA_TINGO", "L1_CENTRO_DE_LOS_HEROES"),
  computeOptimalRoute("OMSA_LIN_BOTANICO", "OMSA_LIN_FERIA"),
  computeOptimalRoute("L1_MAMA_TINGO", "L1_CENTRO_DE_LOS_HEROES", { includeBusCorridor: true }),
].map((r) => ({ regla: r!.fareRuleAppliedId, es: r!.fareExplanationEs, en: r!.fareExplanationEn }));

writeFileSync(
  `${pruebas}/golden.json`,
  JSON.stringify({ rutas, explicaciones, cercanas, ventana, asistente, horario, afluencia, contexto, markdown }) + '\n'
);
console.log(`red.json: ${red.stations.length} estaciones, ${red.lines.length} líneas`);
console.log(`golden.json: ${rutas.length} rutas, ${afluencia.length} afluencias`);
