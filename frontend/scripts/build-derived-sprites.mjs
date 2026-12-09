import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright-core';

const BRAVE_PATH = '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser';
const CITY_DIR = path.resolve(process.cwd(), 'public/assets/sprites/city');
const MAP_DIR = path.resolve(process.cwd(), 'public/assets/sprites/map');
fs.mkdirSync(CITY_DIR, { recursive: true });
fs.mkdirSync(MAP_DIR, { recursive: true });

function loadDataUrl(p) {
  const b64 = fs.readFileSync(p).toString('base64');
  return `data:image/png;base64,${b64}`;
}

async function main() {
  const browser = await chromium.launch({
    executablePath: BRAVE_PATH,
    headless: true,
    args: ['--headless=new', '--no-sandbox'],
  });

  try {
    const page = await browser.newPage();
    await page.setContent('<html><body></body></html>');

    const inputs = {
      barleySalted: loadDataUrl(path.join(CITY_DIR, 'barley_salted.png')),
      brickKiln: loadDataUrl(path.join(CITY_DIR, 'brick_kiln.png')),
      vault: loadDataUrl(path.join(CITY_DIR, 'vault.png')),
      riverQuay: loadDataUrl(path.join(CITY_DIR, 'river_quay.png')),
      zig1: loadDataUrl(path.join(CITY_DIR, 'ziggurat_tier1.png')),
      zig2: loadDataUrl(path.join(CITY_DIR, 'ziggurat_tier2.png')),
      zig3: loadDataUrl(path.join(CITY_DIR, 'ziggurat_tier3.png')),
      houses: loadDataUrl(path.join(CITY_DIR, 'courtyard_houses.png')),
      lapisGate: loadDataUrl(path.join(CITY_DIR, 'lapis_gate.png')),
    };

    const outputs = await page.evaluate(async (inp) => {
      const loadImg = async (url) => {
        const img = new Image();
        img.src = url;
        await img.decode();
        return img;
      };

      const imgs = {};
      for (const [k, v] of Object.entries(inp)) {
        imgs[k] = await loadImg(v);
      }

      const toB64 = (c) => c.toDataURL('image/png').replace(/^data:image\/png;base64,/, '');

      let seed = 918273;
      const rand = () => {
        seed = (seed * 1664525 + 1013904223) >>> 0;
        return seed / 4294967296;
      };

      const res = { city: {}, map: {} };

      // -------------------------------------------------------------
      // 1. BARLEY LUSH (exact full inner diamond replacement inside mudbrick bunds!)
      // -------------------------------------------------------------
      {
        const src = imgs.barleySalted;
        const w = src.width, h = src.height;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');
        ctx.drawImage(src, 0, 0);

        // Full inner basin polygon covering 100% of the salt crust right up to the inner mudbrick wall
        const poly = [
          [w * 0.50, h * 0.088],
          [w * 0.915, h * 0.455],
          [w * 0.50, h * 0.822],
          [w * 0.085, h * 0.455],
        ];

        ctx.save();
        ctx.beginPath();
        ctx.moveTo(poly[0][0], poly[0][1]);
        for (let i = 1; i < poly.length; i++) ctx.lineTo(poly[i][0], poly[i][1]);
        ctx.closePath();
        ctx.clip();

        // Rich damp dark alluvial soil bed
        const soilGrad = ctx.createLinearGradient(0, h * 0.08, w, h * 0.82);
        soilGrad.addColorStop(0, '#5a4424');
        soilGrad.addColorStop(0.5, '#453219');
        soilGrad.addColorStop(1, '#362511');
        ctx.fillStyle = soilGrad;
        ctx.fillRect(0, 0, w, h);

        // Subtle inner shadow cast by the mudbrick bund rim
        ctx.strokeStyle = 'rgba(34, 22, 10, 0.55)';
        ctx.lineWidth = 8;
        ctx.stroke();

        // Narrow turquoise irrigation feeder canal hugging the upper-left bund
        ctx.strokeStyle = '#2d7a80';
        ctx.lineWidth = 6;
        ctx.beginPath();
        ctx.moveTo(w * 0.50, h * 0.102);
        ctx.lineTo(w * 0.102, h * 0.455);
        ctx.stroke();
        ctx.strokeStyle = '#6ec8cc';
        ctx.lineWidth = 1.8;
        ctx.beginPath();
        ctx.moveTo(w * 0.48, h * 0.12);
        ctx.lineTo(w * 0.13, h * 0.432);
        ctx.stroke();

        // Lush dense isometric rows of emerald/olive sunlit voxel-pixel barley
        const cx = w * 0.5;
        const cy = h * 0.455;
        const rx = w * 0.41;
        const ry = h * 0.36;
        const rows = 12;
        for (let row = 0; row < rows; row++) {
          const u = ((row + 0.55) / rows) * 2 - 1;
          const steps = 54;
          for (let s = 0; s < steps; s++) {
            const v = ((s + 0.5) / steps) * 2 - 1;
            const jx = (rand() - 0.5) * 2.2;
            const jy = (rand() - 0.5) * 1.6;
            const px = cx + (u - v) * rx * 0.49 + jx;
            const py = cy + (u + v) * ry * 0.49 + jy;

            // Deep emerald canopy shadow
            ctx.fillStyle = '#2d4b16';
            ctx.fillRect(Math.round(px - 2), Math.round(py - 1), 5, 4);

            // Multi-blade sunlit barley tuft
            const hStalk = 5 + Math.floor(rand() * 5);
            const r = rand();
            ctx.fillStyle = r < 0.33 ? '#4b7522' : r < 0.66 ? '#5e8c2c' : '#6e9d33';
            ctx.fillRect(Math.round(px - 1), Math.round(py - hStalk + 1), 3, hStalk);
            ctx.fillStyle = r < 0.3 ? '#93bc46' : '#7ea83a';
            ctx.fillRect(Math.round(px - 2), Math.round(py - hStalk), 2, 3);
            if (rand() > 0.62) {
              ctx.fillStyle = '#d4d66b';
              ctx.fillRect(Math.round(px), Math.round(py - hStalk - 1), 2, 2);
            }
          }
        }
        ctx.restore();
        res.city.barley_lush = toB64(c);
      }

      // -------------------------------------------------------------
      // 2. BARLEY FALLOW (full inner flooded turquoise basin, damp bunds)
      // -------------------------------------------------------------
      {
        const src = imgs.barleySalted;
        const w = src.width, h = src.height;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');
        ctx.drawImage(src, 0, 0);

        const poly = [
          [w * 0.50, h * 0.088],
          [w * 0.915, h * 0.455],
          [w * 0.50, h * 0.822],
          [w * 0.085, h * 0.455],
        ];

        ctx.save();
        ctx.beginPath();
        ctx.moveTo(poly[0][0], poly[0][1]);
        for (let i = 1; i < poly.length; i++) ctx.lineTo(poly[i][0], poly[i][1]);
        ctx.closePath();
        ctx.clip();

        const wGrad = ctx.createLinearGradient(w * 0.1, h * 0.1, w * 0.9, h * 0.82);
        wGrad.addColorStop(0, '#225e66');
        wGrad.addColorStop(0.35, '#2f7f85');
        wGrad.addColorStop(0.7, '#3f999d');
        wGrad.addColorStop(1, '#235a63');
        ctx.fillStyle = wGrad;
        ctx.fillRect(0, 0, w, h);

        // Submerged dark earthen silt ridges visible beneath water
        const cx = w * 0.5;
        const cy = h * 0.455;
        const rx = w * 0.40;
        const ry = h * 0.35;
        for (let row = 0; row < 10; row++) {
          const u = ((row + 0.5) / 10) * 2 - 1;
          const pA = { x: cx + (u + 1) * rx * 0.49, y: cy + (u - 1) * ry * 0.49 };
          const pB = { x: cx + (u - 1) * rx * 0.49, y: cy + (u + 1) * ry * 0.49 };
          ctx.strokeStyle = 'rgba(22, 54, 54, 0.46)';
          ctx.lineWidth = 5;
          ctx.beginPath();
          ctx.moveTo(pA.x, pA.y);
          ctx.lineTo(pB.x, pB.y);
          ctx.stroke();

          ctx.strokeStyle = 'rgba(130, 220, 224, 0.28)';
          ctx.lineWidth = 1.6;
          ctx.beginPath();
          ctx.moveTo(pA.x - 4, pA.y - 2);
          ctx.lineTo(pB.x + 4, pB.y - 2);
          ctx.stroke();
        }

        // Wet silt bank bevel shadow
        ctx.strokeStyle = 'rgba(28, 44, 42, 0.65)';
        ctx.lineWidth = 9;
        ctx.stroke();

        // Crisp foam flecks hugging sunlit shoreline & gentle surface caustics
        for (let i = 0; i < 65; i++) {
          const t = rand();
          const side = rand() > 0.5 ? 0 : 1;
          const fx = side === 0 ? w * 0.5 + (w * 0.1 - w * 0.5) * t : w * 0.5 + (w * 0.9 - w * 0.5) * t;
          const fy = h * 0.1 + (h * 0.455 - h * 0.1) * t;
          ctx.fillStyle = 'rgba(204, 245, 244, 0.42)';
          ctx.fillRect(Math.round(fx + (rand() - 0.5) * 6), Math.round(fy + rand() * 5), 3, 2);
        }
        for (let i = 0; i < 42; i++) {
          const u = (rand() - 0.5) * 1.6;
          const v = (rand() - 0.5) * 1.6;
          const sxp = cx + (u - v) * rx * 0.42;
          const syp = cy + (u + v) * ry * 0.42;
          ctx.fillStyle = 'rgba(218, 250, 250, 0.58)';
          ctx.fillRect(Math.round(sxp), Math.round(syp), 3 + Math.floor(rand() * 6), 2);
        }
        ctx.restore();
        res.city.barley_fallow = toB64(c);
      }

      // -------------------------------------------------------------
      // 3. BRONZE FOUNDRY (photorealistic voxel-pixel kitbash from
      //    vault basalt hall + brick_kiln glowing smelter dome + copper ingots!)
      // -------------------------------------------------------------
      {
        const vImg = imgs.vault;
        const kImg = imgs.brickKiln;
        const qImg = imgs.riverQuay;
        const w = 384, h = 340;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');

        // Draw fortified basalt-capped mudbrick hall base shifted slightly down
        ctx.drawImage(vImg, 0, 34, 384, 305);

        // Extract the smoking terracotta furnace dome & glowing hearth from brick_kiln
        const domeC = document.createElement('canvas');
        domeC.width = kImg.width;
        domeC.height = kImg.height;
        const dctx = domeC.getContext('2d');
        dctx.drawImage(kImg, 0, 0);
        // Tight soft-bottom mask around the beehive dome + firebox + chimney flue
        dctx.globalCompositeOperation = 'destination-in';
        dctx.beginPath();
        dctx.moveTo(kImg.width * 0.40, kImg.height * 0.01);
        dctx.lineTo(kImg.width * 0.60, kImg.height * 0.01);
        dctx.lineTo(kImg.width * 0.70, kImg.height * 0.36);
        dctx.lineTo(kImg.width * 0.67, kImg.height * 0.56);
        dctx.lineTo(kImg.width * 0.48, kImg.height * 0.68);
        dctx.lineTo(kImg.width * 0.29, kImg.height * 0.58);
        dctx.lineTo(kImg.width * 0.28, kImg.height * 0.30);
        dctx.closePath();
        dctx.fill();

        // Place towering glowing smelter dome seated cleanly inside the back roof deck of the basalt foundry
        ctx.drawImage(domeC, 66, 2, 240, 194);

        // Subtle warm molten-bronze furnace glow spilling from firebox & doorway
        const glow1 = ctx.createRadialGradient(164, 134, 3, 164, 134, 34);
        glow1.addColorStop(0, 'rgba(255, 224, 120, 0.72)');
        glow1.addColorStop(0.45, 'rgba(255, 118, 22, 0.36)');
        glow1.addColorStop(1, 'rgba(255, 90, 12, 0)');
        ctx.fillStyle = glow1;
        ctx.beginPath();
        ctx.arc(164, 134, 34, 0, Math.PI * 2);
        ctx.fill();

        // Subtle fiery glow inside chimney flue
        const glowTop = ctx.createRadialGradient(184, 24, 2, 184, 24, 24);
        glowTop.addColorStop(0, 'rgba(255, 210, 96, 0.75)');
        glowTop.addColorStop(0.5, 'rgba(255, 108, 18, 0.32)');
        glowTop.addColorStop(1, 'rgba(255, 80, 10, 0)');
        ctx.fillStyle = glowTop;
        ctx.beginPath();
        ctx.arc(184, 24, 24, 0, Math.PI * 2);
        ctx.fill();

        // Warm copper-bronze tint badge along the lower foundry doorway
        const glowDoor = ctx.createRadialGradient(236, 196, 4, 236, 196, 36);
        glowDoor.addColorStop(0, 'rgba(255, 188, 76, 0.55)');
        glowDoor.addColorStop(1, 'rgba(235, 96, 20, 0)');
        ctx.fillStyle = glowDoor;
        ctx.beginPath();
        ctx.arc(236, 196, 36, 0, Math.PI * 2);
        ctx.fill();

        res.city.bronze_foundry = toB64(c);
      }

      // -------------------------------------------------------------
      // 4. REED BARGE (photorealistic voxel-pixel reed barge extracted
      //    tightly from river_quay.png with zero dock pixels!)
      // -------------------------------------------------------------
      {
        const qImg = imgs.riverQuay;
        const qw = qImg.width, qh = qImg.height;
        const c = document.createElement('canvas');
        c.width = qw;
        c.height = qh;
        const ctx = c.getContext('2d');
        ctx.drawImage(qImg, 0, 0);

        // Razor-tight polygon tracing ONLY the curved reed prow, cargo sacks, crates, copper ingots, stern & oars
        ctx.globalCompositeOperation = 'destination-in';
        ctx.beginPath();
        ctx.moveTo(qw * 0.422, qh * 0.74);
        ctx.lineTo(qw * 0.452, qh * 0.72);
        ctx.lineTo(qw * 0.470, qh * 0.80);
        ctx.lineTo(qw * 0.545, qh * 0.76);
        ctx.lineTo(qw * 0.625, qh * 0.70);
        ctx.lineTo(qw * 0.715, qh * 0.65);
        ctx.lineTo(qw * 0.810, qh * 0.59);
        ctx.lineTo(qw * 0.885, qh * 0.54);
        ctx.lineTo(qw * 0.922, qh * 0.44);
        ctx.lineTo(qw * 0.955, qh * 0.37);
        ctx.lineTo(qw * 0.992, qh * 0.42);
        ctx.lineTo(qw * 0.988, qh * 0.73);
        ctx.lineTo(qw * 0.945, qh * 0.82);
        ctx.lineTo(qw * 0.775, qh * 0.94);
        ctx.lineTo(qw * 0.560, qh * 1.00);
        ctx.lineTo(qw * 0.412, qh * 0.95);
        ctx.lineTo(qw * 0.405, qh * 0.82);
        ctx.closePath();
        ctx.fill();

        const out = document.createElement('canvas');
        out.width = 250;
        out.height = 195;
        const octx = out.getContext('2d');
        octx.imageSmoothingEnabled = true;
        octx.imageSmoothingQuality = 'high';
        octx.drawImage(c, qw * 0.395, qh * 0.36, qw * 0.605, qh * 0.64, 0, 0, 250, 195);
        res.city.reed_barge = toB64(out);
      }

      // -------------------------------------------------------------
      // 5. DATE PALM GROVE (richer voxel-pixel 3-palm oasis cluster)
      // -------------------------------------------------------------
      {
        const w = 260, h = 280;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');

        const drawVoxelPalm = (bx, by, height, curveX, scale) => {
          // Oasis grass base
          for (let i = 0; i < 16; i++) {
            const gx = bx + (rand() - 0.5) * 32 * scale;
            const gy = by + (rand() - 0.5) * 12 * scale;
            ctx.fillStyle = rand() > 0.45 ? '#4c7524' : '#739e38';
            ctx.fillRect(Math.round(gx), Math.round(gy - 5 * scale), Math.round(3 * scale), Math.round(7 * scale));
          }
          // Textured ringed trunk
          const segs = 16;
          let topX = bx, topY = by;
          for (let s = 0; s < segs; s++) {
            const t = s / (segs - 1);
            const px = bx + Math.sin(t * Math.PI * 0.68) * curveX;
            const py = by - t * height;
            const tw = (11.5 - t * 4.5) * scale;
            const th = height / segs + 2.5;
            ctx.fillStyle = s % 2 === 0 ? '#5a361a' : '#472a13';
            ctx.fillRect(Math.round(px - tw * 0.45), Math.round(py - th), Math.round(tw), Math.round(th + 1));
            ctx.fillStyle = s % 2 === 0 ? '#916035' : '#7a4f28';
            ctx.fillRect(Math.round(px - tw * 0.45), Math.round(py - th), Math.round(tw * 0.52), Math.round(th));
            // Ring notch shadow
            ctx.fillStyle = 'rgba(35, 18, 8, 0.35)';
            ctx.fillRect(Math.round(px - tw * 0.45), Math.round(py - 1), Math.round(tw), 2);
            topX = px;
            topY = py - th * 0.5;
          }
          // Golden date clusters
          for (const dx of [-8, 5]) {
            ctx.fillStyle = '#bd721d';
            ctx.fillRect(Math.round(topX + dx * scale), Math.round(topY + 2 * scale), Math.round(7 * scale), Math.round(9 * scale));
            ctx.fillStyle = '#f2be52';
            ctx.fillRect(Math.round(topX + dx * scale), Math.round(topY + 2 * scale), Math.round(4 * scale), Math.round(5 * scale));
          }
          // 11 lush cascading fronds with feather leaflet pixel teeth
          const fronds = [
            { dx: -46, dy: 8, arch: -24, col: '#456e20', hi: '#79a83b' },
            { dx: -40, dy: -16, arch: -28, col: '#568529', hi: '#92be49' },
            { dx: -22, dy: -36, arch: -22, col: '#659632', hi: '#a7d457' },
            { dx: 6, dy: -38, arch: -24, col: '#5c8a2c', hi: '#96c24c' },
            { dx: 36, dy: -20, arch: -26, col: '#487322', hi: '#78a639' },
            { dx: 48, dy: 6, arch: -24, col: '#3b611c', hi: '#648f2e' },
            { dx: 34, dy: 26, arch: -12, col: '#315216', hi: '#547d26' },
            { dx: -32, dy: 26, arch: -14, col: '#3f661d', hi: '#6d9934' },
            { dx: 0, dy: 24, arch: -10, col: '#4a7523', hi: '#7da83c' },
            { dx: -16, dy: 14, arch: -16, col: '#4e7a25', hi: '#85b342' },
            { dx: 18, dy: 14, arch: -16, col: '#3e661d', hi: '#6d9934' },
          ];
          for (const f of fronds) {
            const steps = 18;
            for (let i = 0; i <= steps; i++) {
              const t = i / steps;
              const fx = topX + f.dx * scale * t;
              const fy = topY + f.dy * scale * t + Math.sin(t * Math.PI) * f.arch * scale;
              const sz = Math.max(2.5, (1 - Math.abs(t - 0.42) * 1.4) * 10.5 * scale);
              ctx.fillStyle = f.col;
              ctx.fillRect(Math.round(fx - sz * 0.5), Math.round(fy - sz * 0.3), Math.round(sz), Math.round(sz * 0.85));
              if (t < 0.85) {
                ctx.fillStyle = f.hi;
                ctx.fillRect(Math.round(fx - sz * 0.5), Math.round(fy - sz * 0.52), Math.round(sz * 0.65), Math.round(sz * 0.45));
              }
            }
          }
        };

        drawVoxelPalm(88, 224, 114, -18, 0.88);
        drawVoxelPalm(172, 232, 102, 20, 0.82);
        drawVoxelPalm(130, 248, 140, -6, 1.02);
        res.city.palm_grove = toB64(c);
      }

      // -------------------------------------------------------------
      // WORLD MAP SPRITES
      // -------------------------------------------------------------
      const makeMapCity = (srcImg, maxW, bannerColor, bannerTrim, hasGlow) => {
        const c = document.createElement('canvas');
        const scale = maxW / srcImg.width;
        const dw = Math.round(srcImg.width * scale);
        const dh = Math.round(srcImg.height * scale);
        c.width = dw + 24;
        c.height = dh + 42;
        const ctx = c.getContext('2d');
        ctx.imageSmoothingEnabled = true;
        ctx.imageSmoothingQuality = 'high';

        const dx = 12, dy = 34;
        if (hasGlow) {
          const g = ctx.createRadialGradient(c.width / 2, dy + dh * 0.55, 8, c.width / 2, dy + dh * 0.55, dw * 0.56);
          g.addColorStop(0, 'rgba(247, 212, 114, 0.45)');
          g.addColorStop(1, 'rgba(247, 212, 114, 0)');
          ctx.fillStyle = g;
          ctx.fillRect(0, 0, c.width, c.height);
        }
        ctx.drawImage(srcImg, dx, dy, dw, dh);

        const mx = Math.round(c.width * 0.5);
        const my = dy + Math.round(dh * 0.08);
        ctx.strokeStyle = '#f5e4c3';
        ctx.lineWidth = 2.5;
        ctx.beginPath();
        ctx.moveTo(mx, my + 8);
        ctx.lineTo(mx, my - 26);
        ctx.stroke();
        ctx.fillStyle = bannerColor;
        ctx.beginPath();
        ctx.moveTo(mx + 1, my - 25);
        ctx.lineTo(mx + 20, my - 21);
        ctx.lineTo(mx + 15, my - 16);
        ctx.lineTo(mx + 20, my - 11);
        ctx.lineTo(mx + 1, my - 10);
        ctx.closePath();
        ctx.fill();
        ctx.strokeStyle = bannerTrim;
        ctx.lineWidth = 1.5;
        ctx.stroke();
        ctx.fillStyle = '#f7d88b';
        ctx.beginPath();
        ctx.arc(mx, my - 27, 3, 0, Math.PI * 2);
        ctx.fill();
        return toB64(c);
      };

      res.map.map_city_own = makeMapCity(imgs.zig2, 184, '#2a5bd7', '#f7d88b', true);
      res.map.map_city_grand = makeMapCity(imgs.zig3, 194, '#2352c4', '#f2c96b', false);
      res.map.map_city_rival = makeMapCity(imgs.zig1, 162, '#b84230', '#e8c47a', false);
      res.map.map_city_town = makeMapCity(imgs.houses, 148, '#a66d2e', '#ebd19c', false);

      // map_shrine: Photorealistic Sacred Me Lapis Gate Sanctuary extracted from lapis_gate.png!
      {
        const lg = imgs.lapisGate;
        const c = document.createElement('canvas');
        c.width = 180;
        c.height = 175;
        const ctx = c.getContext('2d');
        ctx.imageSmoothingEnabled = true;
        ctx.imageSmoothingQuality = 'high';

        // Mystical lapis aura glow
        const g = ctx.createRadialGradient(90, 92, 10, 90, 92, 74);
        g.addColorStop(0, 'rgba(84, 174, 255, 0.52)');
        g.addColorStop(0.6, 'rgba(43, 86, 184, 0.22)');
        g.addColorStop(1, 'rgba(43, 86, 184, 0)');
        ctx.fillStyle = g;
        ctx.fillRect(0, 0, 180, 175);

        // Use full lapis_gate symmetrically as the Sacred Me Sanctuary Portal (both flanking mudbrick wings + twin lapis towers!)
        ctx.drawImage(lg, 14, 24, 152, 122);
        res.map.map_shrine = toB64(c);
      }

      // map_zagros: Sculpted multi-ridge ochre/sienna Zagros rock mesas & crags (matching concept-world-map.png!)
      {
        const w = 220, h = 160;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');

        const drawMountainPeak = (cx, by, rx, ry, hPeak, palettes) => {
          // Stratified stepped rocky ridges
          const layers = 7;
          for (let l = 0; l < layers; l++) {
            const t = l / (layers - 1);
            const curRx = rx * (1 - t * 0.76);
            const curRy = ry * (1 - t * 0.76);
            const curY = by - t * hPeak;
            const steps = 12;
            const pts = [];
            for (let i = 0; i < steps; i++) {
              const ang = (i / steps) * Math.PI * 2;
              const jag = 0.86 + Math.sin(i * 3.7 + l * 2.1) * 0.14;
              pts.push({
                x: cx + Math.cos(ang) * curRx * jag,
                y: curY + Math.sin(ang) * curRy * jag,
              });
            }
            // Cliff side skirt drop
            const drop = hPeak / layers + 7;
            // Left sunlit cliff face
            ctx.fillStyle = palettes.left;
            ctx.beginPath();
            ctx.moveTo(pts[6].x, pts[6].y);
            ctx.lineTo(pts[5].x, pts[5].y);
            ctx.lineTo(pts[4].x, pts[4].y);
            ctx.lineTo(pts[3].x, pts[3].y);
            ctx.lineTo(pts[3].x, pts[3].y + drop);
            ctx.lineTo(pts[4].x, pts[4].y + drop);
            ctx.lineTo(pts[5].x, pts[5].y + drop);
            ctx.lineTo(pts[6].x, pts[6].y + drop);
            ctx.closePath();
            ctx.fill();

            // Right shaded cliff face
            ctx.fillStyle = palettes.right;
            ctx.beginPath();
            ctx.moveTo(pts[3].x, pts[3].y);
            ctx.lineTo(pts[2].x, pts[2].y);
            ctx.lineTo(pts[1].x, pts[1].y);
            ctx.lineTo(pts[0].x, pts[0].y);
            ctx.lineTo(pts[0].x, pts[0].y + drop);
            ctx.lineTo(pts[1].x, pts[1].y + drop);
            ctx.lineTo(pts[2].x, pts[2].y + drop);
            ctx.lineTo(pts[3].x, pts[3].y + drop);
            ctx.closePath();
            ctx.fill();

            // Sunlit stratified plateau top
            ctx.fillStyle = l === layers - 1 ? palettes.peak : palettes.top;
            ctx.beginPath();
            ctx.moveTo(pts[0].x, pts[0].y);
            for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y);
            ctx.closePath();
            ctx.fill();

            // Crisp sandstone highlight rim
            ctx.strokeStyle = 'rgba(247, 224, 182, 0.32)';
            ctx.lineWidth = 1;
            ctx.stroke();
          }
        };

        const pal1 = { top: '#cfa06b', peak: '#e6c596', left: '#a87443', right: '#6e4524' };
        const pal2 = { top: '#bf8e5a', peak: '#dab483', left: '#966538', right: '#5e391c' };
        drawMountainPeak(78, 108, 62, 30, 52, pal2);
        drawMountainPeak(144, 114, 52, 26, 44, pal1);
        drawMountainPeak(108, 122, 56, 28, 62, pal1);
        res.map.map_zagros = toB64(c);
      }

      // map_cedar: Lush organic terraced Lebanese Cedar forest cluster
      {
        const w = 200, h = 175;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');

        // Highland mossy rock base tuft
        ctx.fillStyle = 'rgba(42, 66, 30, 0.55)';
        ctx.beginPath();
        ctx.ellipse(100, 140, 68, 22, 0, 0, Math.PI * 2);
        ctx.fill();

        const drawCedar = (cx, cy, sc) => {
          ctx.fillStyle = '#4e3018';
          ctx.fillRect(Math.round(cx - 3.5 * sc), Math.round(cy - 22 * sc), Math.round(7 * sc), Math.round(24 * sc));
          const tiers = [
            { y: -16, w: 38, h: 10 },
            { y: -26, w: 32, h: 9 },
            { y: -36, w: 25, h: 9 },
            { y: -45, w: 18, h: 8 },
            { y: -53, w: 11, h: 6 },
          ];
          for (const t of tiers) {
            const tw = t.w * sc;
            const th = t.h * sc;
            const ty = cy + t.y * sc;
            // Textured organic pine bough pixels
            for (let i = 0; i < 24; i++) {
              const u = (i / 23) * 2 - 1;
              const bx = cx + u * tw * 0.5;
              const by = ty + Math.abs(u) * 3.5 * sc + (rand() - 0.5) * 2;
              const isSunlit = u < 0.15;
              ctx.fillStyle = isSunlit ? (rand() > 0.4 ? '#4c8540' : '#65a34e') : (rand() > 0.4 ? '#234a26' : '#316132');
              ctx.fillRect(Math.round(bx - 2), Math.round(by), 4 + Math.floor(rand() * 3), Math.round(th * 0.72));
            }
          }
        };

        drawCedar(68, 128, 0.92);
        drawCedar(134, 128, 0.90);
        drawCedar(100, 144, 1.18);
        drawCedar(52, 144, 0.78);
        drawCedar(148, 144, 0.78);
        res.map.map_cedar = toB64(c);
      }

      // map_marsh_reeds: Organic lush golden-green Mesopotamian marsh reed island cluster
      {
        const w = 180, h = 130;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');

        // Turquoise ripple ring around islet
        ctx.strokeStyle = 'rgba(130, 218, 216, 0.45)';
        ctx.lineWidth = 3;
        ctx.beginPath();
        ctx.ellipse(90, 88, 62, 28, 0, 0, Math.PI * 2);
        ctx.stroke();

        ctx.fillStyle = '#4e6331';
        ctx.beginPath();
        ctx.ellipse(90, 86, 54, 24, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#6f8743';
        ctx.beginPath();
        ctx.ellipse(86, 82, 44, 19, 0, 0, Math.PI * 2);
        ctx.fill();

        for (let i = 0; i < 85; i++) {
          const ang = rand() * Math.PI * 2;
          const dist = Math.sqrt(rand());
          const rx = 90 + Math.cos(ang) * dist * 46;
          const ry = 84 + Math.sin(ang) * dist * 19;
          const rh = 16 + rand() * 24;
          const lean = (rx - 90) * 0.12 + (rand() - 0.5) * 4;
          ctx.strokeStyle = rand() > 0.45 ? '#4c752b' : '#7aa33e';
          ctx.lineWidth = 2.2;
          ctx.beginPath();
          ctx.moveTo(rx, ry);
          ctx.quadraticCurveTo(rx + lean * 0.5, ry - rh * 0.6, rx + lean, ry - rh);
          ctx.stroke();
          if (rand() > 0.52) {
            ctx.fillStyle = '#dfc874';
            ctx.fillRect(Math.round(rx + lean - 1), Math.round(ry - rh - 3), 3, 5);
          }
        }
        res.map.map_marsh_reeds = toB64(c);
      }

      // map_palm_cluster
      {
        const palmSrc = await loadImg('data:image/png;base64,' + res.city.palm_grove);
        const c = document.createElement('canvas');
        c.width = 140;
        c.height = 150;
        const ctx = c.getContext('2d');
        ctx.imageSmoothingEnabled = true;
        ctx.imageSmoothingQuality = 'high';
        ctx.drawImage(palmSrc, 0, 0, 140, 150);
        res.map.map_palm_cluster = toB64(c);
      }

      // map_river_boat
      {
        const w = 110, h = 100;
        const c = document.createElement('canvas');
        c.width = w;
        c.height = h;
        const ctx = c.getContext('2d');
        ctx.fillStyle = 'rgba(12, 34, 42, 0.45)';
        ctx.beginPath();
        ctx.ellipse(56, 76, 30, 10, 0.15, 0, Math.PI * 2);
        ctx.fill();
        ctx.strokeStyle = '#5c361a';
        ctx.lineWidth = 9;
        ctx.lineCap = 'round';
        ctx.beginPath();
        ctx.moveTo(26, 60);
        ctx.quadraticCurveTo(55, 84, 86, 60);
        ctx.stroke();
        ctx.strokeStyle = '#b57b42';
        ctx.lineWidth = 4;
        ctx.beginPath();
        ctx.moveTo(28, 59);
        ctx.quadraticCurveTo(55, 79, 84, 59);
        ctx.stroke();
        ctx.strokeStyle = '#472a13';
        ctx.lineWidth = 3;
        ctx.beginPath();
        ctx.moveTo(55, 70);
        ctx.lineTo(55, 22);
        ctx.stroke();
        ctx.fillStyle = '#f2e2be';
        ctx.beginPath();
        ctx.moveTo(40, 26);
        ctx.quadraticCurveTo(60, 22, 74, 28);
        ctx.quadraticCurveTo(80, 44, 72, 56);
        ctx.quadraticCurveTo(56, 52, 38, 54);
        ctx.quadraticCurveTo(44, 42, 40, 26);
        ctx.closePath();
        ctx.fill();
        ctx.strokeStyle = '#a88450';
        ctx.lineWidth = 1.5;
        ctx.stroke();
        ctx.strokeStyle = '#2b56b8';
        ctx.lineWidth = 3;
        ctx.beginPath();
        ctx.moveTo(42, 40);
        ctx.quadraticCurveTo(58, 38, 74, 42);
        ctx.stroke();
        res.map.map_river_boat = toB64(c);
      }

      return res;
    }, inputs);

    for (const [name, b64] of Object.entries(outputs.city)) {
      fs.writeFileSync(path.join(CITY_DIR, `${name}.png`), Buffer.from(b64, 'base64'));
      console.log(`Built city/${name}.png`);
    }
    for (const [name, b64] of Object.entries(outputs.map)) {
      fs.writeFileSync(path.join(MAP_DIR, `${name}.png`), Buffer.from(b64, 'base64'));
      console.log(`Built map/${name}.png`);
    }
  } finally {
    await browser.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
