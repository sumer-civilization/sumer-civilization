package game

import (
	"testing"
	"time"
)

func TestEconomyLazyEvalAndSalinity(t *testing.T) {
	t0 := time.Date(2026, 12, 9, 0, 0, 0, 0, time.UTC)

	base := CityEconomyInput{
		Deity:          DeityInanna,
		Buildings:      StartingBuildings(),
		Units:          UnitCounts{},
		Techs:          map[TechID]bool{},
		Resources:      StartingResources(),
		FarmingMode:    FarmIntensive,
		RiverFlow:      80,
		Salinity:       0.10,
		LastComputedAt: t0,
	}

	// Evaluate 24 hours of intensive farming -> salinity rises, barley rises, copper+tin smelts to bronze
	res24 := EvaluateCity(base, t0.Add(24*time.Hour))
	if res24.Salinity <= base.Salinity {
		t.Fatalf("expected salinity to rise under intensive farming, got %.4f -> %.4f", base.Salinity, res24.Salinity)
	}
	if res24.Resources.Barley <= base.Resources.Barley {
		t.Fatalf("expected barley to grow, got %.2f -> %.2f", base.Resources.Barley, res24.Resources.Barley)
	}
	if res24.Resources.Bronze <= base.Resources.Bronze {
		t.Fatalf("expected bronze foundry to smelt copper+tin into bronze, got %.2f -> %.2f", base.Resources.Bronze, res24.Resources.Bronze)
	}

	// Enki patron slows salinization by 25%
	enki := base
	enki.Deity = DeityEnki
	resEnki := EvaluateCity(enki, t0.Add(24*time.Hour))
	if resEnki.Salinity >= res24.Salinity {
		t.Fatalf("expected Enki to slow salinization: enki=%.4f vs inanna=%.4f", resEnki.Salinity, res24.Salinity)
	}

	// Fallow flush drains salinity and halts barley gross production
	fallow := base
	fallow.Salinity = 0.50
	fallow.FarmingMode = FarmFallowFlush
	resFallow := EvaluateCity(fallow, t0.Add(48*time.Hour))
	if resFallow.Salinity >= 0.50 {
		t.Fatalf("expected fallow flush to reduce salinity, got %.4f", resFallow.Salinity)
	}
	if resFallow.Rates.BarleyGrossPerHr != 0 {
		t.Fatalf("expected 0 barley gross during fallow flush, got %.2f", resFallow.Rates.BarleyGrossPerHr)
	}
}

func TestCombatDeterministicAndMechanics(t *testing.T) {
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	humanOrder := now.Add(-2 * time.Hour)

	attacker := ArmyForce{
		OwnerID:        "p1",
		OwnerName:      "Gilgamesh",
		CityName:       "Uruk",
		Deity:          DeityInanna,
		Units:          UnitCounts{UnitPhalanx: 40, UnitBattleCart: 15, UnitArcher: 20, UnitSapper: 6},
		Techs:          map[TechID]bool{TechCopperSpearheads: true, TechKungaBreeding: true},
		HumanOrderedAt: &humanOrder,
	}
	defender := ArmyForce{
		OwnerID:   "p2",
		OwnerName: "Eannatum",
		CityName:  "Lagash",
		Deity:     DeityNingirsu,
		Units:     UnitCounts{UnitLevy: 30, UnitPhalanx: 20, UnitArcher: 15},
		Techs:     map[TechID]bool{TechPhalanxDrill: true},
	}

	ctx := BattleContext{
		SeasonID:                 "season-1",
		EventID:                  "evt-42",
		ExecAt:                   now,
		Terrain:                  TerrainPlain,
		WallLevel:                3,
		DefenderWallBonus:        0.45,
		DefenderNightWatchActive: false,
		DefenderWoundedRecovery:  0.50,
		DefenderVaultFloor:       400,
		DefenderResources:        Resources{Barley: 1500, Mudbrick: 1200, Bitumen: 500, Silver: 600},
	}

	r1 := ResolveBattle(attacker, defender, ctx)
	r2 := ResolveBattle(attacker, defender, ctx)

	if r1.SeedHex != r2.SeedHex || r1.AttackerEffectivePower != r2.AttackerEffectivePower || r1.Plunder != r2.Plunder {
		t.Fatalf("combat must be 100%% deterministic")
	}
	if !r1.AttackerLugalsGaze {
		t.Fatalf("expected Lugal's Gaze to be active for human-ordered army")
	}
	if r1.DefenderLugalsGaze {
		t.Fatalf("expected Lugal's Gaze to be inactive for non-human-ordered defender")
	}
	if len(r1.Phases) != 4 {
		t.Fatalf("expected 4 combat phases, got %d", len(r1.Phases))
	}
	if r1.DefenderWounded.Total() == 0 {
		t.Fatalf("expected Enki's Mercy to recover defending wounded troops")
	}

	// Watch of Nanna reduces loot and boosts defense
	ctxNight := ctx
	ctxNight.DefenderNightWatchActive = true
	rNight := ResolveBattle(attacker, defender, ctxNight)
	if rNight.DefenderEffectivePower <= r1.DefenderEffectivePower {
		t.Fatalf("expected Night Watch to boost defender power: night=%.2f vs day=%.2f", rNight.DefenderEffectivePower, r1.DefenderEffectivePower)
	}
	if rNight.Plunder.Barley > r1.Plunder.Barley {
		t.Fatalf("expected Night Watch to protect loot")
	}
}

func TestNightWatchMidnightWrap(t *testing.T) {
	// 22:00 UTC + 8h = 22..06 UTC
	if !IsNightWatchActive(22, 0, time.Date(2026, 12, 9, 23, 30, 0, 0, time.UTC)) {
		t.Fatal("23:30 should be inside 22:00-06:00 watch")
	}
	if !IsNightWatchActive(22, 0, time.Date(2026, 12, 9, 3, 0, 0, 0, time.UTC)) {
		t.Fatal("03:00 should be inside 22:00-06:00 watch")
	}
	if IsNightWatchActive(22, 0, time.Date(2026, 12, 9, 14, 0, 0, 0, time.UTC)) {
		t.Fatal("14:00 should be outside 22:00-06:00 watch")
	}
	// Nanna +1h bonus -> 06:30 is still protected
	if !IsNightWatchActive(22, 1, time.Date(2026, 12, 9, 6, 30, 0, 0, time.UTC)) {
		t.Fatal("06:30 should be inside Nanna 9h watch (22:00-07:00)")
	}
}

func TestGenerateBasinMap(t *testing.T) {
	tiles, cities := GenerateBasinMap(36, 36)
	if len(tiles) != 36*36 {
		t.Fatalf("expected 1296 tiles, got %d", len(tiles))
	}
	if len(cities) < 9 {
		t.Fatalf("expected at least 9 historic cities, got %d", len(cities))
	}
	riverCount := 0
	shrineCount := 0
	for _, tile := range tiles {
		if tile.Kind == TileRiver {
			riverCount++
		}
		if tile.Kind == TileMeShrine {
			shrineCount++
		}
	}
	if riverCount < 40 {
		t.Fatalf("expected substantial Tigris & Euphrates river tiles, got %d", riverCount)
	}
	if shrineCount < 3 {
		t.Fatalf("expected at least 3 Sacred Me shrines, got %d", shrineCount)
	}
}
