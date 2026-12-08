import { useState } from 'react';
import { api } from '../api';
import type { Catalog, ChronicleEntry, City, ClayContract, KingListRow } from '../types';

interface Props {
  city: City;
  worldCities: City[];
  catalog: Catalog;
  contracts: ClayContract[];
  chronicle: ChronicleEntry[];
  kingList: KingListRow[];
  onRefresh: () => Promise<void>;
  onToast: (msg: string) => void;
}

export function DiplomacyAndTechView({
  city,
  worldCities,
  catalog,
  contracts,
  chronicle,
  kingList,
  onRefresh,
  onToast,
}: Props) {
  const rivals = worldCities.filter((c) => c.player_id !== city.player_id);
  const [targetPlayerId, setTargetPlayerId] = useState(rivals[0]?.player_id || '');
  const [contractType, setContractType] = useState('water_accord');
  const [terms, setTerms] = useState('Maintain open Euphrates sluice gates and free merchant passage.');

  const schools = ['Hydraulics', 'Metallurgy & War', 'Statecraft & Trade', 'Astral Divination'];

  const handleResearch = async (techId: string) => {
    try {
      await api.researchTech(city.id, techId);
      onToast(`Edubba scribes began inscribing ${techId.replace(/_/g, ' ')}.`);
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Research failed');
    }
  };

  const handlePropose = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!targetPlayerId) return;
    try {
      await api.proposeContract(targetPlayerId, contractType, terms, 7);
      onToast('Binding Clay Contract stamped and recorded.');
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Contract failed');
    }
  };

  const handleBreak = async (id: string) => {
    try {
      await api.breakContract(id);
      onToast('Clay Seal shattered! Utu’s Disfavor (-20% trade yield for 48h) broadcast across Sumer.');
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Break failed');
    }
  };

  return (
    <div className="workspace-scroll">
      <section className="panel-section">
        <h2>Edubba Cuneiform Tech Tree (Edubba Lv {city.buildings.edubba || 1})</h2>
        <div className="school-grid">
          {schools.map((school) => (
            <div key={school} className="school-column">
              <h3>{school}</h3>
              {catalog.techs
                .filter((t) => t.school === school)
                .map((tech) => {
                  const done = !!city.techs[tech.id];
                  const prereqMet = !tech.prereq || !!city.techs[tech.prereq];
                  const edubbaMet = (city.buildings.edubba || 1) >= tech.min_edubba_level;
                  return (
                    <div key={tech.id} className={`tech-item ${done ? 'inscribed' : ''}`}>
                      <div className="tech-head">
                        <strong>{tech.name}</strong>
                        <span>{done ? 'Inscribed' : `Edubba ${tech.min_edubba_level}`}</span>
                      </div>
                      <p>{tech.description}</p>
                      {!done && (
                        <div className="tech-footer">
                          <span className="tabular">
                            {Object.entries(tech.cost)
                              .filter(([, v]) => v > 0)
                              .map(([k, v]) => `${v} ${k}`)
                              .join(' · ')}
                          </span>
                          <button
                            type="button"
                            className="btn-secondary"
                            disabled={!prereqMet || !edubbaMet}
                            onClick={() => handleResearch(tech.id)}
                          >
                            Inscribe
                          </button>
                        </div>
                      )}
                    </div>
                  );
                })}
            </div>
          ))}
        </div>
      </section>

      <div className="split-two">
        <section className="panel-section">
          <h2>Binding Clay Contracts</h2>
          <form onSubmit={handlePropose} className="stack-form">
            <div className="form-grid">
              <label>
                <span>Counterparty city-state</span>
                <select value={targetPlayerId} onChange={(e) => setTargetPlayerId(e.target.value)}>
                  {rivals.map((rc) => (
                    <option key={rc.id} value={rc.player_id}>
                      {rc.name} ({rc.owner_name})
                    </option>
                  ))}
                </select>
              </label>
              <label>
                <span>Contract type</span>
                <select value={contractType} onChange={(e) => setContractType(e.target.value)}>
                  <option value="water_accord">Water-Sharing Accord</option>
                  <option value="nap">Non-Aggression Pact</option>
                  <option value="river_toll">River Toll Charter</option>
                  <option value="vassalage">Tribute Vassalage</option>
                </select>
              </label>
            </div>
            <label>
              <span>Inscribed terms</span>
              <input value={terms} onChange={(e) => setTerms(e.target.value)} required />
            </label>
            <button type="submit" className="btn-primary">
              Stamp Clay Contract (7 Days)
            </button>
          </form>

          <div className="divider-block">
            {contracts.length === 0 ? (
              <p className="muted-copy">No active Clay Contracts yet.</p>
            ) : (
              <div className="table-wrap">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Parties</th>
                      <th>Type</th>
                      <th>Status</th>
                      <th></th>
                    </tr>
                  </thead>
                  <tbody>
                    {contracts.map((c) => (
                      <tr key={c.id}>
                        <td>
                          {c.proposer_name} &amp; {c.target_name}
                        </td>
                        <td>{c.contract_type.replace('_', ' ')}</td>
                        <td>{c.status}</td>
                        <td>
                          {c.status === 'active' && (
                            <button type="button" className="btn-danger-link" onClick={() => handleBreak(c.id)}>
                              Break Oath
                            </button>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </section>

        <section className="panel-section">
          <h2>Sumerian King List &amp; Living Chronicle</h2>
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>Ruler &amp; City</th>
                  <th>Patron</th>
                  <th>Ziggurat</th>
                  <th>Legitimacy</th>
                </tr>
              </thead>
              <tbody>
                {kingList.slice(0, 8).map((k) => (
                  <tr key={k.player_id}>
                    <td>
                      <strong>{k.city_name}</strong> ({k.display_name})
                    </td>
                    <td>{k.patron_deity}</td>
                    <td className="tabular">Tier {k.ziggurat_level}</td>
                    <td className="tabular">{k.legitimacy_score}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <div className="divider-block">
            <h3>Recent World Omens &amp; Dispatches</h3>
            <ul className="chronicle-list">
              {chronicle.slice(0, 6).map((ch) => (
                <li key={ch.id}>
                  <strong>{ch.title}</strong>
                  <p>{ch.body}</p>
                </li>
              ))}
            </ul>
          </div>
        </section>
      </div>
    </div>
  );
}
