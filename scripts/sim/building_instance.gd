extends RefCounted
## One placed building. Static properties (footprint, cost, production...) come from
## ContentDB.building(type); this object only holds per-instance state.

const ContentDB := preload("res://scripts/sim/content_db.gd")

var id: int = 0
var type: StringName = &""
var x: int = 0            ## west-most tile of the (rotated) footprint
var y: int = 0            ## north-most tile of the (rotated) footprint
var rot: int = 0          ## quarter turns clockwise seen from above, 0..3
var level: int = 1        ## e.g. Ziggurat tier 1..7, house tier 1..3
var progress: float = 1.0 ## initial construction progress 0..1; < 1.0 means still being built
var upgrade_progress: float = 0.0 ## 0..1 while level+1 is under construction, otherwise 0
var upgrading: bool = false ## level+1 is under construction (the building keeps working at `level`)
var workers: int = 0      ## citizens currently assigned to its job slots
var builders: int = 0     ## citizens currently building / upgrading it
var farm_mode: int = 2    ## BasinGrid.FarmMode, only used by farmland
var flooded: bool = false ## footprint is under water
var state: Dictionary = {}  ## type-specific extras (must stay JSON-serialisable)

var _def: Dictionary = {}


func is_built() -> bool:
	return progress >= 1.0


func is_operational() -> bool:
	return progress >= 1.0 and not flooded


func is_upgrading() -> bool:
	return upgrading


## True while builders are needed here (initial construction or an upgrade in progress).
func is_construction_site() -> bool:
	return progress < 1.0 or upgrading


## ContentDB definition of this building's type (cached on the instance).
func definition() -> Dictionary:
	if _def.is_empty():
		_def = ContentDB.building(type)
	return _def


## Job slots of this building (`workers` in data).
func job_slots() -> int:
	return int(definition().get("workers", 0))


## Fraction of job slots filled, 0..1 (1.0 for buildings without jobs).
func staffing() -> float:
	var slots := job_slots()
	return 1.0 if slots <= 0 else clampf(float(workers) / float(slots), 0.0, 1.0)


## Footprint in tiles after rotation. `def` is the ContentDB building definition.
func footprint(def: Dictionary) -> Vector2i:
	return rotated_footprint(def, rot)


func rect(def: Dictionary) -> Rect2i:
	return Rect2i(Vector2i(x, y), footprint(def))


static func rotated_footprint(def: Dictionary, rotation: int) -> Vector2i:
	var fp: Array = def.get("footprint", [1, 1])
	var w := int(fp[0])
	var h := int(fp[1])
	return Vector2i(h, w) if (rotation % 2) == 1 else Vector2i(w, h)


func to_dict() -> Dictionary:
	return {
		"id": id, "type": String(type), "x": x, "y": y, "rot": rot, "level": level,
		"progress": progress, "upgrade_progress": upgrade_progress, "upgrading": upgrading,
		"workers": workers, "builders": builders, "farm_mode": farm_mode,
		"flooded": flooded, "state": state,
	}


func from_dict(data: Dictionary) -> void:
	id = int(data["id"])
	type = StringName(data["type"])
	x = int(data["x"])
	y = int(data["y"])
	rot = int(data.get("rot", 0))
	level = int(data.get("level", 1))
	progress = float(data.get("progress", 1.0))
	upgrade_progress = float(data.get("upgrade_progress", 0.0))
	upgrading = bool(data.get("upgrading", false))
	workers = int(data.get("workers", 0))
	builders = int(data.get("builders", 0))
	farm_mode = int(data.get("farm_mode", 2))
	flooded = bool(data.get("flooded", false))
	state = data.get("state", {})
