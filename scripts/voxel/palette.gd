extends RefCounted
## The locked "Sun-Baked Clay, Lapis & Gold" Mesopotamia palette (GDD 5.2) as voxel colour
## indices. Index 0 is always "empty". Every voxel model uses only these indices.
##
## Besides its colour each entry has a `grain` (0..1): how strongly the voxel shader's
## per-voxel sun-baked variation is applied (brick = strong, glaze/cloth = weak). The grain is
## baked into the vertex colour alpha by the mesher. Emissive entries are meshed into a second
## surface that uses the brazier glow material; their `day_glow` (0..1) says how much they
## glow in full daylight (flames always, lit windows only at night / in storms).

const EMPTY := 0
# Sun-baked mudbrick
const MUD_LIGHT := 1
const MUD := 2
const MUD_DARK := 3
const MUD_DEEP := 4
# Plaster and salt
const PLASTER := 5
const PLASTER_SHADE := 6
const SALT := 7
# Sacred lapis lazuli
const LAPIS_DARK := 8
const LAPIS := 9
const LAPIS_LIGHT := 10
# Euphrates silt-teal
const TEAL_DARK := 11
const TEAL := 12
# Barley / palm greens
const GREEN_DARK := 13
const GREEN := 14
const GREEN_LIGHT := 15
# Palm trunk / timber
const TRUNK_DARK := 16
const TRUNK := 17
# Reed
const REED_DARK := 18
const REED := 19
const REED_LIGHT := 20
# Burnished bronze and gold
const BRONZE := 21
const GOLD := 22
const GOLD_LIGHT := 23
# Bitumen obsidian
const BITUMEN := 24
const BITUMEN_LIGHT := 25
# Cloth
const CLOTH_RED := 26
const CLOTH_OCHRE := 27
# Stone
const STONE := 28
const STONE_DARK := 29
# Emissive
const FLAME := 30
const FLAME_CORE := 31
const EMBER := 32
const WINDOW := 33
# Neutral white: tinted per instance (crop tufts)
const WHITE := 34

const COUNT := 35
const FIRST_EMISSIVE := FLAME
const LAST_EMISSIVE := WINDOW

const _HEX: Array[String] = [
	"#000000",
	"#DDAE74", "#C89258", "#9A6338", "#6E4527",
	"#EFE6D2", "#D6C7A8", "#E8DFCE",
	"#1D3E8A", "#3B6FD4", "#7FA6EC",
	"#2E6F73", "#4FA3A5",
	"#47692B", "#6E8F3D", "#A8B84E",
	"#644326", "#8C6239",
	"#A5843C", "#CBAE62", "#E4D08E",
	"#A86B2A", "#D9A441", "#F3CF72",
	"#161310", "#2B2520",
	"#A83C2B", "#D38B2F",
	"#A39A8A", "#736C61",
	"#FF8E2B", "#FFDC73", "#E6501C", "#F5B45A",
	"#FFFFFF",
]

const _GRAIN: Array[float] = [
	0.0,
	1.0, 1.0, 1.0, 1.0,
	0.55, 0.6, 0.6,
	0.5, 0.5, 0.5,
	0.35, 0.35,
	0.9, 0.9, 0.9,
	0.8, 0.8,
	1.0, 1.0, 1.0,
	0.45, 0.4, 0.4,
	0.5, 0.5,
	0.45, 0.45,
	0.9, 0.9,
	0.0, 0.0, 0.0, 0.0,
	0.8,
]

const NAMES: Array[String] = [
	"empty",
	"mud_light", "mud", "mud_dark", "mud_deep",
	"plaster", "plaster_shade", "salt",
	"lapis_dark", "lapis", "lapis_light",
	"teal_dark", "teal",
	"green_dark", "green", "green_light",
	"trunk_dark", "trunk",
	"reed_dark", "reed", "reed_light",
	"bronze", "gold", "gold_light",
	"bitumen", "bitumen_light",
	"cloth_red", "cloth_ochre",
	"stone", "stone_dark",
	"flame", "flame_core", "ember", "window",
	"white",
]

static var _colors: PackedColorArray = PackedColorArray()


## Linear-space colour per index with alpha = grain (emissive: alpha = day_glow).
static func colors() -> PackedColorArray:
	if _colors.is_empty():
		_colors.resize(COUNT)
		for i in COUNT:
			var c := Color(_HEX[i]).srgb_to_linear()
			c.a = _GRAIN[i]
			if i >= FIRST_EMISSIVE and i <= LAST_EMISSIVE:
				c.a = 0.0 if i == WINDOW else 1.0
			_colors[i] = c
	return _colors


## sRGB colour of a palette index (for UI swatches, MultiMesh tints, lights).
static func color(index: int) -> Color:
	return Color(_HEX[index])


static func is_emissive(index: int) -> bool:
	return index >= FIRST_EMISSIVE and index <= LAST_EMISSIVE
