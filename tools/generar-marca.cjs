// Genera, a partir de los logos vectorizados (ios/marca/*.svg), los recursos de la app:
// - Assets.xcassets/MetroM y TelefericoT: vectores en modo plantilla (se tiñen y van dentro del vidrio)
// - AppIcon.icon: ícono por capas de Icon Composer (iOS 26), la M en vidrio sobre azul Metro
// Uso: node tools/generar-marca.cjs
const fs = require('fs');
const path = require('path');

const ios = path.join(__dirname, '..', 'ios');
const app = path.join(ios, 'MetroSD');

function pathsOf(svgFile) {
  const svg = fs.readFileSync(path.join(ios, 'marca', svgFile), 'utf8');
  const [, w, h] = svg.match(/viewBox="0 0 ([\d.]+) ([\d.]+)"/);
  const d = [...svg.matchAll(/<path d="([^"]+)"/g)].map((m) => m[1]);
  return { w: Number(w), h: Number(h), d };
}

function svg({ w, h, d }, { size, vb, fill }) {
  const paths = d.map((p) => `<path d="${p}" fill="${fill}" fill-rule="evenodd"/>`).join('');
  const s = size ? ` width="${size}" height="${size}"` : ` width="${w}" height="${h}"`;
  return `<svg xmlns="http://www.w3.org/2000/svg"${s} viewBox="${vb ?? `0 0 ${w} ${h}`}">${paths}</svg>\n`;
}

function imageset(name, file, content) {
  const dir = path.join(app, 'Assets.xcassets', `${name}.imageset`);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, file), content);
  fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({
    images: [{ filename: file, idiom: 'universal' }],
    info: { author: 'xcode', version: 1 },
    properties: { 'preserves-vector-representation': true, 'template-rendering-intent': 'template' },
  }, null, 2) + '\n');
}

const m = pathsOf('metro-m.svg');
const t = pathsOf('teleferico-t.svg');

fs.mkdirSync(path.join(app, 'Assets.xcassets'), { recursive: true });
fs.writeFileSync(path.join(app, 'Assets.xcassets', 'Contents.json'), JSON.stringify({ info: { author: 'xcode', version: 1 } }, null, 2) + '\n');
imageset('MetroM', 'metro-m.svg', svg(m, { fill: '#000000' }));
imageset('TelefericoT', 'teleferico-t.svg', svg(t, { fill: '#000000' }));

// Color de acento: azul de la M original (#0B166F); en modo oscuro uno más claro para que se lea
const accent = path.join(app, 'Assets.xcassets', 'AccentColor.colorset');
fs.mkdirSync(accent, { recursive: true });
const rgb = (r, g, b) => ({ 'color-space': 'srgb', components: { red: r, green: g, blue: b, alpha: '1.000' } });
fs.writeFileSync(path.join(accent, 'Contents.json'), JSON.stringify({
  colors: [
    { idiom: 'universal', color: rgb('0x0B', '0x16', '0x6F') },
    { idiom: 'universal', appearances: [{ appearance: 'luminosity', value: 'dark' }], color: rgb('0x7C', '0x8C', '0xFF') },
  ],
  info: { author: 'xcode', version: 1 },
}, null, 2) + '\n');

// Ícono: la M ocupa ~62 % del alto, centrada en el lienzo de 1024
const side = m.h / 0.62;
const vb = `${((m.w - side) / 2).toFixed(1)} ${((m.h - side) / 2).toFixed(1)} ${side.toFixed(1)} ${side.toFixed(1)}`;
const icon = path.join(app, 'AppIcon.icon');
fs.mkdirSync(path.join(icon, 'Assets'), { recursive: true });
fs.writeFileSync(path.join(icon, 'Assets', 'metro_m.svg'), svg(m, { size: 1024, vb, fill: '#FFFFFF' }));
fs.writeFileSync(path.join(icon, 'icon.json'), JSON.stringify({
  'fill-specializations': [
    { value: { 'automatic-gradient': 'srgb:0.04314,0.08627,0.43529,1.00000' } },
    { appearance: 'dark', value: { solid: 'srgb:0.03922,0.04706,0.12549,1.00000' } },
  ],
  groups: [{
    name: 'M',
    layers: [{ 'image-name': 'metro_m.svg', name: 'M', glass: true }],
    specular: true,
    shadow: { kind: 'neutral', opacity: 0.55 },
    translucency: { enabled: true, value: 0.15 },
  }],
  'supported-platforms': { squares: 'shared' },
}, null, 2) + '\n');

console.log('Marca generada:', vb);
