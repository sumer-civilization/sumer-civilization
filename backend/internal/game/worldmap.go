package game

import (
	"math"
)

type BasinZone string

const (
	ZoneCedarFrontier  BasinZone = "cedar_frontier"
	ZoneUpperForks     BasinZone = "upper_forks"
	ZoneSacredHeart    BasinZone = "sacred_heartland"
	ZoneGuEdinPlains   BasinZone = "gu_edin_plains"
	ZoneGreatMarshes   BasinZone = "great_marshes"
	ZoneGulfRim        BasinZone = "gulf_rim"
)

type TileKind string

const (
	TileDesert       TileKind = "desert"
	TileAlluvial     TileKind = "alluvial"
	TileRiver        TileKind = "river"
	TileMarsh        TileKind = "marsh"
	TileFoothills    TileKind = "foothills"
	TileGulfSea      TileKind = "gulf_sea"
	TileCedarForest  TileKind = "cedar_forest"
	TileMeShrine     TileKind = "me_shrine"
	TileCitySite     TileKind = "city_site"
)

type MapTile struct {
	Q             int       `json:"q"`
	R             int       `json:"r"`
	Zone          BasinZone `json:"zone"`
	Kind          TileKind  `json:"kind"`
	Elevation     int       `json:"elevation"`      // 0..5 (Deluge floods 0 -> 1 -> 2 in Days 36..42)
	WaterPressure float64   `json:"water_pressure"` // 0..100 hydrological flow
	Salinity      float64   `json:"salinity"`       // 0..1 baseline regional salt
	LandmarkName  string    `json:"landmark_name,omitempty"`
	CityID        string    `json:"city_id,omitempty"`
	OwnerName     string    `json:"owner_name,omitempty"`
	OwnerDeity    string    `json:"owner_deity,omitempty"`
	IsFlooded     bool      `json:"is_flooded"`
}

type HistoricSeedCity struct {
	Name        string
	Q           int
	R           int
	Deity       PatronDeity
	Zone        BasinZone
	ZigguratLvl int
	IsSanctuary bool
}

// GenerateBasinMap deterministically constructs the Two-Rivers Alluvial Basin (Tigris + Euphrates NW -> SE).
func GenerateBasinMap(width, height int) ([]MapTile, []HistoricSeedCity) {
	if width <= 0 {
		width = 36
	}
	if height <= 0 {
		height = 36
	}

	tiles := make([]MapTile, 0, width*height)

	euphratesCol := func(r int) float64 {
		t := float64(r) / float64(height-1)
		return float64(width)*(0.24+0.30*t) + math.Sin(t*math.Pi*2.6)*2.4
	}
	tigrisCol := func(r int) float64 {
		t := float64(r) / float64(height-1)
		return float64(width)*(0.44+0.28*t) + math.Cos(t*math.Pi*2.2)*2.2
	}

	for r := 0; r < height; r++ {
		t := float64(r) / float64(height-1)
		eCol := euphratesCol(r)
		tCol := tigrisCol(r)

		for q := 0; q < width; q++ {
			qf := float64(q)
			distE := math.Abs(qf - eCol)
			distT := math.Abs(qf - tCol)
			minRiverDist := math.Min(distE, distT)
			betweenRivers := qf >= math.Min(eCol, tCol)-0.5 && qf <= math.Max(eCol, tCol)+0.5

			zone := classifyZone(t, qf/float64(width))
			kind := TileDesert
			elev := 3
			water := 18.0
			sal := 0.04

			// Persian Gulf in SE corner
			if r >= height-6 && q >= int(float64(width)*0.55) {
				kind = TileGulfSea
				elev = 0
				water = 100
				sal = 0.60
			} else if r <= 3 && q <= int(float64(width)*0.32) {
				kind = TileCedarForest
				elev = 5
				water = 45
				sal = 0.0
			} else if r <= 4 && q >= int(float64(width)*0.68) {
				kind = TileFoothills
				elev = 5
				water = 30
				sal = 0.01
			} else if minRiverDist <= 0.85 {
				kind = TileRiver
				elev = max(0, int(math.Round(3.0*(1.0-t))))
				water = 95.0 - t*10.0
				sal = 0.02 + t*0.04
			} else if r >= height-10 && minRiverDist <= 4.5 {
				kind = TileMarsh
				elev = 1
				water = 82.0
				sal = 0.08
			} else if betweenRivers || minRiverDist <= 3.6 {
				kind = TileAlluvial
				elev = max(1, int(math.Round(3.5*(1.0-t*0.6))))
				water = math.Max(35, 86.0-minRiverDist*10.0)
				sal = 0.05 + t*0.06
			} else if q >= width-5 && r >= 6 && r <= height-10 {
				kind = TileFoothills // Elamite Zagros Rim
				elev = 4
				water = 24
				sal = 0.02
			} else {
				kind = TileDesert
				elev = 3
				water = 14
				sal = 0.03
			}

			tiles = append(tiles, MapTile{
				Q:             q,
				R:             r,
				Zone:          zone,
				Kind:          kind,
				Elevation:     elev,
				WaterPressure: round2(water),
				Salinity:      round2(sal),
			})
		}
	}

	idx := func(q, r int) int { return r*width + q }

	// Place iconic Sumerian cities along the Two Rivers
	clampQ := func(v float64) int {
		i := int(math.Round(v))
		if i < 2 {
			return 2
		}
		if i > width-3 {
			return width - 3
		}
		return i
	}

	seedCities := []HistoricSeedCity{
		{Name: "Sippar", Q: clampQ(euphratesCol(5) - 1), R: 5, Deity: DeityUtu, Zone: ZoneUpperForks, ZigguratLvl: 2},
		{Name: "Kish", Q: clampQ((euphratesCol(7) + tigrisCol(7)) / 2), R: 7, Deity: DeityEnlil, Zone: ZoneUpperForks, ZigguratLvl: 3},
		{Name: "Nippur (Ekur)", Q: clampQ((euphratesCol(12) + tigrisCol(12)) / 2), R: 12, Deity: DeityEnlil, Zone: ZoneSacredHeart, ZigguratLvl: 4, IsSanctuary: true},
		{Name: "Shuruppak", Q: clampQ(euphratesCol(15) + 1), R: 15, Deity: DeityEnki, Zone: ZoneSacredHeart, ZigguratLvl: 2},
		{Name: "Umma", Q: clampQ(tigrisCol(18) - 2), R: 18, Deity: DeityInanna, Zone: ZoneGuEdinPlains, ZigguratLvl: 2},
		{Name: "Lagash", Q: clampQ(tigrisCol(20) + 1), R: 20, Deity: DeityNingirsu, Zone: ZoneGuEdinPlains, ZigguratLvl: 3},
		{Name: "Uruk", Q: clampQ(euphratesCol(22) - 1), R: 22, Deity: DeityInanna, Zone: ZoneGreatMarshes, ZigguratLvl: 3},
		{Name: "Ur", Q: clampQ(euphratesCol(27) + 1), R: 27, Deity: DeityNanna, Zone: ZoneGulfRim, ZigguratLvl: 3},
		{Name: "Eridu", Q: clampQ(euphratesCol(29) - 2), R: 29, Deity: DeityEnki, Zone: ZoneGreatMarshes, ZigguratLvl: 2},
	}

	for _, sc := range seedCities {
		t := &tiles[idx(sc.Q, sc.R)]
		t.Kind = TileCitySite
		t.LandmarkName = sc.Name
		if t.Elevation < 2 {
			t.Elevation = 2
		}
		if t.WaterPressure < 70 {
			t.WaterPressure = 78
		}
	}

	// Place Sacred Me Shrines & Mythic Landmarks
	landmarks := []struct {
		q, r int
		kind TileKind
		name string
	}{
		{3, 2, TileCedarForest, "Humbaba's Cedar Grove"},
		{clampQ(euphratesCol(11) - 3), 11, TileMeShrine, "Shrine of the First Tablet (Me)"},
		{clampQ(tigrisCol(15) + 3), 15, TileMeShrine, "Gu-Edin Boundary Stele (Me)"},
		{clampQ((euphratesCol(24) + tigrisCol(24)) / 2), 24, TileMeShrine, "Abzu Reed Sanctuary (Me)"},
		{width - 4, height - 4, TileGulfSea, "Dilmun Maritime Gate"},
		{width - 3, 14, TileFoothills, "Elamite Tin Pass"},
	}

	for _, lm := range landmarks {
		if lm.q >= 0 && lm.q < width && lm.r >= 0 && lm.r < height {
			t := &tiles[idx(lm.q, lm.r)]
			if t.Kind != TileCitySite {
				t.Kind = lm.kind
			}
			t.LandmarkName = lm.name
		}
	}

	return tiles, seedCities
}

func classifyZone(normR, normQ float64) BasinZone {
	if normR < 0.12 && normQ < 0.35 {
		return ZoneCedarFrontier
	}
	if normR < 0.28 {
		return ZoneUpperForks
	}
	if normR < 0.48 {
		return ZoneSacredHeart
	}
	if normR < 0.68 {
		return ZoneGuEdinPlains
	}
	if normR < 0.84 {
		return ZoneGreatMarshes
	}
	return ZoneGulfRim
}

// ComputeDelugeLevel returns the highest elevation submerged on a given Season Day (1..42).
func ComputeDelugeLevel(seasonDay int) int {
	switch {
	case seasonDay < 36:
		return -1
	case seasonDay <= 37:
		return 0
	case seasonDay <= 39:
		return 1
	default:
		return 2
	}
}

// SeasonActInfo returns the authored 4-Act narrative phase for a given Season Day.
func SeasonActInfo(seasonDay int) (act int, title, omen string) {
	switch {
	case seasonDay <= 7:
		return 1, "Act I: Dawn of the Reeds", "The primeval waters recede. Carve your canals and claim the silt before rivals awaken."
	case seasonDay <= 24:
		return 2, "Act II: Bronze & Blood", "Dilmun copper flows north and border stones are disputed along the Gu-Edin plain."
	case seasonDay <= 35:
		return 3, "Act III: Wrath of Enlil", "Salt crusts the ancient fields while Elamite warbands gather in the Zagros passes."
	default:
		return 4, "Act IV: The Seven-Day Deluge", "Enki whispers through the reed walls: raise your Ziggurat to heaven or launch the Great Barge!"
	}
}

// HexDistance computes axial/offset distance on our basin grid.
func HexDistance(q1, r1, q2, r2 int) float64 {
	dq := float64(q2 - q1)
	dr := float64(r2 - r1)
	return math.Hypot(dq, dr)
}
