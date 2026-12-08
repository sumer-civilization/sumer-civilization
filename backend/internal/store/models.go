package store

import (
	"encoding/json"
	"time"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/game"
)

type Season struct {
	ID            string    `json:"id"`
	Name          string    `json:"name"`
	StartedAt     time.Time `json:"started_at"`
	CurrentDay    int       `json:"current_day"`
	Act           int       `json:"act"`
	ActTitle      string    `json:"act_title"`
	ActOmen       string    `json:"act_omen"`
	DelugeLevel   int       `json:"deluge_level"`
	DroughtActive bool      `json:"drought_active"`
	Width         int       `json:"width"`
	Height        int       `json:"height"`
}

type Player struct {
	ID                         string           `json:"id"`
	Username                   string           `json:"username"`
	DisplayName                string           `json:"display_name"`
	PatronDeity                game.PatronDeity `json:"patron_deity"`
	AllianceID                 *string          `json:"alliance_id,omitempty"`
	NightWatchStartUTC         int              `json:"night_watch_start_utc"`
	LastHumanBrowserCheckinAt  time.Time        `json:"last_human_browser_checkin_at"`
	UtuDisfavorUntil           *time.Time       `json:"utu_disfavor_until,omitempty"`
	MeTabletsHeld              int              `json:"me_tablets_held"`
	LegitimacyScore            int              `json:"legitimacy_score"`
	IsNPC                      bool             `json:"is_npc"`
	CreatedAt                  time.Time        `json:"created_at"`
}

type City struct {
	ID               string                     `json:"id"`
	SeasonID         string                     `json:"season_id"`
	PlayerID         string                     `json:"player_id"`
	OwnerName        string                     `json:"owner_name,omitempty"`
	PatronDeity      game.PatronDeity           `json:"patron_deity,omitempty"`
	Name             string                     `json:"name"`
	Q                int                        `json:"q"`
	R                int                        `json:"r"`
	IsCapital        bool                       `json:"is_capital"`
	IsSanctuary      bool                       `json:"is_sanctuary"`
	FarmingMode      game.FarmingMode           `json:"farming_mode"`
	SluiceRaised     bool                       `json:"sluice_raised"`
	Salinity         float64                    `json:"salinity"`
	RiverFlow        float64                    `json:"river_flow"`
	Resources        game.Resources             `json:"resources"`
	Buildings        map[game.BuildingType]int  `json:"buildings"`
	Units            game.UnitCounts            `json:"units"`
	Wounded          game.UnitCounts            `json:"wounded"`
	Techs            map[game.TechID]bool       `json:"techs"`
	Rates            game.ProductionRates       `json:"rates"`
	LastComputedAt   time.Time                  `json:"last_computed_at"`
	LastHumanOrderAt *time.Time                 `json:"last_human_order_at,omitempty"`
	RuledBySukkal    bool                       `json:"ruled_by_sukkal"`
}

type ScheduledEvent struct {
	ID          string          `json:"id"`
	SeasonID    string          `json:"season_id"`
	CityID      string          `json:"city_id"`
	PlayerID    string          `json:"player_id"`
	EventType   string          `json:"event_type"`
	PayloadJSON json.RawMessage `json:"payload"`
	Origin      string          `json:"origin"` // "browser" or "mcp"
	ExecAt      time.Time       `json:"exec_at"`
	Status      string          `json:"status"`
	CreatedAt   time.Time       `json:"created_at"`
}

type BattleRecord struct {
	ID               string            `json:"id"`
	SeasonID         string            `json:"season_id"`
	AttackerCityID   string            `json:"attacker_city_id"`
	DefenderCityID   string            `json:"defender_city_id"`
	AttackerPlayerID string            `json:"attacker_player_id"`
	DefenderPlayerID string            `json:"defender_player_id"`
	AttackerName     string            `json:"attacker_name"`
	DefenderName     string            `json:"defender_name"`
	Winner           string            `json:"winner"`
	Report           game.BattleReport `json:"report"`
	CreatedAt        time.Time         `json:"created_at"`
}

type ClayContract struct {
	ID           string    `json:"id"`
	SeasonID     string    `json:"season_id"`
	ProposerID   string    `json:"proposer_id"`
	TargetID     string    `json:"target_id"`
	ProposerName string    `json:"proposer_name"`
	TargetName   string    `json:"target_name"`
	ContractType string    `json:"contract_type"` // nap, water_accord, river_toll, vassalage
	Terms        string    `json:"terms"`
	Status       string    `json:"status"` // active, broken, expired
	ExpiresAt    time.Time `json:"expires_at"`
	CreatedAt    time.Time `json:"created_at"`
}

type Alliance struct {
	ID             string         `json:"id"`
	SeasonID       string         `json:"season_id"`
	Name           string         `json:"name"`
	Tag            string         `json:"tag"`
	LeaderPlayerID string         `json:"leader_player_id"`
	Treasury       game.Resources `json:"treasury"`
	MemberCount    int            `json:"member_count"`
	CreatedAt      time.Time      `json:"created_at"`
}

type MCPSeal struct {
	ID             string     `json:"id"`
	PlayerID       string     `json:"player_id"`
	Label          string     `json:"label"`
	TokenPreview   string     `json:"token_preview"`
	Tier           string     `json:"tier"` // oracle, royal_scribe, war_minister, sovereign_proxy
	Scopes         []string   `json:"scopes"`
	TradeSilverCap float64    `json:"trade_silver_cap"`
	RevokedAt      *time.Time `json:"revoked_at,omitempty"`
	CreatedAt      time.Time  `json:"created_at"`
}

type MCPAuditEntry struct {
	ID        int64           `json:"id"`
	PlayerID  string          `json:"player_id"`
	SealID    string          `json:"seal_id"`
	Method    string          `json:"method"`
	ToolName  string          `json:"tool_name"`
	Args      json.RawMessage `json:"args"`
	Outcome   string          `json:"outcome"`
	Detail    string          `json:"detail"`
	CreatedAt time.Time       `json:"created_at"`
}

type PetitionChoice struct {
	ID          string `json:"id"`
	Label       string `json:"label"`
	Description string `json:"description"`
	EffectHint  string `json:"effect_hint"`
}

type CourtPetition struct {
	ID             string           `json:"id"`
	PlayerID       string           `json:"player_id"`
	Title          string           `json:"title"`
	Prompt         string           `json:"prompt"`
	Choices        []PetitionChoice `json:"choices"`
	ResolvedChoice string           `json:"resolved_choice,omitempty"`
	OutcomeText    string           `json:"outcome_text,omitempty"`
	CreatedAt      time.Time        `json:"created_at"`
	ResolvedAt     *time.Time       `json:"resolved_at,omitempty"`
}

type ChronicleEntry struct {
	ID        int64     `json:"id"`
	SeasonID  string    `json:"season_id"`
	Category  string    `json:"category"`
	Title     string    `json:"title"`
	Body      string    `json:"body"`
	CreatedAt time.Time `json:"created_at"`
}

type KingListRow struct {
	PlayerID        string           `json:"player_id"`
	DisplayName     string           `json:"display_name"`
	CityName        string           `json:"city_name"`
	PatronDeity     game.PatronDeity `json:"patron_deity"`
	ZigguratLevel   int              `json:"ziggurat_level"`
	MeTabletsHeld   int              `json:"me_tablets_held"`
	LegitimacyScore int              `json:"legitimacy_score"`
	IsNPC           bool             `json:"is_npc"`
	RuledBySukkal   bool             `json:"ruled_by_sukkal"`
}
