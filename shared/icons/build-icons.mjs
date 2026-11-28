// Converts the lucide icons the habit picker uses (src/lib/habitOptions.js) into one
// JSON file of SVG path data, which the Windows and Linux apps embed and draw natively
// (WinUI Path geometry, GTK GskPath), so every MINK app shows the same icons.
// Helpers copied from scripts/lucide-to-android.mjs.
//
//   node shared/icons/build-icons.mjs     (needs `npm install` at the repository root)
//
// Writes shared/icons/habit-icons.json. 24×24 viewport, stroke width 2, round caps/joins.

import { existsSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const iconDir = join(root, 'node_modules/lucide-react/dist/esm/icons');
const out = join(root, 'shared/icons/habit-icons.json');

// MINK habit icon id (stored data) → lucide name, as in src/lib/habitOptions.js.
// The interface icons after the habit ones are used by the desktop apps' own UI.
const ICONS = {
  sunrise: 'sunrise', dumbbell: 'dumbbell', book: 'book-open', list: 'list-checks', laptop: 'laptop',
  notebook: 'notebook-pen', moon: 'moon', water: 'droplets', walk: 'footprints', apple: 'apple',
  leaf: 'leaf', brain: 'brain', music: 'music', heart: 'heart', coffee: 'coffee', bike: 'bike',
  'ui-flame': 'flame', 'ui-check': 'check', 'ui-inbox': 'inbox', 'ui-list': 'list', 'ui-sparkles': 'sparkles',
};

const n = (value) => Number(value ?? 0);
const fmt = (value) => String(Math.round(value * 1000) / 1000);

function circle(cx, cy, r) {
  return `M${fmt(cx - r)},${fmt(cy)} a${fmt(r)},${fmt(r)} 0 1,0 ${fmt(2 * r)},0 a${fmt(r)},${fmt(r)} 0 1,0 ${fmt(-2 * r)},0`;
}
function ellipse(cx, cy, rx, ry) {
  return `M${fmt(cx - rx)},${fmt(cy)} a${fmt(rx)},${fmt(ry)} 0 1,0 ${fmt(2 * rx)},0 a${fmt(rx)},${fmt(ry)} 0 1,0 ${fmt(-2 * rx)},0`;
}
function rect({ x, y, width, height, rx, ry }) {
  const [x0, y0, w, h] = [n(x), n(y), n(width), n(height)];
  let r1 = Math.min(n(rx ?? ry), w / 2);
  let r2 = Math.min(n(ry ?? rx), h / 2);
  if (!r1 || !r2) return `M${fmt(x0)},${fmt(y0)} h${fmt(w)} v${fmt(h)} h${fmt(-w)} Z`;
  return [
    `M${fmt(x0 + r1)},${fmt(y0)}`,
    `h${fmt(w - 2 * r1)}`,
    `a${fmt(r1)},${fmt(r2)} 0 0,1 ${fmt(r1)},${fmt(r2)}`,
    `v${fmt(h - 2 * r2)}`,
    `a${fmt(r1)},${fmt(r2)} 0 0,1 ${fmt(-r1)},${fmt(r2)}`,
    `h${fmt(-(w - 2 * r1))}`,
    `a${fmt(r1)},${fmt(r2)} 0 0,1 ${fmt(-r1)},${fmt(-r2)}`,
    `v${fmt(-(h - 2 * r2))}`,
    `a${fmt(r1)},${fmt(r2)} 0 0,1 ${fmt(r1)},${fmt(-r2)}`,
    'Z',
  ].join(' ');
}
function points(list, close) {
  const values = list.trim().split(/[\s,]+/).map(Number);
  const parts = [];
  for (let index = 0; index < values.length; index += 2) parts.push(`${index ? 'L' : 'M'}${values[index]},${values[index + 1]}`);
  return parts.join(' ') + (close ? ' Z' : '');
}

const ARGS = { m: 2, l: 2, h: 1, v: 1, c: 6, s: 4, q: 4, t: 2, a: 7, z: 0 };

/** Every command written out explicitly, with arc flags as separate numbers. */
function normalizePath(d) {
  const out = [];
  let i = 0;
  let command = null;
  const skip = () => { while (i < d.length && /[\s,]/.test(d[i])) i++; };
  const number = () => {
    skip();
    const match = /^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i.exec(d.slice(i));
    if (!match) throw new Error(`Bad path data at ${i}: ${d}`);
    i += match[0].length;
    return match[0];
  };
  const flag = () => { skip(); const f = d[i]; if (f !== '0' && f !== '1') throw new Error(`Bad arc flag in ${d}`); i++; return f; };
  while (true) {
    skip();
    if (i >= d.length) break;
    if (/[a-z]/i.test(d[i])) command = d[i++];
    else if (!command) throw new Error(`Path must start with a command: ${d}`);
    const lower = command.toLowerCase();
    if (lower === 'z') { out.push(command); command = null; continue; }
    const args = lower === 'a'
      ? [number(), number(), number(), flag(), flag(), number(), number()]
      : Array.from({ length: ARGS[lower] }, number);
    out.push(`${command}${args.join(' ')}`);
    // Extra coordinate pairs after a moveto are linetos.
    if (lower === 'm') command = command === 'm' ? 'l' : 'L';
  }
  return out.join(' ');
}

function toPath([tag, attrs]) {
  switch (tag) {
    case 'path': return normalizePath(attrs.d);
    case 'circle': return circle(n(attrs.cx), n(attrs.cy), n(attrs.r));
    case 'ellipse': return ellipse(n(attrs.cx), n(attrs.cy), n(attrs.rx), n(attrs.ry));
    case 'rect': return rect(attrs);
    case 'line': return `M${attrs.x1},${attrs.y1} L${attrs.x2},${attrs.y2}`;
    case 'polyline': return points(attrs.points, false);
    case 'polygon': return points(attrs.points, true);
    default: throw new Error(`Unsupported element <${tag}>`);
  }
}

// Some names are aliases: their module only re-exports another icon's module.
async function loadIcon(file) {
  const module = await import(pathToFileURL(file).href);
  if (module.__iconData) return module.__iconData;
  const { readFileSync } = await import('node:fs');
  const target = readFileSync(file, 'utf8').match(/from '\.\/([^']+)'/)?.[1];
  if (!target) throw new Error(`No icon data in ${file}`);
  return loadIcon(join(iconDir, target));
}

const result = {};
for (const [id, name] of Object.entries(ICONS)) {
  const file = join(iconDir, `${name}.mjs`);
  if (!existsSync(file)) throw new Error(`Missing lucide icon ${name}`);
  const iconData = await loadIcon(file);
  result[id] = {
    lucide: name,
    paths: iconData.node.map((node) => ({ d: toPath(node).replace(/"/g, ''), filled: !!(node[1].fill && node[1].fill !== 'none') })),
  };
}
writeFileSync(out, JSON.stringify({ viewBox: 24, strokeWidth: 2, license: 'lucide (ISC)', icons: result }, null, 1) + '\n');
console.log(`Wrote ${Object.keys(result).length} icons to ${out}`);
