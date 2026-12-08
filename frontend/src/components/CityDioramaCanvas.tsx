import { useEffect, useRef, useState } from 'react';
import { Application, Container, Graphics, Text, TextStyle } from 'pixi.js';
import type { City } from '../types';

interface Props {
  city: City;
  selectedBuilding: string;
  onSelectBuilding: (bldgId: string) => void;
}

const TILE_W = 46;
const TILE_H = 23;

interface DistrictSlot {
  id: string;
  label: string;
  gx: number;
  gy: number;
  gw: number;
  gd: number;
}

const DISTRICTS: DistrictSlot[] = [
  { id: 'ziggurat', label: 'Great Ziggurat', gx: 4.5, gy: 4.5, gw: 3.2, gd: 3.2 },
  { id: 'edubba', label: 'Edubba Tablet House', gx: 2.0, gy: 4.2, gw: 1.9, gd: 1.9 },
  { id: 'bronze_foundry', label: 'Bronze Foundry', gx: 2.0, gy: 6.7, gw: 1.9, gd: 1.9 },
  { id: 'brick_kiln', label: 'Brick Kiln', gx: 4.4, gy: 1.9, gw: 2.0, gd: 1.8 },
  { id: 'vault', label: 'Underground Vault', gx: 6.9, gy: 2.0, gw: 1.8, gd: 1.7 },
  { id: 'infirmary', label: 'Temple Infirmary', gx: 8.3, gy: 4.3, gw: 1.8, gd: 1.9 },
  { id: 'rampart', label: 'Mudbrick Rampart', gx: 2.0, gy: 1.9, gw: 1.9, gd: 1.8 },
  { id: 'canal_sluice', label: 'Canal Sluice', gx: 9.2, gy: 7.4, gw: 1.8, gd: 1.8 },
  { id: 'river_quay', label: 'River Quay', gx: 6.3, gy: 9.2, gw: 2.2, gd: 1.8 },
  { id: 'barley_terraces', label: 'Barley Terraces', gx: 10.6, gy: 9.6, gw: 2.6, gd: 2.6 },
  { id: 'bitumen_seep', label: 'Bitumen Seep', gx: 2.2, gy: 9.6, gw: 2.2, gd: 2.0 },
];

function iso(gx: number, gy: number, gz = 0): { x: number; y: number } {
  return {
    x: (gx - gy) * (TILE_W / 2),
    y: (gx + gy) * (TILE_H / 2) - gz,
  };
}

function lerpColor(c1: number, c2: number, t: number): number {
  const k = Math.max(0, Math.min(1, t));
  const r1 = (c1 >> 16) & 255, g1 = (c1 >> 8) & 255, b1 = c1 & 255;
  const r2 = (c2 >> 16) & 255, g2 = (c2 >> 8) & 255, b2 = c2 & 255;
  const r = Math.round(r1 + (r2 - r1) * k);
  const g = Math.round(g1 + (g2 - g1) * k);
  const b = Math.round(b1 + (b2 - b1) * k);
  return (r << 16) | (g << 8) | b;
}

function drawIsoBox(
  g: Graphics,
  gx: number,
  gy: number,
  gw: number,
  gd: number,
  gz: number,
  h: number,
  topCol: number,
  leftCol: number,
  rightCol: number,
  strokeCol = 0x2a1f16
) {
  const p0 = iso(gx, gy, gz + h);
  const p1 = iso(gx + gw, gy, gz + h);
  const p2 = iso(gx + gw, gy + gd, gz + h);
  const p3 = iso(gx, gy + gd, gz + h);

  const b1 = iso(gx + gw, gy, gz);
  const b2 = iso(gx + gw, gy + gd, gz);
  const b3 = iso(gx, gy + gd, gz);

  // Left face (south-west)
  g.poly([p3.x, p3.y, p2.x, p2.y, b2.x, b2.y, b3.x, b3.y])
    .fill(leftCol)
    .stroke({ width: 1, color: strokeCol, alpha: 0.45 });

  // Right face (south-east)
  g.poly([p1.x, p1.y, p2.x, p2.y, b2.x, b2.y, b1.x, b1.y])
    .fill(rightCol)
    .stroke({ width: 1, color: strokeCol, alpha: 0.45 });

  // Top face
  g.poly([p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y])
    .fill(topCol)
    .stroke({ width: 1, color: strokeCol, alpha: 0.35 });
}

function drawPalm(g: Graphics, gx: number, gy: number, gz = 0) {
  const base = iso(gx, gy, gz);
  const top = iso(gx, gy, gz + 18);
  g.moveTo(base.x, base.y).lineTo(top.x, top.y).stroke({ width: 3, color: 0x6f4b2c });
  const fronds = [
    [-11, -3], [11, -2], [-8, -9], [8, -9], [0, -12], [-9, 4], [9, 4],
  ];
  for (const [dx, dy] of fronds) {
    g.moveTo(top.x, top.y)
      .lineTo(top.x + dx, top.y + dy)
      .stroke({ width: 2.5, color: 0x4b772e });
  }
}

export function CityDioramaCanvas({ city, selectedBuilding, onSelectBuilding }: Props) {
  const hostRef = useRef<HTMLDivElement | null>(null);
  const [hovered, setHovered] = useState<string | null>(null);
  const cityRef = useRef(city);
  const selectedRef = useRef(selectedBuilding);
  const onSelectRef = useRef(onSelectBuilding);

  cityRef.current = city;
  selectedRef.current = selectedBuilding;
  onSelectRef.current = onSelectBuilding;

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;

    let destroyed = false;
    const app = new Application();

    const init = async () => {
      await app.init({
        resizeTo: host,
        backgroundColor: 0x161310,
        antialias: true,
        resolution: Math.min(window.devicePixelRatio || 1, 2),
        autoDensity: true,
      });
      if (destroyed) {
        app.destroy(true);
        return;
      }
      host.innerHTML = '';
      host.appendChild(app.canvas);

      const world = new Container();
      app.stage.addChild(world);

      const baseLayer = new Graphics();
      const buildingLayer = new Container();
      const animLayer = new Graphics();
      const labelLayer = new Container();

      world.addChild(baseLayer, buildingLayer, animLayer, labelLayer);

      const layout = () => {
        const w = app.screen.width;
        const h = app.screen.height;
        const scale = Math.min(w / 720, h / 480, 1.25);
        world.scale.set(Math.max(0.58, scale));
        world.position.set(w * 0.5, h * 0.14);
      };
      layout();

      const renderStaticScene = () => {
        const c = cityRef.current;
        const sel = selectedRef.current;

        baseLayer.clear();
        buildingLayer.removeChildren();
        labelLayer.removeChildren();

        // Raised Mesopotamian alluvial diorama slab (14 x 14)
        drawIsoBox(baseLayer, 0, 0, 14, 14, -22, 22, 0xd8b37b, 0x8f6239, 0x6f4a28, 0x3b2817);

        // Inner sunlit citadel courtyard tile
        drawIsoBox(baseLayer, 1.3, 1.3, 8.9, 7.6, 0, 2, 0xcfae77, 0xa8824e, 0x8c673b, 0x5c4226);

        // Winding Euphrates Silt-Teal Canal along south & east flank
        const canalColor = c.farming_mode === 'fallow_flush' ? 0x3f9da2 : 0x2e6f73;
        drawIsoBox(baseLayer, 0.2, 8.8, 13.6, 1.7, -3, 3, canalColor, 0x1f4f54, 0x183d42, 0x16393d);
        drawIsoBox(baseLayer, 10.2, 0.4, 1.5, 9.6, -3, 3, canalColor, 0x1f4f54, 0x183d42, 0x16393d);

        // Subtle desert dune texture on north-west rim
        drawIsoBox(baseLayer, 0.4, 0.4, 1.0, 2.2, 0, 4, 0xe2c48c, 0xc39f64, 0xa8824d, 0x735631);
        drawIsoBox(baseLayer, 0.5, 3.8, 0.8, 1.6, 0, 3, 0xe2c48c, 0xc39f64, 0xa8824d, 0x735631);

        // Citadel Mudbrick Rampart Perimeter Walls
        const wallH = 8 + Math.min(8, (c.buildings.rampart || 1) * 2);
        // Back walls (NW and NE)
        drawIsoBox(baseLayer, 1.3, 1.3, 8.8, 0.45, 2, wallH, 0xc89258, 0xa36e3b, 0x85562c);
        drawIsoBox(baseLayer, 1.3, 1.3, 0.45, 7.4, 2, wallH, 0xc89258, 0xa36e3b, 0x85562c);
        // Front walls with central South-East river gate gap
        drawIsoBox(baseLayer, 1.3, 8.4, 3.6, 0.45, 2, wallH, 0xc89258, 0xa36e3b, 0x85562c);
        drawIsoBox(baseLayer, 6.4, 8.4, 3.7, 0.45, 2, wallH, 0xc89258, 0xa36e3b, 0x85562c);
        // Lapis Lazuli Gate Towers flanking the quay entrance
        drawIsoBox(baseLayer, 4.9, 8.2, 0.65, 0.75, 2, wallH + 6, 0x3b6fd4, 0x1d3e8a, 0x142c66);
        drawIsoBox(baseLayer, 5.85, 8.2, 0.65, 0.75, 2, wallH + 6, 0x3b6fd4, 0x1d3e8a, 0x142c66);
        drawIsoBox(baseLayer, 4.9, 8.2, 1.6, 0.6, wallH + 5, 4, 0x3b6fd4, 0x1d3e8a, 0x142c66);

        // Date palm groves lining the canals
        const palms = [
          [1.0, 8.4], [3.5, 10.8], [8.8, 10.9], [10.0, 2.2], [10.0, 5.8], [12.2, 7.8], [12.4, 3.2],
        ];
        for (const [px, py] of palms) {
          drawPalm(baseLayer, px, py, 0);
        }

        // Render every clickable District in back-to-front painter's order (gx + gy ascending)
        const sorted = [...DISTRICTS].sort((a, b) => a.gx + a.gy - (b.gx + b.gy));

        for (const slot of sorted) {
          const g = new Graphics();
          g.eventMode = 'static';
          g.cursor = 'pointer';
          const lvl = c.buildings[slot.id] || 1;
          const isSel = sel === slot.id;

          if (isSel) {
            // Luminous gold selection pad
            drawIsoBox(g, slot.gx - 0.15, slot.gy - 0.15, slot.gw + 0.3, slot.gd + 0.3, 1.5, 2.5, 0xf2c96b, 0xd9a441, 0xa87a24, 0xf2c96b);
          }

          switch (slot.id) {
            case 'ziggurat': {
              const tiers = Math.min(7, Math.max(2, lvl + 1));
              for (let t = 0; t < tiers; t++) {
                const inset = t * 0.34;
                const w = Math.max(0.95, slot.gw - inset * 2);
                const d = Math.max(0.95, slot.gd - inset * 2);
                const isTop = t === tiers - 1;
                const topC = isTop ? 0x3b6fd4 : 0xd49d62;
                const leftC = isTop ? 0x1d3e8a : 0xad7640;
                const rightC = isTop ? 0x142c66 : 0x895a2e;
                drawIsoBox(g, slot.gx + inset, slot.gy + inset, w, d, 2 + t * 11, 11, topC, leftC, rightC);
              }
              // Monumental front staircase
              drawIsoBox(g, slot.gx + 1.15, slot.gy + slot.gd - 0.2, 0.9, 1.0, 2, 16, 0xdfb17a, 0xb8844c, 0x8d5e31);
              break;
            }
            case 'barley_terraces': {
              // 4 terraced plots visibly shifting from emerald barley to alkaline salt-crust based on live salinity!
              const saltTint = Math.min(1, c.salinity * 1.65);
              for (let ix = 0; ix < 2; ix++) {
                for (let iy = 0; iy < 2; iy++) {
                  const plotSalt = ix === 1 && iy === 1 ? Math.min(1, saltTint + 0.22) : saltTint;
                  const topCol =
                    c.farming_mode === 'fallow_flush'
                      ? 0x4b9398
                      : lerpColor(0x6e8f3d, 0xe8dfce, plotSalt);
                  drawIsoBox(
                    g,
                    slot.gx + ix * 1.35,
                    slot.gy + iy * 1.35,
                    1.15,
                    1.15,
                    0,
                    3 + Math.min(4, Math.floor(lvl / 2)),
                    topCol,
                    0x536b2c,
                    0x3e5120
                  );
                }
              }
              break;
            }
            case 'brick_kiln': {
              drawIsoBox(g, slot.gx, slot.gy, 1.7, 1.5, 2, 12 + lvl, 0xc37f4c, 0x995a30, 0x764321);
              drawIsoBox(g, slot.gx + 0.45, slot.gy + 0.35, 0.7, 0.7, 14 + lvl, 10, 0x8a4b2a, 0x6b371d, 0x4e2612);
              break;
            }
            case 'bronze_foundry': {
              drawIsoBox(g, slot.gx, slot.gy, 1.75, 1.65, 2, 13 + lvl, 0xb5804d, 0x8a5b32, 0x694220);
              drawIsoBox(g, slot.gx + 0.5, slot.gy + 0.5, 0.65, 0.65, 15 + lvl, 6, 0xe38b34, 0xb85820, 0x7c3412);
              break;
            }
            case 'bitumen_seep': {
              drawIsoBox(g, slot.gx, slot.gy, 2.0, 1.8, 0, 2, 0x24201e, 0x161311, 0x0f0d0c);
              drawIsoBox(g, slot.gx + 0.35, slot.gy + 0.35, 1.1, 0.9, 2, 2, 0x35302d, 0x1c1917, 0x110f0e);
              break;
            }
            case 'canal_sluice': {
              const gateLift = c.sluice_raised ? 9 : 3;
              drawIsoBox(g, slot.gx, slot.gy, 1.6, 1.5, 0, 10, 0xba8b58, 0x8e6338, 0x6f4a26);
              drawIsoBox(g, slot.gx + 0.35, slot.gy + 0.35, 0.9, 0.4, 8, gateLift, 0xd9a441, 0x9e7123, 0x755115);
              break;
            }
            case 'river_quay': {
              drawIsoBox(g, slot.gx, slot.gy, 2.0, 1.3, 0, 6, 0xcba16a, 0x9b7242, 0x7a572f);
              // Moored Dilmun Merchant Barge
              drawIsoBox(g, slot.gx + 0.4, slot.gy + 0.85, 1.3, 0.55, 2, 5, 0x8c562b, 0x5c3619, 0x452711);
              drawIsoBox(g, slot.gx + 0.7, slot.gy + 0.95, 0.45, 0.35, 7, 4, 0xd9a441, 0xa87624, 0x855a18);
              break;
            }
            case 'edubba': {
              drawIsoBox(g, slot.gx, slot.gy, 1.75, 1.7, 2, 13 + lvl, 0xcfa069, 0xa37341, 0x82582e);
              drawIsoBox(g, slot.gx + 0.25, slot.gy + 0.25, 1.25, 1.2, 15 + lvl, 4, 0x3b6fd4, 0x1d3e8a, 0x152e69);
              break;
            }
            case 'rampart': {
              drawIsoBox(g, slot.gx, slot.gy, 1.5, 1.5, 2, 18 + lvl * 2, 0xc89258, 0x9e6c3b, 0x7d5129);
              drawIsoBox(g, slot.gx + 0.3, slot.gy + 0.3, 0.9, 0.9, 20 + lvl * 2, 4, 0xd9a441, 0xa37426, 0x7a5519);
              break;
            }
            case 'vault': {
              drawIsoBox(g, slot.gx, slot.gy, 1.65, 1.5, 2, 9 + lvl, 0xa58966, 0x7d6447, 0x5f4a33);
              drawIsoBox(g, slot.gx + 0.4, slot.gy + 0.4, 0.8, 0.7, 11 + lvl, 3, 0x594a3b, 0x3c3127, 0x29211a);
              break;
            }
            case 'infirmary': {
              drawIsoBox(g, slot.gx, slot.gy, 1.65, 1.65, 2, 12 + lvl, 0xd2ac78, 0xa57c4b, 0x856137);
              drawIsoBox(g, slot.gx + 0.3, slot.gy + 0.3, 1.05, 1.05, 14 + lvl, 4, 0x4fa3a5, 0x2e6f73, 0x1f4f54);
              break;
            }
          }

          g.on('pointerover', () => setHovered(`${slot.label} (Lv ${lvl})`));
          g.on('pointerout', () => setHovered(null));
          g.on('pointertap', () => onSelectRef.current(slot.id));
          buildingLayer.addChild(g);

          // Crisp level badge cleanly elevated above the Ziggurat braziers / selected district
          if (isSel || slot.id === 'ziggurat') {
            const p = iso(slot.gx + slot.gw * 0.5, slot.gy + slot.gd * 0.5, slot.id === 'ziggurat' ? 44 + lvl * 11 : 34);
            const txt = new Text({
              text: `${slot.label} · Lv ${lvl}`,
              style: new TextStyle({
                fontFamily: 'Plus Jakarta Sans, sans-serif',
                fontSize: 12,
                fontWeight: '600',
                fill: isSel ? 0xf7d88b : 0xf4ebdd,
                stroke: { color: 0x161310, width: 3 },
              }),
            });
            txt.anchor.set(0.5, 1);
            txt.position.set(p.x, p.y - 6);
            labelLayer.addChild(txt);
          }
        }
      };

      renderStaticScene();

      // Animated ticker: flickering ziggurat braziers, gliding river barge, kiln smoke, canal sparkles
      let elapsed = 0;
      let lastKey = '';
      app.ticker.add((ticker) => {
        elapsed += ticker.deltaTime * 0.03;
        const c = cityRef.current;
        const key = `${c.id}|${selectedRef.current}|${c.farming_mode}|${c.sluice_raised}|${Math.round(c.salinity * 100)}|${JSON.stringify(c.buildings)}`;
        if (key !== lastKey) {
          lastKey = key;
          renderStaticScene();
        }

        animLayer.clear();

        // 1. Animated Ziggurat Golden Braziers
        const zLvl = c.buildings.ziggurat || 1;
        const tiers = Math.min(7, Math.max(2, zLvl + 1));
        const zTop = 2 + tiers * 11;
        const flicker = 3.5 + Math.sin(elapsed * 5.2) * 1.3;
        const brazierOffsets = [
          [5.4, 5.4],
          [6.8, 5.4],
          [5.4, 6.8],
          [6.8, 6.8],
        ];
        for (let i = 0; i < brazierOffsets.length; i++) {
          const [bx, by] = brazierOffsets[i];
          const p = iso(bx, by, zTop);
          animLayer.circle(p.x, p.y - 4, flicker + (i % 2) * 0.6).fill({ color: 0xffb347, alpha: 0.85 });
          animLayer.circle(p.x, p.y - 5, flicker * 0.45).fill({ color: 0xfff0b3, alpha: 0.95 });
        }

        // 2. Animated Euphrates Barge gliding along southern canal
        const bargeX = 1.0 + ((elapsed * 0.85) % 11.2);
        drawIsoBox(animLayer, bargeX, 9.3, 1.1, 0.42, 0.5, 3.5, 0x8a5429, 0x5c3619, 0x422510, 0x1c120a);
        drawIsoBox(animLayer, bargeX + 0.35, 9.38, 0.4, 0.25, 4, 3, 0xd9a441, 0xa87624, 0x7a5415);

        // 3. Canal water glints
        for (let i = 0; i < 6; i++) {
          const wx = 1.2 + ((i * 2.1 + elapsed * 0.6) % 11.5);
          const wp = iso(wx, 9.5 + (i % 2) * 0.4, 0.5);
          animLayer.rect(wp.x - 5, wp.y, 10, 1.5).fill({ color: 0x89d6d8, alpha: 0.45 });
        }

        // 4. Brick Kiln smoke puff
        const smokeOffset = (elapsed * 12) % 24;
        const sp = iso(5.2, 2.5, 25 + (c.buildings.brick_kiln || 1) + smokeOffset);
        animLayer.circle(sp.x + Math.sin(elapsed * 2) * 3, sp.y, 4 + smokeOffset * 0.18).fill({
          color: 0xd9cbb8,
          alpha: Math.max(0, 0.42 - smokeOffset * 0.017),
        });
      });

      const onResize = () => layout();
      window.addEventListener('resize', onResize);
      return () => {
        window.removeEventListener('resize', onResize);
      };
    };

    let cleanupResize: (() => void) | undefined;
    init().then((fn) => {
      cleanupResize = fn;
    });

    return () => {
      destroyed = true;
      cleanupResize?.();
      try {
        app.destroy(true, { children: true });
      } catch {
        // ignore if destroyed before init completed
      }
    };
  }, []);

  return (
    <div className="canvas-stage">
      <div ref={hostRef} className="pixi-host" />
      <div className="canvas-hint-bar">
        <span>{hovered ? hovered : 'Click any district on the isometric diorama to inspect or upgrade'}</span>
        <span>
          Flow {Math.round(city.rates.effective_canal_flow)} · Salinity {(city.salinity * 100).toFixed(1)}%
        </span>
      </div>
    </div>
  );
}
