import test from 'node:test';
import assert from 'node:assert/strict';
import {
  calculateHaversineMeters,
  calculateTransferWindowStatus,
  computeOptimalRoute,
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
  const nearCentroOlimpico = findNearestStation(18.4801, -69.9115);
  assert.ok(nearCentroOlimpico);
  assert.ok(nearCentroOlimpico.station.id.includes('JUAN_PABLO_DUARTE'));
  assert.ok(calculateHaversineMeters(18.4801, -69.9115, 18.48028, -69.91167) < 50);

  const response = resolveOfflineAssistantQuery(
    '¿Cómo llego de Los Alcarrizos a la Plaza de la Bandera?',
    OFFICIAL_TRANSIT_DATASET
  );
  assert.ok(response.replyText.includes('RD$35.00'));
  assert.ok(response.replyText.includes('90 minutos'));
  assert.ok(response.matchedRoute);
  assert.equal(response.matchedRoute.destination.id, 'OMSA_LUP_PLAZA_BANDERA');
});

test('OMSA and SIT corridors integrate with Metro and Teleferico on RD$35 fare', () => {
  const ebus = computeOptimalRoute('SIT_WC_BLUEMALL', 'OMSA_EBUS_COLON');
  assert.ok(ebus, 'Route from BlueMall SIT to Zona Colonial EBus should be found');
  assert.equal(ebus.fareDOP, 35);
  assert.equal(ebus.requires90MinTimer, true);
  assert.equal(ebus.externalBusCorridorUsed, true);

  const cjb = computeOptimalRoute('L1_CENTRO_DE_LOS_HEROES', 'OMSA_CJB_PARQUE');
  assert.ok(cjb, 'Route to Ciudad Juan Bosch OMSA should be found');
  assert.ok(cjb.linesUsed.includes('OMSA_CJB'));
  assert.equal(cjb.fareDOP, 35);
  assert.equal(cjb.requires90MinTimer, true);

  const offlineCjb = resolveOfflineAssistantQuery('De Villa Mella a Ciudad Juan Bosch');
  assert.ok(offlineCjb.matchedRoute);
  assert.ok(offlineCjb.replyText.includes('1. **'));
});

