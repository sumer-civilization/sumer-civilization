import { useEffect, useState } from 'react';
import { api } from '../api';
import type { BattleRecord, BattleReport, Catalog, City } from '../types';

interface Props {
  city: City;
  worldCities: City[];
  catalog: Catalog;
  battles: BattleRecord[];
  onRefresh: () => Promise<void>;
  onToast: (msg: string) => void;
}

export function WarfareView({ city, worldCities, catalog, battles, onRefresh, onToast }: Props) {
  const rivals = worldCities.filter((c) => c.id !== city.id);
  const [targetId, setTargetId] = useState(rivals[0]?.id || '');
  const [mission, setMission] = useState<'raid' | 'siege' | 'river_assault'>('raid');
  const [sendUnits, setSendUnits] = useState<Record<string, number>>({
    levy: Math.min(12, city.units.levy || 0),
    phalanx: Math.min(8, city.units.phalanx || 0),
    archer: Math.min(6, city.units.archer || 0),
  });
  const [simResult, setSimResult] = useState<{ report: BattleReport; target_name: string } | null>(null);
  const [activeBattle, setActiveBattle] = useState<BattleReport | null>(battles[0]?.report || null);
  const [stelePhase, setStelePhase] = useState(0);
  const [trainCounts, setTrainCounts] = useState<Record<string, number>>({
    levy: 10,
    phalanx: 5,
    archer: 5,
    battle_cart: 2,
    war_barge: 2,
    sapper: 2,
    sacred_retinue: 2,
  });

  useEffect(() => {
    if (!targetId && rivals.length > 0) setTargetId(rivals[0].id);
  }, [rivals, targetId]);

  useEffect(() => {
    if (!activeBattle && battles.length > 0) setActiveBattle(battles[0].report);
  }, [battles, activeBattle]);

  const totalWounded = Object.values(city.wounded || {}).reduce((a, b) => a + b, 0);

  const handleTrain = async (unitId: string) => {
    const qty = trainCounts[unitId] || 1;
    try {
      await api.trainUnits(city.id, unitId, qty);
      onToast(`Queued training for ${qty} ${unitId.replace('_', ' ')}.`);
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Training failed');
    }
  };

  const handleHeal = async () => {
    try {
      await api.healWounded(city.id);
      onToast('Temple Infirmary restored wounded soldiers to your garrison.');
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Healing failed');
    }
  };

  const handleSimulate = async () => {
    if (!targetId) return;
    try {
      const res = await api.simulateBattle(targetId, sendUnits, mission === 'river_assault');
      setSimResult(res);
      setActiveBattle(res.report);
      setStelePhase(0);
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Simulation failed');
    }
  };

  const handleDispatch = async () => {
    if (!targetId) return;
    try {
      await api.dispatchArmy(city.id, targetId, sendUnits, mission);
      onToast('Army dispatched with Lugal’s Gaze (+10% live-order morale)!');
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Dispatch failed');
    }
  };

  return (
    <div className="workspace-scroll">
      <div className="split-two">
        <section className="panel-section">
          <h2>Garrison &amp; Bronze Barracks</h2>
          {totalWounded > 0 && (
            <div className="infirmary-strip">
              <div>
                <strong>Enki’s Mercy — {totalWounded} wounded in Temple Infirmary</strong>
                <span>Heal wounded back to active duty for {totalWounded * 12} Barley.</span>
              </div>
              <button type="button" className="btn-primary" onClick={handleHeal}>
                Heal Wounded
              </button>
            </div>
          )}

          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>Unit</th>
                  <th>Garrison</th>
                  <th>Atk / Def</th>
                  <th>Cost (per 1)</th>
                  <th>Train</th>
                </tr>
              </thead>
              <tbody>
                {catalog.units.map((u) => (
                  <tr key={u.id}>
                    <td>
                      <strong>{u.name}</strong>
                      <div className="sub-line">{u.role}</div>
                    </td>
                    <td className="tabular">{city.units[u.id] || 0}</td>
                    <td className="tabular">
                      {u.attack} / {u.defense}
                    </td>
                    <td className="tabular">
                      {Object.entries(u.cost)
                        .filter(([, v]) => v > 0)
                        .map(([k, v]) => `${v} ${k}`)
                        .join(', ')}
                    </td>
                    <td>
                      <div className="inline-train">
                        <input
                          type="number"
                          min={1}
                          max={100}
                          value={trainCounts[u.id] || 5}
                          onChange={(e) => setTrainCounts({ ...trainCounts, [u.id]: Number(e.target.value) })}
                        />
                        <button type="button" className="btn-secondary" onClick={() => handleTrain(u.id)}>
                          Train
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>

        <section className="panel-section">
          <h2>March Orders &amp; Deterministic Battle Simulator</h2>
          <div className="form-grid">
            <label>
              <span>Target city-state</span>
              <select value={targetId} onChange={(e) => setTargetId(e.target.value)}>
                {rivals.map((rc) => (
                  <option key={rc.id} value={rc.id}>
                    {rc.name} ({rc.q}, {rc.r}) · Ziggurat Lv {rc.buildings?.ziggurat || 1}
                  </option>
                ))}
              </select>
            </label>
            <label>
              <span>Campaign mission</span>
              <select value={mission} onChange={(e) => setMission(e.target.value as 'raid' | 'siege' | 'river_assault')}>
                <option value="raid">Overland Raid</option>
                <option value="siege">Wall Siege</option>
                <option value="river_assault">River War-Barge Assault (3× water speed)</option>
              </select>
            </label>
          </div>

          <div className="unit-picker-grid">
            {catalog.units.map((u) => {
              const avail = city.units[u.id] || 0;
              return (
                <label key={u.id}>
                  <span>
                    {u.name} ({avail})
                  </span>
                  <input
                    type="number"
                    min={0}
                    max={avail}
                    value={sendUnits[u.id] || 0}
                    onChange={(e) =>
                      setSendUnits({ ...sendUnits, [u.id]: Math.max(0, Math.min(avail, Number(e.target.value))) })
                    }
                  />
                </label>
              );
            })}
          </div>

          <div className="action-row">
            <button type="button" className="btn-secondary" onClick={handleSimulate}>
              Simulate 4-Phase Odds
            </button>
            <button type="button" className="btn-primary" onClick={handleDispatch}>
              March with Lugal’s Gaze (+10% Morale)
            </button>
          </div>

          {simResult && (
            <p className="sim-summary">
              Simulated vs {simResult.target_name}: <strong>{simResult.report.winner.toUpperCase()}</strong> wins (ratio{' '}
              {simResult.report.power_ratio}× · seed {simResult.report.seed_hex}).
            </p>
          )}
        </section>
      </div>

      <section className="panel-section stele-section">
        <div className="stele-header">
          <h2>Stele Battle Chronicle (4-Phase Relief Replay)</h2>
          {battles.length > 0 && (
            <select
              onChange={(e) => {
                const found = battles.find((b) => b.id === e.target.value);
                if (found) {
                  setActiveBattle(found.report);
                  setStelePhase(0);
                }
              }}
            >
              {battles.map((b) => (
                <option key={b.id} value={b.id}>
                  {b.attacker_name} vs {b.defender_name} ({b.winner} won)
                </option>
              ))}
            </select>
          )}
        </div>

        {!activeBattle ? (
          <p className="muted-copy">
            Run a Battle Simulation or dispatch a campaign above to carve a 4-phase Sumerian Relief Stele.
          </p>
        ) : (
          <div className="stele-frieze">
            <div className="stele-tabs">
              {activeBattle.phases.map((ph, idx) => (
                <button
                  key={ph.phase}
                  type="button"
                  className={stelePhase === idx ? 'active' : ''}
                  onClick={() => setStelePhase(idx)}
                >
                  Phase {ph.phase}: {ph.name}
                </button>
              ))}
            </div>
            {activeBattle.phases[stelePhase] && (
              <div className="stele-frame">
                <div className="stele-powers">
                  <div>
                    <span className="muted-label">Attacker Effective Power</span>
                    <strong className="tabular">{activeBattle.phases[stelePhase].attacker_power}</strong>
                  </div>
                  <div className="stele-verdict">
                    <strong>{activeBattle.winner === 'attacker' ? 'Attacker Victorious' : 'Defender Holds'}</strong>
                    <span>
                      Ratio {activeBattle.power_ratio}× · {activeBattle.attacker_lugals_gaze ? 'Lugal’s Gaze Active' : 'Standard Morale'}
                    </span>
                  </div>
                  <div>
                    <span className="muted-label">Defender Effective Power</span>
                    <strong className="tabular">{activeBattle.phases[stelePhase].defender_power}</strong>
                  </div>
                </div>
                <p className="stele-narrative">{activeBattle.phases[stelePhase].narrative}</p>
                <div className="stele-loot">
                  <span>
                    Plundered: {Math.round(activeBattle.plunder.barley)} Barley · {Math.round(activeBattle.plunder.mudbrick)}{' '}
                    Mudbrick · {Math.round(activeBattle.plunder.silver)} Silver
                  </span>
                  <span>
                    Walls: Lv {activeBattle.wall_level_before} → Lv {activeBattle.wall_level_after}
                  </span>
                </div>
              </div>
            )}
          </div>
        )}
      </section>
    </div>
  );
}
