package engine

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/game"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/store"
)

const (
	HumanPresenceLeaseDuration = 168 * time.Hour // Strict 7-day human presence cutoff!
)

var (
	ErrUnauthorized          = errors.New("unauthorized")
	ErrNotFound              = errors.New("not found")
	ErrInsufficientResources = errors.New("insufficient resources")
	ErrInvalidAction         = errors.New("invalid action")
	ErrLeaseExpired          = errors.New("throne silent: 7-day human presence lease expired")
)

type Engine struct {
	Store *store.Store
	NowFn func() time.Time // injectable clock for deterministic tests (including 7-day cutoff!)
}

func New(st *store.Store) *Engine {
	return &Engine{
		Store: st,
		NowFn: func() time.Time { return time.Now().UTC() },
	}
}

func (e *Engine) Now() time.Time {
	return e.NowFn().UTC()
}

// --- AUTH & ONBOARDING ---

type RegisterInput struct {
	Username           string           `json:"username"`
	Password           string           `json:"password"`
	DisplayName        string           `json:"display_name"`
	CityName           string           `json:"city_name"`
	PatronDeity        game.PatronDeity `json:"patron_deity"`
	NightWatchStartUTC int              `json:"night_watch_start_utc"`
}

func (e *Engine) RegisterPlayer(ctx context.Context, in RegisterInput) (*store.Player, *store.City, string, error) {
	in.Username = strings.TrimSpace(strings.ToLower(in.Username))
	in.DisplayName = strings.TrimSpace(in.DisplayName)
	in.CityName = strings.TrimSpace(in.CityName)
	if len(in.Username) < 2 {
		return nil, nil, "", fmt.Errorf("%w: username must be at least 2 characters", ErrInvalidAction)
	}
	if len(in.Password) < 4 {
		return nil, nil, "", fmt.Errorf("%w: password must be at least 4 characters", ErrInvalidAction)
	}
	if in.DisplayName == "" {
		in.DisplayName = "Ensi " + strings.ToUpper(in.Username[:1]) + in.Username[1:]
	}
	if in.CityName == "" {
		in.CityName = "New " + strings.ToUpper(in.Username[:1]) + in.Username[1:]
	}
	if _, ok := game.Deities[in.PatronDeity]; !ok {
		in.PatronDeity = game.DeityEnki
	}
	if in.NightWatchStartUTC < 0 || in.NightWatchStartUTC > 23 {
		in.NightWatchStartUTC = 22
	}

	hash, err := bcrypt.GenerateFromPassword([]byte(in.Password), bcrypt.DefaultCost)
	if err != nil {
		return nil, nil, "", err
	}

	now := e.Now()
	playerID := "plr-" + uuid.NewString()[:12]
	cityID := "city-" + uuid.NewString()[:12]
	sessionToken := randomHex(32)

	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, nil, "", err
	}
	defer tx.Rollback(ctx)

	// Pick an open fertile alluvial hex along the Two Rivers with clean spacing from existing cities
	var spawnQ, spawnR int
	err = tx.QueryRow(ctx, `
		SELECT mt.q, mt.r FROM map_tiles mt
		WHERE mt.season_id = $1 AND mt.kind = 'alluvial' AND mt.city_id = '' AND mt.r BETWEEN 7 AND 27
		  AND NOT EXISTS (
		    SELECT 1 FROM cities c2
		    WHERE c2.season_id = $1 AND ABS(c2.q - mt.q) + ABS(c2.r - mt.r) < 4
		  )
		ORDER BY mt.water_pressure DESC, ABS(mt.r - 16) ASC, mt.q ASC
		LIMIT 1
		FOR UPDATE`, store.DefaultSeasonID).Scan(&spawnQ, &spawnR)
	if err != nil {
		// Fallback without spacing constraint if shard is dense
		err = tx.QueryRow(ctx, `
			SELECT q, r FROM map_tiles
			WHERE season_id = $1 AND kind = 'alluvial' AND city_id = '' AND r BETWEEN 6 AND 28
			ORDER BY water_pressure DESC, ABS(r - 16) ASC, q ASC
			LIMIT 1
			FOR UPDATE`, store.DefaultSeasonID).Scan(&spawnQ, &spawnR)
		if err != nil {
			return nil, nil, "", fmt.Errorf("find open alluvial spawn hex: %w", err)
		}
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO players (id, username, password_hash, display_name, patron_deity, night_watch_start_utc, last_human_browser_checkin_at, me_tablets_held, legitimacy_score, is_npc)
		VALUES ($1,$2,$3,$4,$5,$6,$7,0,150,FALSE)`,
		playerID, in.Username, string(hash), in.DisplayName, string(in.PatronDeity), in.NightWatchStartUTC, now,
	)
	if err != nil {
		return nil, nil, "", fmt.Errorf("create player: %w", err)
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO sessions (token, player_id, expires_at) VALUES ($1,$2,$3)`,
		sessionToken, playerID, now.Add(30*24*time.Hour),
	)
	if err != nil {
		return nil, nil, "", err
	}

	res := game.StartingResources()
	bldgs := game.StartingBuildings()
	units := game.StartingUnits()
	techs := map[game.TechID]bool{game.Deities[in.PatronDeity].StartingTech: true}

	resJSON, _ := json.Marshal(res)
	bldgJSON, _ := json.Marshal(bldgs)
	unitJSON, _ := json.Marshal(units)
	techJSON, _ := json.Marshal(techs)

	_, err = tx.Exec(ctx, `
		INSERT INTO cities (id, season_id, player_id, name, q, r, is_capital, is_sanctuary, farming_mode, sluice_raised, salinity, resources_json, buildings_json, units_json, wounded_json, techs_json, last_computed_at, last_human_order_at)
		VALUES ($1,$2,$3,$4,$5,$6,TRUE,FALSE,'balanced',FALSE,0.06,$7,$8,$9,'{}'::jsonb,$10,$11,$11)`,
		cityID, store.DefaultSeasonID, playerID, in.CityName, spawnQ, spawnR, resJSON, bldgJSON, unitJSON, techJSON, now,
	)
	if err != nil {
		return nil, nil, "", err
	}

	_, err = tx.Exec(ctx, `
		UPDATE map_tiles SET city_id = $1, landmark_name = $2, kind = 'city_site', water_pressure = GREATEST(water_pressure, 76)
		WHERE season_id = $3 AND q = $4 AND r = $5`,
		cityID, in.CityName, store.DefaultSeasonID, spawnQ, spawnR,
	)
	if err != nil {
		return nil, nil, "", err
	}

	// Seed an initial interactive Court Petition in the Throne Room!
	choices := []store.PetitionChoice{
		{ID: "grant_cedar", Label: "Commission Upstream Timber Barges", Description: "Dispatch silver to northern river merchants for Sacred Cedar.", EffectHint: "-80 Silver, +45 Cedar"},
		{ID: "flush_canals", Label: "Order Temple Canal Blessing", Description: "Priests of Enki flush salt crusts and rally the levy.", EffectHint: "-4% Salinity, +250 Barley"},
		{ID: "arm_phalanx", Label: "Open the Bronze Armory", Description: "Arm loyal citizens with bronze spearheads for the frontier.", EffectHint: "+8 Phalanx Spearmen, +25 Legitimacy"},
	}
	choicesJSON, _ := json.Marshal(choices)
	_, err = tx.Exec(ctx, `
		INSERT INTO court_petitions (id, player_id, title, prompt, choices_json)
		VALUES ($1,$2,$3,$4,$5)`,
		"pet-"+uuid.NewString()[:10], playerID,
		"The First Envoy from the River Bend",
		"A caravan master from Nippur kneels before your mudbrick dais, offering his loyalty on the day your clay seal first dries. How shall your reign begin, Ensi?",
		choicesJSON,
	)
	if err != nil {
		return nil, nil, "", err
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO chronicle_entries (season_id, category, title, body) VALUES ($1,'dynasty',$2,$3)`,
		store.DefaultSeasonID,
		fmt.Sprintf("%s Founded Along the Two Rivers", in.CityName),
		fmt.Sprintf("%s raised the banner of %s at (%d, %d).", in.DisplayName, game.Deities[in.PatronDeity].Name, spawnQ, spawnR),
	)
	if err != nil {
		return nil, nil, "", err
	}

	if err := tx.Commit(ctx); err != nil {
		return nil, nil, "", err
	}

	// Cache human presence lease in Redis
	e.cacheHumanLease(ctx, playerID, now)

	p, err := e.GetPlayer(ctx, playerID)
	if err != nil {
		return nil, nil, "", err
	}
	c, err := e.GetEvaluatedCity(ctx, cityID)
	if err != nil {
		return nil, nil, "", err
	}
	return p, c, sessionToken, nil
}

func (e *Engine) LoginPlayer(ctx context.Context, username, password string) (*store.Player, string, error) {
	username = strings.TrimSpace(strings.ToLower(username))
	var playerID, hash string
	err := e.Store.DB.QueryRow(ctx, `SELECT id, password_hash FROM players WHERE username = $1 AND is_npc = FALSE`, username).Scan(&playerID, &hash)
	if err != nil {
		return nil, "", ErrUnauthorized
	}
	if err := bcrypt.CompareHashAndPassword([]byte(hash), []byte(password)); err != nil {
		return nil, "", ErrUnauthorized
	}
	token := randomHex(32)
	now := e.Now()
	_, err = e.Store.DB.Exec(ctx, `INSERT INTO sessions (token, player_id, expires_at) VALUES ($1,$2,$3)`, token, playerID, now.Add(30*24*time.Hour))
	if err != nil {
		return nil, "", err
	}
	p, err := e.GetPlayer(ctx, playerID)
	return p, token, err
}

func (e *Engine) AuthenticateSession(ctx context.Context, token string) (*store.Player, error) {
	if token == "" {
		return nil, ErrUnauthorized
	}
	var playerID string
	var expiresAt time.Time
	err := e.Store.DB.QueryRow(ctx, `SELECT player_id, expires_at FROM sessions WHERE token = $1`, token).Scan(&playerID, &expiresAt)
	if err != nil || e.Now().After(expiresAt) {
		return nil, ErrUnauthorized
	}
	return e.GetPlayer(ctx, playerID)
}

func (e *Engine) GetPlayer(ctx context.Context, playerID string) (*store.Player, error) {
	var p store.Player
	var deity string
	err := e.Store.DB.QueryRow(ctx, `
		SELECT id, username, display_name, patron_deity, alliance_id, night_watch_start_utc,
		       last_human_browser_checkin_at, utu_disfavor_until, me_tablets_held, legitimacy_score, is_npc, created_at
		FROM players WHERE id = $1`, playerID).Scan(
		&p.ID, &p.Username, &p.DisplayName, &deity, &p.AllianceID, &p.NightWatchStartUTC,
		&p.LastHumanBrowserCheckinAt, &p.UtuDisfavorUntil, &p.MeTabletsHeld, &p.LegitimacyScore, &p.IsNPC, &p.CreatedAt,
	)
	if err != nil {
		return nil, ErrNotFound
	}
	p.PatronDeity = game.PatronDeity(deity)
	return &p, nil
}

// --- THRONE HUMAN PRESENCE LEASE (7-DAY CUTOFF) ---

type LeaseStatus struct {
	Active              bool      `json:"active"`
	LastCheckinAt       time.Time `json:"last_checkin_at"`
	ExpiresAt           time.Time `json:"expires_at"`
	HoursRemaining      float64   `json:"hours_remaining"`
	WarningLevel        string    `json:"warning_level"` // ok, warning_48h, warning_24h, critical_6h, expired
	TotalDurationHours  float64   `json:"total_duration_hours"`
}

func (e *Engine) GetLeaseStatus(ctx context.Context, playerID string) (*LeaseStatus, error) {
	p, err := e.GetPlayer(ctx, playerID)
	if err != nil {
		return nil, err
	}
	now := e.Now()
	expiresAt := p.LastHumanBrowserCheckinAt.Add(HumanPresenceLeaseDuration)
	rem := expiresAt.Sub(now).Hours()
	active := rem > 0
	if rem < 0 {
		rem = 0
	}
	lvl := "ok"
	switch {
	case !active:
		lvl = "expired"
	case rem <= 6:
		lvl = "critical_6h"
	case rem <= 24:
		lvl = "warning_24h"
	case rem <= 48:
		lvl = "warning_48h"
	}
	return &LeaseStatus{
		Active:             active,
		LastCheckinAt:      p.LastHumanBrowserCheckinAt,
		ExpiresAt:          expiresAt,
		HoursRemaining:     math.Round(rem*100) / 100,
		WarningLevel:       lvl,
		TotalDurationHours: HumanPresenceLeaseDuration.Hours(),
	}, nil
}

// HumanThroneCheckin renews the 168-hour human presence lease (ONLY callable from browser session).
func (e *Engine) HumanThroneCheckin(ctx context.Context, playerID string) (*LeaseStatus, error) {
	now := e.Now()
	_, err := e.Store.DB.Exec(ctx, `UPDATE players SET last_human_browser_checkin_at = $1 WHERE id = $2`, now, playerID)
	if err != nil {
		return nil, err
	}
	e.cacheHumanLease(ctx, playerID, now)
	e.Store.PublishUpdate(ctx, map[string]any{"type": "throne_checkin", "player_id": playerID, "at": now})
	return e.GetLeaseStatus(ctx, playerID)
}

// SetPlayerCheckinForTesting allows tests or local demo verification to simulate lease expiry.
func (e *Engine) SetPlayerCheckinAt(ctx context.Context, playerID string, at time.Time) (*LeaseStatus, error) {
	_, err := e.Store.DB.Exec(ctx, `UPDATE players SET last_human_browser_checkin_at = $1 WHERE id = $2`, at.UTC(), playerID)
	if err != nil {
		return nil, err
	}
	e.cacheHumanLease(ctx, playerID, at.UTC())
	return e.GetLeaseStatus(ctx, playerID)
}

func (e *Engine) cacheHumanLease(ctx context.Context, playerID string, checkinAt time.Time) {
	_ = e.Store.Redis.Set(ctx, "lease:"+playerID, checkinAt.Unix(), HumanPresenceLeaseDuration+24*time.Hour).Err()
}

// --- CITY LAZY EVALUATION & ACTIONS ---

func (e *Engine) GetPlayerCities(ctx context.Context, playerID string) ([]*store.City, error) {
	rows, err := e.Store.DB.Query(ctx, `SELECT id FROM cities WHERE player_id = $1 ORDER BY is_capital DESC, created_at ASC`, playerID)
	if err != nil {
		return nil, err
	}
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err == nil {
			ids = append(ids, id)
		}
	}
	rows.Close()

	out := make([]*store.City, 0, len(ids))
	for _, id := range ids {
		c, err := e.GetEvaluatedCity(ctx, id)
		if err == nil {
			out = append(out, c)
		}
	}
	return out, nil
}

func (e *Engine) GetEvaluatedCity(ctx context.Context, cityID string) (*store.City, error) {
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, e.Now())
	if err != nil {
		return nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return c, nil
}

func (e *Engine) loadAndEvaluateCityTx(ctx context.Context, tx pgx.Tx, cityID string, targetTime time.Time) (*store.City, error) {
	var c store.City
	var resB, bldgB, unitB, woundB, techB []byte
	var fMode, deity string

	err := tx.QueryRow(ctx, `
		SELECT c.id, c.season_id, c.player_id, p.display_name, p.patron_deity, c.name, c.q, c.r,
		       c.is_capital, c.is_sanctuary, c.farming_mode, c.sluice_raised, c.salinity,
		       c.resources_json, c.buildings_json, c.units_json, c.wounded_json, c.techs_json,
		       c.last_computed_at, c.last_human_order_at, COALESCE(mt.water_pressure, 70)
		FROM cities c
		JOIN players p ON p.id = c.player_id
		LEFT JOIN map_tiles mt ON mt.season_id = c.season_id AND mt.q = c.q AND mt.r = c.r
		WHERE c.id = $1
		FOR UPDATE OF c`, cityID).Scan(
		&c.ID, &c.SeasonID, &c.PlayerID, &c.OwnerName, &deity, &c.Name, &c.Q, &c.R,
		&c.IsCapital, &c.IsSanctuary, &fMode, &c.SluiceRaised, &c.Salinity,
		&resB, &bldgB, &unitB, &woundB, &techB,
		&c.LastComputedAt, &c.LastHumanOrderAt, &c.RiverFlow,
	)
	if err != nil {
		return nil, ErrNotFound
	}
	c.PatronDeity = game.PatronDeity(deity)
	c.FarmingMode = game.FarmingMode(fMode)
	_ = json.Unmarshal(resB, &c.Resources)
	_ = json.Unmarshal(bldgB, &c.Buildings)
	_ = json.Unmarshal(unitB, &c.Units)
	_ = json.Unmarshal(woundB, &c.Wounded)
	_ = json.Unmarshal(techB, &c.Techs)
	if c.Buildings == nil {
		c.Buildings = game.StartingBuildings()
	}
	if c.Units == nil {
		c.Units = game.UnitCounts{}
	}
	if c.Wounded == nil {
		c.Wounded = game.UnitCounts{}
	}
	if c.Techs == nil {
		c.Techs = map[game.TechID]bool{}
	}

	// Check Season drought modifier
	var drought bool
	_ = tx.QueryRow(ctx, `SELECT drought_active FROM seasons WHERE id = $1`, c.SeasonID).Scan(&drought)
	effRiver := c.RiverFlow
	if drought {
		effRiver *= 0.70
	}

	ev := game.EvaluateCity(game.CityEconomyInput{
		Deity:          c.PatronDeity,
		Buildings:      c.Buildings,
		Units:          c.Units,
		Techs:          c.Techs,
		Resources:      c.Resources,
		FarmingMode:    c.FarmingMode,
		SluiceRaised:   c.SluiceRaised,
		RiverFlow:      effRiver,
		Salinity:       c.Salinity,
		LastComputedAt: c.LastComputedAt,
	}, targetTime)

	c.Resources = ev.Resources
	c.Salinity = ev.Salinity
	c.Rates = ev.Rates
	c.LastComputedAt = ev.ComputedAt

	newResB, _ := json.Marshal(c.Resources)
	_, err = tx.Exec(ctx, `
		UPDATE cities SET resources_json = $1, salinity = $2, last_computed_at = $3 WHERE id = $4`,
		newResB, c.Salinity, c.LastComputedAt, c.ID,
	)
	if err != nil {
		return nil, err
	}

	// Check "Shadow of the Vizier" (>80% actions over 72h from MCP)
	var mcpCnt, totalCnt int
	_ = tx.QueryRow(ctx, `
		SELECT COUNT(*) FILTER (WHERE origin = 'mcp'), COUNT(*)
		FROM scheduled_events
		WHERE player_id = $1 AND created_at > $2`, c.PlayerID, targetTime.Add(-72*time.Hour)).Scan(&mcpCnt, &totalCnt)
	c.RuledBySukkal = totalCnt >= 3 && float64(mcpCnt)/float64(totalCnt) > 0.80

	return &c, nil
}

func (e *Engine) QueueBuildingUpgrade(ctx context.Context, playerID, cityID string, bt game.BuildingType, origin string) (*store.ScheduledEvent, *store.City, error) {
	spec, ok := game.Buildings[bt]
	if !ok {
		return nil, nil, fmt.Errorf("%w: unknown building %s", ErrInvalidAction, bt)
	}

	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, now)
	if err != nil || c.PlayerID != playerID {
		return nil, nil, ErrNotFound
	}

	nextLvl := c.Buildings[bt] + 1
	if nextLvl > spec.MaxLevel {
		return nil, nil, fmt.Errorf("%w: %s already at max level %d", ErrInvalidAction, spec.Name, spec.MaxLevel)
	}

	cost := game.BuildingUpgradeCost(bt, nextLvl, c.PatronDeity)
	if !c.Resources.CanAfford(cost) {
		return nil, nil, fmt.Errorf("%w: cannot afford %s level %d", ErrInsufficientResources, spec.Name, nextLvl)
	}

	c.Resources = c.Resources.Sub(cost)
	resB, _ := json.Marshal(c.Resources)
	if origin == "browser" {
		c.LastHumanOrderAt = &now
		_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1, last_human_order_at = $2 WHERE id = $3`, resB, now, c.ID)
	} else {
		_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1 WHERE id = $2`, resB, c.ID)
	}
	if err != nil {
		return nil, nil, err
	}

	dur := time.Duration(game.BuildingUpgradeSeconds(bt, nextLvl)) * time.Second
	payload, _ := json.Marshal(map[string]any{"building": bt, "target_level": nextLvl})
	ev := store.ScheduledEvent{
		ID:          "evt-" + uuid.NewString()[:12],
		SeasonID:    c.SeasonID,
		CityID:      c.ID,
		PlayerID:    playerID,
		EventType:   "BUILD_COMPLETE",
		PayloadJSON: payload,
		Origin:      origin,
		ExecAt:      now.Add(dur),
		Status:      "pending",
		CreatedAt:   now,
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO scheduled_events (id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
		ev.ID, ev.SeasonID, ev.CityID, ev.PlayerID, ev.EventType, ev.PayloadJSON, ev.Origin, ev.ExecAt, ev.Status, ev.CreatedAt,
	)
	if err != nil {
		return nil, nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, nil, err
	}

	_ = e.Store.Redis.ZAdd(ctx, store.EventQueueKey, redis.Z{Score: float64(ev.ExecAt.UnixMilli()), Member: ev.ID}).Err()
	e.Store.PublishUpdate(ctx, map[string]any{"type": "event_scheduled", "event": ev, "city_id": c.ID})
	return &ev, c, nil
}

func (e *Engine) QueueUnitTraining(ctx context.Context, playerID, cityID string, ut game.UnitType, count int, origin string) (*store.ScheduledEvent, *store.City, error) {
	spec, ok := game.Units[ut]
	if !ok || count <= 0 || count > 200 {
		return nil, nil, fmt.Errorf("%w: invalid unit type or count (1..200)", ErrInvalidAction)
	}

	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, now)
	if err != nil || c.PlayerID != playerID {
		return nil, nil, ErrNotFound
	}

	cost := spec.Cost.Scale(float64(count))
	if ut == game.UnitWarBarge && game.Deities[c.PatronDeity].BargeCostMult > 0 {
		cost = cost.Scale(game.Deities[c.PatronDeity].BargeCostMult)
	}
	if !c.Resources.CanAfford(cost) {
		return nil, nil, fmt.Errorf("%w: need more resources to train %d %s", ErrInsufficientResources, count, spec.Name)
	}

	c.Resources = c.Resources.Sub(cost)
	resB, _ := json.Marshal(c.Resources)
	if origin == "browser" {
		c.LastHumanOrderAt = &now
		_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1, last_human_order_at = $2 WHERE id = $3`, resB, now, c.ID)
	} else {
		_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1 WHERE id = $2`, resB, c.ID)
	}
	if err != nil {
		return nil, nil, err
	}

	totalSecs := max(8, min(180, spec.TrainSeconds*count/2))
	payload, _ := json.Marshal(map[string]any{"unit": ut, "count": count})
	ev := store.ScheduledEvent{
		ID:          "evt-" + uuid.NewString()[:12],
		SeasonID:    c.SeasonID,
		CityID:      c.ID,
		PlayerID:    playerID,
		EventType:   "UNIT_TRAIN_COMPLETE",
		PayloadJSON: payload,
		Origin:      origin,
		ExecAt:      now.Add(time.Duration(totalSecs) * time.Second),
		Status:      "pending",
		CreatedAt:   now,
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO scheduled_events (id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
		ev.ID, ev.SeasonID, ev.CityID, ev.PlayerID, ev.EventType, ev.PayloadJSON, ev.Origin, ev.ExecAt, ev.Status, ev.CreatedAt,
	)
	if err != nil {
		return nil, nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, nil, err
	}

	_ = e.Store.Redis.ZAdd(ctx, store.EventQueueKey, redis.Z{Score: float64(ev.ExecAt.UnixMilli()), Member: ev.ID}).Err()
	e.Store.PublishUpdate(ctx, map[string]any{"type": "event_scheduled", "event": ev, "city_id": c.ID})
	return &ev, c, nil
}

func (e *Engine) QueueTechResearch(ctx context.Context, playerID, cityID string, techID game.TechID, origin string) (*store.ScheduledEvent, *store.City, error) {
	spec, ok := game.TechByID(techID)
	if !ok {
		return nil, nil, fmt.Errorf("%w: unknown tablet %s", ErrInvalidAction, techID)
	}

	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, now)
	if err != nil || c.PlayerID != playerID {
		return nil, nil, ErrNotFound
	}
	if c.Techs[techID] {
		return nil, nil, fmt.Errorf("%w: tablet already inscribed", ErrInvalidAction)
	}
	if c.Buildings[game.BldgEdubba] < spec.MinEdubbaLevel {
		return nil, nil, fmt.Errorf("%w: requires Edubba level %d", ErrInvalidAction, spec.MinEdubbaLevel)
	}
	if spec.Prereq != "" && !c.Techs[spec.Prereq] {
		return nil, nil, fmt.Errorf("%w: requires prerequisite tablet %s", ErrInvalidAction, spec.Prereq)
	}
	if !c.Resources.CanAfford(spec.Cost) {
		return nil, nil, fmt.Errorf("%w: cannot afford research", ErrInsufficientResources)
	}

	c.Resources = c.Resources.Sub(spec.Cost)
	resB, _ := json.Marshal(c.Resources)
	_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1 WHERE id = $2`, resB, c.ID)
	if err != nil {
		return nil, nil, err
	}

	payload, _ := json.Marshal(map[string]any{"tech_id": techID})
	ev := store.ScheduledEvent{
		ID:          "evt-" + uuid.NewString()[:12],
		SeasonID:    c.SeasonID,
		CityID:      c.ID,
		PlayerID:    playerID,
		EventType:   "RESEARCH_COMPLETE",
		PayloadJSON: payload,
		Origin:      origin,
		ExecAt:      now.Add(time.Duration(spec.ResearchSeconds) * time.Second),
		Status:      "pending",
		CreatedAt:   now,
	}
	_, err = tx.Exec(ctx, `
		INSERT INTO scheduled_events (id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
		ev.ID, ev.SeasonID, ev.CityID, ev.PlayerID, ev.EventType, ev.PayloadJSON, ev.Origin, ev.ExecAt, ev.Status, ev.CreatedAt,
	)
	if err != nil {
		return nil, nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, nil, err
	}

	_ = e.Store.Redis.ZAdd(ctx, store.EventQueueKey, redis.Z{Score: float64(ev.ExecAt.UnixMilli()), Member: ev.ID}).Err()
	e.Store.PublishUpdate(ctx, map[string]any{"type": "event_scheduled", "event": ev, "city_id": c.ID})
	return &ev, c, nil
}

func (e *Engine) SetHydrologyPolicy(ctx context.Context, playerID, cityID string, mode game.FarmingMode, sluiceRaised *bool, origin string) (*store.City, error) {
	if mode != "" && mode != game.FarmIntensive && mode != game.FarmBalanced && mode != game.FarmFallowFlush {
		return nil, fmt.Errorf("%w: invalid farming mode", ErrInvalidAction)
	}
	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, now)
	if err != nil || c.PlayerID != playerID {
		return nil, ErrNotFound
	}
	if mode != "" {
		c.FarmingMode = mode
	}
	sluiceChanged := false
	if sluiceRaised != nil && *sluiceRaised != c.SluiceRaised {
		c.SluiceRaised = *sluiceRaised
		sluiceChanged = true
	}

	_, err = tx.Exec(ctx, `UPDATE cities SET farming_mode = $1, sluice_raised = $2 WHERE id = $3`, string(c.FarmingMode), c.SluiceRaised, c.ID)
	if err != nil {
		return nil, err
	}

	// Upstream sluice manipulation affects downstream regional water pressure!
	if sluiceChanged {
		delta := -8.0
		if !c.SluiceRaised {
			delta = +8.0
		}
		_, _ = tx.Exec(ctx, `
			UPDATE map_tiles SET water_pressure = GREATEST(15, LEAST(100, water_pressure + $1))
			WHERE season_id = $2 AND r > $3 AND r <= $4 AND ABS(q - $5) <= 4 AND kind IN ('river','alluvial','city_site','marsh')`,
			delta, c.SeasonID, c.R, c.R+6, c.Q,
		)
	}

	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	updated, err := e.GetEvaluatedCity(ctx, cityID)
	if err == nil {
		e.Store.PublishUpdate(ctx, map[string]any{"type": "city_updated", "city": updated})
	}
	return updated, err
}

func (e *Engine) HealWounded(ctx context.Context, playerID, cityID string, origin string) (*store.City, error) {
	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, now)
	if err != nil || c.PlayerID != playerID {
		return nil, ErrNotFound
	}
	totalWounded := c.Wounded.Total()
	if totalWounded == 0 {
		return c, nil
	}
	cost := game.Resources{Barley: float64(totalWounded * 12)}
	if !c.Resources.CanAfford(cost) {
		return nil, fmt.Errorf("%w: need %.0f Barley to heal %d wounded", ErrInsufficientResources, cost.Barley, totalWounded)
	}
	c.Resources = c.Resources.Sub(cost)
	for ut, cnt := range c.Wounded {
		c.Units[ut] += cnt
	}
	c.Wounded = game.UnitCounts{}

	resB, _ := json.Marshal(c.Resources)
	unitB, _ := json.Marshal(c.Units)
	_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1, units_json = $2, wounded_json = '{}'::jsonb WHERE id = $3`, resB, unitB, c.ID)
	if err != nil {
		return nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return e.GetEvaluatedCity(ctx, cityID)
}

// --- TRADE BARGES (DILMUN COPPER / ELAM TIN / CEDAR FRONTIER) ---

func (e *Engine) DispatchTradeBarge(ctx context.Context, playerID, cityID, destination string, silverSpend float64, origin string) (*store.ScheduledEvent, *store.City, error) {
	destination = strings.ToLower(strings.TrimSpace(destination))
	if destination != "dilmun" && destination != "elam" && destination != "cedar" {
		return nil, nil, fmt.Errorf("%w: destination must be 'dilmun' (Copper), 'elam' (Tin), or 'cedar' (Sacred Cedar)", ErrInvalidAction)
	}
	if silverSpend < 20 || silverSpend > 5000 {
		return nil, nil, fmt.Errorf("%w: silver spend must be between 20 and 5000", ErrInvalidAction)
	}

	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, nil, err
	}
	defer tx.Rollback(ctx)

	c, err := e.loadAndEvaluateCityTx(ctx, tx, cityID, now)
	if err != nil || c.PlayerID != playerID {
		return nil, nil, ErrNotFound
	}
	cost := game.Resources{Silver: silverSpend, Barley: math.Round(silverSpend * 0.4)}
	if !c.Resources.CanAfford(cost) {
		return nil, nil, fmt.Errorf("%w: need %.0f Silver and %.0f Barley for barge", ErrInsufficientResources, cost.Silver, cost.Barley)
	}

	// Check Utu's Disfavor penalty (-20% trade return)
	p, err := e.GetPlayer(ctx, playerID)
	if err != nil {
		return nil, nil, err
	}
	yieldMult := game.Deities[c.PatronDeity].TradeYieldMult
	if yieldMult <= 0 {
		yieldMult = 1.0
	}
	if c.Techs[game.TechDilmunCharts] {
		yieldMult *= 1.25
	}
	if p.UtuDisfavorUntil != nil && now.Before(*p.UtuDisfavorUntil) {
		yieldMult *= 0.80
	}

	c.Resources = c.Resources.Sub(cost)
	resB, _ := json.Marshal(c.Resources)
	_, err = tx.Exec(ctx, `UPDATE cities SET resources_json = $1 WHERE id = $2`, resB, c.ID)
	if err != nil {
		return nil, nil, err
	}

	var reward game.Resources
	travelSecs := 18
	switch destination {
	case "dilmun":
		reward.Copper = math.Round(silverSpend * 1.15 * yieldMult)
		reward.Bitumen = math.Round(silverSpend * 0.20 * yieldMult)
		travelSecs = 16
	case "elam":
		reward.Tin = math.Round(silverSpend * 0.85 * yieldMult)
		reward.Copper = math.Round(silverSpend * 0.25 * yieldMult)
		travelSecs = 18
	case "cedar":
		reward.Cedar = math.Round(silverSpend * 0.45 * yieldMult)
		travelSecs = 22
	}

	payload, _ := json.Marshal(map[string]any{"destination": destination, "reward": reward, "silver_spent": silverSpend})
	ev := store.ScheduledEvent{
		ID:          "evt-" + uuid.NewString()[:12],
		SeasonID:    c.SeasonID,
		CityID:      c.ID,
		PlayerID:    playerID,
		EventType:   "BARGE_TRADE",
		PayloadJSON: payload,
		Origin:      origin,
		ExecAt:      now.Add(time.Duration(travelSecs) * time.Second),
		Status:      "pending",
		CreatedAt:   now,
	}
	_, err = tx.Exec(ctx, `
		INSERT INTO scheduled_events (id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
		ev.ID, ev.SeasonID, ev.CityID, ev.PlayerID, ev.EventType, ev.PayloadJSON, ev.Origin, ev.ExecAt, ev.Status, ev.CreatedAt,
	)
	if err != nil {
		return nil, nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, nil, err
	}

	_ = e.Store.Redis.ZAdd(ctx, store.EventQueueKey, redis.Z{Score: float64(ev.ExecAt.UnixMilli()), Member: ev.ID}).Err()
	e.Store.PublishUpdate(ctx, map[string]any{"type": "event_scheduled", "event": ev, "city_id": c.ID})
	return &ev, c, nil
}

// --- MILITARY DISPATCH & BATTLE SIMULATION ---

type DispatchArmyInput struct {
	TargetCityID string          `json:"target_city_id"`
	Units        game.UnitCounts `json:"units"`
	Mission      string          `json:"mission"` // raid, siege, river_assault
}

func (e *Engine) DispatchArmy(ctx context.Context, playerID, sourceCityID string, in DispatchArmyInput, origin string) (*store.ScheduledEvent, *store.City, error) {
	if in.Units.Total() <= 0 {
		return nil, nil, fmt.Errorf("%w: must send at least 1 unit", ErrInvalidAction)
	}
	if in.TargetCityID == "" || in.TargetCityID == sourceCityID {
		return nil, nil, fmt.Errorf("%w: invalid target city", ErrInvalidAction)
	}
	if in.Mission == "" {
		in.Mission = "raid"
	}

	now := e.Now()
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return nil, nil, err
	}
	defer tx.Rollback(ctx)

	src, err := e.loadAndEvaluateCityTx(ctx, tx, sourceCityID, now)
	if err != nil || src.PlayerID != playerID {
		return nil, nil, ErrNotFound
	}
	// Verify defender exists
	var defQ, defR int
	var defPlayerID, defName string
	err = tx.QueryRow(ctx, `SELECT player_id, name, q, r FROM cities WHERE id = $1`, in.TargetCityID).Scan(&defPlayerID, &defName, &defQ, &defR)
	if err != nil {
		return nil, nil, fmt.Errorf("%w: target city not found", ErrNotFound)
	}

	// Deduct units from garrison
	for ut, cnt := range in.Units {
		if cnt < 0 || src.Units[ut] < cnt {
			return nil, nil, fmt.Errorf("%w: insufficient %s units in garrison", ErrInvalidAction, ut)
		}
		src.Units[ut] -= cnt
	}
	unitB, _ := json.Marshal(src.Units)
	if origin == "browser" {
		src.LastHumanOrderAt = &now
		_, err = tx.Exec(ctx, `UPDATE cities SET units_json = $1, last_human_order_at = $2 WHERE id = $3`, unitB, now, src.ID)
	} else {
		_, err = tx.Exec(ctx, `UPDATE cities SET units_json = $1 WHERE id = $2`, unitB, src.ID)
	}
	if err != nil {
		return nil, nil, err
	}

	// Travel time based on slowest unit + River War-Barge 3x bonus + Watch of Nanna (+100% siege march penalty)
	dist := math.Max(1.0, game.HexDistance(src.Q, src.R, defQ, defR))
	speed := 2.0
	isRiver := in.Mission == "river_assault" || (in.Units[game.UnitWarBarge] > 0 && in.Units[game.UnitWarBarge]*2 >= in.Units.Total())
	for ut, cnt := range in.Units {
		if cnt <= 0 {
			continue
		}
		sp := game.Units[ut].LandSpeed
		if isRiver {
			sp = game.Units[ut].RiverSpeed
		}
		if sp < speed {
			speed = sp
		}
	}
	travelSecs := int(math.Round((dist / math.Max(0.4, speed)) * 2.5))
	if travelSecs < 10 {
		travelSecs = 10
	}
	if travelSecs > 90 {
		travelSecs = 90
	}

	// Check defender Night Watch -> +100% march duration
	defPlayer, _ := e.GetPlayer(ctx, defPlayerID)
	if defPlayer != nil && game.IsNightWatchActive(defPlayer.NightWatchStartUTC, game.Deities[defPlayer.PatronDeity].NightWatchBonusHours, now.Add(time.Duration(travelSecs)*time.Second)) {
		travelSecs *= 2
	}

	payloadObj := map[string]any{
		"source_city_id": src.ID,
		"target_city_id": in.TargetCityID,
		"target_name":    defName,
		"units":          in.Units,
		"mission":        in.Mission,
		"is_river":       isRiver,
		"human_ordered":  origin == "browser",
		"ordered_at":     now,
	}
	payload, _ := json.Marshal(payloadObj)
	ev := store.ScheduledEvent{
		ID:          "evt-" + uuid.NewString()[:12],
		SeasonID:    src.SeasonID,
		CityID:      src.ID,
		PlayerID:    playerID,
		EventType:   "ARMY_ARRIVE",
		PayloadJSON: payload,
		Origin:      origin,
		ExecAt:      now.Add(time.Duration(travelSecs) * time.Second),
		Status:      "pending",
		CreatedAt:   now,
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO scheduled_events (id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
		ev.ID, ev.SeasonID, ev.CityID, ev.PlayerID, ev.EventType, ev.PayloadJSON, ev.Origin, ev.ExecAt, ev.Status, ev.CreatedAt,
	)
	if err != nil {
		return nil, nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, nil, err
	}

	_ = e.Store.Redis.ZAdd(ctx, store.EventQueueKey, redis.Z{Score: float64(ev.ExecAt.UnixMilli()), Member: ev.ID}).Err()
	e.Store.PublishUpdate(ctx, map[string]any{"type": "army_dispatched", "event": ev})
	return &ev, src, nil
}

// --- REDIS ZSET EVENT WORKER LOOP ---

func (e *Engine) StartWorker(ctx context.Context) {
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()

	// Re-hydrate any pending PostgreSQL events into Redis ZSET on boot (crash recovery!)
	e.rehydratePendingEvents(ctx)

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			e.ProcessDueEvents(ctx)
		}
	}
}

func (e *Engine) rehydratePendingEvents(ctx context.Context) {
	rows, err := e.Store.DB.Query(ctx, `SELECT id, exec_at FROM scheduled_events WHERE status = 'pending'`)
	if err != nil {
		return
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		var execAt time.Time
		if err := rows.Scan(&id, &execAt); err == nil {
			_ = e.Store.Redis.ZAdd(ctx, store.EventQueueKey, redis.Z{Score: float64(execAt.UnixMilli()), Member: id}).Err()
		}
	}
}

func (e *Engine) ProcessDueEvents(ctx context.Context) int {
	nowMs := fmt.Sprintf("%d", e.Now().UnixMilli())
	ids, err := e.Store.Redis.ZRangeByScore(ctx, store.EventQueueKey, &redis.ZRangeBy{
		Min:   "-inf",
		Max:   nowMs,
		Count: 30,
	}).Result()
	if err != nil || len(ids) == 0 {
		return 0
	}

	processed := 0
	for _, id := range ids {
		removed, err := e.Store.Redis.ZRem(ctx, store.EventQueueKey, id).Result()
		if err != nil || removed == 0 {
			continue
		}
		if err := e.executeEvent(ctx, id); err == nil {
			processed++
		}
	}
	return processed
}

func (e *Engine) executeEvent(ctx context.Context, eventID string) error {
	tx, err := e.Store.DB.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)

	var ev store.ScheduledEvent
	err = tx.QueryRow(ctx, `
		SELECT id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status
		FROM scheduled_events WHERE id = $1 FOR UPDATE`, eventID).Scan(
		&ev.ID, &ev.SeasonID, &ev.CityID, &ev.PlayerID, &ev.EventType, &ev.PayloadJSON, &ev.Origin, &ev.ExecAt, &ev.Status,
	)
	if err != nil || ev.Status != "pending" {
		return nil
	}

	switch ev.EventType {
	case "BUILD_COMPLETE":
		var p struct {
			Building    game.BuildingType `json:"building"`
			TargetLevel int               `json:"target_level"`
		}
		_ = json.Unmarshal(ev.PayloadJSON, &p)
		c, err := e.loadAndEvaluateCityTx(ctx, tx, ev.CityID, ev.ExecAt)
		if err == nil {
			c.Buildings[p.Building] = p.TargetLevel
			bldgB, _ := json.Marshal(c.Buildings)
			_, _ = tx.Exec(ctx, `UPDATE cities SET buildings_json = $1 WHERE id = $2`, bldgB, c.ID)
			if p.Building == game.BldgZiggurat {
				_, _ = tx.Exec(ctx, `UPDATE players SET legitimacy_score = legitimacy_score + 60 WHERE id = $1`, c.PlayerID)
			}
		}

	case "UNIT_TRAIN_COMPLETE":
		var p struct {
			Unit  game.UnitType `json:"unit"`
			Count int           `json:"count"`
		}
		_ = json.Unmarshal(ev.PayloadJSON, &p)
		c, err := e.loadAndEvaluateCityTx(ctx, tx, ev.CityID, ev.ExecAt)
		if err == nil {
			c.Units[p.Unit] += p.Count
			unitB, _ := json.Marshal(c.Units)
			_, _ = tx.Exec(ctx, `UPDATE cities SET units_json = $1 WHERE id = $2`, unitB, c.ID)
		}

	case "RESEARCH_COMPLETE":
		var p struct {
			TechID game.TechID `json:"tech_id"`
		}
		_ = json.Unmarshal(ev.PayloadJSON, &p)
		c, err := e.loadAndEvaluateCityTx(ctx, tx, ev.CityID, ev.ExecAt)
		if err == nil {
			c.Techs[p.TechID] = true
			techB, _ := json.Marshal(c.Techs)
			_, _ = tx.Exec(ctx, `UPDATE cities SET techs_json = $1 WHERE id = $2`, techB, c.ID)
			_, _ = tx.Exec(ctx, `UPDATE players SET legitimacy_score = legitimacy_score + 35 WHERE id = $1`, c.PlayerID)
		}

	case "BARGE_TRADE":
		var p struct {
			Destination string         `json:"destination"`
			Reward      game.Resources `json:"reward"`
		}
		_ = json.Unmarshal(ev.PayloadJSON, &p)
		c, err := e.loadAndEvaluateCityTx(ctx, tx, ev.CityID, ev.ExecAt)
		if err == nil {
			c.Resources = c.Resources.Add(p.Reward).ClampToCap(c.Rates.GranaryCap)
			resB, _ := json.Marshal(c.Resources)
			_, _ = tx.Exec(ctx, `UPDATE cities SET resources_json = $1 WHERE id = $2`, resB, c.ID)
		}

	case "ARMY_ARRIVE":
		var p struct {
			SourceCityID string          `json:"source_city_id"`
			TargetCityID string          `json:"target_city_id"`
			Units        game.UnitCounts `json:"units"`
			Mission      string          `json:"mission"`
			IsRiver      bool            `json:"is_river"`
			HumanOrdered bool            `json:"human_ordered"`
			OrderedAt    time.Time       `json:"ordered_at"`
		}
		_ = json.Unmarshal(ev.PayloadJSON, &p)

		// Lock cities in deterministic ascending ID order to prevent deadlocks!
		firstID, secondID := p.SourceCityID, p.TargetCityID
		if secondID < firstID {
			firstID, secondID = secondID, firstID
		}
		c1, err1 := e.loadAndEvaluateCityTx(ctx, tx, firstID, ev.ExecAt)
		c2, err2 := e.loadAndEvaluateCityTx(ctx, tx, secondID, ev.ExecAt)
		if err1 == nil && err2 == nil {
			src, dst := c1, c2
			if src.ID != p.SourceCityID {
				src, dst = c2, c1
			}

			var defNightWatchUTC int
			_ = tx.QueryRow(ctx, `SELECT night_watch_start_utc FROM players WHERE id = $1`, dst.PlayerID).Scan(&defNightWatchUTC)
			nightWatch := game.IsNightWatchActive(defNightWatchUTC, game.Deities[dst.PatronDeity].NightWatchBonusHours, ev.ExecAt)

			var atkHumanAt *time.Time
			if p.HumanOrdered {
				atkHumanAt = &p.OrderedAt
			}
			terrain := game.TerrainPlain
			if dst.R >= 24 {
				terrain = game.TerrainMarsh
			} else if p.IsRiver {
				terrain = game.TerrainRiverCrossing
			}

			report := game.ResolveBattle(
				game.ArmyForce{
					OwnerID:        src.PlayerID,
					OwnerName:      src.OwnerName,
					CityName:       src.Name,
					Deity:          src.PatronDeity,
					Units:          p.Units,
					Techs:          src.Techs,
					HumanOrderedAt: atkHumanAt,
				},
				game.ArmyForce{
					OwnerID:        dst.PlayerID,
					OwnerName:      dst.OwnerName,
					CityName:       dst.Name,
					Deity:          dst.PatronDeity,
					Units:          dst.Units,
					Techs:          dst.Techs,
					HumanOrderedAt: dst.LastHumanOrderAt,
				},
				game.BattleContext{
					SeasonID:                 ev.SeasonID,
					EventID:                  ev.ID,
					ExecAt:                   ev.ExecAt,
					Terrain:                  terrain,
					WallLevel:                dst.Buildings[game.BldgRampart],
					DefenderWallBonus:        dst.Rates.WallDefenseBonus,
					DefenderNightWatchActive: nightWatch,
					DefenderWoundedRecovery:  dst.Rates.WoundedRecovery,
					DefenderVaultFloor:       dst.Rates.VaultFloor,
					DefenderResources:        dst.Resources,
					IsRiverAssault:           p.IsRiver,
				},
			)

			// Apply defender casualties, wounded, wall damage & loot loss
			dst.Units = report.DefenderSurviving
			for ut, cnt := range report.DefenderWounded {
				dst.Wounded[ut] += cnt
			}
			dst.Buildings[game.BldgRampart] = report.WallLevelAfter
			dst.Resources = dst.Resources.Sub(report.Plunder)

			// Return attacker survivors, wounded & plunder to source city
			for ut, cnt := range report.AttackerSurviving {
				src.Units[ut] += cnt
			}
			for ut, cnt := range report.AttackerWounded {
				src.Wounded[ut] += cnt
			}
			src.Resources = src.Resources.Add(report.Plunder).ClampToCap(src.Rates.GranaryCap)

			srcResB, _ := json.Marshal(src.Resources)
			srcUnitB, _ := json.Marshal(src.Units)
			srcWoundB, _ := json.Marshal(src.Wounded)
			_, _ = tx.Exec(ctx, `UPDATE cities SET resources_json=$1, units_json=$2, wounded_json=$3 WHERE id=$4`, srcResB, srcUnitB, srcWoundB, src.ID)

			dstResB, _ := json.Marshal(dst.Resources)
			dstUnitB, _ := json.Marshal(dst.Units)
			dstWoundB, _ := json.Marshal(dst.Wounded)
			dstBldgB, _ := json.Marshal(dst.Buildings)
			_, _ = tx.Exec(ctx, `UPDATE cities SET resources_json=$1, units_json=$2, wounded_json=$3, buildings_json=$4 WHERE id=$5`, dstResB, dstUnitB, dstWoundB, dstBldgB, dst.ID)

			if report.Winner == "attacker" {
				_, _ = tx.Exec(ctx, `UPDATE players SET legitimacy_score = legitimacy_score + 45 WHERE id = $1`, src.PlayerID)
			}

			repB, _ := json.Marshal(report)
			battleID := "bat-" + uuid.NewString()[:12]
			_, _ = tx.Exec(ctx, `
				INSERT INTO battle_reports (id, season_id, attacker_city_id, defender_city_id, attacker_player_id, defender_player_id, attacker_name, defender_name, winner, report_json, created_at)
				VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
				battleID, ev.SeasonID, src.ID, dst.ID, src.PlayerID, dst.PlayerID, src.Name, dst.Name, report.Winner, repB, ev.ExecAt,
			)

			_, _ = tx.Exec(ctx, `
				INSERT INTO chronicle_entries (season_id, category, title, body) VALUES ($1,'war',$2,$3)`,
				ev.SeasonID,
				fmt.Sprintf("Battle of %s: %s Prevails", dst.Name, map[string]string{"attacker": src.Name, "defender": dst.Name}[report.Winner]),
				fmt.Sprintf("%s clashed with %s across the %s (power ratio %.2fx). Enki's Mercy recovered %d defending wounded.",
					src.Name, dst.Name, strings.ReplaceAll(string(report.Terrain), "_", " "), report.PowerRatio, report.DefenderWounded.Total()),
			)
		}
	}

	_, err = tx.Exec(ctx, `UPDATE scheduled_events SET status = 'completed' WHERE id = $1`, ev.ID)
	if err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}

	e.Store.PublishUpdate(ctx, map[string]any{"type": "event_completed", "event_id": ev.ID, "event_type": ev.EventType, "city_id": ev.CityID, "player_id": ev.PlayerID})
	return nil
}

// --- DIPLOMACY, CONTRACTS, PETITIONS, WORLD & QUERIES ---

func (e *Engine) GetSeason(ctx context.Context) (*store.Season, error) {
	var s store.Season
	err := e.Store.DB.QueryRow(ctx, `SELECT id, name, started_at, current_day, drought_active, width, height FROM seasons WHERE id = $1`, store.DefaultSeasonID).Scan(
		&s.ID, &s.Name, &s.StartedAt, &s.CurrentDay, &s.DroughtActive, &s.Width, &s.Height,
	)
	if err != nil {
		return nil, err
	}
	s.Act, s.ActTitle, s.ActOmen = game.SeasonActInfo(s.CurrentDay)
	s.DelugeLevel = game.ComputeDelugeLevel(s.CurrentDay)
	return &s, nil
}

func (e *Engine) GetWorldMap(ctx context.Context) ([]game.MapTile, error) {
	s, err := e.GetSeason(ctx)
	if err != nil {
		return nil, err
	}
	rows, err := e.Store.DB.Query(ctx, `
		SELECT mt.q, mt.r, mt.zone, mt.kind, mt.elevation, mt.water_pressure, mt.salinity, mt.landmark_name, mt.city_id,
		       COALESCE(p.display_name, ''), COALESCE(p.patron_deity, '')
		FROM map_tiles mt
		LEFT JOIN cities c ON c.id = mt.city_id
		LEFT JOIN players p ON p.id = c.player_id
		WHERE mt.season_id = $1
		ORDER BY mt.r ASC, mt.q ASC`, store.DefaultSeasonID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var tiles []game.MapTile
	for rows.Next() {
		var t game.MapTile
		var zone, kind string
		if err := rows.Scan(&t.Q, &t.R, &zone, &kind, &t.Elevation, &t.WaterPressure, &t.Salinity, &t.LandmarkName, &t.CityID, &t.OwnerName, &t.OwnerDeity); err == nil {
			t.Zone = game.BasinZone(zone)
			t.Kind = game.TileKind(kind)
			t.IsFlooded = s.DelugeLevel >= 0 && t.Elevation <= s.DelugeLevel && t.Kind != game.TileGulfSea
			tiles = append(tiles, t)
		}
	}
	return tiles, nil
}

func (e *Engine) ListAllCitiesSummary(ctx context.Context) ([]*store.City, error) {
	rows, err := e.Store.DB.Query(ctx, `
		SELECT c.id, c.player_id, p.display_name, p.patron_deity, c.name, c.q, c.r, c.is_sanctuary, c.salinity, c.buildings_json, c.units_json
		FROM cities c JOIN players p ON p.id = c.player_id
		WHERE c.season_id = $1
		ORDER BY c.is_sanctuary DESC, c.name ASC`, store.DefaultSeasonID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var out []*store.City
	for rows.Next() {
		var c store.City
		var deity string
		var bB, uB []byte
		if err := rows.Scan(&c.ID, &c.PlayerID, &c.OwnerName, &deity, &c.Name, &c.Q, &c.R, &c.IsSanctuary, &c.Salinity, &bB, &uB); err == nil {
			c.PatronDeity = game.PatronDeity(deity)
			_ = json.Unmarshal(bB, &c.Buildings)
			_ = json.Unmarshal(uB, &c.Units)
			out = append(out, &c)
		}
	}
	return out, nil
}

func (e *Engine) ListPendingEvents(ctx context.Context, playerID string) ([]store.ScheduledEvent, error) {
	rows, err := e.Store.DB.Query(ctx, `
		SELECT id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status, created_at
		FROM scheduled_events WHERE player_id = $1 AND status = 'pending' ORDER BY exec_at ASC LIMIT 40`, playerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.ScheduledEvent, 0)
	for rows.Next() {
		var ev store.ScheduledEvent
		if err := rows.Scan(&ev.ID, &ev.SeasonID, &ev.CityID, &ev.PlayerID, &ev.EventType, &ev.PayloadJSON, &ev.Origin, &ev.ExecAt, &ev.Status, &ev.CreatedAt); err == nil {
			out = append(out, ev)
		}
	}
	return out, nil
}

func (e *Engine) ListBattleReports(ctx context.Context, playerID string) ([]store.BattleRecord, error) {
	rows, err := e.Store.DB.Query(ctx, `
		SELECT id, season_id, attacker_city_id, defender_city_id, attacker_player_id, defender_player_id, attacker_name, defender_name, winner, report_json, created_at
		FROM battle_reports
		WHERE attacker_player_id = $1 OR defender_player_id = $1
		ORDER BY created_at DESC LIMIT 25`, playerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.BattleRecord, 0)
	for rows.Next() {
		var b store.BattleRecord
		var repB []byte
		if err := rows.Scan(&b.ID, &b.SeasonID, &b.AttackerCityID, &b.DefenderCityID, &b.AttackerPlayerID, &b.DefenderPlayerID, &b.AttackerName, &b.DefenderName, &b.Winner, &repB, &b.CreatedAt); err == nil {
			_ = json.Unmarshal(repB, &b.Report)
			out = append(out, b)
		}
	}
	return out, nil
}

func (e *Engine) ProposeClayContract(ctx context.Context, playerID, targetPlayerID, contractType, terms string, durationDays int) (*store.ClayContract, error) {
	if durationDays < 3 {
		durationDays = 7
	}
	p1, err := e.GetPlayer(ctx, playerID)
	if err != nil {
		return nil, err
	}
	p2, err := e.GetPlayer(ctx, targetPlayerID)
	if err != nil {
		return nil, fmt.Errorf("%w: target ruler not found", ErrNotFound)
	}
	now := e.Now()
	c := &store.ClayContract{
		ID:           "ctr-" + uuid.NewString()[:10],
		SeasonID:     store.DefaultSeasonID,
		ProposerID:   p1.ID,
		TargetID:     p2.ID,
		ProposerName: p1.DisplayName,
		TargetName:   p2.DisplayName,
		ContractType: contractType,
		Terms:        terms,
		Status:       "active",
		ExpiresAt:    now.Add(time.Duration(durationDays) * 24 * time.Hour),
		CreatedAt:    now,
	}
	_, err = e.Store.DB.Exec(ctx, `
		INSERT INTO clay_contracts (id, season_id, proposer_id, target_id, proposer_name, target_name, contract_type, terms, status, expires_at, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
		c.ID, c.SeasonID, c.ProposerID, c.TargetID, c.ProposerName, c.TargetName, c.ContractType, c.Terms, c.Status, c.ExpiresAt, c.CreatedAt,
	)
	if err != nil {
		return nil, err
	}
	_, _ = e.Store.DB.Exec(ctx, `INSERT INTO chronicle_entries (season_id, category, title, body) VALUES ($1,'diplomacy',$2,$3)`,
		store.DefaultSeasonID,
		fmt.Sprintf("Clay Contract Sealed: %s & %s", p1.DisplayName, p2.DisplayName),
		fmt.Sprintf("A binding %s tablet has been stamped: %s", strings.ReplaceAll(contractType, "_", " "), terms),
	)
	return c, nil
}

func (e *Engine) BreakClayContract(ctx context.Context, playerID, contractID string) error {
	now := e.Now()
	var proposerName, targetName string
	err := e.Store.DB.QueryRow(ctx, `
		UPDATE clay_contracts SET status = 'broken'
		WHERE id = $1 AND (proposer_id = $2 OR target_id = $2) AND status = 'active'
		RETURNING proposer_name, target_name`, contractID, playerID).Scan(&proposerName, &targetName)
	if err != nil {
		return ErrNotFound
	}
	// Apply 48-hour Utu's Disfavor!
	_, _ = e.Store.DB.Exec(ctx, `UPDATE players SET utu_disfavor_until = $1 WHERE id = $2`, now.Add(48*time.Hour), playerID)
	_, _ = e.Store.DB.Exec(ctx, `INSERT INTO chronicle_entries (season_id, category, title, body) VALUES ($1,'diplomacy',$2,$3)`,
		store.DefaultSeasonID,
		fmt.Sprintf("Utu's Disfavor: Clay Seal Shattered!"),
		fmt.Sprintf("The oath between %s and %s was broken before expiry. Sun-Judge Utu imposes a -20%% trade penalty for 48 hours.", proposerName, targetName),
	)
	return nil
}

func (e *Engine) ListClayContracts(ctx context.Context, playerID string) ([]store.ClayContract, error) {
	rows, err := e.Store.DB.Query(ctx, `
		SELECT id, season_id, proposer_id, target_id, proposer_name, target_name, contract_type, terms, status, expires_at, created_at
		FROM clay_contracts WHERE proposer_id = $1 OR target_id = $1 ORDER BY created_at DESC LIMIT 30`, playerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.ClayContract, 0)
	for rows.Next() {
		var c store.ClayContract
		if err := rows.Scan(&c.ID, &c.SeasonID, &c.ProposerID, &c.TargetID, &c.ProposerName, &c.TargetName, &c.ContractType, &c.Terms, &c.Status, &c.ExpiresAt, &c.CreatedAt); err == nil {
			out = append(out, c)
		}
	}
	return out, nil
}

func (e *Engine) ListPetitions(ctx context.Context, playerID string) ([]store.CourtPetition, error) {
	rows, err := e.Store.DB.Query(ctx, `
		SELECT id, player_id, title, prompt, choices_json, resolved_choice, outcome_text, created_at, resolved_at
		FROM court_petitions WHERE player_id = $1 ORDER BY created_at DESC LIMIT 10`, playerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.CourtPetition, 0)
	for rows.Next() {
		var p store.CourtPetition
		var cb []byte
		if err := rows.Scan(&p.ID, &p.PlayerID, &p.Title, &p.Prompt, &cb, &p.ResolvedChoice, &p.OutcomeText, &p.CreatedAt, &p.ResolvedAt); err == nil {
			_ = json.Unmarshal(cb, &p.Choices)
			out = append(out, p)
		}
	}
	return out, nil
}

func (e *Engine) ResolvePetition(ctx context.Context, playerID, petitionID, choiceID string) (*store.CourtPetition, error) {
	now := e.Now()
	cities, err := e.GetPlayerCities(ctx, playerID)
	if err != nil || len(cities) == 0 {
		return nil, ErrNotFound
	}
	city := cities[0]

	outcome := "Your decree is stamped into wet clay."
	switch choiceID {
	case "grant_cedar":
		city.Resources.Silver = math.Max(0, city.Resources.Silver-80)
		city.Resources.Cedar += 45
		outcome = "Northern rafts arrive loaded with fragrant Cedar (-80 Silver, +45 Cedar)."
	case "flush_canals":
		city.Salinity = math.Max(0, city.Salinity-0.04)
		city.Resources.Barley += 250
		outcome = "Priests of Enki open the spillways, washing salt back to the sea (-4% Salinity, +250 Barley)."
	case "arm_phalanx":
		city.Units[game.UnitPhalanx] += 8
		_, _ = e.Store.DB.Exec(ctx, `UPDATE players SET legitimacy_score = legitimacy_score + 25 WHERE id = $1`, playerID)
		outcome = "Eight bronze-clad Phalanx Spearmen swear oaths at the Ziggurat steps (+8 Phalanx, +25 Legitimacy)."
	default:
		return nil, fmt.Errorf("%w: unknown petition choice", ErrInvalidAction)
	}

	resB, _ := json.Marshal(city.Resources)
	unitB, _ := json.Marshal(city.Units)
	_, _ = e.Store.DB.Exec(ctx, `UPDATE cities SET resources_json=$1, units_json=$2, salinity=$3 WHERE id=$4`, resB, unitB, city.Salinity, city.ID)
	_, err = e.Store.DB.Exec(ctx, `
		UPDATE court_petitions SET resolved_choice=$1, outcome_text=$2, resolved_at=$3
		WHERE id=$4 AND player_id=$5 AND resolved_choice=''`, choiceID, outcome, now, petitionID, playerID)
	if err != nil {
		return nil, err
	}
	// Resolving a Court Petition in browser also counts as Sitting on the Throne!
	_, _ = e.HumanThroneCheckin(ctx, playerID)

	list, err := e.ListPetitions(ctx, playerID)
	if err != nil {
		return nil, err
	}
	for i := range list {
		if list[i].ID == petitionID {
			return &list[i], nil
		}
	}
	return nil, ErrNotFound
}

func (e *Engine) ListChronicles(ctx context.Context) ([]store.ChronicleEntry, error) {
	rows, err := e.Store.DB.Query(ctx, `SELECT id, season_id, category, title, body, created_at FROM chronicle_entries WHERE season_id = $1 ORDER BY created_at DESC LIMIT 30`, store.DefaultSeasonID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.ChronicleEntry, 0)
	for rows.Next() {
		var ce store.ChronicleEntry
		if err := rows.Scan(&ce.ID, &ce.SeasonID, &ce.Category, &ce.Title, &ce.Body, &ce.CreatedAt); err == nil {
			out = append(out, ce)
		}
	}
	return out, nil
}

func (e *Engine) GetKingList(ctx context.Context) ([]store.KingListRow, error) {
	rows, err := e.Store.DB.Query(ctx, `
		SELECT p.id, p.display_name, c.name, p.patron_deity, COALESCE((c.buildings_json->>'ziggurat')::int, 1),
		       p.me_tablets_held, p.legitimacy_score, p.is_npc
		FROM players p
		JOIN cities c ON c.player_id = p.id AND c.is_capital = TRUE
		ORDER BY p.legitimacy_score DESC, p.me_tablets_held DESC LIMIT 25`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.KingListRow, 0)
	for rows.Next() {
		var r store.KingListRow
		var deity string
		if err := rows.Scan(&r.PlayerID, &r.DisplayName, &r.CityName, &deity, &r.ZigguratLevel, &r.MeTabletsHeld, &r.LegitimacyScore, &r.IsNPC); err == nil {
			r.PatronDeity = game.PatronDeity(deity)
			out = append(out, r)
		}
	}
	return out, nil
}

func (e *Engine) UpdateNightWatch(ctx context.Context, playerID string, startHourUTC int) (*store.Player, error) {
	if startHourUTC < 0 || startHourUTC > 23 {
		return nil, fmt.Errorf("%w: hour must be 0..23", ErrInvalidAction)
	}
	_, err := e.Store.DB.Exec(ctx, `UPDATE players SET night_watch_start_utc = $1 WHERE id = $2`, startHourUTC, playerID)
	if err != nil {
		return nil, err
	}
	return e.GetPlayer(ctx, playerID)
}

func randomHex(nBytes int) string {
	b := make([]byte, nBytes)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func HashToken(raw string) string {
	sum := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(sum[:])
}
