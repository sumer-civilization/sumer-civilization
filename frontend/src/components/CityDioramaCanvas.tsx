import { useEffect, useRef, useState } from 'react';
import { Application, Assets, Container, Graphics, Sprite, Text, TextStyle, Texture } from 'pixi.js';
import type { City } from '../types';

interface Props {
  city: City;
  selectedBuilding: string;
  onSelectBuilding: (bldgId: string) => void;
}

const GRID_SIZE = 18;
const TILE_W = 46;
const TILE_H = 23;

interface DistrictSlot {
  id: string;
  label: string;
  gx: number;
  gy: number;
  gw: number;
  gd: number;
  /** Exact multiplier on footprint width (gw * TILE_W) so sprite edges lock flush to lot corners */
  widthScale: number;
  /** Fine vertical seat correction (positive pushes sprite deeper onto ground plane) */
  seatY: number;
  /** Elevation for floating selection pill */
  labelZ: number;
  /** Whether to draw a sandstone courtyard foundation pad beneath this lot */
  pavedPad: boolean;
}

/**
 * 18x18 Masterplanned Mesopotamian City Layout (inspired by concept-city-diorama.png):
 * - Every building occupies its own dedicated street-bounded city block with zero overlaps.
 * - Sprites anchor at (0.5, 1.0) directly onto their lot's southern ground corner (gx+gw, gy+gd)
 *   so every structure sits 100% flush and heavy on the terrain with zero floating.
 */
const DISTRICTS: DistrictSlot[] = [
  // Grand Sacred Precinct (wide open sunlit plaza in the heart of the citadel)
  { id: 'ziggurat', label: 'Great Ziggurat', gx: 5.0, gy: 4.9, gw: 4.1, gd: 4.1, widthScale: 1.18, seatY: 6, labelZ: 158, pavedPad: true },

  // Northern Civic & Temple Row (offset cleanly off the Ziggurat's vertical sightline!)
  { id: 'brick_kiln', label: 'Brick Kiln', gx: 1.9, gy: 2.85, gw: 2.25, gd: 2.1, widthScale: 1.04, seatY: 4, labelZ: 92, pavedPad: true },
  { id: 'vault', label: 'Underground Vault', gx: 5.5, gy: 1.85, gw: 2.4, gd: 2.2, widthScale: 1.06, seatY: 4, labelZ: 88, pavedPad: true },
  { id: 'infirmary', label: 'Temple Infirmary', gx: 9.1, gy: 1.85, gw: 2.4, gd: 2.2, widthScale: 1.06, seatY: 4, labelZ: 92, pavedPad: true },

  // Western Craft, Scribal & Fortification Quarter
  { id: 'edubba', label: 'Edubba Tablet House', gx: 1.9, gy: 5.45, gw: 2.3, gd: 2.25, widthScale: 1.06, seatY: 5, labelZ: 96, pavedPad: true },
  { id: 'bronze_foundry', label: 'Bronze Foundry', gx: 1.9, gy: 8.2, gw: 2.3, gd: 2.25, widthScale: 1.04, seatY: 5, labelZ: 106, pavedPad: true },
  { id: 'rampart', label: 'Mudbrick Rampart', gx: 1.15, gy: 10.65, gw: 1.75, gd: 1.75, widthScale: 0.98, seatY: 4, labelZ: 112, pavedPad: false },

  // Hydraulic & Riverfront Infrastructure
  { id: 'canal_sluice', label: 'Canal Sluice', gx: 12.15, gy: 7.45, gw: 2.35, gd: 2.35, widthScale: 1.08, seatY: 14, labelZ: 98, pavedPad: false },
  { id: 'river_quay', label: 'River Quay', gx: 5.6, gy: 12.2, gw: 3.1, gd: 2.1, widthScale: 1.08, seatY: 10, labelZ: 82, pavedPad: false },

  // Outer Alluvial Bank Industry & Irrigated Agriculture
  { id: 'bitumen_seep', label: 'Bitumen Seep', gx: 1.45, gy: 15.05, gw: 2.65, gd: 2.4, widthScale: 1.02, seatY: 4, labelZ: 74, pavedPad: false },
  { id: 'barley_terraces', label: 'Barley Terraces', gx: 6.5, gy: 14.7, gw: 5.6, gd: 2.8, widthScale: 1.0, seatY: 0, labelZ: 62, pavedPad: false },
];

const SPRITE_PATHS: Record<string, string> = {
  ziggurat_tier1: '/assets/sprites/city/ziggurat_tier1.png',
  ziggurat_tier2: '/assets/sprites/city/ziggurat_tier2.png',
  ziggurat_tier3: '/assets/sprites/city/ziggurat_tier3.png',
  lapis_gate: '/assets/sprites/city/lapis_gate.png',
  edubba: '/assets/sprites/city/edubba.png',
  bronze_foundry: '/assets/sprites/city/bronze_foundry.png',
  brick_kiln: '/assets/sprites/city/brick_kiln.png',
  vault: '/assets/sprites/city/vault.png',
  infirmary: '/assets/sprites/city/infirmary.png',
  canal_sluice: '/assets/sprites/city/canal_sluice.png',
  river_quay: '/assets/sprites/city/river_quay.png',
  bitumen_seep: '/assets/sprites/city/bitumen_seep.png',
  rampart_tower: '/assets/sprites/city/rampart_tower.png',
  barley_lush: '/assets/sprites/city/barley_lush.png',
  barley_salted: '/assets/sprites/city/barley_salted.png',
  barley_fallow: '/assets/sprites/city/barley_fallow.png',
  palm_grove: '/assets/sprites/city/palm_grove.png',
  reed_barge: '/assets/sprites/city/reed_barge.png',
  courtyard_houses: '/assets/sprites/city/courtyard_houses.png',
};

function iso(gx: number, gy: number, gz = 0): { x: number; y: number } {
  return {
    x: (gx - gy) * (TILE_W / 2),
    y: (gx + gy) * (TILE_H / 2) - gz,
  };
}

/**
 * Bakes the entire 18x18 Mesopotamian Diorama Base onto a high-res offscreen canvas:
 * - Stratified sedimentary earth cutaway walls with blue water cross-section cuts at canal exits
 * - Sun-baked desert rim with caravan approach road on NW edge
 * - Paved mudbrick citadel interior with organized sunlit stone avenues & individual lot pads
 * - Continuous crenellated perimeter mudbrick ramparts with buttresses and corner watch turrets
 * - Carved stepped earthen & stone riverbanks flanking the Euphrates River & Eastern Irrigation Canal
 * - Narrow turquoise agricultural feeder ditches on the SE and East fertile farmlands
 */
function buildTerrainTexture(wallLevel: number, isFallowFlush: boolean): { texture: Texture; originX: number; originY: number } {
  const W = 1120;
  const H = 680;
  const ox = W * 0.5;
  const oy = 96;

  const canvas = document.createElement('canvas');
  canvas.width = W;
  canvas.height = H;
  const ctx = canvas.getContext('2d')!;

  const pt = (gx: number, gy: number, gz = 0) => {
    const p = iso(gx, gy, gz);
    return { x: ox + p.x, y: oy + p.y };
  };

  let seed = 882194;
  const rand = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return seed / 4294967296;
  };

  const fillPoly = (pts: { x: number; y: number }[], fill: string | CanvasGradient, stroke?: string, lw = 1) => {
    ctx.beginPath();
    ctx.moveTo(pts[0].x, pts[0].y);
    for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y);
    ctx.closePath();
    ctx.fillStyle = fill;
    ctx.fill();
    if (stroke) {
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lw;
      ctx.stroke();
    }
  };

  const drawBox = (
    gx: number,
    gy: number,
    gw: number,
    gd: number,
    gz: number,
    h: number,
    top: string,
    left: string,
    right: string,
    stroke = 'rgba(42, 26, 14, 0.34)'
  ) => {
    const p0 = pt(gx, gy, gz + h);
    const p1 = pt(gx + gw, gy, gz + h);
    const p2 = pt(gx + gw, gy + gd, gz + h);
    const p3 = pt(gx, gy + gd, gz + h);
    const b1 = pt(gx + gw, gy, gz);
    const b2 = pt(gx + gw, gy + gd, gz);
    const b3 = pt(gx, gy + gd, gz);
    fillPoly([p3, p2, b2, b3], left, stroke, 0.75);
    fillPoly([p1, p2, b2, b1], right, stroke, 0.75);
    fillPoly([p0, p1, p2, p3], top, stroke, 0.65);
  };

  const N = GRID_SIZE;

  // 1. Soft grounded shadow beneath the floating diorama slab
  ctx.save();
  ctx.filter = 'blur(20px)';
  fillPoly([pt(0, 0, -48), pt(N, 0, -48), pt(N, N, -48), pt(0, N, -48)], 'rgba(5, 3, 1, 0.82)');
  ctx.restore();

  // 2. Stratified sedimentary mudbrick & alluvial earth cutaway faces (depth 38px)
  const strata = [
    { z: -38, h: 13, left: '#462d19', right: '#331f10' }, // deep rich river loam
    { z: -25, h: 13, left: '#6b4626', right: '#51331a' }, // compact silt clay
    { z: -12, h: 12, left: '#98693e', right: '#78502c' }, // upper sun-baked subsoil
  ];
  for (const s of strata) {
    const p1 = pt(N, 0, s.z + s.h);
    const p2 = pt(N, N, s.z + s.h);
    const p3 = pt(0, N, s.z + s.h);
    const b1 = pt(N, 0, s.z);
    const b2 = pt(N, N, s.z);
    const b3 = pt(0, N, s.z);
    fillPoly([p3, p2, b2, b3], s.left);
    fillPoly([p1, p2, b2, b1], s.right);
  }
  // Sedimentary pebble & stratum flecks along both cutaway walls
  for (let i = 0; i < 220; i++) {
    const isLeftFace = rand() > 0.5;
    const t = rand() * N;
    const gz = -36 + rand() * 34;
    const p = isLeftFace ? pt(t, N, gz) : pt(N, t, gz);
    ctx.fillStyle = rand() > 0.5 ? 'rgba(232, 186, 126, 0.14)' : 'rgba(24, 14, 6, 0.24)';
    ctx.fillRect(Math.round(p.x), Math.round(p.y), 2 + Math.floor(rand() * 5), 2);
  }

  // 3. Base top alluvial desert & fertile silt diamond surface
  const t0 = pt(0, 0, 0);
  const t1 = pt(N, 0, 0);
  const t2 = pt(N, N, 0);
  const t3 = pt(0, N, 0);
  const groundGrad = ctx.createLinearGradient(t0.x - 280, t0.y, t2.x + 280, t2.y);
  groundGrad.addColorStop(0, '#e4c38b');
  groundGrad.addColorStop(0.5, '#d5ae72');
  groundGrad.addColorStop(1, '#bd9358');
  fillPoly([t0, t1, t2, t3], groundGrad, '#5c3e20', 1.2);

  // Clip all terrain detail strictly to top diamond
  ctx.save();
  ctx.beginPath();
  ctx.moveTo(t0.x, t0.y);
  ctx.lineTo(t1.x, t1.y);
  ctx.lineTo(t2.x, t2.y);
  ctx.lineTo(t3.x, t3.y);
  ctx.closePath();
  ctx.clip();

  // Fine sand grain & desert ripples
  for (let i = 0; i < 820; i++) {
    const gx = rand() * N;
    const gy = rand() * N;
    const p = pt(gx, gy, 0);
    ctx.fillStyle = rand() > 0.5 ? 'rgba(255, 240, 202, 0.2)' : 'rgba(112, 74, 36, 0.15)';
    ctx.fillRect(Math.round(p.x), Math.round(p.y), 2 + Math.floor(rand() * 4), 2);
  }

  // Fertile olive-silt agricultural earth washes on East Bank (gx >= 14.3) and South Bank (gy >= 14.5)
  fillPoly([pt(14.3, 0, 0), pt(N, 0, 0), pt(N, 12.6, 0), pt(14.3, 12.6, 0)], 'rgba(128, 146, 72, 0.34)');
  fillPoly([pt(4.8, 14.5, 0), pt(N, 14.5, 0), pt(N, N, 0), pt(4.8, N, 0)], 'rgba(124, 144, 70, 0.34)');

  // Caravan stone road entering the western citadel desert rim
  for (let s = 0; s < 14; s++) {
    const p = pt(0.15 + s * 0.11, 6.2 + (rand() - 0.5) * 0.15, 0);
    ctx.fillStyle = s % 2 === 0 ? '#cdb180' : '#bfa06b';
    ctx.fillRect(Math.round(p.x - 5), Math.round(p.y - 2), 9, 4);
  }

  // 4. INNER SUNLIT MUDBRICK CITADEL PAVED PLATEAU (gx=1.3..12.3, gy=1.3..12.3)
  const c0 = pt(1.3, 1.3, 0);
  const c1 = pt(12.3, 1.3, 0);
  const c2 = pt(12.3, 12.3, 0);
  const c3 = pt(1.3, 12.3, 0);
  const courtGrad = ctx.createLinearGradient(c0.x, c0.y, c2.x, c2.y);
  courtGrad.addColorStop(0, '#dfc089');
  courtGrad.addColorStop(0.55, '#d1ab71');
  courtGrad.addColorStop(1, '#c1975d');
  fillPoly([c0, c1, c2, c3], courtGrad, '#875d32', 1.2);

  // Subtle sandstone flagstone paving grid across the entire citadel interior
  ctx.strokeStyle = 'rgba(116, 78, 39, 0.22)';
  ctx.lineWidth = 0.75;
  for (let gx = 1.7; gx < 12.2; gx += 0.5) {
    const a = pt(gx, 1.35, 0);
    const b = pt(gx, 12.25, 0);
    ctx.beginPath();
    ctx.moveTo(a.x, a.y);
    ctx.lineTo(b.x, b.y);
    ctx.stroke();
  }
  for (let gy = 1.7; gy < 12.2; gy += 0.5) {
    const a = pt(1.35, gy, 0);
    const b = pt(12.25, gy, 0);
    ctx.beginPath();
    ctx.moveTo(a.x, a.y);
    ctx.lineTo(b.x, b.y);
    ctx.stroke();
  }

  // Organized sunlit main city avenues (cleanly framing every district block!)
  const drawAvenue = (gx: number, gy: number, gw: number, gd: number) => {
    fillPoly(
      [pt(gx, gy, 0), pt(gx + gw, gy, 0), pt(gx + gw, gy + gd, 0), pt(gx, gy + gd, 0)],
      'rgba(244, 219, 170, 0.42)',
      'rgba(148, 102, 54, 0.26)',
      0.85
    );
  };
  // East-West cross avenue between North Row and Ziggurat Plaza
  drawAvenue(1.6, 4.25, 10.4, 0.55);
  // North-South West avenue separating Western Quarter from Ziggurat Plaza
  drawAvenue(4.35, 1.6, 0.55, 10.4);
  // North-South East avenue separating Ziggurat Plaza from Eastern Residential Quarter
  drawAvenue(9.15, 4.25, 0.5, 7.8);
  // Grand Processional Royal Avenue from Ziggurat staircase straight through Lapis Gate to River Quay
  drawAvenue(6.35, 8.9, 1.5, 3.6);
  // Raised ceremonial sandstone terrace border surrounding the Great Ziggurat plaza
  fillPoly(
    [pt(4.85, 4.75, 0), pt(9.25, 4.75, 0), pt(9.25, 9.15, 0), pt(4.85, 9.15, 0)],
    'rgba(232, 198, 142, 0.48)',
    'rgba(128, 86, 42, 0.52)',
    1.2
  );

  // Crisp grounded foundation pads + ambient-occlusion borders directly under every paved district
  for (const slot of DISTRICTS) {
    if (!slot.pavedPad) continue;
    const p0 = pt(slot.gx, slot.gy, 0);
    const p1 = pt(slot.gx + slot.gw, slot.gy, 0);
    const p2 = pt(slot.gx + slot.gw, slot.gy + slot.gd, 0);
    const p3 = pt(slot.gx, slot.gy + slot.gd, 0);
    // Warm recessed courtyard plinth
    fillPoly([p0, p1, p2, p3], 'rgba(186, 140, 84, 0.26)', 'rgba(98, 64, 30, 0.45)', 1.1);
    // Crisp SE cast ground shadow projected cleanly onto the street beside the building!
    const shDist = slot.id === 'ziggurat' ? 0.55 : 0.35;
    fillPoly(
      [
        p1,
        pt(slot.gx + slot.gw + shDist, slot.gy + shDist * 0.45, 0),
        pt(slot.gx + slot.gw + shDist, slot.gy + slot.gd + shDist * 0.45, 0),
        p2,
      ],
      'rgba(44, 24, 9, 0.28)'
    );
    fillPoly(
      [
        p3,
        p2,
        pt(slot.gx + slot.gw + shDist * 0.5, slot.gy + slot.gd + shDist * 0.45, 0),
        pt(slot.gx + shDist * 0.5, slot.gy + slot.gd + shDist * 0.45, 0),
      ],
      'rgba(44, 24, 9, 0.18)'
    );
  }

  // 5. CARVED RIVERBANKS & MULTI-LAYERED TURQUOISE EUPHRATES RIVER + IRRIGATION CANALS
  const drawCarvedWaterChannel = (gx: number, gy: number, gw: number, gd: number, depth = 7) => {
    const r0 = pt(gx, gy, 0);
    const r1 = pt(gx + gw, gy, 0);
    const r2 = pt(gx + gw, gy + gd, 0);
    const r3 = pt(gx, gy + gd, 0);

    const w0 = pt(gx, gy, -depth);
    const w1 = pt(gx + gw, gy, -depth);
    const w2 = pt(gx + gw, gy + gd, -depth);
    const w3 = pt(gx, gy + gd, -depth);

    const waterGrad = ctx.createLinearGradient(w0.x, w0.y, w2.x, w2.y);
    if (isFallowFlush) {
      waterGrad.addColorStop(0, '#277c84');
      waterGrad.addColorStop(0.5, '#41a7aa');
      waterGrad.addColorStop(1, '#257078');
    } else {
      waterGrad.addColorStop(0, '#1c5a63');
      waterGrad.addColorStop(0.45, '#2e8188');
      waterGrad.addColorStop(0.75, '#3b969a');
      waterGrad.addColorStop(1, '#1b535d');
    }
    fillPoly([r0, r1, r2, r3], waterGrad);

    // Deeper sapphire-teal river core trough
    if (gw > 0.8 && gd > 0.8) {
      fillPoly(
        [
          pt(gx + 0.25, gy + 0.25, -depth + 2),
          pt(gx + gw - 0.25, gy + 0.25, -depth + 2),
          pt(gx + gw - 0.25, gy + gd - 0.25, -depth + 2),
          pt(gx + 0.25, gy + gd - 0.25, -depth + 2),
        ],
        isFallowFlush ? 'rgba(26, 98, 108, 0.42)' : 'rgba(18, 68, 78, 0.48)'
      );
    }

    // Carved earthen inner embankments plunging cleanly into the turquoise water
    fillPoly([r0, r1, w1, w0], '#865b33', 'rgba(40, 24, 12, 0.42)', 0.8);
    fillPoly([r0, r3, w3, w0], '#a17344', 'rgba(40, 24, 12, 0.42)', 0.8);

    // Wet dark-silt waterline stripe
    const wl0 = pt(gx, gy, -depth + 2);
    const wl1 = pt(gx + gw, gy, -depth + 2);
    const wl3 = pt(gx, gy + gd, -depth + 2);
    ctx.strokeStyle = 'rgba(28, 22, 16, 0.55)';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(wl3.x, wl3.y);
    ctx.lineTo(wl0.x, wl0.y);
    ctx.lineTo(wl1.x, wl1.y);
    ctx.stroke();

    // Subtle sunlit shoreline foam highlight
    ctx.strokeStyle = 'rgba(190, 242, 242, 0.36)';
    ctx.lineWidth = 1.2;
    ctx.beginPath();
    ctx.moveTo(w3.x + 2, w3.y + 1);
    ctx.lineTo(w0.x + 2, w0.y + 2);
    ctx.lineTo(w1.x - 2, w1.y + 1);
    ctx.stroke();
  };

  // Main Southern Euphrates River (gy=12.6..14.5) & Eastern Tributary Canal (gx=12.6..14.2)
  drawCarvedWaterChannel(0.0, 12.65, N, 1.85, 8);
  drawCarvedWaterChannel(12.65, 0.0, 1.65, 13.0, 7);

  // Narrow irrigation feeder ditches subdividing the SE and East farmlands (just like concept-city-diorama.png!)
  drawCarvedWaterChannel(6.05, 14.5, 0.34, 3.5, 4);
  drawCarvedWaterChannel(12.25, 14.5, 0.34, 3.5, 4);
  drawCarvedWaterChannel(14.3, 4.95, 3.7, 0.32, 4);
  drawCarvedWaterChannel(14.3, 9.65, 3.7, 0.32, 4);

  // Timber & mudbrick footbridge linking the citadel SW corner to the Bitumen Seep bank!
  drawBox(3.45, 12.45, 0.85, 2.25, -1, 3, '#a87846', '#7a522a', '#5c3c1d');
  // Stone waterfront promenade terrace along the southern citadel wall
  fillPoly([pt(1.3, 12.25, 0), pt(12.65, 12.25, 0), pt(12.65, 12.65, 0), pt(1.3, 12.65, 0)], '#d4ae76', '#7d5630', 0.9);

  // Riverbank green reed tufts hugging the waterlines
  const reedSpots = [
    [0.8, 12.55], [2.4, 12.55], [4.6, 12.55], [9.8, 12.55], [11.6, 12.55],
    [1.1, 14.65], [4.9, 14.65], [15.4, 14.65], [12.5, 2.6], [12.5, 5.4], [14.4, 3.6], [14.4, 11.4],
  ];
  for (const [rx, ry] of reedSpots) {
    const p = pt(rx, ry, 0);
    for (let k = 0; k < 7; k++) {
      ctx.fillStyle = k % 2 === 0 ? '#507829' : '#78a33b';
      ctx.fillRect(Math.round(p.x + (rand() - 0.5) * 14), Math.round(p.y - 3 - rand() * 5), 2, 4 + Math.floor(rand() * 4));
    }
  }

  ctx.restore();

  // Translucent turquoise water cutaway faces where canals slice cleanly through the outer diorama rim!
  const drawWaterRimCut = (isRightFace: boolean, start: number, end: number) => {
    const a = isRightFace ? pt(N, start, -6) : pt(start, N, -6);
    const b = isRightFace ? pt(N, end, -6) : pt(end, N, -6);
    const c = isRightFace ? pt(N, end, -16) : pt(end, N, -16);
    const d = isRightFace ? pt(N, start, -16) : pt(start, N, -16);
    fillPoly([a, b, c, d], 'rgba(32, 108, 118, 0.86)', 'rgba(130, 224, 226, 0.35)', 0.9);
  };
  drawWaterRimCut(true, 12.65, 14.5); // Euphrates exits East rim
  drawWaterRimCut(false, 6.05, 6.39); // Feeder ditch 1 exits South rim
  drawWaterRimCut(false, 12.25, 12.59); // Feeder ditch 2 exits South rim
  drawWaterRimCut(true, 4.95, 5.27); // East farmland ditch 1
  drawWaterRimCut(true, 9.65, 9.97); // East farmland ditch 2

  // 6. CITADEL MUDBRICK RAMPART PERIMETER WALLS (flush along gx/gy = 1.3..12.25!)
  const wallH = 11 + Math.min(7, wallLevel * 1.3);
  const drawWallX = (gx: number, gy: number, len: number) => {
    // Grounded SE wall shadow inside courtyard
    fillPoly(
      [pt(gx, gy + 0.42, 0), pt(gx + len, gy + 0.42, 0), pt(gx + len + 0.3, gy + 0.95, 0), pt(gx + 0.3, gy + 0.95, 0)],
      'rgba(40, 22, 9, 0.24)'
    );
    drawBox(gx, gy, len, 0.42, 0, wallH, '#d9ab6e', '#b57e46', '#8d5d2f');
    const count = Math.max(2, Math.floor(len * 2.1));
    for (let i = 0; i < count; i++) {
      const mx = gx + (i + 0.16) * (len / count);
      drawBox(mx, gy + 0.05, 0.22, 0.3, wallH, 3.5, '#e4bc80', '#be884f', '#956434');
    }
  };
  const drawWallY = (gx: number, gy: number, len: number) => {
    fillPoly(
      [pt(gx + 0.42, gy, 0), pt(gx + 0.95, gy + 0.3, 0), pt(gx + 0.95, gy + len + 0.3, 0), pt(gx + 0.42, gy + len, 0)],
      'rgba(40, 22, 9, 0.22)'
    );
    drawBox(gx, gy, 0.42, len, 0, wallH, '#d9ab6e', '#b57e46', '#8d5d2f');
    const count = Math.max(2, Math.floor(len * 2.1));
    for (let i = 0; i < count; i++) {
      const my = gy + (i + 0.16) * (len / count);
      drawBox(gx + 0.05, my, 0.3, 0.22, wallH, 3.5, '#e4bc80', '#be884f', '#956434');
    }
  };

  // NW, NE, SW walls + SE riverfront walls flanking the Lapis Gate opening (gx=5.7..8.4)
  drawWallX(1.3, 1.3, 10.95);
  drawWallY(1.3, 1.3, 9.6); // connects straight into the SW Rampart Fortress Bastion!
  drawWallY(11.85, 1.3, 10.95);
  drawWallX(2.7, 11.85, 3.0);
  drawWallX(8.45, 11.85, 3.8);

  // Corner turrets on North, East, and South-East corners
  drawBox(1.15, 1.15, 0.85, 0.85, 0, wallH + 6, '#e2b77b', '#ba834a', '#916031');
  drawBox(11.6, 1.15, 0.85, 0.85, 0, wallH + 6, '#e2b77b', '#ba834a', '#916031');
  drawBox(11.6, 11.6, 0.85, 0.85, 0, wallH + 6, '#e2b77b', '#ba834a', '#916031');

  return {
    texture: Texture.from(canvas),
    originX: ox,
    originY: oy,
  };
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
    let cachedTerrainTex: Texture | null = null;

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

      const textures: Record<string, Texture> = {};
      await Promise.all(
        Object.entries(SPRITE_PATHS).map(async ([key, url]) => {
          try {
            textures[key] = await Assets.load(url);
          } catch {
            // graceful fallback
          }
        })
      );
      if (destroyed) {
        app.destroy(true);
        return;
      }

      const world = new Container();
      const sunbeamLayer = new Graphics();
      app.stage.addChild(world, sunbeamLayer);

      const terrainContainer = new Container();
      const waterAnimLayer = new Graphics();
      const bargeLayer = new Container();
      const sceneLayer = new Container();
      sceneLayer.sortableChildren = true;
      const fxLayer = new Graphics();
      const labelLayer = new Container();

      world.addChild(terrainContainer, waterAnimLayer, bargeLayer, sceneLayer, fxLayer, labelLayer);

      // Two animated river reed barges gliding smoothly in the center of the Euphrates water channel
      const createBarge = (scale: number) => {
        const tex = textures.reed_barge;
        if (!tex) return null;
        const sp = new Sprite(tex);
        sp.anchor.set(0.5, 0.84);
        sp.scale.set((52 / tex.width) * scale);
        bargeLayer.addChild(sp);
        return sp;
      };
      const barge1 = createBarge(1.0);
      const barge2 = createBarge(0.82);

      // 26 warm golden-hour dust motes
      const motes = Array.from({ length: 26 }, (_, i) => ({
        x: ((i * 107) % 900) - 450,
        y: ((i * 59) % 450) - 20,
        r: 1.0 + (i % 3) * 0.6,
        speed: 0.2 + (i % 5) * 0.07,
        phase: i * 0.9,
      }));

      const layout = () => {
        const w = app.screen.width;
        const h = app.screen.height;
        const scale = Math.min((w - 24) / 860, (h - 46) / 515, 1.24);
        world.scale.set(Math.max(0.46, scale));
        world.position.set(w * 0.5, h * 0.13);

        sunbeamLayer.clear();
        sunbeamLayer
          .poly([0, 0, w * 0.45, 0, w * 0.2, h, 0, h])
          .fill({ color: 0xffd28a, alpha: 0.022 });
      };
      layout();

      /**
       * Places any isometric sprite strictly grounded onto its lot's southern corner (gx+gw, gy+gd)
       * with anchor (0.5, 1.0), guaranteeing flush ground contact and proper isometric depth sorting.
       */
      const addGroundedProp = (
        texKey: string,
        gx: number,
        gy: number,
        gw: number,
        gd: number,
        widthScale: number,
        seatY = 0,
        zBias = 0
      ) => {
        const tex = textures[texKey];
        if (!tex) return;
        const southPt = iso(gx + gw, gy + gd, 0);
        const sp = new Sprite(tex);
        sp.anchor.set(0.5, 1.0);
        const targetW = gw * TILE_W * widthScale;
        sp.scale.set(targetW / tex.width);
        sp.position.set(southPt.x, southPt.y + seatY);
        sp.zIndex = (gx + gw * 0.5) + (gy + gd * 0.5) + zBias;
        sceneLayer.addChild(sp);
      };

      const renderStaticScene = () => {
        const c = cityRef.current;
        const sel = selectedRef.current;

        terrainContainer.removeChildren();
        if (cachedTerrainTex) {
          cachedTerrainTex.destroy(true);
          cachedTerrainTex = null;
        }
        const terrain = buildTerrainTexture(c.buildings.rampart || 1, c.farming_mode === 'fallow_flush');
        cachedTerrainTex = terrain.texture;
        const terrainSprite = new Sprite(terrain.texture);
        terrainSprite.position.set(-terrain.originX, -terrain.originY);
        terrainContainer.addChild(terrainSprite);

        sceneLayer.removeChildren();
        labelLayer.removeChildren();

        // --- AMBIENT GROUNDED CITY ARCHITECTURE & LUSH EAST-BANK FARMLANDS ---
        // Lapis Lazuli Gate integrated directly into the SE citadel wall above the River Quay
        addGroundedProp('lapis_gate', 5.65, 10.65, 2.8, 1.55, 1.04, 6, 0.3);

        // Two authentic Mudbrick Courtyard House residential quarters lining the eastern citadel avenue
        addGroundedProp('courtyard_houses', 9.65, 4.95, 2.1, 2.1, 1.04, 4, 0.0);
        addGroundedProp('courtyard_houses', 9.65, 8.2, 2.1, 2.1, 1.04, 4, 0.0);

        // Decorative irrigated farmlands across the eastern river bank (matches concept-city-diorama.png's lush rim!)
        const eastPlots: [number, number, boolean][] = [
          [14.7, 1.2, false],
          [14.7, 3.0, false],
          [14.7, 5.7, false],
          [14.7, 7.6, false],
          [14.7, 10.4, false],
          [14.7, 15.0, true], // SE corner shows subtle salt creep matching concept art!
        ];
        const saltGlobal = Math.max(0, Math.min(1, c.salinity * 2.0));
        for (const [fx, fy, isSaltCorner] of eastPlots) {
          const fw = 2.6;
          const fd = 1.65;
          const southPt = iso(fx + fw, fy + fd, 0);
          const plotW = fw * TILE_W * 0.98;
          if (c.farming_mode === 'fallow_flush' && textures.barley_fallow) {
            const sp = new Sprite(textures.barley_fallow);
            sp.anchor.set(0.5, 1.0);
            sp.scale.set(plotW / textures.barley_fallow.width);
            sp.position.set(southPt.x, southPt.y + 2);
            sp.zIndex = fx + fy - 4;
            sceneLayer.addChild(sp);
          } else {
            const lush = textures.barley_lush;
            const salted = textures.barley_salted;
            if (lush) {
              const spL = new Sprite(lush);
              spL.anchor.set(0.5, 1.0);
              spL.scale.set(plotW / lush.width);
              spL.position.set(southPt.x, southPt.y + 2);
              spL.zIndex = fx + fy - 4;
              sceneLayer.addChild(spL);
            }
            const effSalt = isSaltCorner ? Math.min(1, saltGlobal + 0.55) : saltGlobal * 0.45;
            if (salted && effSalt > 0.22) {
              const spS = new Sprite(salted);
              spS.anchor.set(0.5, 1.0);
              spS.scale.set(plotW / salted.width);
              spS.position.set(southPt.x, southPt.y + 2);
              spS.alpha = Math.min(1, (effSalt - 0.22) * 1.2);
              spS.zIndex = fx + fy - 3.9;
              sceneLayer.addChild(spS);
            }
          }
        }

        // Date Palm Groves planted cleanly along canal banks & oasis fringes (never blocking buildings or barges!)
        const palmSites: [number, number, number][] = [
          [0.7, 11.4, 1.15],
          [14.35, 0.85, 1.25],
          [14.4, 4.75, 1.25],
          [14.4, 9.5, 1.25],
          [14.5, 12.2, 1.2],
          [5.1, 15.1, 1.25],
          [5.1, 17.1, 1.15],
          [12.9, 15.1, 1.25],
          [13.3, 17.2, 1.15],
        ];
        for (const [px, py, pScale] of palmSites) {
          const p = iso(px, py, 0);
          // Tight grounded shadow tuft directly under palm trunks
          const sh = new Graphics();
          sh.ellipse(p.x + 4, p.y - 1, 14 * pScale, 6 * pScale).fill({ color: 0x241508, alpha: 0.28 });
          sh.zIndex = px + py - 0.2;
          sceneLayer.addChild(sh);

          const tex = textures.palm_grove;
          if (tex) {
            const sp = new Sprite(tex);
            sp.anchor.set(0.5, 0.94);
            sp.scale.set((46 * pScale) / tex.width);
            sp.position.set(p.x, p.y);
            sp.zIndex = px + py + 0.1;
            sceneLayer.addChild(sp);
          }
        }

        // --- ALL 11 CLICKABLE DISTRICTS (strictly grounded flush onto their exact street blocks!) ---
        for (const slot of DISTRICTS) {
          const lvl = c.buildings[slot.id] || 1;
          const isSel = sel === slot.id;
          const cx = slot.gx + slot.gw * 0.5;
          const cy = slot.gy + slot.gd * 0.5;
          const southPt = iso(slot.gx + slot.gw, slot.gy + slot.gd, 0);

          const group = new Container();
          group.position.set(southPt.x, southPt.y);
          group.zIndex = cx + cy + (slot.id === 'ziggurat' ? 0.35 : 0.15);
          group.eventMode = 'static';
          group.cursor = 'pointer';

          // Exact isometric lot polygon relative to the southern corner (0, 0)
          const p0 = iso(-slot.gw, -slot.gd, 0);
          const p1 = iso(0, -slot.gd, 0);
          const p2 = { x: 0, y: 0 };
          const p3 = iso(-slot.gw, 0, 0);

          const hitPad = new Graphics();
          if (isSel) {
            hitPad
              .poly([p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y])
              .fill({ color: 0xf7d26a, alpha: 0.2 })
              .stroke({ width: 2.2, color: 0xf7d88b, alpha: 0.96 });
          } else {
            hitPad
              .poly([p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y])
              .fill({ color: 0xffffff, alpha: 0.001 });
          }
          group.addChild(hitPad);

          if (slot.id === 'barley_terraces') {
            // 3x2 lush irrigated terraced barley plots neatly filling the SE agricultural bank!
            const cols = 3;
            const rows = 2;
            const plotGw = slot.gw / cols;
            const plotGd = slot.gd / rows;
            const saltRatio = Math.max(0, Math.min(1, c.salinity * 2.1));

            for (let ix = 0; ix < cols; ix++) {
              for (let iy = 0; iy < rows; iy++) {
                // Relative south corner of this subplot from group origin (slot.gx+slot.gw, slot.gy+slot.gd)
                const relGx = -slot.gw + (ix + 1) * plotGw;
                const relGy = -slot.gd + (iy + 1) * plotGd;
                const spPos = iso(relGx, relGy, 0);
                const plotW = plotGw * TILE_W * 0.96;

                if (c.farming_mode === 'fallow_flush' && textures.barley_fallow) {
                  const sp = new Sprite(textures.barley_fallow);
                  sp.anchor.set(0.5, 1.0);
                  sp.scale.set(plotW / textures.barley_fallow.width);
                  sp.position.set(spPos.x, spPos.y + 2);
                  group.addChild(sp);
                } else {
                  const lushTex = textures.barley_lush;
                  const saltTex = textures.barley_salted;
                  const saltBias = ix === 2 && iy === 1 ? 0.55 : ix === 1 && iy === 1 ? 0.22 : 0.0;
                  const effSalt = Math.min(1, saltRatio + saltBias * (c.salinity > 0.02 ? 1 : 0.4));
                  if (lushTex) {
                    const spL = new Sprite(lushTex);
                    spL.anchor.set(0.5, 1.0);
                    spL.scale.set(plotW / lushTex.width);
                    spL.position.set(spPos.x, spPos.y + 2);
                    group.addChild(spL);
                  }
                  if (saltTex && effSalt > 0.16) {
                    const spS = new Sprite(saltTex);
                    spS.anchor.set(0.5, 1.0);
                    spS.scale.set(plotW / saltTex.width);
                    spS.position.set(spPos.x, spPos.y + 2);
                    spS.alpha = Math.min(1, Math.max(0, (effSalt - 0.16) * 1.15));
                    group.addChild(spS);
                  }
                }
              }
            }
          } else {
            let spriteKey = slot.id;
            let dynScale = slot.widthScale;
            if (slot.id === 'ziggurat') {
              if (lvl >= 5) {
                spriteKey = 'ziggurat_tier3';
                dynScale = 1.24;
              } else if (lvl >= 3) {
                spriteKey = 'ziggurat_tier2';
                dynScale = 1.22;
              } else {
                spriteKey = 'ziggurat_tier1';
                dynScale = 1.18;
              }
            } else if (slot.id === 'rampart') {
              spriteKey = 'rampart_tower';
              dynScale = 0.98 + Math.min(0.14, lvl * 0.02);
            }

            const tex = textures[spriteKey];
            if (tex) {
              // Subtle contact-occlusion line right along the building's base edges (no floating oval!)
              const ao = new Graphics();
              ao.moveTo(p3.x, p3.y + 1)
                .lineTo(p2.x, p2.y + 2)
                .lineTo(p1.x, p1.y + 1)
                .stroke({ width: 3.5, color: 0x261507, alpha: 0.42 });
              group.addChild(ao);

              const sp = new Sprite(tex);
              sp.anchor.set(0.5, 1.0);
              const targetW = slot.gw * TILE_W * dynScale;
              sp.scale.set(targetW / tex.width);
              sp.y = slot.seatY;
              group.addChild(sp);

              if (slot.id === 'canal_sluice' && c.sluice_raised) {
                const boost = new Graphics();
                boost
                  .poly([p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, p3.x, p3.y])
                  .stroke({ width: 2, color: 0x6ce3e8, alpha: 0.8 });
                group.addChild(boost);
              }
            }
          }

          group.on('pointerover', () => {
            setHovered(`${slot.label} (Lv ${lvl})`);
            group.alpha = 0.96;
          });
          group.on('pointerout', () => {
            setHovered(null);
            group.alpha = 1.0;
          });
          group.on('pointertap', () => onSelectRef.current(slot.id));

          sceneLayer.addChild(group);

          // Crisp pill badge cleanly elevated above the selected district
          if (isSel) {
            const zLift = slot.id === 'ziggurat' && lvl >= 5 ? 196 : slot.labelZ;
            const p = iso(cx, cy, zLift);
            const pill = new Container();
            pill.position.set(p.x, p.y);

            const txt = new Text({
              text: `${slot.label} · Lv ${lvl}`,
              style: new TextStyle({
                fontFamily: 'Plus Jakarta Sans, sans-serif',
                fontSize: 12,
                fontWeight: '700',
                fill: 0xf7dca0,
              }),
            });
            txt.anchor.set(0.5, 0.5);

            const pw = txt.width + 20;
            const ph = 24;
            const bg = new Graphics();
            bg.roundRect(-pw / 2, -ph / 2, pw, ph, 12)
              .fill({ color: 0x17120d, alpha: 0.92 })
              .stroke({ width: 1.25, color: 0xd9a441, alpha: 0.9 });
            bg.poly([-5, ph / 2, 5, ph / 2, 0, ph / 2 + 5]).fill({ color: 0xd9a441, alpha: 0.9 });

            pill.addChild(bg, txt);
            labelLayer.addChild(pill);
          }
        }
      };

      renderStaticScene();

      let elapsed = 0;
      let lastKey = '';
      app.ticker.add((ticker) => {
        elapsed += ticker.deltaTime * 0.025;
        const c = cityRef.current;
        const key = `${c.id}|${selectedRef.current}|${c.farming_mode}|${c.sluice_raised}|${Math.round(c.salinity * 100)}|${JSON.stringify(c.buildings)}`;
        if (key !== lastKey) {
          lastKey = key;
          renderStaticScene();
        }

        waterAnimLayer.clear();
        fxLayer.clear();

        // 1. Shimmering river water ripples & shoreline foam along Southern Euphrates & Eastern Canal
        const flowSpeed = c.sluice_raised ? 1.55 : 1.0;
        for (let i = 0; i < 16; i++) {
          const wx = 0.5 + ((i * 1.2 + elapsed * 0.7 * flowSpeed) % 16.8);
          const wy = 13.05 + (i % 3) * 0.42;
          const wp = iso(wx, wy, -3);
          const len = 7 + Math.sin(elapsed * 2 + i) * 3;
          waterAnimLayer
            .moveTo(wp.x - len, wp.y - len * 0.5)
            .lineTo(wp.x + len, wp.y + len * 0.5)
            .stroke({ width: 1.4, color: 0x9ce8ea, alpha: 0.26 + Math.sin(elapsed * 3 + i) * 0.14 });
        }
        for (let i = 0; i < 11; i++) {
          const wy = 0.6 + ((i * 1.15 + elapsed * 0.6 * flowSpeed) % 11.8);
          const wx = 13.15 + (i % 2) * 0.48;
          const wp = iso(wx, wy, -3);
          waterAnimLayer
            .moveTo(wp.x + 5, wp.y - 2.5)
            .lineTo(wp.x - 5, wp.y + 2.5)
            .stroke({ width: 1.3, color: 0x9ce8ea, alpha: 0.24 + Math.cos(elapsed * 2.5 + i) * 0.12 });
        }
        const foamAlpha = 0.22 + Math.sin(elapsed * 2.2) * 0.09;
        for (let i = 0; i < 14; i++) {
          const fx = 0.6 + i * 1.25;
          const fp = iso(fx, 12.74 + Math.sin(elapsed * 2 + i) * 0.02, -5);
          waterAnimLayer.circle(fp.x, fp.y, 1.6).fill({ color: 0xe6fbfb, alpha: foamAlpha });
        }

        // 2. Animated Reed Barges gliding cleanly inside the open southern Euphrates water lane
        const updateBarge = (sp: Sprite | null, phaseOffset: number, laneY: number) => {
          if (!sp) return;
          const bx = 1.6 + ((elapsed * 0.56 + phaseOffset) % 14.8);
          const bob = Math.sin(elapsed * 3.2 + phaseOffset) * 1.1;
          const bp = iso(bx, laneY, -5);
          sp.position.set(bp.x, bp.y + bob);
          const wakeP = iso(bx - 0.65, laneY, -5);
          waterAnimLayer.ellipse(bp.x + 2, bp.y + 1, 15, 6).fill({ color: 0x103338, alpha: 0.28 });
          waterAnimLayer
            .moveTo(wakeP.x - 8, wakeP.y - 2)
            .lineTo(wakeP.x + 6, wakeP.y + 3)
            .stroke({ width: 1.2, color: 0xc2f5f5, alpha: 0.36 });
        };
        updateBarge(barge1, 3.2, 14.08);
        updateBarge(barge2, 10.6, 13.78);

        // 3. Flickering golden fire braziers atop Great Ziggurat
        const zLvl = c.buildings.ziggurat || 1;
        const flicker = 3.8 + Math.sin(elapsed * 7.5) * 1.3;
        const zigPts =
          zLvl >= 5
            ? [[6.4, 6.2, 160], [7.2, 6.2, 160], [6.6, 7.0, 150], [7.4, 7.0, 150]]
            : zLvl >= 3
              ? [[6.3, 6.2, 110], [7.3, 6.2, 110], [6.3, 7.3, 88], [7.5, 7.3, 88]]
              : [[6.4, 6.2, 98], [7.3, 6.2, 98], [6.4, 7.3, 78], [7.3, 7.3, 78]];
        for (let i = 0; i < zigPts.length; i++) {
          const [bx, by, bz] = zigPts[i];
          const p = iso(bx, by, bz);
          const r = flicker + (i % 2) * 0.7;
          fxLayer.circle(p.x, p.y, r * 2.0).fill({ color: 0xffa834, alpha: 0.22 });
          fxLayer.circle(p.x, p.y, r * 0.72).fill({ color: 0xffe48a, alpha: 0.65 });
        }

        // 4. Rising warm smoke plumes from Brick Kiln & Bronze Foundry chimneys
        const drawSmoke = (gx: number, gy: number, baseZ: number, phase: number, tint: number) => {
          for (let k = 0; k < 3; k++) {
            const prog = (elapsed * 0.4 + phase + k * 0.33) % 1;
            const sp = iso(gx, gy, baseZ + prog * 34);
            const driftX = Math.sin(elapsed * 1.6 + k * 2.1) * 3.5 + prog * 9;
            const rad = 3.2 + prog * 7.0;
            const alpha = Math.sin(prog * Math.PI) * 0.3;
            fxLayer.circle(sp.x + driftX, sp.y, rad).fill({ color: tint, alpha });
          }
        };
        drawSmoke(3.05, 3.9, 74, 0.0, 0xdfd2be); // Brick Kiln chimney
        drawSmoke(3.05, 9.3, 86, 0.4, 0xd4b698); // Bronze Foundry chimney

        const ep = iso(3.05, 9.3, 82 + ((elapsed * 20) % 22));
        fxLayer.circle(ep.x + Math.sin(elapsed * 5) * 3.5, ep.y, 1.5).fill({ color: 0xffb347, alpha: 0.85 });

        // 5. Drifting golden-hour dust motes
        for (const m of motes) {
          const mx = ((m.x + elapsed * 13 * m.speed + 450) % 900) - 450;
          const my = m.y + Math.sin(elapsed * 1.3 + m.phase) * 8;
          const a = 0.14 + Math.sin(elapsed * 2.1 + m.phase) * 0.1;
          fxLayer.circle(mx, my, m.r).fill({ color: 0xffe3a8, alpha: Math.max(0.03, a) });
        }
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
      if (cachedTerrainTex) {
        try {
          cachedTerrainTex.destroy(true);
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
