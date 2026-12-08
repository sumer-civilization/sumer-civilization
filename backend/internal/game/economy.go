package game

import (
	"math"
	"time"
)

type FarmingMode string

const (
	FarmIntensive   FarmingMode = "intensive"
	FarmBalanced    FarmingMode = "balanced"
	FarmFallowFlush FarmingMode = "fallow_flush"
)

type CityEconomyInput struct {
	Deity          PatronDeity
	Buildings      map[BuildingType]int
	Units          UnitCounts
	Techs          map[TechID]bool
	Resources      Resources
	FarmingMode    FarmingMode
	SluiceRaised   bool
	RiverFlow      float64 // 0..100 from tile hydrology
	Salinity       float64 // 0..1
	LastComputedAt time.Time
}

type ProductionRates struct {
	BarleyGrossPerHr   float64 `json:"barley_gross_per_hr"`
	BarleyUpkeepPerHr  float64 `json:"barley_upkeep_per_hr"`
	BarleyNetPerHr     float64 `json:"barley_net_per_hr"`
	MudbrickPerHr      float64 `json:"mudbrick_per_hr"`
	BitumenPerHr       float64 `json:"bitumen_per_hr"`
	SilverPerHr        float64 `json:"silver_per_hr"`
	BronzeSmeltCapHr   float64 `json:"bronze_smelt_cap_hr"`
	EffectiveCanalFlow float64 `json:"effective_canal_flow"`
	SalinityPerDay     float64 `json:"salinity_per_day"`
	GranaryCap         float64 `json:"granary_cap"`
	VaultFloor         float64 `json:"vault_floor"`
	WoundedRecovery    float64 `json:"wounded_recovery"`
	WallDefenseBonus   float64 `json:"wall_defense_bonus"`
}

// ComputeProductionRates calculates instantaneous hourly rates and hydraulic/salinity slopes.
func ComputeProductionRates(in CityEconomyInput) ProductionRates {
	d := Deities[in.Deity]
	lvl := func(bt BuildingType) int { return in.Buildings[bt] }

	// Effective canal flow combines tile river flow + Canal Sluice engineering + raised sluice diversion.
	flow := in.RiverFlow + float64(lvl(BldgCanalSluice))*6.0
	if in.SluiceRaised {
		flow += 20.0
	}
	flow = math.Max(10, math.Min(100, flow))

	sal := math.Max(0, math.Min(1, in.Salinity))

	// Exact GDD Barley formula: BaseYield(Level) * (0.4 + 0.6*(F/100)) * (1 - 0.65 * S^1.5)
	barleyLevel := float64(max(1, lvl(BldgBarleyTerrace)))
	baseBarley := 90.0 * math.Pow(1.28, barleyLevel-1)
	if in.Techs[TechShadufLifts] {
		baseBarley *= 1.12
	}
	modeYieldMult := 1.0
	modeSalinityBase := 0.008 // balanced
	switch in.FarmingMode {
	case FarmIntensive:
		modeYieldMult = 1.30
		modeSalinityBase = 0.018
	case FarmFallowFlush:
		modeYieldMult = 0.0
		modeSalinityBase = -0.060
	default:
		modeYieldMult = 1.0
		modeSalinityBase = 0.008
	}

	flowFactor := 0.4 + 0.6*(flow/100.0)
	salinityPenalty := 1.0 - 0.65*math.Pow(sal, 1.5)
	barleyGross := baseBarley * modeYieldMult * flowFactor * salinityPenalty
	barleyUpkeep := in.Units.UpkeepPerHour()

	// Salinity daily slope
	salPerDay := modeSalinityBase
	if salPerDay > 0 {
		if flow > 60 {
			salPerDay += 0.005 * ((flow - 60.0) / 40.0)
		}
		// Drainage reduces salinity accumulation
		drainage := float64(lvl(BldgCanalSluice)) * 0.004
		salPerDay = math.Max(-0.01, salPerDay-drainage)
		if salPerDay > 0 {
			if d.SalinityRateMult > 0 {
				salPerDay *= d.SalinityRateMult
			}
			if in.Techs[TechDeepDrainage] {
				salPerDay *= 0.70
			}
		}
	} else {
		// Fallow flush drains faster with better Canal Sluice
		salPerDay -= float64(lvl(BldgCanalSluice)) * 0.006
	}

	// Mudbrick
	brickLvl := float64(max(1, lvl(BldgBrickKiln)))
	mudbrickHr := 85.0 * math.Pow(1.26, brickLvl-1)
	if in.Techs[TechBakedBrickLevees] {
		mudbrickHr *= 1.10
	}

	// Reeds & Bitumen
	bitumenLvl := float64(max(1, lvl(BldgBitumenSeep)))
	bitumenHr := 48.0 * math.Pow(1.24, bitumenLvl-1)

	// Silver tolls from River Quay
	quayLvl := float64(max(1, lvl(BldgRiverQuay)))
	silverHr := 36.0 * math.Pow(1.25, quayLvl-1)
	if in.Techs[TechStandardizedShekels] {
		silverHr *= 1.15
	}
	if d.TradeYieldMult > 0 {
		silverHr *= (1.0 + (d.TradeYieldMult-1.0)*0.5)
	}

	// Bronze Foundry smelting capacity (1 Copper + 0.5 Tin -> 1 Bronze)
	foundryLvl := float64(lvl(BldgBronzeFoundry))
	bronzeCap := 0.0
	if foundryLvl > 0 {
		bronzeCap = 18.0 * math.Pow(1.25, foundryLvl-1)
		if in.Techs[TechTinBronzeAlloying] {
			bronzeCap *= 1.25
		}
	}

	// Storage & Defensive Derived Metrics
	zigLvl := float64(max(1, lvl(BldgZiggurat)))
	granaryCap := 2500.0 * math.Pow(1.45, zigLvl-1)
	vaultFloor := 200.0 + float64(lvl(BldgVault))*140.0
	woundedRec := 0.40 + float64(lvl(BldgInfirmary))*0.02 + d.InfirmaryBonus
	if in.Techs[TechTempleMedicine] {
		woundedRec += 0.08
	}
	if woundedRec > 0.65 {
		woundedRec = 0.65
	}
	wallBonus := math.Min(1.20, float64(lvl(BldgRampart))*0.15) + d.WallDefenseBonus
	if in.Techs[TechBakedBrickLevees] {
		wallBonus += 0.15
	}

	return ProductionRates{
		BarleyGrossPerHr:   round2(barleyGross),
		BarleyUpkeepPerHr:  round2(barleyUpkeep),
		BarleyNetPerHr:     round2(barleyGross - barleyUpkeep),
		MudbrickPerHr:      round2(mudbrickHr),
		BitumenPerHr:       round2(bitumenHr),
		SilverPerHr:        round2(silverHr),
		BronzeSmeltCapHr:   round2(bronzeCap),
		EffectiveCanalFlow: round2(flow),
		SalinityPerDay:     math.Round(salPerDay*10000) / 10000,
		GranaryCap:         math.Round(granaryCap),
		VaultFloor:         math.Round(vaultFloor),
		WoundedRecovery:    math.Round(woundedRec*100) / 100,
		WallDefenseBonus:   math.Round(wallBonus*100) / 100,
	}
}

type LazyEvalResult struct {
	Resources      Resources
	Salinity       float64
	Rates          ProductionRates
	ComputedAt     time.Time
	ElapsedSeconds float64
}

// EvaluateCity performs deterministic lazy evaluation from LastComputedAt to targetTime.
func EvaluateCity(in CityEconomyInput, targetTime time.Time) LazyEvalResult {
	if targetTime.Before(in.LastComputedAt) || targetTime.Equal(in.LastComputedAt) {
		rates := ComputeProductionRates(in)
		return LazyEvalResult{
			Resources:  in.Resources,
			Salinity:   in.Salinity,
			Rates:      rates,
			ComputedAt: in.LastComputedAt,
		}
	}

	totalSecs := targetTime.Sub(in.LastComputedAt).Seconds()
	// Sub-step in up to 1-hour slices so nonlinear salinity penalty integrates accurately.
	steps := int(math.Ceil(totalSecs / 3600.0))
	if steps < 1 {
		steps = 1
	}
	if steps > 720 {
		steps = 720
	}
	stepHours := (totalSecs / 3600.0) / float64(steps)
	stepDays := stepHours / 24.0

	res := in.Resources
	sal := math.Max(0, math.Min(1, in.Salinity))
	cur := in

	var lastRates ProductionRates
	for i := 0; i < steps; i++ {
		cur.Salinity = sal
		cur.Resources = res
		rates := ComputeProductionRates(cur)
		lastRates = rates

		res.Barley = math.Max(0, res.Barley+rates.BarleyNetPerHr*stepHours)
		res.Mudbrick += rates.MudbrickPerHr * stepHours
		res.Bitumen += rates.BitumenPerHr * stepHours
		res.Silver += rates.SilverPerHr * stepHours

		// Auto-smelt Copper + Tin -> Bronze at Foundry rate (1 Copper + 0.5 Tin -> 1 Bronze)
		if rates.BronzeSmeltCapHr > 0 && res.Copper > 0 && res.Tin > 0 {
			maxSmelt := rates.BronzeSmeltCapHr * stepHours
			possible := math.Min(maxSmelt, math.Min(res.Copper, res.Tin*2.0))
			if possible > 0 {
				res.Copper -= possible
				res.Tin -= possible * 0.5
				res.Bronze += possible
			}
		}

		res = res.ClampToCap(rates.GranaryCap)
		sal = math.Max(0, math.Min(1, sal+rates.SalinityPerDay*stepDays))
	}

	cur.Salinity = sal
	cur.Resources = res
	lastRates = ComputeProductionRates(cur)

	return LazyEvalResult{
		Resources:      res,
		Salinity:       math.Round(sal*10000) / 10000,
		Rates:          lastRates,
		ComputedAt:     targetTime,
		ElapsedSeconds: totalSecs,
	}
}

func round2(v float64) float64 {
	return math.Round(v*100) / 100
}
