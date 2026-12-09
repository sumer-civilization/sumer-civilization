extends RefCounted
## 64 x 64 tile basin: terrain, canals, hydrology and salinity state. Pure data, no nodes.
## Tile (x, y): x grows east, y grows south. Index = y * SIZE + x.

const SIZE := 64
const TILE_COUNT := SIZE * SIZE
const MAX_ELEVATION := 5
## `flood_level` when nothing is flooding: the river surface sits just below elevation-0 land.
const BASE_WATER_LEVEL := -0.25

enum Canal { NONE = 0, CANAL = 1, SLUICE_OPEN = 2, SLUICE_CLOSED = 3 }
enum FarmMode { NONE = 0, INTENSIVE = 1, BALANCED = 2, FALLOW = 3 }

## kind: &"terrain"   elevation / river / canal layout changed (meshes must rebuild)
##       &"hydrology" water_flow / moisture / salinity / farm_mode changed (data texture only)
##       &"flood"     flood_level changed
signal changed(kind: StringName)

var elevation := PackedByteArray()      ## 0..MAX_ELEVATION
var river := PackedByteArray()          ## 1 = Euphrates channel tile
var canal := PackedByteArray()          ## Canal enum
var water_flow := PackedByteArray()     ## 0..100, only meaningful on river / canal tiles
var moisture := PackedByteArray()       ## 0..100 irrigation reaching this tile (water tiles: == water_flow)
var salinity := PackedFloat32Array()    ## 0.0..1.0
var farm_mode := PackedByteArray()      ## FarmMode enum; NONE on tiles that are not farmland
var building := PackedInt32Array()      ## building instance id occupying the tile, 0 = none

## Water surface height in elevation units. A tile is submerged when flood_level > its elevation.
var flood_level := BASE_WATER_LEVEL


func _init() -> void:
	elevation.resize(TILE_COUNT)
	river.resize(TILE_COUNT)
	canal.resize(TILE_COUNT)
	water_flow.resize(TILE_COUNT)
	moisture.resize(TILE_COUNT)
	salinity.resize(TILE_COUNT)
	farm_mode.resize(TILE_COUNT)
	building.resize(TILE_COUNT)


static func idx(x: int, y: int) -> int:
	return y * SIZE + x


static func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < SIZE and y < SIZE


func elevation_at(x: int, y: int) -> int:
	return elevation[y * SIZE + x]


func is_river(x: int, y: int) -> bool:
	return river[y * SIZE + x] != 0


func has_canal(x: int, y: int) -> bool:
	return canal[y * SIZE + x] != Canal.NONE


## River or canal tile (whether or not water currently reaches it).
func is_channel(x: int, y: int) -> bool:
	var i := y * SIZE + x
	return river[i] != 0 or canal[i] != Canal.NONE


func is_submerged(x: int, y: int) -> bool:
	return flood_level > float(elevation[y * SIZE + x])


func flood_depth(x: int, y: int) -> float:
	return maxf(0.0, flood_level - float(elevation[y * SIZE + x]))


func building_at(x: int, y: int) -> int:
	return building[y * SIZE + x]


func set_flood_level(level: float) -> void:
	if is_equal_approx(level, flood_level):
		return
	flood_level = level
	changed.emit(&"flood")


func notify_changed(kind: StringName) -> void:
	changed.emit(kind)


## Packs live per-tile state for shaders: R = moisture, G = salinity, B = flood depth / 4,
## A = water_flow on channel tiles (0 elsewhere). One texel per tile, row = y.
func to_data_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(TILE_COUNT * 4)
	for i in TILE_COUNT:
		var o := i * 4
		bytes[o] = int(moisture[i] * 2.55)
		bytes[o + 1] = int(clampf(salinity[i], 0.0, 1.0) * 255.0)
		bytes[o + 2] = int(clampf((flood_level - float(elevation[i])) / 4.0, 0.0, 1.0) * 255.0)
		bytes[o + 3] = int(water_flow[i] * 2.55) if (river[i] != 0 or canal[i] != 0) else 0
	return Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, bytes)


## Packs per-tile layout for shaders: R = elevation / MAX_ELEVATION, G = farm_mode / 3,
## B = channel kind / 4 (0 land, 1 river, 2 canal, 3 open sluice, 4 closed sluice),
## A = 1 when a building occupies the tile.
func to_layout_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(TILE_COUNT * 4)
	for i in TILE_COUNT:
		var o := i * 4
		bytes[o] = elevation[i] * 255 / MAX_ELEVATION
		bytes[o + 1] = farm_mode[i] * 85
		var kind := 1 if river[i] != 0 else (canal[i] + 1 if canal[i] != 0 else 0)
		bytes[o + 2] = kind * 255 / 4
		bytes[o + 3] = 255 if building[i] != 0 else 0
	return Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, bytes)


func to_dict() -> Dictionary:
	return {
		"size": SIZE,
		"elevation": Marshalls.raw_to_base64(elevation),
		"river": Marshalls.raw_to_base64(river),
		"canal": Marshalls.raw_to_base64(canal),
		"water_flow": Marshalls.raw_to_base64(water_flow),
		"moisture": Marshalls.raw_to_base64(moisture),
		"salinity": Marshalls.raw_to_base64(salinity.to_byte_array()),
		"farm_mode": Marshalls.raw_to_base64(farm_mode),
		"building": Marshalls.raw_to_base64(building.to_byte_array()),
		"flood_level": flood_level,
	}


func from_dict(data: Dictionary) -> void:
	elevation = Marshalls.base64_to_raw(data["elevation"])
	river = Marshalls.base64_to_raw(data["river"])
	canal = Marshalls.base64_to_raw(data["canal"])
	water_flow = Marshalls.base64_to_raw(data["water_flow"])
	moisture = Marshalls.base64_to_raw(data["moisture"])
	salinity = Marshalls.base64_to_raw(data["salinity"]).to_float32_array()
	farm_mode = Marshalls.base64_to_raw(data["farm_mode"])
	building = Marshalls.base64_to_raw(data["building"]).to_int32_array()
	flood_level = float(data.get("flood_level", BASE_WATER_LEVEL))
