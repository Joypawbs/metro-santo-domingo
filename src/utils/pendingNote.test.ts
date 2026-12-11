import test from 'node:test';
import assert from 'node:assert/strict';
import { humanizePending, pendingNoteLine, splitPendingNote } from './pendingNote';

test('Same splitting rules as PendingNote in iOS', () => {
  assert.deepEqual(splitPendingNote('Válida 90 minutos. (TODO_VERIFICAR: costo del cartón unitario).'), {
    text: 'Válida 90 minutos.',
    pending: 'costo del cartón unitario',
  });
  assert.deepEqual(splitPendingNote('Sun 8:00 AM – 9:00 PM (TODO_VERIFICAR scheduled maintenance)'), {
    text: 'Sun 8:00 AM – 9:00 PM',
    pending: 'scheduled maintenance',
  });
  assert.deepEqual(splitPendingNote('Cambios (Santo Domingo Oeste / Haina — TODO_VERIFICAR)'), {
    text: 'Cambios (Santo Domingo Oeste / Haina)',
    pending: '',
  });
  assert.deepEqual(splitPendingNote('TODO_VERIFICAR: En fase de planificación por FITRAM.'), {
    text: '',
    pending: 'En fase de planificación por FITRAM.',
  });
  assert.deepEqual(splitPendingNote('Lun–Vie 6:00 AM – 10:30 PM'), {
    text: 'Lun–Vie 6:00 AM – 10:30 PM',
    pending: null,
  });
});

test('Display line and long-text humanizer never show the raw marker', () => {
  assert.equal(
    pendingNoteLine('Estación elevada. (TODO_VERIFICAR estado del ascensor).', 'es'),
    'Estación elevada. · Por verificar: estado del ascensor'
  );
  assert.equal(
    humanizePending('Feriados marcados como `TODO_VERIFICAR`.', 'es'),
    'Feriados marcados como por verificar.'
  );
});
