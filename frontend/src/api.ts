import type {
  BattleRecord,
  BattleReport,
  Catalog,
  ChronicleEntry,
  City,
  ClayContract,
  KingListRow,
  LeaseStatus,
  MapTile,
  MCPSeal,
  MePayload,
  Season,
} from './types';

const TOKEN_KEY = 'sumer_session_token';

export function getToken(): string | null {
  return localStorage.getItem(TOKEN_KEY);
}

export function setToken(token: string | null) {
  if (!token) localStorage.removeItem(TOKEN_KEY);
  else localStorage.setItem(TOKEN_KEY, token);
}

async function req<T>(path: string, opts: RequestInit = {}): Promise<T> {
  const token = getToken();
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    ...(opts.headers as Record<string, string> | undefined),
  };
  if (token) headers['Authorization'] = `Bearer ${token}`;

  const res = await fetch(path, { ...opts, headers });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data.error || `Request failed (${res.status})`);
  }
  return data as T;
}

export const api = {
  getCatalog: () => req<Catalog>('/api/v1/catalog'),
  register: (payload: {
    username: string;
    password: string;
    display_name: string;
    city_name: string;
    patron_deity: string;
    night_watch_start_utc: number;
  }) => req<{ token: string }>('/api/v1/auth/register', { method: 'POST', body: JSON.stringify(payload) }),
  login: (username: string, password: string) =>
    req<{ token: string }>('/api/v1/auth/login', { method: 'POST', body: JSON.stringify({ username, password }) }),
  getMe: () => req<MePayload>('/api/v1/me'),
  getWorldMap: () => req<{ season: Season; tiles: MapTile[] }>('/api/v1/world/map'),
  getWorldCities: () => req<{ cities: City[] }>('/api/v1/world/cities'),
  getChronicle: () => req<{ entries: ChronicleEntry[] }>('/api/v1/world/chronicle'),
  getKingList: () => req<{ king_list: KingListRow[] }>('/api/v1/world/king-list'),

  upgradeBuilding: (cityId: string, building: string) =>
    req<{ city: City }>(`/api/v1/cities/${cityId}/upgrade`, { method: 'POST', body: JSON.stringify({ building }) }),
  trainUnits: (cityId: string, unit: string, count: number) =>
    req<{ city: City }>(`/api/v1/cities/${cityId}/train`, { method: 'POST', body: JSON.stringify({ unit, count }) }),
  researchTech: (cityId: string, tech_id: string) =>
    req<{ city: City }>(`/api/v1/cities/${cityId}/research`, { method: 'POST', body: JSON.stringify({ tech_id }) }),
  setHydrology: (cityId: string, farming_mode?: string, sluice_raised?: boolean) =>
    req<{ city: City }>(`/api/v1/cities/${cityId}/hydrology`, {
      method: 'POST',
      body: JSON.stringify({ farming_mode, sluice_raised }),
    }),
  dispatchTrade: (cityId: string, destination: string, silver_spend: number) =>
    req<{ city: City }>(`/api/v1/cities/${cityId}/trade`, {
      method: 'POST',
      body: JSON.stringify({ destination, silver_spend }),
    }),
  healWounded: (cityId: string) =>
    req<{ city: City }>(`/api/v1/cities/${cityId}/heal`, { method: 'POST' }),

  simulateBattle: (target_city_id: string, units: Record<string, number>, is_river: boolean) =>
    req<{ report: BattleReport; target_name: string }>('/api/v1/military/simulate', {
      method: 'POST',
      body: JSON.stringify({ target_city_id, units, is_river }),
    }),
  dispatchArmy: (source_city_id: string, target_city_id: string, units: Record<string, number>, mission: string) =>
    req('/api/v1/military/dispatch', {
      method: 'POST',
      body: JSON.stringify({ source_city_id, target_city_id, units, mission }),
    }),
  listBattles: () => req<{ battles: BattleRecord[] }>('/api/v1/military/battles'),

  listContracts: () => req<{ contracts: ClayContract[] }>('/api/v1/diplomacy/contracts'),
  proposeContract: (target_player_id: string, contract_type: string, terms: string, duration_days: number) =>
    req<{ contract: ClayContract }>('/api/v1/diplomacy/contracts', {
      method: 'POST',
      body: JSON.stringify({ target_player_id, contract_type, terms, duration_days }),
    }),
  breakContract: (contractId: string) =>
    req(`/api/v1/diplomacy/contracts/${contractId}/break`, { method: 'POST' }),

  throneCheckin: () => req<{ lease: LeaseStatus; message: string }>('/api/v1/throne/checkin', { method: 'POST' }),
  simulateLeaseExpiry: () =>
    req<{ lease: LeaseStatus; message: string }>('/api/v1/throne/simulate-expiry', { method: 'POST' }),
  updateNightWatch: (start_hour_utc: number) =>
    req('/api/v1/player/night-watch', { method: 'POST', body: JSON.stringify({ start_hour_utc }) }),
  resolvePetition: (petitionId: string, choice_id: string) =>
    req(`/api/v1/throne/petitions/${petitionId}/resolve`, { method: 'POST', body: JSON.stringify({ choice_id }) }),

  mintSeal: (label: string, tier: string, scopes?: string[], trade_silver_cap = 250) =>
    req<{ seal: MCPSeal; raw_token: string }>('/api/v1/mcp/seals', {
      method: 'POST',
      body: JSON.stringify({ label, tier, scopes, trade_silver_cap }),
    }),
  updateSeal: (sealId: string, tier: string, scopes: string[], trade_silver_cap: number) =>
    req<{ seal: MCPSeal }>(`/api/v1/mcp/seals/${sealId}`, {
      method: 'PUT',
      body: JSON.stringify({ tier, scopes, trade_silver_cap }),
    }),
  revokeSeal: (sealId: string) => req(`/api/v1/mcp/seals/${sealId}`, { method: 'DELETE' }),
};
