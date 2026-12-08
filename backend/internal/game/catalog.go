package game

import "math"

// PatronDeity represents one of the six historical-mythic Sumerian deities.
type PatronDeity string

const (
	DeityEnki     PatronDeity = "enki"
	DeityInanna   PatronDeity = "inanna"
	DeityEnlil    PatronDeity = "enlil"
	DeityUtu      PatronDeity = "utu"
	DeityNanna    PatronDeity = "nanna"
	DeityNingirsu PatronDeity = "ningirsu"
)

type DeitySpec struct {
	ID                   PatronDeity `json:"id"`
	Name                 string      `json:"name"`
	Title                string      `json:"title"`
	CityTradition        string      `json:"city_tradition"`
	Summary              string      `json:"summary"`
	AccentHex            string      `json:"accent_hex"`
	SalinityRateMult     float64     `json:"salinity_rate_mult"`
	DrainageCostMult     float64     `json:"drainage_cost_mult"`
	BargeCostMult        float64     `json:"barge_cost_mult"`
	SacredRetinueMult    float64     `json:"sacred_retinue_mult"`
	ZigguratCostMult     float64     `json:"ziggurat_cost_mult"`
	WallDefenseBonus     float64     `json:"wall_defense_bonus"`
	TradeYieldMult       float64     `json:"trade_yield_mult"`
	NightWatchBonusHours int         `json:"night_watch_bonus_hours"`
	InfirmaryBonus       float64     `json:"infirmary_bonus"`
	PhalanxDefenseMult   float64     `json:"phalanx_defense_mult"`
	StartingTech         TechID      `json:"starting_tech"`
}

var Deities = map[PatronDeity]DeitySpec{
	DeityEnki: {
		ID: DeityEnki, Name: "Enki", Title: "Lord of the Abzu",
		CityTradition: "Eridu Tradition",
		Summary:       "-25% soil salinization, -20% canal & barge costs, starts with Shaduf Lifts.",
		AccentHex:     "#2E6F73",
		SalinityRateMult: 0.75, DrainageCostMult: 0.80, BargeCostMult: 0.80,
		SacredRetinueMult: 1.0, ZigguratCostMult: 1.0, TradeYieldMult: 1.0, PhalanxDefenseMult: 1.0,
		StartingTech: TechShadufLifts,
	},
	DeityInanna: {
		ID: DeityInanna, Name: "Inanna", Title: "Queen of Heaven & War",
		CityTradition: "Uruk Tradition",
		Summary:       "+15% Sacred Retinue & Hero combat power, faster Me shrine capture.",
		AccentHex:     "#B84A39",
		SalinityRateMult: 1.0, DrainageCostMult: 1.0, BargeCostMult: 1.0,
		SacredRetinueMult: 1.15, ZigguratCostMult: 1.0, TradeYieldMult: 1.0, PhalanxDefenseMult: 1.0,
		StartingTech: TechVotiveSteles,
	},
	DeityEnlil: {
		ID: DeityEnlil, Name: "Enlil", Title: "Lord of Wind & Command",
		CityTradition: "Nippur Tradition",
		Summary:       "-15% Ziggurat construction costs and +15% Mudbrick Rampart defense.",
		AccentHex:     "#1D3E8A",
		SalinityRateMult: 1.0, DrainageCostMult: 1.0, BargeCostMult: 1.0,
		SacredRetinueMult: 1.0, ZigguratCostMult: 0.85, WallDefenseBonus: 0.15, TradeYieldMult: 1.0, PhalanxDefenseMult: 1.0,
		StartingTech: TechBakedBrickLevees,
	},
	DeityUtu: {
		ID: DeityUtu, Name: "Utu", Title: "Sun Judge of Trade",
		CityTradition: "Sippar & Larsa Tradition",
		Summary:       "+20% Dilmun & Elam caravan trade yield and starts with Standardized Shekels.",
		AccentHex:     "#D9A441",
		SalinityRateMult: 1.0, DrainageCostMult: 1.0, BargeCostMult: 1.0,
		SacredRetinueMult: 1.0, ZigguratCostMult: 1.0, TradeYieldMult: 1.20, PhalanxDefenseMult: 1.0,
		StartingTech: TechStandardizedShekels,
	},
	DeityNanna: {
		ID: DeityNanna, Name: "Nanna", Title: "Moon Shepherd of Ur",
		CityTradition: "Ur Tradition",
		Summary:       "+1h Watch of Nanna night shield (9h total) and +8% wounded recovery.",
		AccentHex:     "#5B7FA6",
		SalinityRateMult: 1.0, DrainageCostMult: 1.0, BargeCostMult: 1.0,
		SacredRetinueMult: 1.0, ZigguratCostMult: 1.0, TradeYieldMult: 1.0, NightWatchBonusHours: 1, InfirmaryBonus: 0.08, PhalanxDefenseMult: 1.0,
		StartingTech: TechStarChartOmens,
	},
	DeityNingirsu: {
		ID: DeityNingirsu, Name: "Ningirsu", Title: "Thunder Plough & Spear",
		CityTradition: "Lagash Tradition",
		Summary:       "+12% Phalanx Spearman defense and starts with Copper Spearheads.",
		AccentHex:     "#6E8F3D",
		SalinityRateMult: 1.0, DrainageCostMult: 1.0, BargeCostMult: 1.0,
		SacredRetinueMult: 1.0, ZigguratCostMult: 1.0, TradeYieldMult: 1.0, PhalanxDefenseMult: 1.12,
		StartingTech: TechCopperSpearheads,
	},
}

func DeityList() []DeitySpec {
	order := []PatronDeity{DeityEnki, DeityInanna, DeityEnlil, DeityUtu, DeityNanna, DeityNingirsu}
	out := make([]DeitySpec, 0, len(order))
	for _, id := range order {
		out = append(out, Deities[id])
	}
	return out
}

// Resources models the 6 core Sumerian resources plus raw Copper & Tin inputs.
type Resources struct {
	Barley   float64 `json:"barley"`
	Mudbrick float64 `json:"mudbrick"`
	Bitumen  float64 `json:"bitumen"`
	Copper   float64 `json:"copper"`
	Tin      float64 `json:"tin"`
	Bronze   float64 `json:"bronze"`
	Silver   float64 `json:"silver"`
	Cedar    float64 `json:"cedar"`
}

func StartingResources() Resources {
	return Resources{
		Barley:   800,
		Mudbrick: 700,
		Bitumen:  320,
		Copper:   120,
		Tin:      60,
		Bronze:   80,
		Silver:   250,
		Cedar:    20,
	}
}

func (r Resources) CanAfford(cost Resources) bool {
	return r.Barley+1e-6 >= cost.Barley &&
		r.Mudbrick+1e-6 >= cost.Mudbrick &&
		r.Bitumen+1e-6 >= cost.Bitumen &&
		r.Copper+1e-6 >= cost.Copper &&
		r.Tin+1e-6 >= cost.Tin &&
		r.Bronze+1e-6 >= cost.Bronze &&
		r.Silver+1e-6 >= cost.Silver &&
		r.Cedar+1e-6 >= cost.Cedar
}

func (r Resources) Sub(cost Resources) Resources {
	return Resources{
		Barley:   math.Max(0, r.Barley-cost.Barley),
		Mudbrick: math.Max(0, r.Mudbrick-cost.Mudbrick),
		Bitumen:  math.Max(0, r.Bitumen-cost.Bitumen),
		Copper:   math.Max(0, r.Copper-cost.Copper),
		Tin:      math.Max(0, r.Tin-cost.Tin),
		Bronze:   math.Max(0, r.Bronze-cost.Bronze),
		Silver:   math.Max(0, r.Silver-cost.Silver),
		Cedar:    math.Max(0, r.Cedar-cost.Cedar),
	}
}

func (r Resources) Add(other Resources) Resources {
	return Resources{
		Barley:   r.Barley + other.Barley,
		Mudbrick: r.Mudbrick + other.Mudbrick,
		Bitumen:  r.Bitumen + other.Bitumen,
		Copper:   r.Copper + other.Copper,
		Tin:      r.Tin + other.Tin,
		Bronze:   r.Bronze + other.Bronze,
		Silver:   r.Silver + other.Silver,
		Cedar:    r.Cedar + other.Cedar,
	}
}

func (r Resources) Scale(factor float64) Resources {
	return Resources{
		Barley:   math.Round(r.Barley * factor),
		Mudbrick: math.Round(r.Mudbrick * factor),
		Bitumen:  math.Round(r.Bitumen * factor),
		Copper:   math.Round(r.Copper * factor),
		Tin:      math.Round(r.Tin * factor),
		Bronze:   math.Round(r.Bronze * factor),
		Silver:   math.Round(r.Silver * factor),
		Cedar:    math.Round(r.Cedar * factor),
	}
}

func (r Resources) ClampToCap(capVal float64) Resources {
	clamp := func(v, maxV float64) float64 {
		if v < 0 {
			return 0
		}
		if v > maxV {
			return maxV
		}
		return v
	}
	return Resources{
		Barley:   clamp(r.Barley, capVal),
		Mudbrick: clamp(r.Mudbrick, capVal),
		Bitumen:  clamp(r.Bitumen, capVal*0.75),
		Copper:   clamp(r.Copper, capVal*0.5),
		Tin:      clamp(r.Tin, capVal*0.5),
		Bronze:   clamp(r.Bronze, capVal*0.5),
		Silver:   clamp(r.Silver, capVal*2.0),
		Cedar:    clamp(r.Cedar, capVal*0.5),
	}
}

// BuildingType enumerates all 11 Sumerian city-state structures.
type BuildingType string

const (
	BldgZiggurat      BuildingType = "ziggurat"
	BldgCanalSluice   BuildingType = "canal_sluice"
	BldgBarleyTerrace BuildingType = "barley_terraces"
	BldgBrickKiln     BuildingType = "brick_kiln"
	BldgBitumenSeep   BuildingType = "bitumen_seep"
	BldgBronzeFoundry BuildingType = "bronze_foundry"
	BldgRiverQuay     BuildingType = "river_quay"
	BldgEdubba        BuildingType = "edubba"
	BldgRampart       BuildingType = "rampart"
	BldgVault         BuildingType = "vault"
	BldgInfirmary     BuildingType = "infirmary"
)

type BuildingSpec struct {
	ID           BuildingType `json:"id"`
	Name         string       `json:"name"`
	SumerianName string       `json:"sumerian_name"`
	Description  string       `json:"description"`
	MaxLevel     int          `json:"max_level"`
	BaseCost     Resources    `json:"base_cost"`
	CostGrowth   float64      `json:"cost_growth"`
	BaseSeconds  int          `json:"base_seconds"`
}

var Buildings = map[BuildingType]BuildingSpec{
	BldgZiggurat: {
		ID: BldgZiggurat, Name: "Great Ziggurat", SumerianName: "E-temen",
		Description: "City heart, Patron favor, storage capacity, and Act IV Wonder tiers (Tier 7 wins Divine Kingship).",
		MaxLevel: 7, BaseCost: Resources{Mudbrick: 260, Barley: 140, Bitumen: 90, Silver: 80, Cedar: 15},
		CostGrowth: 1.75, BaseSeconds: 45,
	},
	BldgCanalSluice: {
		ID: BldgCanalSluice, Name: "Canal Sluice & Drainage", SumerianName: "Pa-gal",
		Description: "Regulates water flow (+6/lvl) and drains soil salinization (-0.008/day per level).",
		MaxLevel: 10, BaseCost: Resources{Mudbrick: 120, Bitumen: 70, Barley: 60},
		CostGrowth: 1.45, BaseSeconds: 25,
	},
	BldgBarleyTerrace: {
		ID: BldgBarleyTerrace, Name: "Irrigated Barley Terraces", SumerianName: "A-sha",
		Description: "Produces Barley (She) scaled by Canal Flow and Soil Salinity.",
		MaxLevel: 12, BaseCost: Resources{Mudbrick: 90, Barley: 50, Bitumen: 30},
		CostGrowth: 1.42, BaseSeconds: 20,
	},
	BldgBrickKiln: {
		ID: BldgBrickKiln, Name: "Brick Kiln & Clay Pit", SumerianName: "Udun-im",
		Description: "Produces Mudbrick (Im) for rapid construction and city ramparts.",
		MaxLevel: 12, BaseCost: Resources{Barley: 80, Mudbrick: 70, Bitumen: 25},
		CostGrowth: 1.42, BaseSeconds: 20,
	},
	BldgBitumenSeep: {
		ID: BldgBitumenSeep, Name: "Bitumen Seep & Reed Yard", SumerianName: "Esir-gi",
		Description: "Harvests Reeds & Bitumen for river barges, canal waterproofing, and Ark hulls.",
		MaxLevel: 10, BaseCost: Resources{Barley: 90, Mudbrick: 110},
		CostGrowth: 1.44, BaseSeconds: 22,
	},
	BldgBronzeFoundry: {
		ID: BldgBronzeFoundry, Name: "Bronze Foundry", SumerianName: "E-simug",
		Description: "Smelts imported Copper + Tin into Bronze (Zabar) for elite military units.",
		MaxLevel: 10, BaseCost: Resources{Mudbrick: 160, Bitumen: 80, Silver: 60},
		CostGrowth: 1.48, BaseSeconds: 30,
	},
	BldgRiverQuay: {
		ID: BldgRiverQuay, Name: "River Quay", SumerianName: "Kar",
		Description: "Generates Silver river tolls and expands Dilmun & Elam barge trade capacity.",
		MaxLevel: 10, BaseCost: Resources{Mudbrick: 140, Bitumen: 95, Barley: 70},
		CostGrowth: 1.46, BaseSeconds: 28,
	},
	BldgEdubba: {
		ID: BldgEdubba, Name: "Edubba Tablet House", SumerianName: "E-dub-ba",
		Description: "Unlocks Cuneiform research schools and houses your Sukkal's Scribe Ledger.",
		MaxLevel: 10, BaseCost: Resources{Mudbrick: 130, Barley: 90, Silver: 50},
		CostGrowth: 1.48, BaseSeconds: 28,
	},
	BldgRampart: {
		ID: BldgRampart, Name: "Mudbrick Rampart", SumerianName: "Bad-gal",
		Description: "Fortifies city perimeter (+15% defender wall bonus per level, up to +120%).",
		MaxLevel: 8, BaseCost: Resources{Mudbrick: 190, Bitumen: 60, Barley: 80},
		CostGrowth: 1.50, BaseSeconds: 32,
	},
	BldgVault: {
		ID: BldgVault, Name: "Underground Vault", SumerianName: "Gagum",
		Description: "Protects baseline Barley, Mudbrick, and Silver from enemy plunder.",
		MaxLevel: 10, BaseCost: Resources{Mudbrick: 110, Bitumen: 55, Silver: 35},
		CostGrowth: 1.40, BaseSeconds: 20,
	},
	BldgInfirmary: {
		ID: BldgInfirmary, Name: "Temple Infirmary", SumerianName: "Asutu",
		Description: "Recovers 40%-60% of defending casualties as wounded (Enki's Mercy).",
		MaxLevel: 10, BaseCost: Resources{Barley: 120, Mudbrick: 130, Silver: 45},
		CostGrowth: 1.44, BaseSeconds: 24,
	},
}

func BuildingOrder() []BuildingType {
	return []BuildingType{
		BldgZiggurat, BldgBarleyTerrace, BldgBrickKiln, BldgBitumenSeep,
		BldgCanalSluice, BldgBronzeFoundry, BldgRiverQuay, BldgEdubba,
		BldgRampart, BldgVault, BldgInfirmary,
	}
}

func BuildingUpgradeCost(bt BuildingType, nextLevel int, deity PatronDeity) Resources {
	spec := Buildings[bt]
	mult := math.Pow(spec.CostGrowth, float64(max(0, nextLevel-1)))
	cost := spec.BaseCost.Scale(mult)
	d := Deities[deity]
	if bt == BldgZiggurat && d.ZigguratCostMult > 0 {
		cost = cost.Scale(d.ZigguratCostMult)
	}
	if bt == BldgCanalSluice && d.DrainageCostMult > 0 {
		cost = cost.Scale(d.DrainageCostMult)
	}
	// Upper Ziggurat tiers (4+) require escalating Sacred Cedar
	if bt == BldgZiggurat && nextLevel >= 4 {
		cost.Cedar += float64((nextLevel - 3) * 60)
	}
	return cost
}

func BuildingUpgradeSeconds(bt BuildingType, nextLevel int) int {
	spec := Buildings[bt]
	return int(math.Round(float64(spec.BaseSeconds) * math.Pow(1.38, float64(max(0, nextLevel-1)))))
}

// TechID enumerates the 4 Schools of Cuneiform Tablets.
type TechID string

const (
	// School of Enki (Hydraulics)
	TechShadufLifts       TechID = "shaduf_lifts"
	TechBakedBrickLevees  TechID = "baked_brick_levees"
	TechDeepDrainage      TechID = "deep_drainage"
	TechArkWaterproofing  TechID = "ark_waterproofing"
	// School of Ningirsu (Metallurgy & War)
	TechCopperSpearheads  TechID = "copper_spearheads"
	TechPhalanxDrill      TechID = "phalanx_drill"
	TechTinBronzeAlloying TechID = "tin_bronze_alloying"
	TechKungaBreeding     TechID = "kunga_breeding"
	// School of Utu (Statecraft & Trade)
	TechStandardizedShekels TechID = "standardized_shekels"
	TechCylinderSealAudits  TechID = "cylinder_seal_audits"
	TechDilmunCharts        TechID = "dilmun_charts"
	TechClayContractLaw     TechID = "clay_contract_law"
	// School of Nanna/Inanna (Astral Divination & Lore)
	TechStarChartOmens    TechID = "star_chart_omens"
	TechTempleMedicine    TechID = "temple_medicine"
	TechVotiveSteles      TechID = "votive_steles"
	TechMasteryOfTheMe    TechID = "mastery_of_the_me"
)

type TechSpec struct {
	ID              TechID    `json:"id"`
	School          string    `json:"school"`
	Name            string    `json:"name"`
	Description     string    `json:"description"`
	Prereq          TechID    `json:"prereq,omitempty"`
	MinEdubbaLevel  int       `json:"min_edubba_level"`
	Cost            Resources `json:"cost"`
	ResearchSeconds int       `json:"research_seconds"`
}

var TechCatalog = []TechSpec{
	{ID: TechShadufLifts, School: "Hydraulics", Name: "Shaduf Water Lifts", Description: "+12% Barley irrigation yield.", MinEdubbaLevel: 1, Cost: Resources{Barley: 180, Mudbrick: 120, Silver: 40}, ResearchSeconds: 25},
	{ID: TechBakedBrickLevees, School: "Hydraulics", Name: "Baked-Brick Levees", Description: "+15% Rampart strength & +10% Mudbrick output.", Prereq: TechShadufLifts, MinEdubbaLevel: 2, Cost: Resources{Mudbrick: 260, Bitumen: 110, Silver: 70}, ResearchSeconds: 40},
	{ID: TechDeepDrainage, School: "Hydraulics", Name: "Deep Drainage Channels", Description: "-30% Soil Salinization rate across all terraces.", Prereq: TechBakedBrickLevees, MinEdubbaLevel: 3, Cost: Resources{Mudbrick: 360, Bitumen: 180, Silver: 110}, ResearchSeconds: 55},
	{ID: TechArkWaterproofing, School: "Hydraulics", Name: "Ark Hull Waterproofing", Description: "Unlocks Ziusudra's Great Barge survival bonus in Act IV.", Prereq: TechDeepDrainage, MinEdubbaLevel: 4, Cost: Resources{Bitumen: 380, Cedar: 120, Silver: 200}, ResearchSeconds: 75},

	{ID: TechCopperSpearheads, School: "Metallurgy & War", Name: "Copper Spearheads", Description: "+10% Infantry attack power.", MinEdubbaLevel: 1, Cost: Resources{Copper: 90, Barley: 140, Silver: 45}, ResearchSeconds: 25},
	{ID: TechPhalanxDrill, School: "Metallurgy & War", Name: "Close-Order Phalanx Drill", Description: "+15% Phalanx Spearman defense.", Prereq: TechCopperSpearheads, MinEdubbaLevel: 2, Cost: Resources{Bronze: 90, Barley: 220, Silver: 85}, ResearchSeconds: 40},
	{ID: TechTinBronzeAlloying, School: "Metallurgy & War", Name: "Tin-Bronze Alloying", Description: "+25% Bronze Foundry smelting throughput.", Prereq: TechPhalanxDrill, MinEdubbaLevel: 3, Cost: Resources{Copper: 180, Tin: 120, Silver: 120}, ResearchSeconds: 55},
	{ID: TechKungaBreeding, School: "Metallurgy & War", Name: "Kunga Hybrid Breeding", Description: "+18% Battle-Cart shock power & speed.", Prereq: TechTinBronzeAlloying, MinEdubbaLevel: 4, Cost: Resources{Bronze: 160, Barley: 340, Silver: 180}, ResearchSeconds: 70},

	{ID: TechStandardizedShekels, School: "Statecraft & Trade", Name: "Standardized Shekel Weights", Description: "+15% Silver revenue from River Quays.", MinEdubbaLevel: 1, Cost: Resources{Silver: 70, Mudbrick: 140}, ResearchSeconds: 25},
	{ID: TechCylinderSealAudits, School: "Statecraft & Trade", Name: "Cylinder Seal Audits", Description: "+50% MCP Scribe Ink hourly write quota & richer scout reports.", Prereq: TechStandardizedShekels, MinEdubbaLevel: 2, Cost: Resources{Silver: 110, Mudbrick: 180, Bitumen: 70}, ResearchSeconds: 35},
	{ID: TechDilmunCharts, School: "Statecraft & Trade", Name: "Dilmun Navigation Charts", Description: "+25% Copper & Tin return from Dilmun and Elam barges.", Prereq: TechCylinderSealAudits, MinEdubbaLevel: 3, Cost: Resources{Bitumen: 160, Silver: 160, Barley: 200}, ResearchSeconds: 50},
	{ID: TechClayContractLaw, School: "Statecraft & Trade", Name: "Clay Contract Law", Description: "Increases diplomatic contract cap & reduces river tolls.", Prereq: TechDilmunCharts, MinEdubbaLevel: 4, Cost: Resources{Silver: 240, Mudbrick: 260}, ResearchSeconds: 65},

	{ID: TechStarChartOmens, School: "Astral Divination", Name: "Star-Chart Weather Omens", Description: "Reveals Drought & Great Deluge shifts 24h early.", MinEdubbaLevel: 1, Cost: Resources{Silver: 65, Barley: 150}, ResearchSeconds: 25},
	{ID: TechTempleMedicine, School: "Astral Divination", Name: "Temple Medicine", Description: "+8% Enki's Mercy wounded troop recovery.", Prereq: TechStarChartOmens, MinEdubbaLevel: 2, Cost: Resources{Barley: 240, Bitumen: 80, Silver: 90}, ResearchSeconds: 40},
	{ID: TechVotiveSteles, School: "Astral Divination", Name: "Votive Battle Steles", Description: "+8% base army morale in all engagements.", Prereq: TechTempleMedicine, MinEdubbaLevel: 3, Cost: Resources{Mudbrick: 280, Bronze: 80, Silver: 130}, ResearchSeconds: 50},
	{ID: TechMasteryOfTheMe, School: "Astral Divination", Name: "Mastery of the Me", Description: "+20% Ziggurat divine legitimacy & Sacred Retinue combat bonus.", Prereq: TechVotiveSteles, MinEdubbaLevel: 4, Cost: Resources{Silver: 280, Cedar: 100, Bronze: 120}, ResearchSeconds: 75},
}

func TechByID(id TechID) (TechSpec, bool) {
	for _, t := range TechCatalog {
		if t.ID == id {
			return t, true
		}
	}
	return TechSpec{}, false
}

// UnitType enumerates all 7 historical-mythic Sumerian unit classes.
type UnitType string

const (
	UnitLevy          UnitType = "levy"
	UnitPhalanx       UnitType = "phalanx"
	UnitArcher        UnitType = "archer"
	UnitBattleCart    UnitType = "battle_cart"
	UnitWarBarge      UnitType = "war_barge"
	UnitSapper        UnitType = "sapper"
	UnitSacredRetinue UnitType = "sacred_retinue"
)

type UnitSpec struct {
	ID           UnitType  `json:"id"`
	Name         string    `json:"name"`
	SumerianName string    `json:"sumerian_name"`
	Role         string    `json:"role"`
	Attack       float64   `json:"attack"`
	Defense      float64   `json:"defense"`
	WallDamage   float64   `json:"wall_damage"`
	LandSpeed    float64   `json:"land_speed"`  // hexes per minute (demo-tuned; real season scales)
	RiverSpeed   float64   `json:"river_speed"` // hexes per minute along Tigris/Euphrates
	Cargo        float64   `json:"cargo"`
	UpkeepPerHr  float64   `json:"upkeep_per_hr"`
	TrainSeconds int       `json:"train_seconds"`
	Cost         Resources `json:"cost"`
	Counters     []UnitType `json:"counters"`
	WeakAgainst  []UnitType `json:"weak_against"`
}

var Units = map[UnitType]UnitSpec{
	UnitLevy: {
		ID: UnitLevy, Name: "Reed-Shield Levy", SumerianName: "Erin",
		Role: "Cheap skirmish & marsh militia; counters archers & light raiders.",
		Attack: 12, Defense: 14, WallDamage: 1, LandSpeed: 1.2, RiverSpeed: 2.0, Cargo: 25, UpkeepPerHr: 0.6, TrainSeconds: 8,
		Cost: Resources{Barley: 35, Bitumen: 10},
		Counters: []UnitType{UnitArcher}, WeakAgainst: []UnitType{UnitPhalanx, UnitBattleCart},
	},
	UnitPhalanx: {
		ID: UnitPhalanx, Name: "Phalanx Spearman", SumerianName: "Shukergallum",
		Role: "Heavy bronze shield-wall frontline; crushes battle-carts head-on.",
		Attack: 28, Defense: 38, WallDamage: 2, LandSpeed: 0.9, RiverSpeed: 1.8, Cargo: 20, UpkeepPerHr: 1.5, TrainSeconds: 14,
		Cost: Resources{Barley: 55, Bronze: 14, Silver: 6},
		Counters: []UnitType{UnitBattleCart, UnitLevy}, WeakAgainst: []UnitType{UnitArcher},
	},
	UnitArcher: {
		ID: UnitArcher, Name: "Slinger & Composite Archer", SumerianName: "Pan-gal",
		Role: "Volley specialists firing in Phase 1; shreds slow phalanx blocks.",
		Attack: 24, Defense: 12, WallDamage: 1, LandSpeed: 1.2, RiverSpeed: 2.0, Cargo: 18, UpkeepPerHr: 1.0, TrainSeconds: 11,
		Cost: Resources{Barley: 45, Mudbrick: 15, Bronze: 6},
		Counters: []UnitType{UnitPhalanx}, WeakAgainst: []UnitType{UnitBattleCart, UnitWarBarge},
	},
	UnitBattleCart: {
		ID: UnitBattleCart, Name: "Kunga Battle-Cart", SumerianName: "Gish-gigir",
		Role: "4-wheeled heavy shock wagon; shatters archers & open plains flanks.",
		Attack: 46, Defense: 26, WallDamage: 4, LandSpeed: 1.8, RiverSpeed: 1.4, Cargo: 45, UpkeepPerHr: 2.8, TrainSeconds: 20,
		Cost: Resources{Barley: 80, Bronze: 26, Silver: 18, Bitumen: 12},
		Counters: []UnitType{UnitArcher, UnitLevy}, WeakAgainst: []UnitType{UnitPhalanx},
	},
	UnitWarBarge: {
		ID: UnitWarBarge, Name: "River War-Barge", SumerianName: "Magur",
		Role: "3x river highway raider & amphibious assault craft along Tigris/Euphrates.",
		Attack: 30, Defense: 24, WallDamage: 5, LandSpeed: 0.4, RiverSpeed: 3.6, Cargo: 80, UpkeepPerHr: 1.8, TrainSeconds: 18,
		Cost: Resources{Bitumen: 30, Bronze: 16, Barley: 40, Silver: 10},
		Counters: []UnitType{UnitArcher, UnitSapper}, WeakAgainst: []UnitType{UnitPhalanx},
	},
	UnitSapper: {
		ID: UnitSapper, Name: "Sapper & Siege Ram", SumerianName: "Gish-gid",
		Role: "Breaches Mudbrick Ramparts and drains canal defenses.",
		Attack: 10, Defense: 18, WallDamage: 120, LandSpeed: 0.7, RiverSpeed: 1.5, Cargo: 15, UpkeepPerHr: 2.0, TrainSeconds: 22,
		Cost: Resources{Mudbrick: 70, Bronze: 18, Bitumen: 20, Silver: 12},
		Counters: []UnitType{}, WeakAgainst: []UnitType{UnitLevy, UnitPhalanx, UnitBattleCart, UnitWarBarge},
	},
	UnitSacredRetinue: {
		ID: UnitSacredRetinue, Name: "Sacred Temple Retinue", SumerianName: "Lugal-kur",
		Role: "Patron-blessed elite guard; dominates mythic raids and siege defense.",
		Attack: 52, Defense: 48, WallDamage: 8, LandSpeed: 1.2, RiverSpeed: 2.2, Cargo: 35, UpkeepPerHr: 3.5, TrainSeconds: 28,
		Cost: Resources{Barley: 90, Bronze: 30, Silver: 35, Cedar: 4},
		Counters: []UnitType{UnitLevy, UnitSapper}, WeakAgainst: []UnitType{},
	},
}

func UnitOrder() []UnitType {
	return []UnitType{
		UnitLevy, UnitPhalanx, UnitArcher, UnitBattleCart,
		UnitWarBarge, UnitSapper, UnitSacredRetinue,
	}
}

type UnitCounts map[UnitType]int

func (u UnitCounts) Total() int {
	sum := 0
	for _, n := range u {
		if n > 0 {
			sum += n
		}
	}
	return sum
}

func (u UnitCounts) Clone() UnitCounts {
	out := make(UnitCounts, len(u))
	for k, v := range u {
		if v > 0 {
			out[k] = v
		}
	}
	return out
}

func (u UnitCounts) UpkeepPerHour() float64 {
	sum := 0.0
	for ut, count := range u {
		if count <= 0 {
			continue
		}
		sum += float64(count) * Units[ut].UpkeepPerHr
	}
	return sum
}

func (u UnitCounts) CargoCapacity() float64 {
	sum := 0.0
	for ut, count := range u {
		if count <= 0 {
			continue
		}
		sum += float64(count) * Units[ut].Cargo
	}
	return sum
}

func StartingBuildings() map[BuildingType]int {
	return map[BuildingType]int{
		BldgZiggurat:      1,
		BldgCanalSluice:   1,
		BldgBarleyTerrace: 2,
		BldgBrickKiln:     2,
		BldgBitumenSeep:   1,
		BldgBronzeFoundry: 1,
		BldgRiverQuay:     1,
		BldgEdubba:        1,
		BldgRampart:       1,
		BldgVault:         1,
		BldgInfirmary:     1,
	}
}

func StartingUnits() UnitCounts {
	return UnitCounts{
		UnitLevy:       25,
		UnitPhalanx:    10,
		UnitArcher:     8,
		UnitWarBarge:   3,
		UnitBattleCart: 2,
	}
}
