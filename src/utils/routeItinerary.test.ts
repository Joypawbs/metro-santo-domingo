import test from 'node:test';
import assert from 'node:assert/strict';
import { computeOptimalRoute } from './transitEngine';
import {
  buildRouteLegs,
  buildRouteMapStrokes,
  describeLeg,
  pinRoleFor,
} from './routeItinerary';

test('Los Alcarrizos → UASD: the OMSA express bus and the L2→L1 change are their own legs', () => {
  const route = computeOptimalRoute('T2_LOS_ALCARRIZOS', 'L1_AMIN_ABEL');
  assert.ok(route);
  const legs = buildRouteLegs(route);
  assert.deepEqual(
    legs.map((l) => l.kind),
    ['bus', 'ride', 'transfer', 'ride']
  );
  assert.equal(legs[0].to.id, 'L2_MARIA_MONTEZ');
  assert.match(legs[0].corridorName ?? '', /OMSA/);
  assert.equal(legs[1].lineId, 'L2');
  assert.equal(legs[1].to.id, 'L2_JUAN_PABLO_DUARTE');
  assert.equal(legs[3].lineId, 'L1');
  assert.equal(legs[3].to.id, 'L1_AMIN_ABEL');
  assert.equal(
    legs.reduce((n, l) => n + l.stops, 0),
    route.segments.filter((s) => !s.isTransfer).length
  );
  assert.match(describeLeg(legs[0], 'es', true), /hasta María Montez/);
});

test('A metro-only trip on one line is a single ride leg with every stop counted', () => {
  const route = computeOptimalRoute('L1_MAMA_TINGO', 'L1_CENTRO_DE_LOS_HEROES');
  assert.ok(route);
  const legs = buildRouteLegs(route);
  assert.equal(legs.length, 1);
  assert.equal(legs[0].kind, 'ride');
  assert.equal(legs[0].stops, route.orderedStations.length - 1);
  assert.match(describeLeg(legs[0], 'en', true), /^L1 to Centro de los Héroes · 15 stops$/);
});

test('Map strokes never draw the bus or the walking change as a rail line', () => {
  const route = computeOptimalRoute('T2_LOS_ALCARRIZOS', 'L1_AMIN_ABEL');
  assert.ok(route);
  const strokes = buildRouteMapStrokes(route);
  assert.deepEqual(
    strokes.map((s) => s.kind),
    ['bus', 'ride', 'transfer', 'ride']
  );
  assert.equal(strokes[0].points.length, 2);
  const ridePoints = strokes.filter((s) => s.kind === 'ride').reduce((n, s) => n + s.points.length, 0);
  assert.equal(ridePoints, route.segments.filter((s) => !s.isTransfer).length + 2);
});

test('Pins mark origin, destination and both ends of each change', () => {
  const route = computeOptimalRoute('L1_MAMA_TINGO', 'L2_CONCEPCION_BONA');
  assert.ok(route);
  assert.equal(pinRoleFor(route, 'L1_MAMA_TINGO'), 'origin');
  assert.equal(pinRoleFor(route, 'L2_CONCEPCION_BONA'), 'destination');
  assert.equal(pinRoleFor(route, 'L1_JUAN_PABLO_DUARTE'), 'transfer');
  assert.equal(pinRoleFor(route, 'L2_JUAN_PABLO_DUARTE'), 'transfer');
  assert.equal(pinRoleFor(route, 'L1_AMIN_ABEL'), null);
});
