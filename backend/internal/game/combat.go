package game

import (
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"math"
	"time"
)

type TerrainType string

const (
	TerrainPlain         TerrainType = "alluvial_plain"
	TerrainMarsh         TerrainType = "marsh"
	TerrainRiverCrossing TerrainType = "river_crossing"
	TerrainFoothills     TerrainType = "foothills"
	TerrainDesert        TerrainType = "desert"
)

type ArmyForce struct {
	OwnerID        string          `json:"owner_id"`
	OwnerName      string          `json:"owner_name"`
	CityName       string          `json:"city_name"`
	Deity          PatronDeity     `json:"deity"`
	Units          UnitCounts      `json:"units"`
	Techs          map[TechID]bool `json:"techs,omitempty"`
	HumanOrderedAt *time.Time      `json:"human_ordered_at,omitempty"`
	BarleyShortage bool            `json:"barley_shortage"`
	HeroName       string          `json:"hero_name,omitempty"`
}

type BattleContext struct {
	SeasonID                 string      `json:"season_id"`
	EventID                  string      `json:"event_id"`
	ExecAt                   time.Time   `json:"exec_at"`
	Terrain                  TerrainType `json:"terrain"`
	WallLevel                int         `json:"wall_level"`
	DefenderWallBonus        float64     `json:"defender_wall_bonus"`
	DefenderNightWatchActive bool        `json:"defender_night_watch_active"`
	DefenderWoundedRecovery  float64     `json:"defender_wounded_recovery"`
	DefenderVaultFloor       float64     `json:"defender_vault_floor"`
	DefenderResources        Resources   `json:"defender_resources"`
	IsRiverAssault           bool        `json:"is_river_assault"`
}

type StelePhaseFrame struct {
	Phase          int     `json:"phase"`
	Name           string  `json:"name"`
	Narrative      string  `json:"narrative"`
	AttackerPower  float64 `json:"attacker_power"`
	DefenderPower  float64 `json:"defender_power"`
	WallDamageDealt float64 `json:"wall_damage_dealt,omitempty"`
}

type BattleReport struct {
	SeedHex                 string            `json:"seed_hex"`
	Winner                  string            `json:"winner"` // "attacker" or "defender"
	Terrain                 TerrainType       `json:"terrain"`
	NightWatchActive        bool              `json:"night_watch_active"`
	AttackerLugalsGaze      bool              `json:"attacker_lugals_gaze"`
	DefenderLugalsGaze      bool              `json:"defender_lugals_gaze"`
	AttackerMorale          float64           `json:"attacker_morale"`
	DefenderMorale          float64           `json:"defender_morale"`
	AttackerEffectivePower  float64           `json:"attacker_effective_power"`
	DefenderEffectivePower  float64           `json:"defender_effective_power"`
	PowerRatio              float64           `json:"power_ratio"`
	WallLevelBefore         int               `json:"wall_level_before"`
	WallLevelAfter          int               `json:"wall_level_after"`
	AttackerInitial         UnitCounts        `json:"attacker_initial"`
	DefenderInitial         UnitCounts        `json:"defender_initial"`
	AttackerDead            UnitCounts        `json:"attacker_dead"`
	AttackerWounded         UnitCounts        `json:"attacker_wounded"`
	AttackerSurviving       UnitCounts        `json:"attacker_surviving"`
	DefenderDead            UnitCounts        `json:"defender_dead"`
	DefenderWounded         UnitCounts        `json:"defender_wounded"`
	DefenderSurviving       UnitCounts        `json:"defender_surviving"`
	Plunder                 Resources         `json:"plunder"`
	Phases                  []StelePhaseFrame `json:"phases"`
}

// ResolveBattle is a pure, deterministic 4-phase Sumerian combat resolver.
func ResolveBattle(attacker, defender ArmyForce, ctx BattleContext) BattleReport {
	seedBytes := sha256.Sum256([]byte(fmt.Sprintf("%s|%s|%d", ctx.SeasonID, ctx.EventID, ctx.ExecAt.UnixMilli())))
	seedHex := fmt.Sprintf("%x", seedBytes[:8])
	// Small deterministic variance (+-3%) so identical armies aren't brittle ties while remaining 100% reproducible.
	jitterRaw := float64(binary.BigEndian.Uint64(seedBytes[:8])%601) / 10000.0 // 0.0000 .. 0.0600
	atkJitter := 0.97 + jitterRaw

	atkGaze := attacker.HumanOrderedAt != nil && ctx.ExecAt.Sub(*attacker.HumanOrderedAt) <= 12*time.Hour && ctx.ExecAt.Sub(*attacker.HumanOrderedAt) >= -5*time.Minute
	defGaze := defender.HumanOrderedAt != nil && ctx.ExecAt.Sub(*defender.HumanOrderedAt) <= 12*time.Hour && ctx.ExecAt.Sub(*defender.HumanOrderedAt) >= -5*time.Minute

	atkMorale := computeMorale(attacker, atkGaze)
	defMorale := computeMorale(defender, defGaze)

	// Wall defense bonus + Watch of Nanna (+50% wall defense)
	wallMult := 1.0 + ctx.DefenderWallBonus
	if ctx.DefenderNightWatchActive {
		wallMult += 0.50
	}

	// Phase 1: Skirmish & Volley (Archers + Rampart towers)
	p1Atk := float64(attacker.Units[UnitArcher])*Units[UnitArcher].Attack*1.25 + float64(attacker.Units[UnitWarBarge])*Units[UnitWarBarge].Attack*0.35
	p1Def := float64(defender.Units[UnitArcher])*Units[UnitArcher].Defense*1.40*wallMult + float64(ctx.WallLevel)*35.0
	if ctx.DefenderNightWatchActive {
		p1Def *= 1.25
	}

	// Phase 2: Kunga Battle-Cart Shock
	cartTerrainMult := 1.0
	if ctx.Terrain == TerrainMarsh {
		cartTerrainMult = 0.60
	}
	defPhalanxShare := 0.0
	if defender.Units.Total() > 0 {
		defPhalanxShare = float64(defender.Units[UnitPhalanx]) / float64(defender.Units.Total())
	}
	atkPhalanxShare := 0.0
	if attacker.Units.Total() > 0 {
		atkPhalanxShare = float64(attacker.Units[UnitPhalanx]) / float64(attacker.Units.Total())
	}

	atkCartBonus := 1.0
	if attacker.Techs[TechKungaBreeding] {
		atkCartBonus = 1.18
	}
	if defPhalanxShare >= 0.35 {
		atkCartBonus *= 0.70 // blunted by disciplined spear wall
	}
	defCartBonus := 1.0
	if defender.Techs[TechKungaBreeding] {
		defCartBonus = 1.18
	}
	if atkPhalanxShare >= 0.35 {
		defCartBonus *= 0.70
	}

	p2Atk := float64(attacker.Units[UnitBattleCart]) * Units[UnitBattleCart].Attack * cartTerrainMult * atkCartBonus
	p2Def := float64(defender.Units[UnitBattleCart]) * Units[UnitBattleCart].Defense * cartTerrainMult * defCartBonus

	// Phase 3: Phalanx Clash, Counter Matrix & Siege Sappers
	sapperWallDamage := float64(attacker.Units[UnitSapper]) * Units[UnitSapper].WallDamage
	wallLevelsBroken := 0
	if ctx.WallLevel > 0 && sapperWallDamage > 0 {
		wallLevelsBroken = int(math.Floor(sapperWallDamage / 450.0))
		if wallLevelsBroken > ctx.WallLevel {
			wallLevelsBroken = ctx.WallLevel
		}
	}
	effectiveWallAfterSiege := math.Max(1.0, wallMult-float64(wallLevelsBroken)*0.15)

	p3Atk := computeFormationPower(attacker, defender, true, ctx.Terrain, ctx.IsRiverAssault)
	p3Def := computeFormationPower(defender, attacker, false, ctx.Terrain, false) * effectiveWallAfterSiege

	totalAtk := (p1Atk + p2Atk + p3Atk) * atkMorale * atkJitter
	totalDef := (p1Def + p2Def + p3Def) * defMorale

	if totalAtk < 1 {
		totalAtk = 1
	}
	if totalDef < 1 {
		totalDef = 1
	}

	winner := "attacker"
	powerRatio := totalAtk / totalDef
	if totalDef >= totalAtk {
		winner = "defender"
		powerRatio = totalDef / totalAtk
	}

	// Exact v1.1 monotonic Lanchester-blended casualty curve
	lossLoser := math.Min(0.85, 0.30+0.55*(1.0-math.Pow(powerRatio, -0.85)))
	lossWinner := 0.30 * math.Pow(powerRatio, -1.35)

	var atkLossRatio, defLossRatio float64
	if winner == "attacker" {
		atkLossRatio = lossWinner
		defLossRatio = lossLoser
	} else {
		atkLossRatio = lossLoser
		defLossRatio = lossWinner
	}

	defRec := ctx.DefenderWoundedRecovery
	if defRec <= 0 {
		defRec = 0.40
	}
	atkRec := 0.25

	atkDead, atkWounded, atkSurv := applyCasualties(attacker.Units, atkLossRatio, atkRec)
	defDead, defWounded, defSurv := applyCasualties(defender.Units, defLossRatio, defRec)

	// Plunder calculation if attacker won
	var plunder Resources
	if winner == "attacker" && atkSurv.Total() > 0 {
		plunder = computePlunder(atkSurv.CargoCapacity(), ctx.DefenderResources, ctx.DefenderVaultFloor, ctx.DefenderNightWatchActive)
	}

	wallAfter := ctx.WallLevel
	if winner == "attacker" {
		wallAfter = max(0, ctx.WallLevel-wallLevelsBroken)
	}

	phases := []StelePhaseFrame{
		{
			Phase: 1, Name: "Skirmish & Volley",
			Narrative:     fmt.Sprintf("Slingers and rampart towers loose bronze-tipped volleys across the %s.", humanTerrain(ctx.Terrain)),
			AttackerPower: round2(p1Atk * atkMorale),
			DefenderPower: round2(p1Def * defMorale),
		},
		{
			Phase: 2, Name: "Kunga Battle-Cart Shock",
			Narrative:     shockNarrative(defPhalanxShare >= 0.35, ctx.Terrain == TerrainMarsh),
			AttackerPower: round2(p2Atk * atkMorale),
			DefenderPower: round2(p2Def * defMorale),
		},
		{
			Phase: 3, Name: "Phalanx Clash & Siege",
			Narrative:       fmt.Sprintf("Locked copper shields clash in close order; sappers deal %.0f wall damage.", sapperWallDamage),
			AttackerPower:   round2(p3Atk * atkMorale),
			DefenderPower:   round2(p3Def * defMorale),
			WallDamageDealt: round2(sapperWallDamage),
		},
		{
			Phase: 4, Name: "Pursuit, Mercy & Plunder",
			Narrative:     fmt.Sprintf("%s claims the field (ratio %.2fx). Enki's Mercy spares %.0f%% of defending fallen as wounded.", capitalize(winner), powerRatio, defRec*100),
			AttackerPower: round2(totalAtk),
			DefenderPower: round2(totalDef),
		},
	}

	return BattleReport{
		SeedHex:                seedHex,
		Winner:                 winner,
		Terrain:                ctx.Terrain,
		NightWatchActive:       ctx.DefenderNightWatchActive,
		AttackerLugalsGaze:     atkGaze,
		DefenderLugalsGaze:     defGaze,
		AttackerMorale:         round2(atkMorale),
		DefenderMorale:         round2(defMorale),
		AttackerEffectivePower: round2(totalAtk),
		DefenderEffectivePower: round2(totalDef),
		PowerRatio:             round2(powerRatio),
		WallLevelBefore:        ctx.WallLevel,
		WallLevelAfter:         wallAfter,
		AttackerInitial:        attacker.Units.Clone(),
		DefenderInitial:        defender.Units.Clone(),
		AttackerDead:           atkDead,
		AttackerWounded:        atkWounded,
		AttackerSurviving:      atkSurv,
		DefenderDead:           defDead,
		DefenderWounded:        defWounded,
		DefenderSurviving:      defSurv,
		Plunder:                plunder,
		Phases:                 phases,
	}
}

func computeMorale(force ArmyForce, lugalsGaze bool) float64 {
	m := 1.0
	if lugalsGaze {
		m += 0.10
	}
	if force.Techs[TechVotiveSteles] {
		m += 0.08
	}
	if force.HeroName != "" {
		m += 0.10
	}
	if force.BarleyShortage {
		m -= 0.20
	}
	return math.Max(0.60, m)
}

func computeFormationPower(self, enemy ArmyForce, isAttacker bool, terrain TerrainType, isRiverAssault bool) float64 {
	enemyTotal := float64(enemy.Units.Total())
	if enemyTotal < 1 {
		enemyTotal = 1
	}
	d := Deities[self.Deity]
	total := 0.0

	for ut, count := range self.Units {
		if count <= 0 {
			continue
		}
		spec := Units[ut]
		base := spec.Defense
		if isAttacker {
			base = spec.Attack
		}

		// Deity & Tech bonuses
		if ut == UnitPhalanx && !isAttacker && d.PhalanxDefenseMult > 0 {
			base *= d.PhalanxDefenseMult
		}
		if ut == UnitPhalanx && self.Techs[TechPhalanxDrill] {
			base *= 1.15
		}
		if (ut == UnitLevy || ut == UnitPhalanx) && isAttacker && self.Techs[TechCopperSpearheads] {
			base *= 1.10
		}
		if ut == UnitSacredRetinue {
			if d.SacredRetinueMult > 0 {
				base *= d.SacredRetinueMult
			}
			if self.Techs[TechMasteryOfTheMe] {
				base *= 1.20
			}
		}

		// Terrain modifiers
		if terrain == TerrainMarsh {
			if ut == UnitBattleCart {
				base *= 0.60
			} else if !isAttacker && (ut == UnitLevy || ut == UnitWarBarge) {
				base *= 1.20
			}
		}
		if terrain == TerrainRiverCrossing && isAttacker && !isRiverAssault && ut != UnitWarBarge {
			base *= 0.75
		}

		// Counter matrix weighted by enemy unit shares
		counterMult := 1.0
		for _, c := range spec.Counters {
			counterMult += 0.35 * (float64(enemy.Units[c]) / enemyTotal)
		}
		for _, w := range spec.WeakAgainst {
			counterMult -= 0.25 * (float64(enemy.Units[w]) / enemyTotal)
		}
		counterMult = math.Max(0.70, math.Min(1.35, counterMult))

		total += float64(count) * base * counterMult
	}
	return total
}

func applyCasualties(initial UnitCounts, lossRatio, recoveryRate float64) (dead, wounded, surviving UnitCounts) {
	dead = make(UnitCounts)
	wounded = make(UnitCounts)
	surviving = make(UnitCounts)

	for ut, count := range initial {
		if count <= 0 {
			continue
		}
		totalLost := int(math.Round(float64(count) * lossRatio))
		if totalLost > count {
			totalLost = count
		}
		w := int(math.Round(float64(totalLost) * recoveryRate))
		d := totalLost - w
		s := count - totalLost
		if d > 0 {
			dead[ut] = d
		}
		if w > 0 {
			wounded[ut] = w
		}
		if s > 0 {
			surviving[ut] = s
		}
	}
	return dead, wounded, surviving
}

func computePlunder(cargoCap float64, defRes Resources, vaultFloor float64, nightWatch bool) Resources {
	lootMult := 0.35
	if nightWatch {
		lootMult *= 0.25 // -75% loot protection during Watch of Nanna
	}
	availBarley := math.Max(0, defRes.Barley-vaultFloor) * lootMult
	availBrick := math.Max(0, defRes.Mudbrick-vaultFloor) * lootMult
	availBitumen := math.Max(0, defRes.Bitumen-vaultFloor*0.5) * lootMult
	availSilver := math.Max(0, defRes.Silver-vaultFloor*0.5) * lootMult

	totalAvail := availBarley + availBrick + availBitumen + availSilver
	if totalAvail <= 0 || cargoCap <= 0 {
		return Resources{}
	}
	ratio := math.Min(1.0, cargoCap/totalAvail)
	return Resources{
		Barley:   math.Floor(availBarley * ratio),
		Mudbrick: math.Floor(availBrick * ratio),
		Bitumen:  math.Floor(availBitumen * ratio),
		Silver:   math.Floor(availSilver * ratio),
	}
}

func shockNarrative(bluntedByPhalanx, boggedInMarsh bool) string {
	if boggedInMarsh {
		return "Heavy Kunga battle-carts bog down in the reed marshes, blunting their charge."
	}
	if bluntedByPhalanx {
		return "Disciplined Phalanx spear-walls hold firm against the thunder of Kunga battle-carts."
	}
	return "Four-wheeled Kunga battle-carts crash into enemy ranks with bronze javelins flying."
}

func humanTerrain(t TerrainType) string {
	switch t {
	case TerrainPlain:
		return "alluvial plain"
	case TerrainRiverCrossing:
		return "river crossing"
	default:
		return string(t)
	}
}

func capitalize(s string) string {
	if s == "" {
		return s
	}
	if s[0] >= 'a' && s[0] <= 'z' {
		return string(s[0]-32) + s[1:]
	}
	return s
}

// IsNightWatchActive checks whether atTime falls inside the defender's daily Watch of Nanna window.
func IsNightWatchActive(startHourUTC int, bonusHours int, atTime time.Time) bool {
	duration := 8 + bonusHours
	h := atTime.UTC().Hour()
	endHour := (startHourUTC + duration) % 24
	if startHourUTC < endHour {
		return h >= startHourUTC && h < endHour
	}
	// Wraps past midnight UTC
	return h >= startHourUTC || h < endHour
}
