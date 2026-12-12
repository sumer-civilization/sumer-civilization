extends RefCounted
## Registry of the procedural voxel models: one per building id in data/buildings.json plus
## props. Model space: 8 voxels per tile, x/z centred on the footprint, front = +Z.
##
##   Models.build(&"house", 2, variant)       -> VoxelModel
##   Models.variant_count(&"house", 2)        -> how many visual variants exist
##   Models.stage_box(&"ziggurat", 3)         -> the voxel box an upgrade to that level adds

const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Ziggurat := preload("res://scripts/voxel/models/ziggurat.gd")
const Housing := preload("res://scripts/voxel/models/housing.gd")
const Industry := preload("res://scripts/voxel/models/industry.gd")
const Civic := preload("res://scripts/voxel/models/civic.gd")
const Defense := preload("res://scripts/voxel/models/defense.gd")
const Props := preload("res://scripts/voxel/models/props.gd")
const Storage := preload("res://scripts/voxel/models/storage.gd")
const GreatBarge := preload("res://scripts/voxel/models/great_barge.gd")
const Citizens := preload("res://scripts/voxel/models/citizens.gd")

const VOXELS_PER_TILE := 8

const BUILDING_IDS: Array[StringName] = [
	&"ziggurat", &"barley_terrace", &"house", &"kiln", &"reed_yard", &"foundry", &"quay",
	&"edubba", &"rampart", &"lapis_gate", &"infirmary", &"brewery", &"granary", &"great_barge",
]
const PROP_IDS: Array[StringName] = [
	&"palm", &"reed_clump", &"rock", &"rubble", &"brick_pile", &"crop_tuft", &"barge",
	&"scaffold", &"foundation", &"citizen", &"spearman", &"battle_cart",
]
## Footprints in tiles (unrotated), used when a type is not (yet) in data/buildings.json.
const FOOTPRINTS := {
	&"ziggurat": Vector2i(6, 6), &"barley_terrace": Vector2i(3, 3), &"house": Vector2i(2, 2),
	&"kiln": Vector2i(2, 2), &"reed_yard": Vector2i(2, 2), &"foundry": Vector2i(2, 2),
	&"quay": Vector2i(3, 2), &"edubba": Vector2i(2, 2), &"rampart": Vector2i(1, 1),
	&"lapis_gate": Vector2i(1, 1), &"infirmary": Vector2i(2, 2), &"brewery": Vector2i(3, 3),
	&"granary": Vector2i(2, 2), &"great_barge": Vector2i(6, 3),
}


static func has_model(type: StringName) -> bool:
	return BUILDING_IDS.has(type) or PROP_IDS.has(type)


static func is_prop(type: StringName) -> bool:
	return PROP_IDS.has(type)


## Unrotated footprint of a building model in tiles ((1, 1) for unknown types and props).
static func footprint_tiles(type: StringName) -> Vector2i:
	return FOOTPRINTS.get(type, Vector2i(1, 1))


## Builds the voxel model. Unknown types return a small placeholder block.
## Props `scaffold` / `foundation` encode their size: variant = w | (d << 8) in voxels and,
## for the scaffold, level = height in voxels. Prop `citizen`: level = carried item
## (Citizens.Carry), variant = body variant. `great_barge` accepts the states &"slipway" and
## &"hull" (the two halves of the default model). `barge` variants 2 and 3 carry a crew.
static func build(type: StringName, level: int = 1, variant: int = 0, state: StringName = &"") -> VoxelModel:
	match type:
		&"ziggurat": return Ziggurat.build(level, variant, state)
		&"house": return Housing.build(level, variant, state)
		&"barley_terrace": return Industry.barley_terrace(level, variant, state)
		&"kiln": return Industry.kiln(level, variant, state)
		&"reed_yard": return Industry.reed_yard(level, variant, state)
		&"foundry": return Industry.foundry(level, variant, state)
		&"quay": return Industry.quay(level, variant, state)
		&"barge": return Industry.barge(level, variant, state)
		&"edubba": return Civic.edubba(level, variant, state)
		&"infirmary": return Civic.infirmary(level, variant, state)
		&"brewery": return Civic.brewery(level, variant, state)
		&"rampart": return Defense.rampart(level, variant, state)
		&"lapis_gate": return Defense.lapis_gate(level, variant, state)
		&"granary": return Storage.granary(level, variant, state)
		&"great_barge": return GreatBarge.build(level, variant, state)
		&"citizen": return Citizens.citizen(level, variant, state)
		&"spearman": return Citizens.spearman(level, variant, state)
		&"battle_cart": return Citizens.battle_cart(level, variant, state)
		&"palm": return Props.palm(level, variant, state)
		&"reed_clump": return Props.reed_clump(level, variant, state)
		&"rock": return Props.rock(level, variant, state)
		&"rubble": return Props.rubble(level, variant, state)
		&"brick_pile": return Props.brick_pile(level, variant, state)
		&"crop_tuft": return Props.crop_tuft(level, variant, state)
		&"scaffold": return Props.scaffold(variant & 0xFF, (variant >> 8) & 0xFF, level)
		&"foundation": return Props.foundation(variant & 0xFF, (variant >> 8) & 0xFF)
	var placeholder := VoxelModel.new(8, 8, 8)
	placeholder.box(1, 0, 1, 6, 6, 6, 2)
	return placeholder


## Number of visual variants for a type/level (variant indices 0 .. count - 1).
static func variant_count(type: StringName, _level: int = 1) -> int:
	match type:
		&"house": return Housing.VARIANTS
		&"rampart": return Defense.CANONICAL_MASK.size()
		&"palm": return Props.PALM_VARIANTS
		&"reed_clump": return Props.REED_VARIANTS
		&"rock": return Props.ROCK_VARIANTS
		&"rubble", &"crop_tuft", &"brick_pile": return 2
		&"barge": return 4
		&"citizen": return Citizens.BODY_VARIANTS
		&"spearman": return 3
	return 1


## Highest level with a distinct model.
static func max_level(type: StringName) -> int:
	match type:
		&"ziggurat": return Ziggurat.MAX_LEVEL
		&"house": return 3
	return 1


## True when level N + 1 only adds geometry on top of level N (the upgrade is revealed by
## clipping the next level's mesh from stage_box().y upward).
static func upgrades_stack(type: StringName) -> bool:
	return type == &"ziggurat"


## Voxel box { x, y, z, w, h, d } that building `level` adds: for stacking types the new
## tier, otherwise an empty dictionary (the whole model is rebuilt).
static func stage_box(type: StringName, level: int) -> Dictionary:
	if type == &"ziggurat":
		return Ziggurat.stage_box(level)
	return {}
