import { useState } from 'react';
import { api, setToken } from '../api';
import type { DeitySpec } from '../types';

interface Props {
  deities: DeitySpec[];
  onAuthenticated: () => void;
}

export function OnboardingView({ deities, onAuthenticated }: Props) {
  const [mode, setMode] = useState<'register' | 'login'>('register');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [cityName, setCityName] = useState('Eridu-on-Silt');
  const [deity, setDeity] = useState('enki');
  const [nightWatch, setNightWatch] = useState(22);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    setBusy(true);
    try {
      if (mode === 'register') {
        const res = await api.register({
          username,
          password,
          display_name: displayName || `Ensi ${username}`,
          city_name: cityName,
          patron_deity: deity,
          night_watch_start_utc: nightWatch,
        });
        setToken(res.token);
      } else {
        const res = await api.login(username, password);
        setToken(res.token);
      }
      onAuthenticated();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to enter Sumer');
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="onboarding-shell">
      <div className="onboarding-backdrop" />
      <main className="onboarding-content">
        <header className="onboarding-hero">
          <h1>SUMER: River of Decrees</h1>
          <p>
            Carve canals between the Tigris and Euphrates, command bronze phalanxes, and bind an AI Vizier to your seven-day throne.
          </p>
        </header>

        <section className="onboarding-panel">
          <div className="segmented-tabs" role="tablist">
            <button
              type="button"
              role="tab"
              aria-selected={mode === 'register'}
              className={mode === 'register' ? 'active' : ''}
              onClick={() => setMode('register')}
            >
              Found a City-State
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={mode === 'login'}
              className={mode === 'login' ? 'active' : ''}
              onClick={() => setMode('login')}
            >
              Return to the Throne
            </button>
          </div>

          <form onSubmit={handleSubmit} className="onboarding-form">
            <div className="form-grid">
              <label>
                <span>Ruler handle</span>
                <input
                  required
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                  placeholder="gilgamesh"
                  autoComplete="username"
                />
              </label>
              <label>
                <span>Royal passphrase</span>
                <input
                  required
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Minimum 4 characters"
                  autoComplete={mode === 'register' ? 'new-password' : 'current-password'}
                />
              </label>
            </div>

            {mode === 'register' && (
              <>
                <div className="form-grid">
                  <label>
                    <span>City-state name</span>
                    <input
                      required
                      value={cityName}
                      onChange={(e) => setCityName(e.target.value)}
                      placeholder="New Uruk"
                    />
                  </label>
                  <label>
                    <span>Ruler title &amp; name</span>
                    <input
                      value={displayName}
                      onChange={(e) => setDisplayName(e.target.value)}
                      placeholder="Ensi Gilgamesh"
                    />
                  </label>
                </div>

                <label className="watch-select">
                  <span>Watch of Nanna (daily 8-hour offline shield, UTC start)</span>
                  <select value={nightWatch} onChange={(e) => setNightWatch(Number(e.target.value))}>
                    {Array.from({ length: 24 }, (_, h) => (
                      <option key={h} value={h}>
                        {String(h).padStart(2, '0')}:00 – {String((h + 8) % 24).padStart(2, '0')}:00 UTC
                      </option>
                    ))}
                  </select>
                </label>

                <div className="deity-section">
                  <span className="field-label">Choose your Patron Deity</span>
                  <div className="deity-grid">
                    {deities.map((d) => (
                      <label key={d.id} className={`deity-option ${deity === d.id ? 'selected' : ''}`}>
                        <input
                          type="radio"
                          name="patron_deity"
                          value={d.id}
                          checked={deity === d.id}
                          onChange={() => setDeity(d.id)}
                        />
                        <div className="deity-head">
                          <strong>{d.name}</strong>
                          <span className="deity-sub">{d.city_tradition}</span>
                        </div>
                        <p>{d.summary}</p>
                      </label>
                    ))}
                  </div>
                </div>
              </>
            )}

            {error && <p className="error-text">{error}</p>}

            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? 'Stamping clay tablet...' : mode === 'register' ? 'Claim Your Silt Island' : 'Enter the Throne Room'}
            </button>
          </form>
        </section>
      </main>
    </div>
  );
}
