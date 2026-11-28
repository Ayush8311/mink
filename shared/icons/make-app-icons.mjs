// Makes the Windows and Linux app icons from MINK's existing app icon
// (public/pwa-512x512.png, the same artwork as the web app, Android and macOS).
//
//   node shared/icons/make-app-icons.mjs      (uses sharp from the root node_modules)
//
// Windows: windows/src/Mink.App/Assets (MSIX logos at scale 100/200, mink.ico)
// Linux:   linux/data/icons/hicolor/<size>/apps/com.ayush8311.Mink.png

import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import sharp from 'sharp';

const root = join(dirname(fileURLToPath(import.meta.url)), '../..');
const source = join(root, 'public/pwa-512x512.png');
const win = join(root, 'windows/src/Mink.App/Assets');
const linux = join(root, 'linux/data/icons/hicolor');
const BG = { r: 0xf6, g: 0xf5, b: 0xf1, alpha: 0 };

const square = (size) => sharp(source).resize(size, size, { kernel: 'lanczos3' }).png().toBuffer();

/** The icon centred on a transparent canvas (tiles and splash screen). */
async function onCanvas(width, height, iconSize) {
  const icon = await square(iconSize);
  return sharp({ create: { width, height, channels: 4, background: BG } })
    .composite([{ input: icon, left: Math.round((width - iconSize) / 2), top: Math.round((height - iconSize) / 2) }])
    .png().toBuffer();
}

mkdirSync(win, { recursive: true });
const tiles = [
  ['Square44x44Logo', 44, 44, 44],
  ['Square150x150Logo', 150, 150, 120],
  ['Wide310x150Logo', 310, 150, 120],
  ['StoreLogo', 50, 50, 50],
  ['SplashScreen', 620, 300, 200],
];
for (const [name, w, h, icon] of tiles) {
  writeFileSync(join(win, `${name}.png`), await onCanvas(w, h, icon));
  writeFileSync(join(win, `${name}.scale-200.png`), await onCanvas(w * 2, h * 2, icon * 2));
}
// Taskbar / Start icons without the plate.
for (const size of [16, 24, 32, 48, 256]) {
  writeFileSync(join(win, `Square44x44Logo.targetsize-${size}_altform-unplated.png`), await square(size));
}

// .ico with PNG images (Windows Vista+ reads PNG entries).
const sizes = [16, 24, 32, 48, 64, 128, 256];
const images = await Promise.all(sizes.map(square));
const header = Buffer.alloc(6 + 16 * sizes.length);
header.writeUInt16LE(0, 0);
header.writeUInt16LE(1, 2);
header.writeUInt16LE(sizes.length, 4);
let offset = header.length;
sizes.forEach((size, i) => {
  const e = 6 + i * 16;
  header.writeUInt8(size >= 256 ? 0 : size, e);
  header.writeUInt8(size >= 256 ? 0 : size, e + 1);
  header.writeUInt16LE(1, e + 4);
  header.writeUInt16LE(32, e + 6);
  header.writeUInt32LE(images[i].length, e + 8);
  header.writeUInt32LE(offset, e + 12);
  offset += images[i].length;
});
writeFileSync(join(win, 'mink.ico'), Buffer.concat([header, ...images]));

for (const size of [16, 32, 48, 64, 128, 256, 512]) {
  const dir = join(linux, `${size}x${size}`, 'apps');
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, 'com.ayush8311.Mink.png'), await square(size));
}
console.log('Wrote Windows and Linux app icons');
