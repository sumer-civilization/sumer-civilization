import { useEffect, useRef, useState } from 'react';
import { Application, Assets, Container, Graphics, Sprite, Text, TextStyle, Texture } from 'pixi.js';
import type { MapTile } from '../types';

interface Props {
  tiles: MapTile[];
  playerCityId: string;
  selectedTile: MapTile | null;
  onSelectTile: (tile: MapTile) => void;
}

const HEX_W = 40;
const HEX_H = 22;

const MAP_SPRITE_PATHS: Record<string, string> = {
  city_own: '/assets/sprites/map/map_city_own.png',
  city_grand: '/assets/sprites/map/map_city_grand.png',
  city_rival: '/assets/sprites/map/map_city_rival.png',
  city_town: '/assets/sprites/map/map_city_town.png',
  shrine: '/assets/sprites/map/map_shrine.png',
  zagros: '/assets/sprites/map/map_zagros.png',
  cedar: '/assets/sprites/map/map_cedar.png',
  marsh_reeds: '/assets/sprites/map/map_marsh_reeds.png',
  palm_cluster: '/assets/sprites/map/map_palm_cluster.png',
  river_boat: '/assets/sprites/map/map_river_boat.png',
};

function tileCenter(q: number, r: number, elevation: number): { x: number; y: number } {
  return {
    x: (q - r) * (HEX_W * 0.5),
    y: (q + r) * (HEX_H * 0.5) - elevation * 2.4,
  };
}

function hash2d(q: number, r: number): number {
  const n = Math.sin(q * 127.1 + r * 311.7) * 43758.5453123;
  return n - Math.floor(n);
}

/**
 * Pre-bakes the entire Two-Rivers Basin terrain onto a crisp high-resolution offscreen canvas:
 * textured parchment-desert dunes, irrigated canal-grid alluvial tiles, carved riverbanks,
 * multi-layered turquoise Tigris/Euphrates & Persian Gulf water, and highland foothills.
 */
function bakeBasinTerrain(tiles: MapTile[]): {
  texture: Texture;
  minX: number;
  minY: number;
  riverPaths: { x: number; y: number }[][];
} {
  if (tiles.length === 0) {
    return { texture: Texture.EMPTY, minX: 0, minY: 0, riverPaths: [] };
  }

  let minX = Infinity;
  let maxX = -Infinity;
  let minY = Infinity;
  let maxY = -Infinity;
  const tileLookup = new Map<string, MapTile>();

  for (const t of tiles) {
    tileLookup.set(`${t.q},${t.r}`, t);
    const c = tileCenter(t.q, t.r, t.elevation);
    if (c.x - HEX_W < minX) minX = c.x - HEX_W;
    if (c.x + HEX_W > maxX) maxX = c.x + HEX_W;
    if (c.y - HEX_H * 2 < minY) minY = c.y - HEX_H * 2;
    if (c.y + HEX_H * 2 > maxY) maxY = c.y + HEX_H * 2;
  }

  const pad = 48;
  minX = Math.floor(minX - pad);
  minY = Math.floor(minY - pad);
  const W = Math.ceil(maxX - minX + pad);
  const H = Math.ceil(maxY - minY + pad);

  const canvas = document.createElement('canvas');
  canvas.width = W;
  canvas.height = H;
  const ctx = canvas.getContext('2d')!;

  // Painter's order sort: back-to-front (q + r ascending)
  const sorted = [...tiles].sort((a, b) => a.q + a.r - (b.q + b.r) || a.q - b.q);

  const isWater = (t?: MapTile) => !!t && (t.is_flooded || t.kind === 'river' || t.kind === 'gulf_sea');

  for (const t of sorted) {
    const c = tileCenter(t.q, t.r, t.elevation);
    const cx = c.x - minX;
    const cy = c.y - minY;
    const hVal = hash2d(t.q, t.r);
    const hVal2 = hash2d(t.q + 19, t.r + 37);

    const top = { x: cx, y: cy - HEX_H * 0.5 };
    const right = { x: cx + HEX_W * 0.5, y: cy };
    const bottom = { x: cx, y: cy + HEX_H * 0.5 };
    const left = { x: cx - HEX_W * 0.5, y: cy };

    const waterTile = isWater(t);
    const skirtDepth = waterTile ? 4 : 7 + t.elevation * 2.2;

    // 1. Isometric tile earth bevel / cliff skirt (gives carved riverbanks & raised Zagros highlands!)
    const swN = tileLookup.get(`${t.q},${t.r + 1}`);
    const seN = tileLookup.get(`${t.q + 1},${t.r}`);
    const needsLeftSkirt = !swN || swN.elevation < t.elevation || isWater(swN);
    const needsRightSkirt = !seN || seN.elevation < t.elevation || isWater(seN);

    if (needsLeftSkirt) {
      ctx.fillStyle = t.kind === 'foothills' ? '#7b5431' : t.kind === 'cedar_forest' ? '#58442a' : '#966d42';
      ctx.beginPath();
      ctx.moveTo(left.x, left.y);
      ctx.lineTo(bottom.x, bottom.y);
      ctx.lineTo(bottom.x, bottom.y + skirtDepth);
      ctx.lineTo(left.x, left.y + skirtDepth);
      ctx.closePath();
      ctx.fill();
    }
    if (needsRightSkirt) {
      ctx.fillStyle = t.kind === 'foothills' ? '#5e3d21' : t.kind === 'cedar_forest' ? '#43321e' : '#73512e';
      ctx.beginPath();
      ctx.moveTo(bottom.x, bottom.y);
      ctx.lineTo(right.x, right.y);
      ctx.lineTo(right.x, right.y + skirtDepth);
      ctx.lineTo(bottom.x, bottom.y + skirtDepth);
      ctx.closePath();
      ctx.fill();
    }

    // 2. Tile base biome fill (warm sunlit Mesopotamian cartographic palette matching concept-world-map.png!)
    let fillCol = '#dec18c';
    if (t.is_flooded) {
      fillCol = '#287684';
    } else {
      switch (t.kind) {
        case 'river':
          fillCol = hVal > 0.5 ? '#2d8289' : '#348c92';
          break;
        case 'gulf_sea':
          fillCol = t.r > 32 ? '#1b5569' : '#23687a';
          break;
        case 'alluvial': {
          const lushness = Math.max(0, 1 - t.salinity * 2.5);
          fillCol = lushness > 0.72 ? (hVal > 0.5 ? '#7c9c45' : '#89a74c') : '#9aa454';
          break;
        }
        case 'marsh':
          fillCol = hVal > 0.45 ? '#357b7c' : '#408784';
          break;
        case 'cedar_forest':
          fillCol = hVal > 0.5 ? '#55753d' : '#496834';
          break;
        case 'foothills':
          fillCol = hVal > 0.5 ? '#b98856' : '#a87848';
          break;
        case 'me_shrine':
          fillCol = '#688a4b';
          break;
        case 'city_site':
          fillCol = '#cfa76b';
          break;
        default: // desert parchment-sand
          fillCol = hVal < 0.33 ? '#e4c794' : hVal < 0.66 ? '#dcbb84' : '#d4b078';
          break;
      }
    }

    ctx.beginPath();
    ctx.moveTo(top.x, top.y);
    ctx.lineTo(right.x, right.y);
    ctx.lineTo(bottom.x, bottom.y);
    ctx.lineTo(left.x, left.y);
    ctx.closePath();
    ctx.fillStyle = fillCol;
    ctx.fill();

    // 3. Rich per-biome surface detail clipped to tile diamond
    ctx.save();
    ctx.clip();

    if (t.kind === 'desert') {
      // Organic sparse parchment-desert crescent dunes, wind ripples & occasional sandstone outcrops
      if (hVal > 0.68) {
        const dScale = 0.75 + hVal2 * 0.5;
        ctx.fillStyle = 'rgba(255, 241, 206, 0.32)';
        ctx.beginPath();
        ctx.ellipse(cx - 3 + (hVal2 - 0.5) * 8, cy - 1.5, 12 * dScale, 4.2 * dScale, -0.24, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = 'rgba(136, 94, 46, 0.24)';
        ctx.beginPath();
        ctx.ellipse(cx + 1 + (hVal2 - 0.5) * 8, cy + 1.8, 10 * dScale, 2.8 * dScale, -0.24, 0, Math.PI * 2);
        ctx.fill();
      } else if (hVal < 0.14) {
        // Tiny warm ochre sandstone desert rock mesa tuft
        ctx.fillStyle = '#9c6e3f';
        ctx.beginPath();
        ctx.ellipse(cx + (hVal2 - 0.5) * 8, cy + 1, 5.5, 2.6, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#cfa06b';
        ctx.beginPath();
        ctx.ellipse(cx - 0.8 + (hVal2 - 0.5) * 8, cy - 0.4, 3.8, 1.8, 0, 0, Math.PI * 2);
        ctx.fill();
      }
      // Subtle parchment stipple grain
      ctx.fillStyle = hVal2 > 0.5 ? 'rgba(255, 244, 214, 0.16)' : 'rgba(116, 78, 38, 0.14)';
      ctx.fillRect(Math.round(cx + (hVal - 0.5) * 18), Math.round(cy + (hVal2 - 0.5) * 8), 2, 1);
    } else if (t.kind === 'alluvial' && !t.is_flooded) {
      // Iconic Mesopotamian criss-crossing irrigation canal grid & rectangular barley crop patches!
      ctx.fillStyle = hVal > 0.5 ? 'rgba(92, 128, 38, 0.45)' : 'rgba(138, 166, 64, 0.42)';
      ctx.fillRect(cx - 10, cy - 5, 9, 4);
      ctx.fillStyle = 'rgba(164, 178, 72, 0.32)';
      ctx.fillRect(cx + 1, cy - 1, 9, 4);

      // Narrow turquoise irrigation feeder canals splitting the tile along isometric axes
      ctx.strokeStyle = 'rgba(58, 152, 158, 0.72)';
      ctx.lineWidth = 1.6;
      ctx.beginPath();
      ctx.moveTo((top.x + left.x) * 0.5, (top.y + left.y) * 0.5);
      ctx.lineTo((bottom.x + right.x) * 0.5, (bottom.y + right.y) * 0.5);
      if (hVal2 > 0.32) {
        ctx.moveTo((top.x + right.x) * 0.5, (top.y + right.y) * 0.5);
        ctx.lineTo((bottom.x + left.x) * 0.5, (bottom.y + left.y) * 0.5);
      }
      ctx.stroke();

      // Sunlit mud bund highlight beside irrigation channel
      ctx.strokeStyle = 'rgba(222, 196, 138, 0.35)';
      ctx.lineWidth = 0.8;
      ctx.beginPath();
      ctx.moveTo((top.x + left.x) * 0.5 + 1.5, (top.y + left.y) * 0.5);
      ctx.lineTo((bottom.x + right.x) * 0.5 + 1.5, (bottom.y + right.y) * 0.5);
      ctx.stroke();
    } else if (t.kind === 'river' || t.kind === 'gulf_sea' || t.is_flooded) {
      // Multi-layered turquoise water depth + carved earthen NW/NE riverbank rim when adjacent to dry land!
      const nwN = tileLookup.get(`${t.q},${t.r - 1}`);
      const neN = tileLookup.get(`${t.q - 1},${t.r}`);
      if (nwN && !isWater(nwN)) {
        // Carved bank shadow + warm tan rim on upper-right edge
        ctx.strokeStyle = '#9e7346';
        ctx.lineWidth = 3.2;
        ctx.beginPath();
        ctx.moveTo(top.x, top.y);
        ctx.lineTo(right.x, right.y);
        ctx.stroke();
        ctx.strokeStyle = 'rgba(195, 244, 244, 0.42)';
        ctx.lineWidth = 1.2;
        ctx.beginPath();
        ctx.moveTo(top.x - 1, top.y + 3);
        ctx.lineTo(right.x - 3, right.y + 1);
        ctx.stroke();
      }
      if (neN && !isWater(neN)) {
        ctx.strokeStyle = '#b48653';
        ctx.lineWidth = 3.2;
        ctx.beginPath();
        ctx.moveTo(top.x, top.y);
        ctx.lineTo(left.x, left.y);
        ctx.stroke();
        ctx.strokeStyle = 'rgba(195, 244, 244, 0.42)';
        ctx.lineWidth = 1.2;
        ctx.beginPath();
        ctx.moveTo(top.x + 1, top.y + 3);
        ctx.lineTo(left.x + 3, left.y + 1);
        ctx.stroke();
      }

      // Subtle sunlit wave shimmer dashes
      ctx.strokeStyle = t.kind === 'gulf_sea' ? 'rgba(130, 212, 224, 0.28)' : 'rgba(166, 236, 236, 0.38)';
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      ctx.moveTo(cx - 6, cy - 1 + hVal * 3);
      ctx.lineTo(cx + 5, cy - 1 + hVal * 3);
      ctx.stroke();
    } else if (t.kind === 'marsh') {
      // Shallow marsh delta pool glints
      ctx.fillStyle = 'rgba(92, 168, 162, 0.35)';
      ctx.beginPath();
      ctx.ellipse(cx, cy + 1, 11, 4.5, 0, 0, Math.PI * 2);
      ctx.fill();
    } else if (t.kind === 'city_site') {
      // Warm paved sandstone city foundation pad
      ctx.fillStyle = 'rgba(242, 216, 166, 0.45)';
      ctx.beginPath();
      ctx.ellipse(cx, cy, 13, 6.5, 0, 0, Math.PI * 2);
      ctx.fill();
    }
    ctx.restore();

    // Subtle crisp cartographic grid outline (delicate warm umber matching concept-world-map.png!)
    ctx.beginPath();
    ctx.moveTo(top.x, top.y);
    ctx.lineTo(right.x, right.y);
    ctx.lineTo(bottom.x, bottom.y);
    ctx.lineTo(left.x, left.y);
    ctx.closePath();
    ctx.strokeStyle = waterTile ? 'rgba(14, 48, 56, 0.28)' : 'rgba(84, 56, 28, 0.24)';
    ctx.lineWidth = 0.75;
    ctx.stroke();
  }

  // Build two river boat paths from actual river tiles (west branch Euphrates & east branch Tigris)
  const byRow = new Map<number, MapTile[]>();
  for (const t of tiles) {
    if (t.kind === 'river') {
      const list = byRow.get(t.r) || [];
      list.push(t);
      byRow.set(t.r, list);
    }
  }
  const westBranch: { x: number; y: number }[] = [];
  const eastBranch: { x: number; y: number }[] = [];
  const rows = [...byRow.keys()].sort((a, b) => a - b);
  for (const r of rows) {
    const rowTiles = (byRow.get(r) || []).sort((a, b) => a.q - b.q);
    if (rowTiles.length > 0) {
      const first = rowTiles[0];
      westBranch.push(tileCenter(first.q, first.r, first.elevation));
      const last = rowTiles[rowTiles.length - 1];
      if (last.q - first.q >= 2) {
        eastBranch.push(tileCenter(last.q, last.r, last.elevation));
      }
    }
  }

  return {
    texture: Texture.from(canvas),
    minX,
    minY,
    riverPaths: [westBranch, eastBranch].filter((p) => p.length >= 4),
  };
}

interface LabelCandidate {
  id: string;
  text: string;
  anchorX: number;
  anchorY: number;
  priority: number;
  kind: 'own' | 'city' | 'shrine' | 'landmark';
}

interface PlacedBox {
  x1: number;
  y1: number;
  x2: number;
  y2: number;
}

function boxesOverlap(a: PlacedBox, b: PlacedBox, margin = 5): boolean {
  return !(a.x2 + margin < b.x1 || a.x1 - margin > b.x2 || a.y2 + margin < b.y1 || a.y1 - margin > b.y2);
}

const HISTORIC_CITIES = new Set(['Nippur (Ekur)', 'Uruk', 'Ur', 'Lagash', 'Kish', 'Eridu', 'Sippar', 'Shuruppak', 'Umma']);

export function WorldMapCanvas({ tiles, playerCityId, selectedTile, onSelectTile }: Props) {
  const hostRef = useRef<HTMLDivElement | null>(null);
  const [zoom, setZoom] = useState(1.05);
  const tilesRef = useRef(tiles);
  const selRef = useRef(selectedTile);
  const playerCityRef = useRef(playerCityId);
  const onSelectRef = useRef(onSelectTile);
  const worldRef = useRef<Container | null>(null);

  tilesRef.current = tiles;
  selRef.current = selectedTile;
  playerCityRef.current = playerCityId;
  onSelectRef.current = onSelectTile;

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;
    let destroyed = false;
    const app = new Application();
    let bakedTerrainTex: Texture | null = null;

    const init = async () => {
      await app.init({
        resizeTo: host,
        backgroundAlpha: 0,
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

      // Load all map sprites concurrently
      const textures: Record<string, Texture> = {};
      await Promise.all(
        Object.entries(MAP_SPRITE_PATHS).map(async ([k, url]) => {
          try {
            textures[k] = await Assets.load(url);
          } catch {
            // graceful fallback
          }
        })
      );
      if (destroyed) {
        app.destroy(true);
        return;
      }

      const bgG = new Graphics();
      const world = new Container();
      const vignetteG = new Graphics();
      worldRef.current = world;
      app.stage.addChild(bgG, world, vignetteG);

      const terrainLayer = new Container();
      const featuresLayer = new Container();
      featuresLayer.sortableChildren = true;
      const animLayer = new Container();
      const animG = new Graphics();
      const selectG = new Graphics();
      const labelLayer = new Container();
      world.addChild(terrainLayer, animG, animLayer, featuresLayer, selectG, labelLayer);

      const drawFrameChrome = () => {
        bgG.clear();
        vignetteG.clear();
      };
      drawFrameChrome();

      // Frame the whole fertile Sumerian heartland (blended between player capital and central Tigris-Euphrates plain)
      const centerCamera = () => {
        const playerTile = tilesRef.current.find((t) => t.city_id === playerCityRef.current);
        const heartTile = tilesRef.current.find((t) => t.landmark_name?.includes('Nippur')) || { q: 16, r: 16, elevation: 2 };
        const targetQ = playerTile ? playerTile.q * 0.4 + heartTile.q * 0.6 : 16;
        const targetR = playerTile ? playerTile.r * 0.4 + heartTile.r * 0.6 + 2.0 : 17;
        const fc = tileCenter(targetQ, targetR, 2);
        const initZoom = 1.05;
        world.scale.set(initZoom);
        world.position.set(app.screen.width * 0.5 - fc.x * initZoom, app.screen.height * 0.5 - fc.y * initZoom);
      };
      centerCamera();

      let riverPaths: { x: number; y: number }[][] = [];
      let boatSprites: { sp: Sprite; pathIdx: number; phase: number; speed: number }[] = [];
      let shrineCoords: { x: number; y: number }[] = [];
      let riverSparkles: { x: number; y: number; phase: number }[] = [];

      const drawSelection = () => {
        selectG.clear();
        const sel = selRef.current;
        if (!sel) return;
        const c = tileCenter(sel.q, sel.r, sel.elevation);
        selectG
          .poly([c.x, c.y - HEX_H * 0.5, c.x + HEX_W * 0.5, c.y, c.x, c.y + HEX_H * 0.5, c.x - HEX_W * 0.5, c.y])
          .fill({ color: 0xf7d88b, alpha: 0.22 })
          .stroke({ width: 2.4, color: 0xf7d88b, alpha: 0.98 });
      };

      const rebuildWorld = () => {
        const curTiles = tilesRef.current;
        if (curTiles.length === 0) return;

        // 1. Bake rich textured terrain canvas
        terrainLayer.removeChildren();
        if (bakedTerrainTex) {
          bakedTerrainTex.destroy(true);
          bakedTerrainTex = null;
        }
        const baked = bakeBasinTerrain(curTiles);
        bakedTerrainTex = baked.texture;
        riverPaths = baked.riverPaths;
        const tSprite = new Sprite(baked.texture);
        tSprite.position.set(baked.minX, baked.minY);
        terrainLayer.addChild(tSprite);

        // 2. Place biome sprites (Zagros mountains, Cedar forests, Marsh reeds, Palm oases, Shrines, Cities)
        featuresLayer.removeChildren();
        labelLayer.removeChildren();
        animLayer.removeChildren();
        boatSprites = [];
        shrineCoords = [];
        riverSparkles = [];

        const labelCandidates: LabelCandidate[] = [];
        const sorted = [...curTiles].sort((a, b) => a.q + a.r - (b.q + b.r));

        const placeFeature = (texKey: string, x: number, y: number, targetW: number, anchorY: number, zIdx: number, alpha = 1) => {
          const tex = textures[texKey];
          if (!tex) return;
          const sp = new Sprite(tex);
          sp.anchor.set(0.5, anchorY);
          sp.scale.set(targetW / tex.width);
          sp.position.set(x, y);
          sp.zIndex = zIdx;
          sp.alpha = alpha;
          featuresLayer.addChild(sp);
        };

        for (const t of sorted) {
          const c = tileCenter(t.q, t.r, t.elevation);
          const hv = hash2d(t.q, t.r);
          const zIdx = t.q + t.r;

          if (t.kind === 'river' && hv > 0.65) {
            riverSparkles.push({ x: c.x, y: c.y, phase: hv * 12 });
          }

          if (t.kind === 'city_site') {
            const isOwn = t.city_id === playerCityRef.current;
            const isNippur = !!t.landmark_name?.includes('Nippur');
            const isHistoric = !!t.landmark_name && HISTORIC_CITIES.has(t.landmark_name);

            // Soft ground shadow beneath city
            const sh = new Graphics();
            sh.ellipse(c.x + 2, c.y + 3, isOwn || isNippur ? 22 : 18, 9).fill({ color: 0x1e1207, alpha: 0.36 });
            sh.zIndex = zIdx - 0.1;
            featuresLayer.addChild(sh);

            if (isOwn) {
              // Radiant golden territory aura ring around player's capital
              const aura = new Graphics();
              aura.ellipse(c.x, c.y + 1, 24, 12).stroke({ width: 2, color: 0xf7d88b, alpha: 0.85 });
              aura.zIndex = zIdx - 0.05;
              featuresLayer.addChild(aura);
              placeFeature('city_own', c.x, c.y + 5, 56, 0.84, zIdx + 0.5);
            } else if (isNippur) {
              placeFeature('city_grand', c.x, c.y + 5, 58, 0.84, zIdx + 0.45);
            } else if (isHistoric) {
              placeFeature('city_rival', c.x, c.y + 5, 48, 0.84, zIdx + 0.4);
            } else {
              placeFeature('city_town', c.x, c.y + 5, 44, 0.84, zIdx + 0.35);
            }

            if (t.landmark_name) {
              labelCandidates.push({
                id: `city-${t.q}-${t.r}`,
                text: isOwn ? `${t.landmark_name} (You)` : t.landmark_name,
                anchorX: c.x,
                anchorY: c.y,
                priority: isOwn ? 100 : isNippur ? 90 : isHistoric ? 75 : 55,
                kind: isOwn ? 'own' : 'city',
              });
            }
          } else if (t.kind === 'me_shrine') {
            shrineCoords.push({ x: c.x, y: c.y - 6 });
            placeFeature('shrine', c.x, c.y + 4, 38, 0.82, zIdx + 0.35);
            labelCandidates.push({
              id: `shrine-${t.q}-${t.r}`,
              text: t.landmark_name || 'Sacred Me',
              anchorX: c.x,
              anchorY: c.y,
              priority: 68,
              kind: 'shrine',
            });
          } else {
            // Rich natural biome props (with deterministic density so the map breathes cleanly!)
            if (t.kind === 'foothills' && (hv > 0.38 || t.landmark_name)) {
              placeFeature('zagros', c.x, c.y + 5, 36 + hv * 12, 0.78, zIdx + 0.15);
            } else if (t.kind === 'cedar_forest' && (hv > 0.24 || t.landmark_name)) {
              placeFeature('cedar', c.x, c.y + 5, 34 + hv * 10, 0.82, zIdx + 0.15);
            } else if (t.kind === 'marsh' && hv > 0.25) {
              placeFeature('marsh_reeds', c.x, c.y + 4, 30 + hv * 8, 0.76, zIdx + 0.12);
            } else if (t.kind === 'alluvial' && !t.is_flooded && hv > 0.76) {
              placeFeature('palm_cluster', c.x, c.y + 4, 24 + (hv - 0.76) * 26, 0.85, zIdx + 0.12);
            }

            // Mythic non-city landmarks (Dilmun Maritime Gate, Elamite Tin Pass, Humbaba's Cedar Grove)
            if (t.landmark_name && t.landmark_name.length > 0) {
              const marker = new Graphics();
              marker
                .circle(c.x, c.y - 3, 5)
                .fill(0xe6b54c)
                .stroke({ width: 1.5, color: 0x17120d });
              marker.zIndex = zIdx + 0.3;
              featuresLayer.addChild(marker);

              labelCandidates.push({
                id: `lm-${t.q}-${t.r}`,
                text: t.landmark_name,
                anchorX: c.x,
                anchorY: c.y,
                priority: 62,
                kind: 'landmark',
              });
            }
          }
        }

        // 3. Spawn animated miniature Sumerian sailboats along Tigris & Euphrates
        if (textures.river_boat && riverPaths.length > 0) {
          const configs = [
            { pathIdx: 0, phase: 0.12, speed: 0.018 },
            { pathIdx: 0, phase: 0.62, speed: 0.015 },
            { pathIdx: Math.min(1, riverPaths.length - 1), phase: 0.35, speed: 0.017 },
            { pathIdx: Math.min(1, riverPaths.length - 1), phase: 0.80, speed: 0.016 },
          ];
          for (const cfg of configs) {
            const sp = new Sprite(textures.river_boat);
            sp.anchor.set(0.5, 0.78);
            sp.scale.set(22 / textures.river_boat.width);
            animLayer.addChild(sp);
            boatSprites.push({ sp, ...cfg });
          }
        }

        // 4. CLEAN PILL LABELS WITH ZERO OVERLAP (2D bounding-box collision solver!)
        labelCandidates.sort((a, b) => b.priority - a.priority);
        const placedBoxes: PlacedBox[] = [];

        // Candidate offsets tested in order of visual neatness (below, above, staggered diagonals, wider wings)
        const candidateOffsets: [number, number][] = [
          [0, 17],
          [0, -33],
          [38, 14],
          [-38, 14],
          [42, -26],
          [-42, -26],
          [0, 34],
          [0, -50],
          [66, 0],
          [-66, 0],
          [56, 28],
          [-56, 28],
          [56, -42],
          [-56, -42],
          [0, 52],
          [0, -68],
          [88, 18],
          [-88, 18],
          [88, -22],
          [-88, -22],
        ];

        for (const cand of labelCandidates) {
          const isOwn = cand.kind === 'own';
          const isShrine = cand.kind === 'shrine';
          const isLandmark = cand.kind === 'landmark';

          const txt = new Text({
            text: cand.text,
            style: new TextStyle({
              fontFamily: 'Plus Jakarta Sans, sans-serif',
              fontSize: isOwn ? 10.5 : 9.5,
              fontWeight: isOwn ? '700' : '600',
              fill: isOwn ? 0xfce19c : isShrine ? 0xb4dcff : isLandmark ? 0xf0cf88 : 0xf4ebdd,
            }),
          });
          txt.anchor.set(0.5, 0.5);

          const padX = 11;
          const dotSpace = 7;
          const pw = txt.width + padX * 2 + dotSpace;
          const ph = isOwn ? 20 : 18;

          let bestX = cand.anchorX;
          let bestY = cand.anchorY + 17;
          let found = false;

          for (const [ox, oy] of candidateOffsets) {
            const cx = cand.anchorX + ox;
            const cy = cand.anchorY + oy;
            const box: PlacedBox = {
              x1: cx - pw * 0.5,
              y1: cy - ph * 0.5,
              x2: cx + pw * 0.5,
              y2: cy + ph * 0.5,
            };
            if (!placedBoxes.some((pb) => boxesOverlap(box, pb, 5))) {
              bestX = cx;
              bestY = cy;
              placedBoxes.push(box);
              found = true;
              break;
            }
          }

          if (!found) {
            // Guaranteed fallback spiral further outward if ultra-crowded
            for (let step = 1; step <= 8 && !found; step++) {
              const oy = step % 2 === 0 ? 18 + step * 11 : -34 - step * 11;
              const ox = ((step % 3) - 1) * 44;
              const cx = cand.anchorX + ox;
              const cy = cand.anchorY + oy;
              const box: PlacedBox = { x1: cx - pw * 0.5, y1: cy - ph * 0.5, x2: cx + pw * 0.5, y2: cy + ph * 0.5 };
              if (!placedBoxes.some((pb) => boxesOverlap(box, pb, 4))) {
                bestX = cx;
                bestY = cy;
                placedBoxes.push(box);
                found = true;
              }
            }
          }

          const pillGroup = new Container();

          // Subtle leader connector if label was nudged away from its default base position
          const distFromBase = Math.hypot(bestX - cand.anchorX, bestY - (cand.anchorY + 10));
          if (distFromBase > 24) {
            const leader = new Graphics();
            leader
              .moveTo(cand.anchorX, cand.anchorY + 2)
              .lineTo(bestX, bestY)
              .stroke({
                width: 1,
                color: isOwn ? 0xf7d88b : isShrine ? 0x62b6ff : 0xc89258,
                alpha: 0.6,
              });
            pillGroup.addChild(leader);
          }

          const pillBg = new Graphics();
          const borderCol = isOwn ? 0xf2c96b : isShrine ? 0x5ca6f5 : isLandmark ? 0xd9a441 : 0xb58652;
          const fillCol = isOwn ? 0x1c150c : isShrine ? 0x111a2b : 0x17120e;

          pillBg
            .roundRect(bestX - pw * 0.5, bestY - ph * 0.5, pw, ph, ph * 0.5)
            .fill({ color: fillCol, alpha: 0.9 })
            .stroke({ width: isOwn ? 1.4 : 1.0, color: borderCol, alpha: 0.92 });

          // Crisp colored indicator dot inside left side of pill
          const dotCol = isOwn ? 0xf7d88b : isShrine ? 0x69b8ff : isLandmark ? 0xe5b149 : 0xc95842;
          pillBg.circle(bestX - pw * 0.5 + 8.5, bestY, 2.7).fill(dotCol);

          txt.position.set(bestX + 4, bestY);
          pillGroup.addChild(pillBg, txt);
          labelLayer.addChild(pillGroup);
        }

        drawSelection();
      };

      rebuildWorld();

      // Drag to pan + click to select nearest tile (exact same UX!)
      let dragging = false;
      let moved = false;
      let lastX = 0;
      let lastY = 0;

      const canvas = app.canvas;
      const onDown = (e: PointerEvent) => {
        dragging = true;
        moved = false;
        lastX = e.clientX;
        lastY = e.clientY;
      };
      const onMove = (e: PointerEvent) => {
        if (!dragging) return;
        const dx = e.clientX - lastX;
        const dy = e.clientY - lastY;
        if (Math.hypot(dx, dy) > 4) moved = true;
        world.position.x += dx;
        world.position.y += dy;
        lastX = e.clientX;
        lastY = e.clientY;
      };
      const onUp = (e: PointerEvent) => {
        if (!dragging) return;
        dragging = false;
        if (!moved) {
          const rect = canvas.getBoundingClientRect();
          const lx = (e.clientX - rect.left - world.position.x) / world.scale.x;
          const ly = (e.clientY - rect.top - world.position.y) / world.scale.y;
          let best: MapTile | null = null;
          let bestDist = 30;
          for (const t of tilesRef.current) {
            const c = tileCenter(t.q, t.r, t.elevation);
            const d = Math.hypot(lx - c.x, ly - c.y);
            if (d < bestDist) {
              bestDist = d;
              best = t;
            }
          }
          if (best) {
            onSelectRef.current(best);
          }
        }
      };

      canvas.addEventListener('pointerdown', onDown);
      window.addEventListener('pointermove', onMove);
      window.addEventListener('pointerup', onUp);

      const onResize = () => drawFrameChrome();
      window.addEventListener('resize', onResize);

      let prevTileSig = '';
      let prevSelSig = '';
      let elapsed = 0;

      app.ticker.add((ticker) => {
        elapsed += ticker.deltaTime * 0.025;

        const tileSig = `${tilesRef.current.length}|${playerCityRef.current}|${tilesRef.current.filter((t) => t.kind === 'city_site').length}`;
        if (tileSig !== prevTileSig) {
          prevTileSig = tileSig;
          rebuildWorld();
          centerCamera();
        }
        const selSig = `${selRef.current?.q ?? -1},${selRef.current?.r ?? -1}`;
        if (selSig !== prevSelSig) {
          prevSelSig = selSig;
          drawSelection();
        }

        animG.clear();

        // 1. Subtle shimmering water glints along the Tigris & Euphrates
        for (const s of riverSparkles) {
          const a = 0.14 + Math.sin(elapsed * 2.5 + s.phase) * 0.14;
          if (a > 0.06) {
            animG
              .moveTo(s.x - 5, s.y)
              .lineTo(s.x + 5, s.y)
              .stroke({ width: 1.2, color: 0xaaefef, alpha: a });
          }
        }

        // 2. Soft pulsing lapis aura on Sacred Me shrines
        const pulse = 0.22 + Math.sin(elapsed * 2.8) * 0.12;
        for (const sh of shrineCoords) {
          animG.circle(sh.x, sh.y, 12 + Math.sin(elapsed * 2.8) * 3).fill({ color: 0x62b6ff, alpha: pulse });
        }

        // 3. Animated Sumerian sailboats smoothly gliding down the Two Rivers!
        for (const b of boatSprites) {
          const path = riverPaths[b.pathIdx];
          if (!path || path.length < 2) continue;
          const prog = (elapsed * b.speed + b.phase) % 1;
          const fIdx = prog * (path.length - 1);
          const idx0 = Math.floor(fIdx);
          const idx1 = Math.min(path.length - 1, idx0 + 1);
          const frac = fIdx - idx0;
          const bx = path[idx0].x + (path[idx1].x - path[idx0].x) * frac;
          const by = path[idx0].y + (path[idx1].y - path[idx0].y) * frac;
          b.sp.position.set(bx, by + Math.sin(elapsed * 3.5 + b.phase * 8) * 1.1);
        }
      });

      return () => {
        canvas.removeEventListener('pointerdown', onDown);
        window.removeEventListener('pointermove', onMove);
        window.removeEventListener('pointerup', onUp);
        window.removeEventListener('resize', onResize);
      };
    };

    let cleanup: (() => void) | undefined;
    init().then((fn) => {
      cleanup = fn;
    });

    return () => {
      destroyed = true;
      cleanup?.();
      if (bakedTerrainTex) {
        try {
          bakedTerrainTex.destroy(true);
        } catch {
          // ignore
        }
      }
      try {
        app.destroy(true, { children: true });
      } catch {
        // ignore
      }
    };
  }, []);

  const applyZoom = (next: number) => {
    const clamped = Math.max(0.65, Math.min(2.2, next));
    setZoom(clamped);
    worldRef.current?.scale.set(clamped);
  };

  return (
    <div className="canvas-stage">
      <div ref={hostRef} className="pixi-host" />
      <div className="map-zoom-controls">
        <button type="button" onClick={() => applyZoom(zoom + 0.2)} aria-label="Zoom in">
          +
        </button>
        <button type="button" onClick={() => applyZoom(zoom - 0.2)} aria-label="Zoom out">
          −
        </button>
      </div>
      <div className="canvas-hint-bar">
        <span>Drag to pan the Tigris &amp; Euphrates basin · Click any hex or city-state</span>
        <span>Zoom {Math.round(zoom * 100)}%</span>
      </div>
    </div>
  );
}
