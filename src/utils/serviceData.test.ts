import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { OFFICIAL_TRANSIT_DATASET } from '../data/officialTransitData';
import {
  activeNotices,
  acceptsContactless,
  applyServiceFares,
  formatVerifiedDate,
  isDataStale,
  isNewerServiceVersion,
  parseServiceData,
  refreshServiceData,
  RemoteNotice,
  SERVICE_DATA_STORAGE_KEY,
} from '../data/serviceData';
import { computeOptimalRoute } from './transitEngine';
import { makeServiceAlert } from './serviceAlert';

const here = path.dirname(fileURLToPath(import.meta.url));
const sample = JSON.parse(fs.readFileSync(path.join(here, '__fixtures__/servicio.sample.json'), 'utf8'));
const shared = path.join(here, '../../ios/MetroSD/Resources/servicio.json');

test('Reads the servicio.json format the iOS app uses (schema 1)', () => {
  const s = parseServiceData(sample, OFFICIAL_TRANSIT_DATASET);
  assert.ok(s);
  assert.equal(s.fares.metroSingleDOP, 20);
  assert.equal(s.fares.integratedCapDOP, 35);
  assert.equal(s.fares.integratedWindowMinutes, 90);
  assert.equal(s.fares.integratedMaxEntries, 3);
  assert.ok(s.lines.some((l) => l.lineId === 'L2C'));
  assert.equal(acceptsContactless(s, 'L1_MAMA_TINGO'), true);
  assert.equal(acceptsContactless(s, 'L1_AMIN_ABEL'), false);
});

test('The shared servicio.json in the repo, when present, stays readable by the web', { skip: !fs.existsSync(shared) }, () => {
  const s = parseServiceData(JSON.parse(fs.readFileSync(shared, 'utf8')), OFFICIAL_TRANSIT_DATASET);
  assert.ok(s, 'ios/MetroSD/Resources/servicio.json must stay valid for the web reader');
});

test('Rejects files the app cannot use (unknown schema, unknown line, incoherent fares)', () => {
  assert.equal(parseServiceData({ ...sample, schema: 2 }, OFFICIAL_TRANSIT_DATASET), null);
  assert.equal(
    parseServiceData({ ...sample, lines: [{ ...sample.lines[0], lineId: 'L9' }] }, OFFICIAL_TRANSIT_DATASET),
    null
  );
  assert.equal(
    parseServiceData({ ...sample, fares: { ...sample.fares, integratedCapDOP: 10 } }, OFFICIAL_TRANSIT_DATASET),
    null
  );
  assert.equal(parseServiceData('nope', OFFICIAL_TRANSIT_DATASET), null);
});

test('Version comparison matches iOS (numeric by parts)', () => {
  assert.equal(isNewerServiceVersion('2026.12.11-2', '2026.12.11-1'), true);
  assert.equal(isNewerServiceVersion('2026.12.11-10', '2026.12.11-9'), true);
  assert.equal(isNewerServiceVersion('2026.12.11-1', '2026.12.11-1'), false);
  assert.equal(isNewerServiceVersion('2026.12.11-1', null), true);
});

test('Remote fares reach the route engine without a deploy', () => {
  const s = parseServiceData(
    { ...sample, version: '2027.01.01-1', verifiedAt: '2027-01-01', fares: { ...sample.fares, metroSingleDOP: 25, integratedCapDOP: 40 } },
    OFFICIAL_TRANSIT_DATASET
  );
  const ds = applyServiceFares(OFFICIAL_TRANSIT_DATASET, s);
  assert.equal(ds.lastVerifiedDate, '2027-01-01');
  assert.equal(computeOptimalRoute('L1_MAMA_TINGO', 'L1_CENTRO_DE_LOS_HEROES', {}, ds)?.fareDOP, 25);
  assert.equal(computeOptimalRoute('T2_LOS_ALCARRIZOS', 'L1_AMIN_ABEL', {}, ds)?.fareDOP, 40);
  const same = parseServiceData(sample, OFFICIAL_TRANSIT_DATASET);
  assert.equal(applyServiceFares(OFFICIAL_TRANSIT_DATASET, same), OFFICIAL_TRANSIT_DATASET);
});

test('Verification date: fixed format and stale after 60 days', () => {
  assert.equal(formatVerifiedDate('2026-12-11', 'es'), '11 dic 2026');
  assert.equal(formatVerifiedDate('2026-12-11', 'en'), 'Dec 11, 2026');
  assert.equal(isDataStale('2026-12-11', 60, new Date('2027-01-20T12:00:00-04:00')), false);
  assert.equal(isDataStale('2026-12-11', 60, new Date('2027-02-15T12:00:00-04:00')), true);
});

test('refreshServiceData keeps only newer valid copies and survives no network', async () => {
  const store = new Map<string, string>();
  const storage = { setItem: (k: string, v: string) => void store.set(k, v) };
  const current = parseServiceData(sample, OFFICIAL_TRANSIT_DATASET);
  const newer = { ...sample, version: '2026.12.12-1' };
  const ok = await refreshServiceData(current, OFFICIAL_TRANSIT_DATASET, {
    fetchImpl: async () => new Response(JSON.stringify(newer)),
    storage,
  });
  assert.equal(ok?.version, '2026.12.12-1');
  assert.ok(store.get(SERVICE_DATA_STORAGE_KEY)?.includes('2026.12.12-1'));

  const same = await refreshServiceData(current, OFFICIAL_TRANSIT_DATASET, {
    fetchImpl: async () => new Response(JSON.stringify(sample)),
    storage,
  });
  assert.equal(same, null);
  const missing = await refreshServiceData(current, OFFICIAL_TRANSIT_DATASET, {
    fetchImpl: async () => new Response('Not Found', { status: 404 }),
    storage,
  });
  assert.equal(missing, null);
  const offline = await refreshServiceData(current, OFFICIAL_TRANSIT_DATASET, {
    fetchImpl: async () => {
      throw new TypeError('Failed to fetch');
    },
    storage,
  });
  assert.equal(offline, null);
});

const closure: RemoteNotice = {
  id: 'cierre-l1',
  severity: 'closure',
  lineIds: ['L1'],
  titleEs: 'L1 cerrada entre Mamá Tingó y Gregorio Urbano Gilbert',
  titleEn: 'L1 closed between Mamá Tingó and Gregorio Urbano Gilbert',
  bodyEs: 'Mantenimiento programado.',
  bodyEn: 'Scheduled maintenance.',
  startsAt: '2026-12-12T06:00:00-04:00',
  endsAt: '2026-12-12T14:00:00-04:00',
};

test('Remote notices apply only to their lines and time window', () => {
  const s = parseServiceData({ ...sample, notices: [closure] }, OFFICIAL_TRANSIT_DATASET);
  const during = new Date('2026-12-12T09:00:00-04:00');
  assert.equal(activeNotices(s, ['L1'], during).length, 1);
  assert.equal(activeNotices(s, ['T1'], during).length, 0);
  assert.equal(activeNotices(s, [], during).length, 1);
  assert.equal(activeNotices(s, ['L1'], new Date('2026-12-12T15:00:00-04:00')).length, 0);
});

test('Service alert: published closure first, then closed / closing soon / cable car weather', () => {
  const s = parseServiceData({ ...sample, notices: [closure] }, OFFICIAL_TRANSIT_DATASET);
  const notice = makeServiceAlert({ now: new Date('2026-12-12T09:00:00-04:00'), lang: 'es', lines: ['L1'], service: s });
  assert.equal(notice?.kind, 'notice');
  assert.match(notice?.title ?? '', /L1 cerrada/);

  const night = makeServiceAlert({ now: new Date('2026-12-11T23:30:00-04:00'), lang: 'es' });
  assert.equal(night?.kind, 'closed');
  assert.equal(night?.title, 'Servicio cerrado ahora');

  const closing = makeServiceAlert({ now: new Date('2026-12-11T22:00:00-04:00'), lang: 'en', lines: ['L1'] });
  assert.equal(closing?.kind, 'closingSoon');
  assert.match(closing?.detail ?? '', /Metro: closes in 30m/);

  const weather = makeServiceAlert({ now: new Date('2026-12-11T10:00:00-04:00'), lang: 'es', lines: ['L2', 'T1'], includeWeather: true });
  assert.equal(weather?.kind, 'weather');
  assert.equal(makeServiceAlert({ now: new Date('2026-12-11T10:00:00-04:00'), lang: 'es', lines: ['L1'] }), null);
});
