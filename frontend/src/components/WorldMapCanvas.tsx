import { useEffect, useRef, useState } from 'react';
import { Application, Container, Graphics, Text, TextStyle } from 'pixi.js';
import type { MapTile } from '../types';

interface Props {
  tiles: MapTile[];
  playerCityId: string;
  selectedTile: MapTile | null;
  onSelectTile: (tile: MapTile) => void;
}

const HEX_W = 34;
const HEX_H = 19;

function tileFill(kind: string, isFlooded: boolean): number {
  if (isFlooded) return 0x266c7a;
  switch (kind) {
    case 'river':
      return 0x2e7b80;
    case 'gulf_sea':
      return 0x1d5466;
    case 'alluvial':
      return 0x6f8e41;
    case 'marsh':
      return 0x4c7852;
    case 'cedar_forest':
      return 0x355c37;
    case 'foothills':
      return 0x8e6542;
    case 'me_shrine':
      return 0x2b56b8;
    case 'city_site':
      return 0xc89258;
    default:
      return 0xc6a471;
  }
}

export function WorldMapCanvas({ tiles, playerCityId, selectedTile, onSelectTile }: Props) {
  const hostRef = useRef<HTMLDivElement | null>(null);
  const [zoom, setZoom] = useState(1.2);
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

    const init = async () => {
      await app.init({
        resizeTo: host,
        backgroundColor: 0x14110e,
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
      worldRef.current = world;
      app.stage.addChild(world);

      const mapG = new Graphics();
      const overlayG = new Graphics();
      const labelLayer = new Container();
      world.addChild(mapG, overlayG, labelLayer);

      // Center on the player's capital or heart of Sumer at 1.2x comfortable zoom
      const focusTile = tilesRef.current.find((t) => t.city_id === playerCityRef.current) || { q: 16, r: 16 };
      const fx = (focusTile.q - focusTile.r) * (HEX_W * 0.5);
      const fy = (focusTile.q + focusTile.r) * (HEX_H * 0.5);
      world.scale.set(1.2);
      world.position.set(app.screen.width * 0.5 - fx * 1.2, app.screen.height * 0.5 - fy * 1.2);

      const drawMap = () => {
        mapG.clear();
        overlayG.clear();
        labelLayer.removeChildren();

        for (const t of tilesRef.current) {
          const cx = (t.q - t.r) * (HEX_W * 0.5);
          const cy = (t.q + t.r) * (HEX_H * 0.5) - t.elevation * 2.2;
          const col = tileFill(t.kind, t.is_flooded);

          // Isometric diamond tile
          mapG
            .poly([cx, cy - HEX_H / 2, cx + HEX_W / 2, cy, cx, cy + HEX_H / 2, cx - HEX_W / 2, cy])
            .fill(col)
            .stroke({ width: 0.75, color: 0x1a1510, alpha: 0.35 });

          // City Ziggurat Miniature
          if (t.kind === 'city_site') {
            const isOwn = t.city_id === playerCityRef.current;
            const bannerCol = isOwn ? 0xf2c96b : t.landmark_name?.includes('Nippur') ? 0x5ca0ff : 0xd9614a;
            // Stepped mudbrick base
            overlayG.rect(cx - 8, cy - 8, 16, 8).fill(0xd6a063).stroke({ width: 1, color: 0x3b2817 });
            overlayG.rect(cx - 5, cy - 14, 10, 6).fill(0x1d3e8a).stroke({ width: 1, color: 0x112454 });
            // Banner mast
            overlayG.moveTo(cx, cy - 14).lineTo(cx, cy - 23).stroke({ width: 1.5, color: 0xf4ebdd });
            overlayG.poly([cx, cy - 23, cx + 8, cy - 20, cx, cy - 17]).fill(bannerCol);

            if (t.landmark_name) {
              const label = new Text({
                text: isOwn ? `${t.landmark_name} (You)` : t.landmark_name,
                style: new TextStyle({
                  fontFamily: 'Plus Jakarta Sans, sans-serif',
                  fontSize: 11,
                  fontWeight: isOwn ? '700' : '600',
                  fill: isOwn ? 0xf7d88b : 0xf4ebdd,
                  stroke: { color: 0x14110e, width: 3 },
                }),
              });
              label.anchor.set(0.5, 0);
              label.position.set(cx, cy + 5);
              labelLayer.addChild(label);
            }
          } else if (t.kind === 'me_shrine' || (t.landmark_name && t.landmark_name.length > 0)) {
            overlayG.circle(cx, cy - 4, 4.5).fill(t.kind === 'me_shrine' ? 0x62b6ff : 0xd9a441).stroke({ width: 1, color: 0x14110e });
            const label = new Text({
              text: t.landmark_name || 'Sacred Me',
              style: new TextStyle({
                fontFamily: 'Plus Jakarta Sans, sans-serif',
                fontSize: 10,
                fontWeight: '600',
                fill: 0x9cd2ff,
                stroke: { color: 0x14110e, width: 2.5 },
              }),
            });
            label.anchor.set(0.5, 1);
            label.position.set(cx, cy - 10);
            labelLayer.addChild(label);
          }

          if (selRef.current && selRef.current.q === t.q && selRef.current.r === t.r) {
            overlayG
              .poly([cx, cy - HEX_H / 2, cx + HEX_W / 2, cy, cx, cy + HEX_H / 2, cx - HEX_W / 2, cy])
              .stroke({ width: 2.5, color: 0xf7d88b });
          }
        }
      };

      drawMap();

      // Drag to pan + click to select nearest tile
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
          let bestDist = 28;
          for (const t of tilesRef.current) {
            const cx = (t.q - t.r) * (HEX_W * 0.5);
            const cy = (t.q + t.r) * (HEX_H * 0.5) - t.elevation * 2.2;
            const d = Math.hypot(lx - cx, ly - cy);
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

      let prevSig = '';
      app.ticker.add(() => {
        const sig = `${tilesRef.current.length}|${selRef.current?.q ?? -1},${selRef.current?.r ?? -1}|${playerCityRef.current}`;
        if (sig !== prevSig) {
          prevSig = sig;
          drawMap();
        }
      });

      return () => {
        canvas.removeEventListener('pointerdown', onDown);
        window.removeEventListener('pointermove', onMove);
        window.removeEventListener('pointerup', onUp);
      };
    };

    let cleanup: (() => void) | undefined;
    init().then((fn) => {
      cleanup = fn;
    });

    return () => {
      destroyed = true;
      cleanup?.();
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
