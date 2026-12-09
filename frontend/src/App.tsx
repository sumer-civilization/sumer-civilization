import { useCallback, useEffect, useMemo, useState } from 'react';
import { api, getToken, setToken } from './api';
import { CityDioramaCanvas } from './components/CityDioramaCanvas';
import { CommandPalette } from './components/CommandPalette';
import { DiplomacyAndTechView } from './components/DiplomacyAndTechView';
import { OnboardingView } from './components/OnboardingView';
import { ThroneRoomView } from './components/ThroneRoomView';
import { WarfareView } from './components/WarfareView';
import { WorldMapCanvas } from './components/WorldMapCanvas';
import type {
  BattleRecord,
  Catalog,
  ChronicleEntry,
  City,
  ClayContract,
  KingListRow,
  MapTile,
  MePayload,
  Resources,
} from './types';

type TabID = 'city' | 'map' | 'war' | 'diplomacy' | 'throne';

function getDistrictPreviewUrl(buildingId: string, city: City): string {
  if (buildingId === 'ziggurat') {
    const lvl = city.buildings.ziggurat || 1;
    if (lvl >= 5) return '/assets/sprites/city/ziggurat_tier3.png';
    if (lvl >= 3) return '/assets/sprites/city/ziggurat_tier2.png';
    return '/assets/sprites/city/ziggurat_tier1.png';
  }
  if (buildingId === 'rampart') return '/assets/sprites/city/rampart_tower.png';
  if (buildingId === 'barley_terraces') {
    if (city.farming_mode === 'fallow_flush') return '/assets/sprites/city/barley_fallow.png';
    return city.salinity >= 0.35 ? '/assets/sprites/city/barley_salted.png' : '/assets/sprites/city/barley_lush.png';
  }
  return `/assets/sprites/city/${buildingId}.png`;
}

function ResourceGlyph({ kind }: { kind: 'barley' | 'mudbrick' | 'bitumen' | 'bronze' | 'silver' | 'cedar' }) {
  switch (kind) {
    case 'barley':
      return (
        <svg className="res-glyph" viewBox="0 0 16 16" aria-hidden="true">
          <path d="M8 14V3M8 5L5 3M8 5l3-2M8 8L4.5 6M8 8l3.5-2M8 11L5 9M8 11l3-2" stroke="#9ec44e" strokeWidth="1.5" strokeLinecap="square" fill="none" />
        </svg>
      );
    case 'mudbrick':
      return (
        <svg className="res-glyph" viewBox="0 0 16 16" aria-hidden="true">
          <path d="M2 7l6-3.5L14 7 8 10.5 2 7z" fill="#e0b072" />
          <path d="M2 7v4l6 3.5v-4L2 7z" fill="#b37b42" />
          <path d="M14 7v4l-6 3.5v-4L14 7z" fill="#855529" />
        </svg>
      );
    case 'bitumen':
      return (
        <svg className="res-glyph" viewBox="0 0 16 16" aria-hidden="true">
          <path d="M8 2.2C6 5.4 4 7.8 4 10.3a4 4 0 0 0 8 0C12 7.8 10 5.4 8 2.2z" fill="#3a332e" stroke="#a68a6a" strokeWidth="1.2" />
          <circle cx="6.8" cy="10.2" r="1" fill="#8b7d72" />
        </svg>
      );
    case 'bronze':
      return (
        <svg className="res-glyph" viewBox="0 0 16 16" aria-hidden="true">
          <path d="M3 11.5L5.2 6h5.6L13 11.5H3z" fill="#d9873c" stroke="#f7c873" strokeWidth="1" />
          <path d="M5.5 7.5h5" stroke="#ffe19e" strokeWidth="1.2" />
        </svg>
      );
    case 'silver':
      return (
        <svg className="res-glyph" viewBox="0 0 16 16" aria-hidden="true">
          <circle cx="8" cy="8" r="4.6" fill="none" stroke="#d8dee6" strokeWidth="2" />
          <circle cx="8" cy="8" r="2.2" fill="none" stroke="#8a97a6" strokeWidth="1" />
        </svg>
      );
    case 'cedar':
      return (
        <svg className="res-glyph" viewBox="0 0 16 16" aria-hidden="true">
          <path d="M8 2.5L4.5 6.5h7L8 2.5zM3.5 9.5h9L8 5.2 3.5 9.5zM3 12.2h10L8 8.2 3 12.2z" fill="#528a42" />
          <rect x="7" y="12" width="2" height="2.5" fill="#8a5a32" />
        </svg>
      );
  }
}

export function App() {
  const [catalog, setCatalog] = useState<Catalog | null>(null);
  const [me, setMe] = useState<MePayload | null>(null);
  const [loading, setLoading] = useState(true);
  const [tab, setTab] = useState<TabID>('city');
  const [selectedBuilding, setSelectedBuilding] = useState('ziggurat');
  const [mapTiles, setMapTiles] = useState<MapTile[]>([]);
  const [selectedTile, setSelectedTile] = useState<MapTile | null>(null);
  const [worldCities, setWorldCities] = useState<City[]>([]);
  const [battles, setBattles] = useState<BattleRecord[]>([]);
  const [contracts, setContracts] = useState<ClayContract[]>([]);
  const [chronicle, setChronicle] = useState<ChronicleEntry[]>([]);
  const [kingList, setKingList] = useState<KingListRow[]>([]);
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [toast, setToast] = useState<string | null>(null);
  const [nowMs, setNowMs] = useState(() => Date.now());

  const showToast = useCallback((msg: string) => {
    setToast(msg);
    window.setTimeout(() => {
      setToast((prev) => (prev === msg ? null : prev));
    }, 4500);
  }, []);

  const loadAuthenticatedState = useCallback(async () => {
    try {
      const [meData, mapData, wc, bat, ctr, chr, kl] = await Promise.all([
        api.getMe(),
        api.getWorldMap(),
        api.getWorldCities(),
        api.listBattles(),
        api.listContracts(),
        api.getChronicle(),
        api.getKingList(),
      ]);
      setMe(meData);
      setMapTiles(mapData.tiles);
      setWorldCities(wc.cities);
      setBattles(bat.battles);
      setContracts(ctr.contracts);
      setChronicle(chr.entries);
      setKingList(kl.king_list);
    } catch {
      setToken(null);
      setMe(null);
    }
  }, []);

  useEffect(() => {
    const boot = async () => {
      try {
        const cat = await api.getCatalog();
        setCatalog(cat);
        if (getToken()) {
          await loadAuthenticatedState();
        }
      } finally {
        setLoading(false);
      }
    };
    void boot();
  }, [loadAuthenticatedState]);

  // Smooth 1-second local clock for lazy-interpolated resources & event countdowns
  useEffect(() => {
    const id = window.setInterval(() => setNowMs(Date.now()), 1000);
    return () => window.clearInterval(id);
  }, []);

  // WebSocket live push updates (events completing, MCP agent calls, battles)
  useEffect(() => {
    const token = getToken();
    if (!me || !token) return;
    const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
    const ws = new WebSocket(`${proto}//${window.location.host}/ws?token=${encodeURIComponent(token)}`);
    ws.onmessage = () => {
      void loadAuthenticatedState();
    };
    return () => ws.close();
  }, [me?.player.id, loadAuthenticatedState]);

  // Global `/` and `Ctrl+K` Command Palette shortcut
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      const typing = target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.tagName === 'SELECT');
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setPaletteOpen((v) => !v);
      } else if (!typing && e.key === '/') {
        e.preventDefault();
        setPaletteOpen(true);
      } else if (e.key === 'Escape') {
        setPaletteOpen(false);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const city = me?.cities[0] ?? null;

  // Client-side lazy interpolation matching server production equations
  const liveResources: Resources | null = useMemo(() => {
    if (!city) return null;
    const computedAt = Date.parse(city.last_computed_at);
    const elapsedHr = Math.max(0, (nowMs - computedAt) / 3600000);
    const cap = city.rates.granary_cap || 2500;
    return {
      barley: Math.min(cap, Math.max(0, city.resources.barley + city.rates.barley_net_per_hr * elapsedHr)),
      mudbrick: Math.min(cap, city.resources.mudbrick + city.rates.mudbrick_per_hr * elapsedHr),
      bitumen: Math.min(cap * 0.75, city.resources.bitumen + city.rates.bitumen_per_hr * elapsedHr),
      copper: city.resources.copper,
      tin: city.resources.tin,
      bronze: city.resources.bronze,
      silver: Math.min(cap * 2, city.resources.silver + city.rates.silver_per_hr * elapsedHr),
      cedar: city.resources.cedar,
    };
  }, [city, nowMs]);

  const executePaletteCommand = async (raw: string) => {
    if (!city) return;
    const parts = raw.trim().replace(/^\//, '').toLowerCase().split(/\s+/);
    const cmd = parts[0];
    try {
      if (cmd === 'map') setTab('map');
      else if (cmd === 'city') setTab('city');
      else if (cmd === 'war') setTab('war');
      else if (cmd === 'diplomacy' || cmd === 'tech') setTab('diplomacy');
      else if (cmd === 'throne' || cmd === 'mcp' || cmd === 'seal') setTab('throne');
      else if (cmd === 'checkin') {
        const res = await api.throneCheckin();
        showToast(res.message);
        await loadAuthenticatedState();
      } else if (cmd === 'upgrade' && parts[1]) {
        await api.upgradeBuilding(city.id, parts[1]);
        showToast(`Queued ${parts[1]} upgrade.`);
        await loadAuthenticatedState();
      } else if (cmd === 'train' && parts[1]) {
        await api.trainUnits(city.id, parts[1], Number(parts[2] || 5));
        showToast(`Training ${parts[2] || 5} ${parts[1]}.`);
        await loadAuthenticatedState();
      } else if (cmd === 'barge' && parts[1]) {
        await api.dispatchTrade(city.id, parts[1], Number(parts[2] || 100));
        showToast(`Dispatched trade barge to ${parts[1]}.`);
        await loadAuthenticatedState();
      } else if (cmd === 'fallow' || cmd === 'balanced' || cmd === 'intensive') {
        const mode = cmd === 'fallow' ? 'fallow_flush' : cmd;
        await api.setHydrology(city.id, mode, undefined);
        showToast(`Terraces switched to ${mode.replace('_', ' ')}.`);
        await loadAuthenticatedState();
      } else if (cmd === 'sluice') {
        await api.setHydrology(city.id, undefined, !city.sluice_raised);
        showToast(`Upstream canal sluice ${!city.sluice_raised ? 'raised' : 'lowered'}.`);
        await loadAuthenticatedState();
      } else {
        showToast(`Unknown decree: ${raw}`);
      }
    } catch (e) {
      showToast(e instanceof Error ? e.message : 'Command failed');
    }
  };

  if (loading || !catalog) {
    return (
      <div className="loading-screen">
        <h1>SUMER: River of Decrees</h1>
        <p>Preparing the alluvial basin...</p>
      </div>
    );
  }

  if (!me || !city || !liveResources) {
    return <OnboardingView deities={catalog.deities} onAuthenticated={loadAuthenticatedState} />;
  }

  const selSpec = catalog.buildings.find((b) => b.id === selectedBuilding) || catalog.buildings[0];
  const selMeta = me.upgrade_meta[selSpec.id];

  return (
    <div className="app-shell">
      <header className="top-nav">
        <div className="brand-group">
          <span className="brand-wordmark">SUMER</span>
          <span className="season-label">
            Day {me.season.current_day}/42 · {me.season.act_title}
          </span>
        </div>

        <nav className="nav-tabs" aria-label="Primary">
          {(
            [
              ['city', 'City Diorama'],
              ['map', 'Two-Rivers Map'],
              ['war', 'Warfare & Stele'],
              ['diplomacy', 'Edubba & Contracts'],
              ['throne', 'Throne & MCP'],
            ] as [TabID, string][]
          ).map(([id, label]) => (
            <button
              key={id}
              type="button"
              className={tab === id ? 'active' : ''}
              onClick={() => setTab(id)}
            >
              {label}
            </button>
          ))}
        </nav>

        <div className="nav-actions">
          <button type="button" className="btn-palette" onClick={() => setPaletteOpen(true)}>
            Decree <span>/</span>
          </button>
          <button
            type="button"
            className="btn-ghost"
            onClick={() => {
              setToken(null);
              setMe(null);
            }}
          >
            Sign Out
          </button>
        </div>
      </header>

      <section className="resource-bar" aria-label="Empire resources">
        <div className="res-cell">
          <ResourceGlyph kind="barley" />
          <span>Barley</span>
          <strong className="tabular">{Math.floor(liveResources.barley)}</strong>
          <em>{city.rates.barley_net_per_hr >= 0 ? `+${Math.round(city.rates.barley_net_per_hr)}/h` : `${Math.round(city.rates.barley_net_per_hr)}/h`}</em>
        </div>
        <div className="res-cell">
          <ResourceGlyph kind="mudbrick" />
          <span>Mudbrick</span>
          <strong className="tabular">{Math.floor(liveResources.mudbrick)}</strong>
          <em>+{Math.round(city.rates.mudbrick_per_hr)}/h</em>
        </div>
        <div className="res-cell">
          <ResourceGlyph kind="bitumen" />
          <span>Bitumen</span>
          <strong className="tabular">{Math.floor(liveResources.bitumen)}</strong>
          <em>+{Math.round(city.rates.bitumen_per_hr)}/h</em>
        </div>
        <div className="res-cell">
          <ResourceGlyph kind="bronze" />
          <span>Bronze</span>
          <strong className="tabular">{Math.floor(liveResources.bronze)}</strong>
          <em>
            Cu {Math.floor(liveResources.copper)} · Sn {Math.floor(liveResources.tin)}
          </em>
        </div>
        <div className="res-cell">
          <ResourceGlyph kind="silver" />
          <span>Silver</span>
          <strong className="tabular">{Math.floor(liveResources.silver)}</strong>
          <em>+{Math.round(city.rates.silver_per_hr)}/h</em>
        </div>
        <div className="res-cell">
          <ResourceGlyph kind="cedar" />
          <span>Cedar</span>
          <strong className="tabular">{Math.floor(liveResources.cedar)}</strong>
          <em>Ziggurat Tier {city.buildings.ziggurat || 1}/7</em>
        </div>
        <button
          type="button"
          className={`lease-pill ${me.lease.active ? 'ok' : 'expired'}`}
          onClick={() => setTab('throne')}
        >
          {me.lease.active
            ? `Throne Lease: ${Math.floor(me.lease.hours_remaining)}h`
            : 'Silent Throne (MCP Cut Off)'}
        </button>
      </section>

      {toast && <div className="toast-banner">{toast}</div>}

      <main className="main-stage">
        {tab === 'city' && (
          <div className="stage-split">
            <CityDioramaCanvas
              city={city}
              selectedBuilding={selectedBuilding}
              onSelectBuilding={setSelectedBuilding}
            />
            <aside className="side-inspector">
              <div className="inspector-header">
                <div>
                  <h2>{city.name}</h2>
                  <p className="muted-copy">
                    {me.player.display_name} · Patron {me.player.patron_deity.toUpperCase()} · ({city.q}, {city.r})
                  </p>
                </div>
              </div>

              <div className="inspector-block">
                <div className="district-preview-row">
                  <div className="district-thumb-frame">
                    <img
                      src={getDistrictPreviewUrl(selSpec.id, city)}
                      alt={selSpec.name}
                      className="district-thumb-img"
                    />
                  </div>
                  <div className="district-preview-meta">
                    <div className="block-title-row">
                      <h3>
                        {selSpec.name} ({selSpec.sumerian_name})
                      </h3>
                      <strong className="tabular district-lvl-tag">
                        Lv {selMeta?.level ?? 1} / {selSpec.max_level}
                      </strong>
                    </div>
                    <p className="muted-copy">{selSpec.description}</p>
                  </div>
                </div>
                {selMeta && selMeta.level < selMeta.max_level && (
                  <>
                    <div className="cost-line tabular">
                      Next level:{' '}
                      {Object.entries(selMeta.next_cost)
                        .filter(([, v]) => v > 0)
                        .map(([k, v]) => `${v} ${k}`)
                        .join(' · ')}{' '}
                      ({selMeta.next_seconds}s)
                    </div>
                    <button
                      type="button"
                      className="btn-primary full-width"
                      onClick={async () => {
                        try {
                          await api.upgradeBuilding(city.id, selSpec.id);
                          showToast(`Started upgrading ${selSpec.name}.`);
                          await loadAuthenticatedState();
                        } catch (e) {
                          showToast(e instanceof Error ? e.message : 'Upgrade failed');
                        }
                      }}
                    >
                      Upgrade {selSpec.name}
                    </button>
                  </>
                )}
              </div>

              <div className="inspector-block">
                <h3>Hydraulics &amp; Soil Salinization</h3>
                <p className="muted-copy">
                  Flow {Math.round(city.rates.effective_canal_flow)}/100 · Salinity {(city.salinity * 100).toFixed(1)}% ({city.rates.salinity_per_day >= 0 ? '+' : ''}
                  {(city.rates.salinity_per_day * 100).toFixed(2)}%/day)
                </p>
                <div className="segmented-tabs compact">
                  {(
                    [
                      ['intensive', 'Intensive'],
                      ['balanced', 'Balanced'],
                      ['fallow_flush', 'Fallow Flush'],
                    ] as const
                  ).map(([m, lbl]) => (
                    <button
                      key={m}
                      type="button"
                      className={city.farming_mode === m ? 'active' : ''}
                      onClick={async () => {
                        await api.setHydrology(city.id, m, undefined);
                        showToast(`Terraces set to ${lbl}.`);
                        await loadAuthenticatedState();
                      }}
                    >
                      {lbl}
                    </button>
                  ))}
                </div>
                <label className="checkbox-row">
                  <input
                    type="checkbox"
                    checked={city.sluice_raised}
                    onChange={async (e) => {
                      await api.setHydrology(city.id, undefined, e.target.checked);
                      showToast(e.target.checked ? 'Diversion sluice raised (+20 local flow, drains downstream).' : 'Diversion sluice lowered.');
                      await loadAuthenticatedState();
                    }}
                  />
                  <span>Raise Upstream Diversion Sluice (+20 flow)</span>
                </label>
              </div>

              <div className="inspector-block">
                <h3>Dilmun &amp; Elam Trade Barges</h3>
                <p className="muted-copy">Spend 80 Silver to import Bronze ores or Cedar timber.</p>
                <div className="barge-row">
                  <button
                    type="button"
                    className="btn-secondary"
                    onClick={async () => {
                      try {
                        await api.dispatchTrade(city.id, 'dilmun', 80);
                        showToast('Merchant barge launched to Dilmun for Copper.');
                        await loadAuthenticatedState();
                      } catch (e) {
                        showToast(e instanceof Error ? e.message : 'Trade failed');
                      }
                    }}
                  >
                    Dilmun (Copper)
                  </button>
                  <button
                    type="button"
                    className="btn-secondary"
                    onClick={async () => {
                      try {
                        await api.dispatchTrade(city.id, 'elam', 80);
                        showToast('Caravan dispatched to Elam for Tin.');
                        await loadAuthenticatedState();
                      } catch (e) {
                        showToast(e instanceof Error ? e.message : 'Trade failed');
                      }
                    }}
                  >
                    Elam (Tin)
                  </button>
                  <button
                    type="button"
                    className="btn-secondary"
                    onClick={async () => {
                      try {
                        await api.dispatchTrade(city.id, 'cedar', 80);
                        showToast('Timber raft sent north for Sacred Cedar.');
                        await loadAuthenticatedState();
                      } catch (e) {
                        showToast(e instanceof Error ? e.message : 'Trade failed');
                      }
                    }}
                  >
                    Cedar North
                  </button>
                </div>
              </div>

              <div className="inspector-block">
                <h3>Active Queues ({me.pending_events.length})</h3>
                {me.pending_events.length === 0 ? (
                  <p className="muted-copy">All scribes and builders await orders.</p>
                ) : (
                  <ul className="queue-list">
                    {me.pending_events.slice(0, 6).map((ev) => {
                      const remSec = Math.max(0, Math.ceil((Date.parse(ev.exec_at) - nowMs) / 1000));
                      return (
                        <li key={ev.id}>
                          <span>
                            {ev.event_type.replace(/_/g, ' ')} {ev.origin === 'mcp' ? '(MCP)' : ''}
                          </span>
                          <strong className="tabular">{remSec}s</strong>
                        </li>
                      );
                    })}
                  </ul>
                )}
              </div>
            </aside>
          </div>
        )}

        {tab === 'map' && (
          <div className="stage-split">
            <WorldMapCanvas
              tiles={mapTiles}
              playerCityId={city.id}
              selectedTile={selectedTile}
              onSelectTile={setSelectedTile}
            />
            <aside className="side-inspector">
              <div className="inspector-header">
                <h2>Two-Rivers Basin</h2>
                <p className="muted-copy">{me.season.act_omen}</p>
              </div>
              {selectedTile ? (
                <div className="inspector-block">
                  <h3>{selectedTile.landmark_name || `${selectedTile.kind.replace('_', ' ')} Hex`}</h3>
                  <dl className="kv-grid tabular">
                    <dt>Coordinates</dt>
                    <dd>
                      ({selectedTile.q}, {selectedTile.r})
                    </dd>
                    <dt>Zone</dt>
                    <dd>{selectedTile.zone.replace(/_/g, ' ')}</dd>
                    <dt>Elevation</dt>
                    <dd>Tier {selectedTile.elevation} {selectedTile.is_flooded ? '(Submerged)' : '(Dry)'}</dd>
                    <dt>River Pressure</dt>
                    <dd>{Math.round(selectedTile.water_pressure)} / 100</dd>
                    <dt>Regional Salt</dt>
                    <dd>{(selectedTile.salinity * 100).toFixed(1)}%</dd>
                    {selectedTile.owner_name && (
                      <>
                        <dt>Ruler</dt>
                        <dd>{selectedTile.owner_name}</dd>
                      </>
                    )}
                  </dl>
                  {selectedTile.city_id && selectedTile.city_id !== city.id && (
                    <button type="button" className="btn-primary full-width" onClick={() => setTab('war')}>
                      Plan Campaign Against {selectedTile.landmark_name}
                    </button>
                  )}
                </div>
              ) : (
                <div className="inspector-block">
                  <p className="muted-copy">
                    Select any hex on the Tigris &amp; Euphrates basin to inspect hydrology, elevation, Sacred Me shrines, or rival city-states.
                  </p>
                </div>
              )}

              <div className="inspector-block">
                <h3>Rival City-States ({worldCities.length})</h3>
                <ul className="queue-list">
                  {worldCities.slice(0, 10).map((wc) => (
                    <li key={wc.id}>
                      <span>
                        {wc.name} ({wc.q}, {wc.r})
                      </span>
                      <span className="muted-copy">{wc.patron_deity}</span>
                    </li>
                  ))}
                </ul>
              </div>
            </aside>
          </div>
        )}

        {tab === 'war' && (
          <WarfareView
            city={city}
            worldCities={worldCities}
            catalog={catalog}
            battles={battles}
            onRefresh={loadAuthenticatedState}
            onToast={showToast}
          />
        )}

        {tab === 'diplomacy' && (
          <DiplomacyAndTechView
            city={city}
            worldCities={worldCities}
            catalog={catalog}
            contracts={contracts}
            chronicle={chronicle}
            kingList={kingList}
            onRefresh={loadAuthenticatedState}
            onToast={showToast}
          />
        )}

        {tab === 'throne' && (
          <ThroneRoomView
            me={me}
            catalog={catalog}
            onRefresh={loadAuthenticatedState}
            onToast={showToast}
          />
        )}
      </main>

      <CommandPalette open={paletteOpen} onClose={() => setPaletteOpen(false)} onExecute={executePaletteCommand} />
    </div>
  );
}
