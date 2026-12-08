import { useState } from 'react';
import { api } from '../api';
import type { Catalog, MePayload } from '../types';

interface Props {
  me: MePayload;
  catalog: Catalog;
  onRefresh: () => Promise<void>;
  onToast: (msg: string) => void;
}

const TIER_INFO: Record<string, { label: string; desc: string }> = {
  oracle: { label: 'Tier 0: Oracle (Read-Only)', desc: 'Analyze maps, simulate battles, and stream raid alerts. Zero write tools.' },
  royal_scribe: { label: 'Tier 1: Royal Scribe (Default)', desc: 'Reads + routine canal/fallow upkeep, infirmary healing, and capped Dilmun trade barges.' },
  war_minister: { label: 'Tier 2: War Minister', desc: 'Adds building queues, tablet research, and defensive unit training.' },
  sovereign_proxy: { label: 'Tier 3: Sovereign Proxy (Full)', desc: 'Full ruthless MCP authority including offensive wars and binding Clay Contracts.' },
};

export function ThroneRoomView({ me, catalog, onRefresh, onToast }: Props) {
  const [label, setLabel] = useState('Claude Sukkal');
  const [tier, setTier] = useState('royal_scribe');
  const [tradeCap, setTradeCap] = useState(250);
  const [mintedToken, setMintedToken] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const leasePct = Math.max(0, Math.min(100, (me.lease.hours_remaining / me.lease.total_duration_hours) * 100));

  const handleCheckin = async () => {
    setBusy(true);
    try {
      const res = await api.throneCheckin();
      onToast(res.message);
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Check-in failed');
    } finally {
      setBusy(false);
    }
  };

  const handleSimulateExpiry = async () => {
    setBusy(true);
    try {
      const res = await api.simulateLeaseExpiry();
      onToast(res.message);
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Failed to simulate expiry');
    } finally {
      setBusy(false);
    }
  };

  const handleMint = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const res = await api.mintSeal(label, tier, undefined, tradeCap);
      setMintedToken(res.raw_token);
      onToast(`Cylinder Seal carved (${TIER_INFO[tier]?.label || tier}).`);
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Failed to mint seal');
    } finally {
      setBusy(false);
    }
  };

  const handleTierSwitch = async (sealId: string, nextTier: string, cap: number) => {
    try {
      await api.updateSeal(sealId, nextTier, catalog.mcp_presets[nextTier] || ['sumer:read'], cap);
      onToast(`Updated Seal permissions to ${nextTier}.`);
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Update failed');
    }
  };

  const handleRevoke = async (sealId: string) => {
    try {
      await api.revokeSeal(sealId);
      onToast('Cylinder Seal shattered and revoked.');
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Revoke failed');
    }
  };

  const handlePetition = async (petitionId: string, choiceId: string) => {
    try {
      await api.resolvePetition(petitionId, choiceId);
      onToast('Royal decree stamped and Throne Lease renewed.');
      await onRefresh();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Petition failed');
    }
  };

  const mcpConfigSnippet = mintedToken
    ? JSON.stringify(
        {
          mcpServers: {
            'sumer-sukkal': {
              url: `${window.location.origin}/v1/mcp`,
              headers: {
                Authorization: `Bearer ${mintedToken}`,
              },
            },
          },
        },
        null,
        2
      )
    : null;

  return (
    <div className="workspace-scroll">
      <section className="throne-banner">
        <img
          src="/assets/concept-characters-sukkal.png"
          alt="Sumerian Lugal, Sukkal Vizier, Phalanx, Battle-Cart, and Anzu"
          className="throne-art"
        />
        <div className="throne-mandate">
          <h2>Throne Room &amp; Seven-Day Royal Mandate</h2>
          <p>
            Your MCP Vizier (Sukkal) acts with whatever permissions you carve into its Cylinder Seal, but if you do not appear in the browser Throne Room once every 168 hours, all MCP access severs immediately.
          </p>

          <div className="lease-meter">
            <div className="lease-meta">
              <strong>
                {me.lease.active
                  ? `Mandate active · ${me.lease.hours_remaining.toFixed(1)}h remaining`
                  : 'Silent Throne · MCP access severed'}
              </strong>
              <span>7-day human tether</span>
            </div>
            <div className="progress-track">
              <div
                className={`progress-fill ${me.lease.active ? 'ok' : 'expired'}`}
                style={{ width: `${leasePct}%` }}
              />
            </div>
          </div>

          <div className="action-row">
            <button type="button" className="btn-primary" disabled={busy} onClick={handleCheckin}>
              Stamp Clay Seal (Sit on Throne)
            </button>
            <button type="button" className="btn-secondary" disabled={busy} onClick={handleSimulateExpiry}>
              Test 7-Day Cutoff
            </button>
          </div>
        </div>
      </section>

      <div className="split-two">
        <section className="panel-section">
          <h2>Carve an MCP Cylinder Seal</h2>
          <p className="muted-copy">
            Connect Claude, Cursor, or any Streamable HTTP MCP agent to <code>{window.location.origin}/v1/mcp</code>. Default tier is Royal Scribe.
          </p>

          <form onSubmit={handleMint} className="stack-form">
            <div className="form-grid">
              <label>
                <span>Seal label</span>
                <input value={label} onChange={(e) => setLabel(e.target.value)} required />
              </label>
              <label>
                <span>Trade barge silver cap</span>
                <input
                  type="number"
                  min={50}
                  max={5000}
                  value={tradeCap}
                  onChange={(e) => setTradeCap(Number(e.target.value))}
                />
              </label>
            </div>

            <div className="tier-list">
              {Object.entries(TIER_INFO).map(([k, info]) => (
                <label key={k} className={`tier-row ${tier === k ? 'selected' : ''}`}>
                  <input type="radio" name="mcp_tier" checked={tier === k} onChange={() => setTier(k)} />
                  <div>
                    <strong>{info.label}</strong>
                    <p>{info.desc}</p>
                  </div>
                </label>
              ))}
            </div>

            <button type="submit" className="btn-primary" disabled={busy}>
              Mint Cylinder Seal
            </button>
          </form>

          {mcpConfigSnippet && (
            <div className="token-reveal">
              <div className="token-reveal-head">
                <strong>New MCP Configuration (shown once)</strong>
                <button
                  type="button"
                  className="btn-secondary"
                  onClick={() => {
                    navigator.clipboard?.writeText(mcpConfigSnippet);
                    onToast('Copied MCP JSON configuration.');
                  }}
                >
                  Copy JSON
                </button>
              </div>
              <pre>{mcpConfigSnippet}</pre>
            </div>
          )}

          <div className="divider-block">
            <h3>Active &amp; Revoked Seals</h3>
            {me.mcp_seals.length === 0 ? (
              <p className="muted-copy">No Cylinder Seals carved yet. Mint one above to connect an AI agent.</p>
            ) : (
              <div className="table-wrap">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Label</th>
                      <th>Token</th>
                      <th>Permission tier</th>
                      <th>Status</th>
                      <th></th>
                    </tr>
                  </thead>
                  <tbody>
                    {me.mcp_seals.map((s) => (
                      <tr key={s.id}>
                        <td>{s.label}</td>
                        <td className="tabular">{s.token_preview}</td>
                        <td>
                          {s.revoked_at ? (
                            s.tier
                          ) : (
                            <select
                              value={s.tier}
                              onChange={(e) => handleTierSwitch(s.id, e.target.value, s.trade_silver_cap)}
                            >
                              {Object.entries(TIER_INFO).map(([k, v]) => (
                                <option key={k} value={k}>
                                  {v.label.replace(' (Read-Only)', '').replace(' (Default)', '').replace(' (Full)', '')}
                                </option>
                              ))}
                            </select>
                          )}
                        </td>
                        <td>{s.revoked_at ? 'Revoked' : me.lease.active ? 'Active' : 'Cut off (Silent Throne)'}</td>
                        <td>
                          {!s.revoked_at && (
                            <button type="button" className="btn-danger-link" onClick={() => handleRevoke(s.id)}>
                              Revoke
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
          <h2>Court Petitions</h2>
          {me.petitions.map((pet) => (
            <div key={pet.id} className="petition-block">
              <h3>{pet.title}</h3>
              <p>{pet.prompt}</p>
              {pet.resolved_choice ? (
                <p className="resolved-note">Decreed: {pet.outcome_text}</p>
              ) : (
                <div className="petition-choices">
                  {pet.choices.map((ch) => (
                    <button
                      key={ch.id}
                      type="button"
                      className="petition-choice-btn"
                      onClick={() => handlePetition(pet.id, ch.id)}
                    >
                      <strong>{ch.label}</strong>
                      <span>{ch.description}</span>
                      <span className="effect-hint">{ch.effect_hint}</span>
                    </button>
                  ))}
                </div>
              )}
            </div>
          ))}

          <div className="divider-block">
            <h2>Scribe Audit Ledger (Live MCP Calls)</h2>
            {me.mcp_audit.length === 0 ? (
              <p className="muted-copy">
                Every read, trade, upkeep, or blocked command executed by your AI Vizier will be inscribed here in real time.
              </p>
            ) : (
              <div className="table-wrap">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Tool / Method</th>
                      <th>Outcome</th>
                      <th>Detail</th>
                    </tr>
                  </thead>
                  <tbody>
                    {me.mcp_audit.slice(0, 14).map((row) => (
                      <tr key={row.id}>
                        <td>{row.tool_name || row.method}</td>
                        <td className={`status-${row.outcome}`}>{row.outcome}</td>
                        <td>{row.detail}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </section>
      </div>
    </div>
  );
}
