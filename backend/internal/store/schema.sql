CREATE TABLE IF NOT EXISTS seasons (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    current_day INT NOT NULL DEFAULT 8,
    drought_active BOOLEAN NOT NULL DEFAULT FALSE,
    width INT NOT NULL DEFAULT 36,
    height INT NOT NULL DEFAULT 36
);

CREATE TABLE IF NOT EXISTS alliances (
    id TEXT PRIMARY KEY,
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    name TEXT NOT NULL UNIQUE,
    tag TEXT NOT NULL,
    leader_player_id TEXT NOT NULL,
    treasury_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS players (
    id TEXT PRIMARY KEY,
    username TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    display_name TEXT NOT NULL,
    patron_deity TEXT NOT NULL DEFAULT 'enki',
    alliance_id TEXT NULL,
    night_watch_start_utc INT NOT NULL DEFAULT 22,
    last_human_browser_checkin_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    utu_disfavor_until TIMESTAMPTZ NULL,
    me_tablets_held INT NOT NULL DEFAULT 0,
    legitimacy_score INT NOT NULL DEFAULT 100,
    is_npc BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS sessions (
    token TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS map_tiles (
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    q INT NOT NULL,
    r INT NOT NULL,
    zone TEXT NOT NULL,
    kind TEXT NOT NULL,
    elevation INT NOT NULL DEFAULT 2,
    water_pressure DOUBLE PRECISION NOT NULL DEFAULT 50,
    salinity DOUBLE PRECISION NOT NULL DEFAULT 0.05,
    landmark_name TEXT NOT NULL DEFAULT '',
    city_id TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (season_id, q, r)
);

CREATE TABLE IF NOT EXISTS cities (
    id TEXT PRIMARY KEY,
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    q INT NOT NULL,
    r INT NOT NULL,
    is_capital BOOLEAN NOT NULL DEFAULT TRUE,
    is_sanctuary BOOLEAN NOT NULL DEFAULT FALSE,
    farming_mode TEXT NOT NULL DEFAULT 'balanced',
    sluice_raised BOOLEAN NOT NULL DEFAULT FALSE,
    salinity DOUBLE PRECISION NOT NULL DEFAULT 0.08,
    resources_json JSONB NOT NULL,
    buildings_json JSONB NOT NULL,
    units_json JSONB NOT NULL,
    wounded_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    techs_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    last_computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_human_order_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS scheduled_events (
    id TEXT PRIMARY KEY,
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    city_id TEXT NOT NULL,
    player_id TEXT NOT NULL,
    event_type TEXT NOT NULL,
    payload_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    origin TEXT NOT NULL DEFAULT 'browser',
    exec_at TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_events_pending_exec ON scheduled_events (status, exec_at);

CREATE TABLE IF NOT EXISTS battle_reports (
    id TEXT PRIMARY KEY,
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    attacker_city_id TEXT NOT NULL,
    defender_city_id TEXT NOT NULL,
    attacker_player_id TEXT NOT NULL,
    defender_player_id TEXT NOT NULL,
    attacker_name TEXT NOT NULL,
    defender_name TEXT NOT NULL,
    winner TEXT NOT NULL,
    report_json JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS clay_contracts (
    id TEXT PRIMARY KEY,
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    proposer_id TEXT NOT NULL,
    target_id TEXT NOT NULL,
    proposer_name TEXT NOT NULL,
    target_name TEXT NOT NULL,
    contract_type TEXT NOT NULL,
    terms TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'active',
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS mcp_seals (
    id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    label TEXT NOT NULL,
    token_hash TEXT NOT NULL UNIQUE,
    token_preview TEXT NOT NULL,
    tier TEXT NOT NULL DEFAULT 'royal_scribe',
    scopes_json JSONB NOT NULL,
    trade_silver_cap DOUBLE PRECISION NOT NULL DEFAULT 250,
    revoked_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS mcp_audit_log (
    id BIGSERIAL PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    seal_id TEXT NOT NULL DEFAULT '',
    method TEXT NOT NULL,
    tool_name TEXT NOT NULL DEFAULT '',
    args_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    outcome TEXT NOT NULL,
    detail TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_mcp_audit_player ON mcp_audit_log (player_id, created_at DESC);

CREATE TABLE IF NOT EXISTS court_petitions (
    id TEXT PRIMARY KEY,
    player_id TEXT NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    prompt TEXT NOT NULL,
    choices_json JSONB NOT NULL,
    resolved_choice TEXT NOT NULL DEFAULT '',
    outcome_text TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS chronicle_entries (
    id BIGSERIAL PRIMARY KEY,
    season_id TEXT NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
    category TEXT NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_chronicle_season ON chronicle_entries (season_id, created_at DESC);
