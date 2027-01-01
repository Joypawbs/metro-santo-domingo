import { readFileSync } from 'node:fs';
import { deepStrictEqual, ok } from 'node:assert/strict';

const read = (path) => JSON.parse(readFileSync(new URL(path, import.meta.url),'utf8'));
const { rutas } = read('../ios/MetroSDTests/golden.json');
const { stations } = read('../ios/MetroSD/Resources/red.json');
const rows = new Map();
for (let options = 0; options < 4; options++) {
  for (const i of stations.keys()) {
    const file = 'r' + options + '_' + i;
    const row = read('app/build/generated/routes/' + file + '.json');
    deepStrictEqual(row.length, stations.length);
    row.forEach((r,j) => {
      if (!r) return;
      ok(r[0] >= 0 && r[1] >= 0);
      deepStrictEqual(r[3][0],i);
      deepStrictEqual(r[3].at(-1),j);
      if (options & 2) ok(r[3].every(k => stations[k].accessibility.stepFreeVerified));
    });
    rows.set(file,row);
  }
}
for (const {o,d,op,r} of rutas) {
  const actual = rows.get('r' + op + '_' + o)[d];
  deepStrictEqual(actual, r && [r.tarifa,r.minutos,r.temporizador,r.paradas,r.lineas,r.integrados]);
}
console.log('Rutas verificadas', rutas.length, 'de', stations.length ** 2 * 4, 'combinaciones');
