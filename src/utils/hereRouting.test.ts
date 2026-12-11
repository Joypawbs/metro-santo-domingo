import test from 'node:test';
import assert from 'node:assert/strict';
import { answerFromHere, destinationInQuery, mentionsHere } from './hereRouting';
import { findNearestStation } from './transitEngine';

test('Detects "desde donde estoy" phrasing with or without accents, in Spanish and English', () => {
  assert.equal(mentionsHere('Desde donde estoy, ¿cómo llego a la UASD?'), true);
  assert.equal(mentionsHere('desde aquí a Megacentro'), true);
  assert.equal(mentionsHere('How do I get to UASD from here?'), true);
  assert.equal(mentionsHere('¿Cómo voy de Los Alcarrizos a la UASD?'), false);
});

test('Destination uses aliases and prefers the longest station name', () => {
  assert.equal(destinationInQuery('desde aquí a la UASD')?.id, 'L1_AMIN_ABEL');
  assert.equal(destinationInQuery('desde aqui a Megacentro')?.id, 'L2_TRINA_DE_MOYA');
  const jpd = destinationInQuery('desde aquí a Juan Pablo Duarte');
  assert.ok(jpd?.officialName.includes('Juan Pablo Duarte'));
});

test('Routes from the nearest station and states the walk, the lines and the fare', () => {
  const nearest = findNearestStation(18.4801, -69.9115);
  assert.ok(nearest);
  const answer = answerFromHere({
    query: 'Desde donde estoy, ¿cómo llego a la UASD?',
    nearest,
    lang: 'es',
  });
  assert.ok(answer?.matchedRoute);
  assert.equal(answer.matchedRoute.origin.id, nearest.station.id);
  assert.equal(answer.matchedRoute.destination.id, 'L1_AMIN_ABEL');
  assert.match(answer.replyText, /La estación más cercana es \*\*Juan Pablo Duarte/);
  assert.match(answer.replyText, /RD\$20\.00/);
});

test('Without location it asks for permission instead of inventing coordinates', () => {
  const answer = answerFromHere({ query: 'desde aquí a la UASD', nearest: null, lang: 'es' });
  assert.ok(answer);
  assert.equal(answer.matchedRoute, null);
  assert.match(answer.replyText, /necesito tu ubicación/);
  assert.equal(answerFromHere({ query: 'tarifa del metro', nearest: null, lang: 'es' }), null);
});

test('Step-free option is respected when routing from here', () => {
  const nearest = findNearestStation(18.4801, -69.9115, undefined, true);
  assert.ok(nearest);
  const answer = answerFromHere({
    query: 'desde aquí a la UASD',
    nearest,
    lang: 'en',
    requireStepFree: true,
  });
  assert.ok(answer);
  if (answer.matchedRoute) {
    assert.equal(answer.matchedRoute.isFullyStepFree, true);
  } else {
    assert.match(answer.replyText, /step-free route/);
  }
});
