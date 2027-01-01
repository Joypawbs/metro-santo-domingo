import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { deepStrictEqual } from 'node:assert';
import { OFFICIAL_TRANSIT_DATASET as red } from '../tools/referencia/data/officialTransitData';
import { computeOptimalRoute } from '../tools/referencia/utils/transitEngine';

const output = process.argv[2];
deepStrictEqual(JSON.parse(readFileSync('ios/MetroSD/Resources/red.json', 'utf8')), JSON.parse(JSON.stringify(red)), 'Regenera la red con npm run datos');
mkdirSync(output, { recursive: true });
// Solo se abre el archivo correspondiente al origen y a las opciones activas.
// Cada fila sigue el orden de estaciones de red.json. El APK comprime los archivos.
const ids = new Map(red.stations.map((station, i) => [station.id, i]));
for (let flags = 0; flags < 4; flags++) {
  const options = { includeBusCorridor: !!(flags & 1), requireStepFree: !!(flags & 2) };
  for (const [index, from] of red.stations.entries()) {
    const routes = red.stations.map(to => {
      const r = computeOptimalRoute(from.id, to.id, options);
      return r && [r.fareDOP, r.totalMinutes, r.requires90MinTimer,
        r.orderedStations.map(s => ids.get(s.id)), r.linesUsed, r.integratedTurnstileTransfersCount];
    });
    writeFileSync(join(output, 'r' + flags + '_' + index + '.json'), JSON.stringify(routes));
  }
}
