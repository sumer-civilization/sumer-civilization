package store

import (
	"context"
	_ "embed"
	"encoding/json"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/game"
)

//go:embed schema.sql
var schemaSQL string

const (
	DefaultSeasonID  = "season-1"
	DefaultMapWidth  = 36
	DefaultMapHeight = 36
	EventQueueKey    = "events:shard:season-1"
	PubSubChannel    = "pubsub:shard:season-1"
)

type Store struct {
	DB    *pgxpool.Pool
	Redis *redis.Client
}

func New(ctx context.Context, databaseURL, redisURL string) (*Store, error) {
	pool, err := pgxpool.New(ctx, databaseURL)
	if err != nil {
		return nil, fmt.Errorf("connect postgres: %w", err)
	}
	if err := pool.Ping(ctx); err != nil {
		return nil, fmt.Errorf("ping postgres: %w", err)
	}

	opts, err := redis.ParseURL(redisURL)
	if err != nil {
		return nil, fmt.Errorf("parse redis url: %w", err)
	}
	rdb := redis.NewClient(opts)
	if err := rdb.Ping(ctx).Err(); err != nil {
		return nil, fmt.Errorf("ping redis: %w", err)
	}

	s := &Store{DB: pool, Redis: rdb}
	if err := s.Migrate(ctx); err != nil {
		return nil, err
	}
	if err := s.SeedSeasonIfEmpty(ctx); err != nil {
		return nil, err
	}
	return s, nil
}

func (s *Store) Close() {
	if s.DB != nil {
		s.DB.Close()
	}
	if s.Redis != nil {
		_ = s.Redis.Close()
	}
}

func (s *Store) Migrate(ctx context.Context) error {
	_, err := s.DB.Exec(ctx, schemaSQL)
	if err != nil {
		return fmt.Errorf("run schema migration: %w", err)
	}
	return nil
}

func (s *Store) SeedSeasonIfEmpty(ctx context.Context) error {
	var count int
	if err := s.DB.QueryRow(ctx, `SELECT COUNT(*) FROM seasons WHERE id = $1`, DefaultSeasonID).Scan(&count); err != nil {
		return err
	}
	if count > 0 {
		return nil
	}

	tx, err := s.DB.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)

	_, err = tx.Exec(ctx,
		`INSERT INTO seasons (id, name, current_day, drought_active, width, height) VALUES ($1, $2, $3, FALSE, $4, $5)`,
		DefaultSeasonID, "Age of the First Flood — Season I", 10, DefaultMapWidth, DefaultMapHeight,
	)
	if err != nil {
		return err
	}

	tiles, seedCities := game.GenerateBasinMap(DefaultMapWidth, DefaultMapHeight)

	// Insert all tiles first
	for _, t := range tiles {
		_, err = tx.Exec(ctx,
			`INSERT INTO map_tiles (season_id, q, r, zone, kind, elevation, water_pressure, salinity, landmark_name, city_id)
			 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,'')`,
			DefaultSeasonID, t.Q, t.R, string(t.Zone), string(t.Kind), t.Elevation, t.WaterPressure, t.Salinity, t.LandmarkName,
		)
		if err != nil {
			return err
		}
	}

	// Create historic NPC rival city-states
	now := time.Now().UTC()
	for i, sc := range seedCities {
		playerID := fmt.Sprintf("npc-%d-%s", i+1, slug(sc.Name))
		cityID := fmt.Sprintf("city-npc-%d", i+1)

		_, err = tx.Exec(ctx,
			`INSERT INTO players (id, username, password_hash, display_name, patron_deity, night_watch_start_utc, last_human_browser_checkin_at, me_tablets_held, legitimacy_score, is_npc)
			 VALUES ($1,$2,'npc',$3,$4,$5,$6,$7,$8,TRUE)`,
			playerID, playerID, "Ensi of "+sc.Name, string(sc.Deity), (i*3)%24, now,
			func() int {
				if sc.IsSanctuary {
					return 2
				}
				return i % 2
			}(),
			120+sc.ZigguratLvl*80,
		)
		if err != nil {
			return err
		}

		bldgs := game.StartingBuildings()
		bldgs[game.BldgZiggurat] = sc.ZigguratLvl
		bldgs[game.BldgRampart] = sc.ZigguratLvl
		bldgs[game.BldgBarleyTerrace] = sc.ZigguratLvl + 1

		units := game.UnitCounts{
			game.UnitLevy:       18 + sc.ZigguratLvl*8,
			game.UnitPhalanx:    8 + sc.ZigguratLvl*6,
			game.UnitArcher:     6 + sc.ZigguratLvl*5,
			game.UnitBattleCart: sc.ZigguratLvl * 2,
			game.UnitWarBarge:   sc.ZigguratLvl + 1,
		}
		if sc.IsSanctuary {
			units[game.UnitSacredRetinue] = 10
		}

		res := game.StartingResources().Scale(1.4 + float64(sc.ZigguratLvl)*0.3)
		techs := map[game.TechID]bool{game.Deities[sc.Deity].StartingTech: true}

		resJSON, _ := json.Marshal(res)
		bldgJSON, _ := json.Marshal(bldgs)
		unitJSON, _ := json.Marshal(units)
		techJSON, _ := json.Marshal(techs)

		_, err = tx.Exec(ctx,
			`INSERT INTO cities (id, season_id, player_id, name, q, r, is_capital, is_sanctuary, farming_mode, sluice_raised, salinity, resources_json, buildings_json, units_json, wounded_json, techs_json, last_computed_at)
			 VALUES ($1,$2,$3,$4,$5,$6,TRUE,$7,'balanced',FALSE,$8,$9,$10,$11,'{}'::jsonb,$12,$13)`,
			cityID, DefaultSeasonID, playerID, sc.Name, sc.Q, sc.R, sc.IsSanctuary, 0.08+float64(i)*0.02,
			resJSON, bldgJSON, unitJSON, techJSON, now,
		)
		if err != nil {
			return err
		}

		_, err = tx.Exec(ctx,
			`UPDATE map_tiles SET city_id = $1, landmark_name = $2, kind = 'city_site' WHERE season_id = $3 AND q = $4 AND r = $5`,
			cityID, sc.Name, DefaultSeasonID, sc.Q, sc.R,
		)
		if err != nil {
			return err
		}
	}

	// Seed inaugural Season Chronicles
	chronicles := []struct{ cat, title, body string }{
		{"omen", "After Kingship Descended from Heaven", "The primeval waters parted along the Tigris and Euphrates. Nine ancient city-states stand watch as new Ensi rise from the alluvial silt."},
		{"event", "Inanna's Boat of Heaven Sighted Near Eridu", "Priests report a golden barge bearing three Sacred Me tablets ascending the Euphrates toward Nippur. River War-Barges are mobilizing."},
		{"diplomacy", "Gu-Edin Boundary Stones Disputed", "Umma and Lagash argue over upstream sluice diversions along the eastern canal. Water rights grow tense across the plains."},
	}
	for _, c := range chronicles {
		_, err = tx.Exec(ctx,
			`INSERT INTO chronicle_entries (season_id, category, title, body) VALUES ($1,$2,$3,$4)`,
			DefaultSeasonID, c.cat, c.title, c.body,
		)
		if err != nil {
			return err
		}
	}

	return tx.Commit(ctx)
}

func (s *Store) ScheduleEvent(ctx context.Context, ev ScheduledEvent) error {
	if ev.ID == "" {
		ev.ID = uuid.NewString()
	}
	if ev.Status == "" {
		ev.Status = "pending"
	}
	if ev.Origin == "" {
		ev.Origin = "browser"
	}
	_, err := s.DB.Exec(ctx,
		`INSERT INTO scheduled_events (id, season_id, city_id, player_id, event_type, payload_json, origin, exec_at, status)
		 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
		ev.ID, ev.SeasonID, ev.CityID, ev.PlayerID, ev.EventType, ev.PayloadJSON, ev.Origin, ev.ExecAt, ev.Status,
	)
	if err != nil {
		return err
	}
	return s.Redis.ZAdd(ctx, EventQueueKey, redis.Z{
		Score:  float64(ev.ExecAt.UnixMilli()),
		Member: ev.ID,
	}).Err()
}

func (s *Store) PublishUpdate(ctx context.Context, msg any) {
	b, err := json.Marshal(msg)
	if err != nil {
		return
	}
	_ = s.Redis.Publish(ctx, PubSubChannel, b).Err()
}

func slug(s string) string {
	out := make([]byte, 0, len(s))
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c >= 'A' && c <= 'Z' {
			c += 32
		}
		if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') {
			out = append(out, c)
		}
	}
	return string(out)
}
