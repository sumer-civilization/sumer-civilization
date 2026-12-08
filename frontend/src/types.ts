export interface Resources {
  barley: number;
  mudbrick: number;
  bitumen: number;
  copper: number;
  tin: number;
  bronze: number;
  silver: number;
  cedar: number;
}

export interface DeitySpec {
  id: string;
  name: string;
  title: string;
  city_tradition: string;
  summary: string;
  accent_hex: string;
  night_watch_bonus_hours: number;
}

export interface BuildingSpec {
  id: string;
  name: string;
  sumerian_name: string;
  description: string;
  max_level: number;
  base_cost: Resources;
  base_seconds: number;
}

export interface TechSpec {
  id: string;
  school: string;
  name: string;
  description: string;
  prereq?: string;
  min_edubba_level: number;
  cost: Resources;
  research_seconds: number;
}

export interface UnitSpec {
  id: string;
  name: string;
  sumerian_name: string;
  role: string;
  attack: number;
  defense: number;
  wall_damage: number;
  land_speed: number;
  river_speed: number;
  cargo: number;
  upkeep_per_hr: number;
  train_seconds: number;
  cost: Resources;
  counters: string[];
  weak_against: string[];
}

export interface Catalog {
  deities: DeitySpec[];
  buildings: BuildingSpec[];
  techs: TechSpec[];
  units: UnitSpec[];
  mcp_scopes: string[];
  mcp_presets: Record<string, string[]>;
}

export interface ProductionRates {
  barley_gross_per_hr: number;
  barley_upkeep_per_hr: number;
  barley_net_per_hr: number;
  mudbrick_per_hr: number;
  bitumen_per_hr: number;
  silver_per_hr: number;
  bronze_smelt_cap_hr: number;
  effective_canal_flow: number;
  salinity_per_day: number;
  granary_cap: number;
  vault_floor: number;
  wounded_recovery: number;
  wall_defense_bonus: number;
}

export interface City {
  id: string;
  season_id: string;
  player_id: string;
  owner_name?: string;
  patron_deity: string;
  name: string;
  q: number;
  r: number;
  is_capital: boolean;
  is_sanctuary: boolean;
  farming_mode: 'intensive' | 'balanced' | 'fallow_flush';
  sluice_raised: boolean;
  salinity: number;
  river_flow: number;
  resources: Resources;
  buildings: Record<string, number>;
  units: Record<string, number>;
  wounded: Record<string, number>;
  techs: Record<string, boolean>;
  rates: ProductionRates;
  last_computed_at: string;
  last_human_order_at?: string;
  ruled_by_sukkal: boolean;
}

export interface Season {
  id: string;
  name: string;
  current_day: number;
  act: number;
  act_title: string;
  act_omen: string;
  deluge_level: number;
  drought_active: boolean;
  width: number;
  height: number;
}

export interface Player {
  id: string;
  username: string;
  display_name: string;
  patron_deity: string;
  night_watch_start_utc: number;
  last_human_browser_checkin_at: string;
  utu_disfavor_until?: string;
  me_tablets_held: number;
  legitimacy_score: number;
  is_npc: boolean;
}

export interface LeaseStatus {
  active: boolean;
  last_checkin_at: string;
  expires_at: string;
  hours_remaining: number;
  warning_level: 'ok' | 'warning_48h' | 'warning_24h' | 'critical_6h' | 'expired';
  total_duration_hours: number;
}

export interface ScheduledEvent {
  id: string;
  city_id: string;
  event_type: string;
  payload: Record<string, unknown>;
  origin: string;
  exec_at: string;
  status: string;
}

export interface PetitionChoice {
  id: string;
  label: string;
  description: string;
  effect_hint: string;
}

export interface CourtPetition {
  id: string;
  title: string;
  prompt: string;
  choices: PetitionChoice[];
  resolved_choice?: string;
  outcome_text?: string;
}

export interface MCPSeal {
  id: string;
  label: string;
  token_preview: string;
  tier: string;
  scopes: string[];
  trade_silver_cap: number;
  revoked_at?: string;
  created_at: string;
}

export interface MCPAuditEntry {
  id: number;
  seal_id: string;
  method: string;
  tool_name: string;
  args: Record<string, unknown>;
  outcome: string;
  detail: string;
  created_at: string;
}

export interface UpgradeMeta {
  level: number;
  max_level: number;
  next_cost: Resources;
  next_seconds: number;
}

export interface MePayload {
  server_time: string;
  season: Season;
  player: Player;
  night_watch_now: boolean;
  cities: City[];
  upgrade_meta: Record<string, UpgradeMeta>;
  pending_events: ScheduledEvent[];
  lease: LeaseStatus;
  petitions: CourtPetition[];
  mcp_seals: MCPSeal[];
  mcp_audit: MCPAuditEntry[];
}

export interface MapTile {
  q: number;
  r: number;
  zone: string;
  kind: string;
  elevation: number;
  water_pressure: number;
  salinity: number;
  landmark_name?: string;
  city_id?: string;
  owner_name?: string;
  owner_deity?: string;
  is_flooded: boolean;
}

export interface StelePhaseFrame {
  phase: number;
  name: string;
  narrative: string;
  attacker_power: number;
  defender_power: number;
  wall_damage_dealt?: number;
}

export interface BattleReport {
  seed_hex: string;
  winner: 'attacker' | 'defender';
  terrain: string;
  night_watch_active: boolean;
  attacker_lugals_gaze: boolean;
  defender_lugals_gaze: boolean;
  attacker_morale: number;
  defender_morale: number;
  attacker_effective_power: number;
  defender_effective_power: number;
  power_ratio: number;
  wall_level_before: number;
  wall_level_after: number;
  attacker_initial: Record<string, number>;
  defender_initial: Record<string, number>;
  attacker_dead: Record<string, number>;
  attacker_wounded: Record<string, number>;
  attacker_surviving: Record<string, number>;
  defender_dead: Record<string, number>;
  defender_wounded: Record<string, number>;
  defender_surviving: Record<string, number>;
  plunder: Resources;
  phases: StelePhaseFrame[];
}

export interface BattleRecord {
  id: string;
  attacker_name: string;
  defender_name: string;
  winner: 'attacker' | 'defender';
  report: BattleReport;
  created_at: string;
}

export interface ClayContract {
  id: string;
  proposer_id: string;
  target_id: string;
  proposer_name: string;
  target_name: string;
  contract_type: string;
  terms: string;
  status: string;
  expires_at: string;
  created_at: string;
}

export interface ChronicleEntry {
  id: number;
  category: string;
  title: string;
  body: string;
  created_at: string;
}

export interface KingListRow {
  player_id: string;
  display_name: string;
  city_name: string;
  patron_deity: string;
  ziggurat_level: number;
  me_tablets_held: number;
  legitimacy_score: number;
  is_npc: boolean;
}
