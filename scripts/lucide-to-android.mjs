// Converts the lucide icons MINK uses into Android vector drawables, so the native
// app draws exactly the same icons as the web app (lucide-react is the source).
//
//   node scripts/lucide-to-android.mjs
//
// Writes android-native/app/src/main/res/drawable/ic_<name>.xml (24×24, round
// caps and joins, stroke only, tinted at runtime). Re-run after adding a name below.

import { mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const iconDir = join(root, 'node_modules/lucide-react/dist/esm/icons');
const outDir = join(root, 'android-native/app/src/main/res/drawable');

const ICONS = [
  // Habit icons (ids in src/lib/habitOptions.js)
  'sunrise', 'dumbbell', 'book-open', 'list-checks', 'laptop', 'notebook-pen', 'moon', 'droplets',
  'footprints', 'apple', 'leaf', 'brain', 'music', 'heart', 'coffee', 'bike',
  // Interface
  'list-todo', 'circle-check-big', 'calendar-days', 'chart-no-axes-column', 'settings', 'plus', 'check',
  'chevron-left', 'chevron-right', 'chevron-down', 'chevron-up', 'flame', 'grip-vertical', 'undo-2',
  'sparkles', 'inbox', 'list', 'list-plus', 'pencil', 'trash-2', 'x', 'clock', 'calendar-clock',
  'notebook-text', 'calendar-arrow-up', 'repeat', 'sun-medium', 'cloud-off', 'triangle-alert',
  'download', 'upload', 'hard-drive', 'rotate-ccw', 'eraser', 'smile', 'calendar-check-2',
  'chart-column', 'trophy', 'target', 'trending-up', 'trending-down', 'minus', 'circle-check',
  'calendar-plus', 'arrow-left-right', 'log-out', 'user-round', 'cloud', 'cloud-check', 'refresh-cw',
  'columns-2', 'layout-grid', 'eye-off', 'mail', 'lock', 'square-plus', 'sun', 'monitor',
  'smartphone', 'archive-restore', 'eye', 'circle-alert',
];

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
export function normalizePath(d) {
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

mkdirSync(outDir, { recursive: true });
const missing = [];
for (const name of ICONS) {
  const file = join(iconDir, `${name}.mjs`);
  if (!existsSync(file)) {
    missing.push(name);
    continue;
  }
  const iconData = await loadIcon(file);
  const paths = iconData.node
    .map((node) => {
      const filled = node[1].fill && node[1].fill !== 'none';
      const data = toPath(node).replace(/"/g, '');
      return filled
        ? `    <path android:fillColor="#FF000000" android:pathData="${data}" />`
        : `    <path android:strokeColor="#FF000000" android:strokeWidth="2" android:strokeLineCap="round" android:strokeLineJoin="round" android:fillColor="#00000000" android:pathData="${data}" />`;
    })
    .join('\n');
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<!-- Generated from lucide "${name}" (ISC) by scripts/lucide-to-android.mjs. Do not edit. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24"
    android:autoMirrored="false">
${paths}
</vector>
`;
  writeFileSync(join(outDir, `ic_${name.replace(/-/g, '_')}.xml`), xml);
}
if (missing.length) {
  console.error(`Missing lucide icons: ${missing.join(', ')}`);
  process.exit(1);
}
console.log(`Wrote ${ICONS.length} icons to ${outDir}`);
