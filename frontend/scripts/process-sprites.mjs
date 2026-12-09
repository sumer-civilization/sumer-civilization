import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright-core';

const BRAVE_PATH = '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser';
const RAW_DIR = path.resolve(process.cwd(), 'public/assets/sprites/raw');
const CITY_DIR = path.resolve(process.cwd(), 'public/assets/sprites/city');
const MAP_DIR = path.resolve(process.cwd(), 'public/assets/sprites/map');

fs.mkdirSync(CITY_DIR, { recursive: true });
fs.mkdirSync(MAP_DIR, { recursive: true });

// Target output max dimension (crisp high-res pixel art)
const TARGET_SIZES = {
  // City diorama sprites
  ziggurat_tier1: { dir: CITY_DIR, maxDim: 512 },
  ziggurat_tier2: { dir: CITY_DIR, maxDim: 560 },
  ziggurat_tier3: { dir: CITY_DIR, maxDim: 600 },
  lapis_gate: { dir: CITY_DIR, maxDim: 384 },
  edubba: { dir: CITY_DIR, maxDim: 384 },
  bronze_foundry: { dir: CITY_DIR, maxDim: 384 },
  brick_kiln: { dir: CITY_DIR, maxDim: 384 },
  vault: { dir: CITY_DIR, maxDim: 384 },
  infirmary: { dir: CITY_DIR, maxDim: 384 },
  canal_sluice: { dir: CITY_DIR, maxDim: 360 },
  river_quay: { dir: CITY_DIR, maxDim: 420 },
  bitumen_seep: { dir: CITY_DIR, maxDim: 360 },
  rampart_tower: { dir: CITY_DIR, maxDim: 340 },
  barley_lush: { dir: CITY_DIR, maxDim: 320 },
  barley_salted: { dir: CITY_DIR, maxDim: 320 },
  barley_fallow: { dir: CITY_DIR, maxDim: 320 },
  palm_grove: { dir: CITY_DIR, maxDim: 300 },
  reed_barge: { dir: CITY_DIR, maxDim: 260 },
  courtyard_houses: { dir: CITY_DIR, maxDim: 384 },

  // World map sprites
  map_city_own: { dir: MAP_DIR, maxDim: 280 },
  map_city_rival: { dir: MAP_DIR, maxDim: 256 },
  map_shrine: { dir: MAP_DIR, maxDim: 220 },
  map_zagros: { dir: MAP_DIR, maxDim: 256 },
  map_cedar: { dir: MAP_DIR, maxDim: 240 },
  map_marsh_reeds: { dir: MAP_DIR, maxDim: 220 },
  map_palm_cluster: { dir: MAP_DIR, maxDim: 200 },
  map_river_boat: { dir: MAP_DIR, maxDim: 160 },
};

async function main() {
  const files = fs.readdirSync(RAW_DIR).filter((f) => f.endsWith('.png') || f.endsWith('.jpg') || f.endsWith('.jpeg'));
  if (files.length === 0) {
    console.log('No raw image files found in', RAW_DIR);
    return;
  }

  const browser = await chromium.launch({
    executablePath: BRAVE_PATH,
    headless: true,
    args: ['--headless=new', '--no-sandbox'],
  });

  try {
    const page = await browser.newPage();
    await page.setContent('<html><body><canvas id="c"></canvas></body></html>');

    for (const file of files) {
      const ext = path.extname(file);
      const name = path.basename(file, ext);
      const spec = TARGET_SIZES[name];
      if (!spec) {
        console.log(`Skipping unknown sprite ${name}`);
        continue;
      }

      const rawPath = path.join(RAW_DIR, file);
      const mime = ext === '.png' ? 'image/png' : 'image/jpeg';
      const b64 = fs.readFileSync(rawPath).toString('base64');
      const dataUrl = `data:${mime};base64,${b64}`;

      const result = await page.evaluate(async ({ dataUrl, maxDim }) => {
        const img = new Image();
        img.src = dataUrl;
        await img.decode();

        const w = img.naturalWidth;
        const h = img.naturalHeight;
        const src = document.createElement('canvas');
        src.width = w;
        src.height = h;
        const sctx = src.getContext('2d', { willReadFrequently: true });
        sctx.drawImage(img, 0, 0);
        const imgData = sctx.getImageData(0, 0, w, h);
        const d = imgData.data;

        // Sample border pixels to detect exact background color (usually magenta #FF00FF, or fallback corner average)
        const corners = [
          0,
          (w - 1) * 4,
          ((h - 1) * w) * 4,
          ((h - 1) * w + (w - 1)) * 4,
          Math.floor(w / 2) * 4,
          ((h - 1) * w + Math.floor(w / 2)) * 4,
        ];
        let bgR = 0, bgG = 0, bgB = 0;
        for (const idx of corners) {
          bgR += d[idx];
          bgG += d[idx + 1];
          bgB += d[idx + 2];
        }
        bgR /= corners.length;
        bgG /= corners.length;
        bgB /= corners.length;

        const isMagentaBg = bgR > 180 && bgB > 180 && bgG < 95;

        const isBgPixel = (r, g, b, tol) => {
          if (isMagentaBg) {
            // Strong magenta / pink chroma key detector
            const magScore = Math.min(r, b) - g;
            const dist = Math.hypot(r - bgR, g - bgG, b - bgB);
            return dist < tol || (magScore > 75 && r > 140 && b > 130);
          }
          const dist = Math.hypot(r - bgR, g - bgG, b - bgB);
          return dist < tol * 0.72;
        };

        // Flood fill from all 4 image edges so interior highlights are never eaten
        const visited = new Uint8Array(w * h);
        const bgMask = new Uint8Array(w * h);
        const queue = new Int32Array(w * h);
        let head = 0;
        let tail = 0;

        const enqueue = (x, y) => {
          const p = y * w + x;
          if (visited[p]) return;
          visited[p] = 1;
          const i = p * 4;
          if (isBgPixel(d[i], d[i + 1], d[i + 2], 105)) {
            bgMask[p] = 1;
            queue[tail++] = p;
          }
        };

        for (let x = 0; x < w; x++) {
          enqueue(x, 0);
          enqueue(x, h - 1);
        }
        for (let y = 0; y < h; y++) {
          enqueue(0, y);
          enqueue(w - 1, y);
        }

        while (head < tail) {
          const p = queue[head++];
          const x = p % w;
          const y = (p - x) / w;
          if (x > 0) enqueue(x - 1, y);
          if (x < w - 1) enqueue(x + 1, y);
          if (y > 0) enqueue(x, y - 1);
          if (y < h - 1) enqueue(x, y + 1);
        }

        // Also remove any enclosed pure magenta holes (e.g., between palm fronds, arches, or gears)
        if (isMagentaBg) {
          for (let p = 0; p < w * h; p++) {
            if (bgMask[p]) continue;
            const i = p * 4;
            const r = d[i], g = d[i + 1], b = d[i + 2];
            const magScore = Math.min(r, b) - g;
            if (magScore > 58 && r > 145 && b > 140) {
              bgMask[p] = 1;
            }
          }
        }

        // Clear background pixels & apply 1px edge despill + anti-halo feather
        for (let p = 0; p < w * h; p++) {
          const i = p * 4;
          if (bgMask[p]) {
            d[i + 3] = 0;
          }
        }

        // Two-pass fringe cleanup & magenta despill on boundary pixels adjacent to transparent background
        if (isMagentaBg) {
          for (let pass = 0; pass < 2; pass++) {
            const toClear = [];
            for (let y = 1; y < h - 1; y++) {
              for (let x = 1; x < w - 1; x++) {
                const p = y * w + x;
                const i = p * 4;
                if (d[i + 3] === 0) continue;
                const hasBgNeighbor =
                  d[(p - 1) * 4 + 3] === 0 ||
                  d[(p + 1) * 4 + 3] === 0 ||
                  d[(p - w) * 4 + 3] === 0 ||
                  d[(p + w) * 4 + 3] === 0;
                if (!hasBgNeighbor) continue;

                const r = d[i], g = d[i + 1], b = d[i + 2];
                const magScore = Math.min(r, b) - g;
                if (magScore > 36) {
                  toClear.push(p);
                } else if (magScore > 8) {
                  // Despill magenta fringe into warm neutral sandstone shadow
                  const maxAllowed = g + 12;
                  if (b > maxAllowed && r > g + 15) {
                    d[i + 2] = Math.min(b, Math.round((g + r) * 0.45));
                    d[i] = Math.round(r * 0.88);
                  }
                  if (pass === 0 && magScore > 20) {
                    d[i + 3] = Math.round(d[i + 3] * 0.55);
                  }
                }
              }
            }
            for (const p of toClear) {
              d[p * 4 + 3] = 0;
            }
          }
        }

        // Find tight opaque bounding box
        let minX = w, minY = h, maxX = 0, maxY = 0;
        let opaqueCount = 0;
        for (let y = 0; y < h; y++) {
          for (let x = 0; x < w; x++) {
            const a = d[(y * w + x) * 4 + 3];
            if (a > 24) {
              if (x < minX) minX = x;
              if (x > maxX) maxX = x;
              if (y < minY) minY = y;
              if (y > maxY) maxY = y;
              opaqueCount++;
            }
          }
        }

        if (opaqueCount === 0 || maxX <= minX || maxY <= minY) {
          return { error: 'Empty image after alpha extraction' };
        }

        sctx.putImageData(imgData, 0, 0);

        const pad = 6;
        const cw = maxX - minX + 1 + pad * 2;
        const ch = maxY - minY + 1 + pad * 2;
        const scale = Math.min(1, maxDim / Math.max(cw, ch));
        const outW = Math.max(16, Math.round(cw * scale));
        const outH = Math.max(16, Math.round(ch * scale));

        const out = document.createElement('canvas');
        out.width = outW;
        out.height = outH;
        const octx = out.getContext('2d');
        octx.imageSmoothingEnabled = true;
        octx.imageSmoothingQuality = 'high';
        octx.drawImage(
          src,
          minX,
          minY,
          maxX - minX + 1,
          maxY - minY + 1,
          Math.round(pad * scale),
          Math.round(pad * scale),
          Math.round((maxX - minX + 1) * scale),
          Math.round((maxY - minY + 1) * scale)
        );

        return {
          pngBase64: out.toDataURL('image/png').replace(/^data:image\/png;base64,/, ''),
          outW,
          outH,
          isMagentaBg,
          bgRGB: [Math.round(bgR), Math.round(bgG), Math.round(bgB)],
        };
      }, { dataUrl, maxDim: spec.maxDim });

      if (result.error) {
        console.error(`FAIL ${name}: ${result.error}`);
        continue;
      }

      const outPath = path.join(spec.dir, `${name}.png`);
      fs.writeFileSync(outPath, Buffer.from(result.pngBase64, 'base64'));
      console.log(`OK ${name} -> ${result.outW}x${result.outH} (magenta=${result.isMagentaBg}, bg=${result.bgRGB.join(',')})`);
    }
  } finally {
    await browser.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
