import test from 'node:test';
import assert from 'node:assert/strict';
import {
  calculateHaversineMeters,
  calculateTransferWindowStatus,
  computeOptimalRoute,
  evaluateRouteFare,
  findNearestStation,
  resolveOfflineAssistantQuery,
} from './transitEngine';
import { OFFICIAL_TRANSIT_DATASET } from '../data/officialTransitData';

test('Metro-only internal route (Mamá Tingó -> Centro de los Héroes) applies RD$20 fare', () => {
  const route = computeOptimalRoute('L1_MAMA_TINGO', 'L1_CENTRO_DE_LOS_HEROES');
  assert.ok(route, 'Route should be found');
  assert.equal(route.fareDOP, 20);
  assert.equal(route.requires90MinTimer, false);
  assert.equal(route.orderedStations.length, 16);
});

test('Internal transfer L1 <-> L2 via Juan Pablo Duarte remains RD$20 without integrated turnstile exit', () => {
  const route = computeOptimalRoute('L1_MAMA_TINGO', 'L2_CONCEPCION_BONA');
  assert.ok(route, 'Route should be found across L1 and L2');
  assert.equal(route.fareDOP, 20);
  assert.equal(route.internalTransfersCount, 1);
  assert.equal(route.requires90MinTimer, false);
});

test('Las notas de transbordo interno no anuncian una tarifa integrada', () => {
  const network = OFFICIAL_TRANSIT_DATASET;
  const integrated = 'RD$' + network.fareRules.integratedSit.amountDOP;
  const conflicts = network.stations.flatMap(st => st.connections
    .filter(c => c.transferType === 'INTERNAL_FREE' &&
      [c.notesEs, c.notesEn].some(note => note.includes(integrated)))
    .map(c => st.id + ' → ' + c.targetStationId));
  assert.deepEqual(conflicts, []);
});

test('Multimodal route from Teleférico L2 Los Alcarrizos or with SIT Bus Corridor applies RD$35 and 90-min window', () => {
  const route = computeOptimalRoute('T2_LOS_ALCARRIZOS', 'L1_AMIN_ABEL');
  assert.ok(route, 'Multimodal route from Los Alcarrizos to UASD should be found');
  assert.equal(route.fareDOP, 35);
  assert.equal(route.requires90MinTimer, true);
});

test('90-minute transfer window timer calculates remaining time and urgency levels accurately', () => {
  const startMs = 1_000_000;
  // 10 minutes elapsed -> 80 minutes left
  const active80 = calculateTransferWindowStatus(startMs, startMs + 10 * 60 * 1000, 90);
  assert.equal(active80.isActive, true);
  assert.equal(active80.remainingFormatted, '80:00');
  assert.equal(active80.urgencyLevel, 'NORMAL');

  // 86 minutes elapsed -> 4 minutes left (CRITICAL_5M)
  const critical4 = calculateTransferWindowStatus(startMs, startMs + 86 * 60 * 1000, 90);
  assert.equal(critical4.isActive, true);
  assert.equal(critical4.remainingFormatted, '04:00');
  assert.equal(critical4.urgencyLevel, 'CRITICAL_5M');

  // 91 minutes elapsed -> EXPIRED
  const expired = calculateTransferWindowStatus(startMs, startMs + 91 * 60 * 1000, 90);
  assert.equal(expired.isActive, false);
  assert.equal(expired.remainingSeconds, 0);
  assert.equal(expired.urgencyLevel, 'EXPIRED');
});

test('Nearest station lookup and offline Dominican Spanish assistant query resolution work deterministically', () => {
  // Junto a la estación Juan Pablo Duarte (nodo de OpenStreetMap 12643028291)
  const nearCentroOlimpico = findNearestStation(18.4815, -69.9142);
  assert.ok(nearCentroOlimpico);
  assert.ok(nearCentroOlimpico.station.id.includes('JUAN_PABLO_DUARTE'));
  assert.ok(calculateHaversineMeters(18.4815, -69.9142, 18.481625, -69.914385) < 50);

  const response = resolveOfflineAssistantQuery(
    '¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?',
    OFFICIAL_TRANSIT_DATASET
  );
  assert.ok(response.replyText.includes('RD$35.00'));
  assert.ok(response.replyText.includes('90 minutos'));
  assert.ok(response.matchedRoute);
  assert.equal(response.matchedRoute.destination.id, 'OMSA_LUP_PLAZA_BANDERA');
});

test('Bus fare rules charge RD$15 for standard OMSA only and RD$35 for SIT, EBus, 27 de Febrero, or OMSA + Metro', () => {
  const busRule = OFFICIAL_TRANSIT_DATASET.fareRules.busSingle;
  const sitRule = OFFICIAL_TRANSIT_DATASET.fareRules.integratedSit;

  assert.deepEqual(busRule.appliesToModes, ['OMSA']);

  // Solo OMSA estándar -> RD$15 (busSingle)
  const lincolnOnly = computeOptimalRoute('OMSA_LIN_BOTANICO', 'OMSA_LIN_FERIA');
  assert.ok(lincolnOnly, 'Standard OMSA Lincoln route should be found');
  assert.deepEqual(lincolnOnly.linesUsed, ['OMSA_LIN']);
  assert.equal(lincolnOnly.fareDOP, busRule.amountDOP);
  assert.equal(lincolnOnly.fareRuleAppliedId, busRule.id);
  assert.equal(lincolnOnly.requires90MinTimer, false);

  const jfkOnly = computeOptimalRoute('OMSA_JFK_KM9', 'OMSA_JFK_LOS_MINA');
  assert.ok(jfkOnly, 'Standard OMSA Kennedy route should be found');
  assert.deepEqual(jfkOnly.linesUsed, ['OMSA_JFK']);
  assert.equal(jfkOnly.fareDOP, busRule.amountDOP);
  assert.equal(jfkOnly.fareRuleAppliedId, busRule.id);
  assert.equal(jfkOnly.requires90MinTimer, false);

  // Solo corredor SIT -> RD$35 (integratedSit)
  const churchillOnly = computeOptimalRoute('SIT_WC_ARROYO_HONDO', 'SIT_WC_FERIA');
  assert.ok(churchillOnly, 'SIT Winston Churchill route should be found');
  assert.deepEqual(churchillOnly.linesUsed, ['SIT_WC']);
  assert.equal(churchillOnly.fareDOP, 35);
  assert.equal(churchillOnly.fareDOP, sitRule.amountDOP);
  assert.equal(churchillOnly.fareRuleAppliedId, sitRule.id);
  assert.equal(churchillOnly.requires90MinTimer, true);

  const independenciaOnly = computeOptimalRoute('SIT_IN_PARQUE', 'SIT_IN_KM12');
  assert.ok(independenciaOnly, 'SIT Independencia route should be found');
  assert.deepEqual(independenciaOnly.linesUsed, ['SIT_IN']);
  assert.equal(independenciaOnly.fareDOP, 35);
  assert.equal(independenciaOnly.fareRuleAppliedId, sitRule.id);
  assert.equal(independenciaOnly.requires90MinTimer, true);

  // Solo OMSA EBus Cultural -> RD$35 (integratedSit)
  const ebusOnly = computeOptimalRoute('OMSA_EBUS_CULTURA', 'OMSA_EBUS_ALCAZAR');
  assert.ok(ebusOnly, 'Standalone EBus Cultural route should be found');
  assert.deepEqual(ebusOnly.linesUsed, ['OMSA_EBUS']);
  assert.equal(ebusOnly.fareDOP, 35);
  assert.equal(ebusOnly.fareDOP, sitRule.amountDOP);
  assert.equal(ebusOnly.fareRuleAppliedId, sitRule.id);
  assert.equal(ebusOnly.requires90MinTimer, true);

  // Solo OMSA 27 de Febrero -> RD$35 (integratedSit)
  const omsa27Only = computeOptimalRoute('OMSA_27_LAS_CAOBAS', 'OMSA_27_MAXIMO_GOMEZ');
  assert.ok(omsa27Only, 'OMSA 27 de Febrero route should be found');
  assert.deepEqual(omsa27Only.linesUsed, ['OMSA_27']);
  assert.equal(omsa27Only.fareDOP, 35);
  assert.equal(omsa27Only.fareRuleAppliedId, sitRule.id);
  assert.equal(omsa27Only.requires90MinTimer, true);

  // Combinación SIT + EBus
  const busCorridorsCombo = computeOptimalRoute('SIT_WC_BLUEMALL', 'OMSA_EBUS_COLON');
  assert.ok(busCorridorsCombo, 'Route from BlueMall SIT to Zona Colonial EBus should be found');
  assert.equal(busCorridorsCombo.fareDOP, sitRule.amountDOP);
  assert.equal(busCorridorsCombo.fareRuleAppliedId, sitRule.id);
  assert.equal(busCorridorsCombo.requires90MinTimer, true);
  assert.equal(busCorridorsCombo.externalBusCorridorUsed, true);

  // OMSA estándar + Metro -> RD$35 (integratedSit)
  const omsaPlusMetro = computeOptimalRoute('OMSA_JFK_LOS_MINA', 'L1_AMIN_ABEL');
  assert.ok(omsaPlusMetro, 'OMSA + Metro multimodal route should be found');
  assert.ok(omsaPlusMetro.linesUsed.includes('OMSA_JFK'));
  assert.ok(omsaPlusMetro.linesUsed.includes('L1'));
  assert.equal(omsaPlusMetro.fareDOP, 35);
  assert.equal(omsaPlusMetro.fareDOP, sitRule.amountDOP);
  assert.equal(omsaPlusMetro.fareRuleAppliedId, sitRule.id);
  assert.equal(omsaPlusMetro.requires90MinTimer, true);

  const cjb = computeOptimalRoute('L1_CENTRO_DE_LOS_HEROES', 'OMSA_CJB_PARQUE');
  assert.ok(cjb, 'Route to Ciudad Juan Bosch OMSA should be found');
  assert.ok(cjb.linesUsed.includes('OMSA_CJB'));
  assert.equal(cjb.fareDOP, 35);
  assert.equal(cjb.fareRuleAppliedId, sitRule.id);
  assert.equal(cjb.requires90MinTimer, true);

  // Direct evaluateRouteFare checks against dataset rules
  assert.equal(evaluateRouteFare(['OMSA_LIN'], 0, true).fareRuleAppliedId, busRule.id);
  assert.equal(evaluateRouteFare(['SIT_WC'], 0, true).fareRuleAppliedId, sitRule.id);
  assert.equal(evaluateRouteFare(['OMSA_EBUS'], 0, true).fareRuleAppliedId, sitRule.id);
  assert.equal(evaluateRouteFare(['OMSA_LIN', 'L1'], 1, true).fareRuleAppliedId, sitRule.id);
  assert.equal(evaluateRouteFare(['T2', 'L1'], 1, false).fareRuleAppliedId, sitRule.id);

  const offlineCjb = resolveOfflineAssistantQuery('De Villa Mella a Ciudad Juan Bosch');
  assert.ok(offlineCjb.matchedRoute);
  assert.ok(offlineCjb.replyText.includes('1. **'));
});

test('All 12 SIT and OMSA corridors either have an officialSource when VERIFIED or are marked TODO_VERIFICAR', () => {
  const busLines = OFFICIAL_TRANSIT_DATASET.lines.filter(
    (l) => l.mode === 'CORREDOR_SIT' || l.mode === 'OMSA'
  );
  assert.equal(busLines.length, 12);
  for (const line of busLines) {
    if (line.verificationStatus === 'VERIFIED') {
      assert.ok(
        line.officialSource && line.officialSource.trim().length > 0,
        `${line.id} is VERIFIED and must define officialSource`
      );
    } else {
      assert.equal(line.verificationStatus, 'TODO_VERIFICAR', `${line.id} must have source or be TODO_VERIFICAR`);
    }
  }
});


test('Sentido, palabra SIT y viaje sin desplazamiento', () => {
  const back = resolveOfflineAssistantQuery('De Plaza de la Bandera a Los Alcarrizos').matchedRoute;
  assert.equal(back?.origin.id, 'OMSA_LUP_PLAZA_BANDERA');
  assert.equal(back?.destination.id, 'T2_LOS_ALCARRIZOS');
  const q = 'Necesito ir de Mamá Tingó a Gregorio Urbano Gilbert';
  assert.equal(resolveOfflineAssistantQuery(q).matchedRoute?.fareDOP, 20);
  assert.equal(resolveOfflineAssistantQuery(q + ' en SIT.').matchedRoute?.fareDOP, 35);
  const id = 'OMSA_LIN_FERIA';
  assert.equal(computeOptimalRoute(id, id, {includeBusCorridor: true})?.fareDOP, 0);
});

test('Un cuarto acceso posible deja el importe total sin confirmar', () => {
  const r = computeOptimalRoute('L1_MAMA_TINGO', 'T2_LOS_ALCARRIZOS', {includeBusCorridor: true});
  assert.equal(r?.integratedTurnstileTransfersCount, 3);
  assert.equal(r?.fareRuleAppliedId, 'SIT_PARTIAL');
});
