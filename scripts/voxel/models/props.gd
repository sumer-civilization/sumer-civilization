extends RefCounted
## Scenery and construction props: date palms, reed clumps, rocks, rubble, brick pile,
## crop tuft, construction scaffold and foundation.

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")

const PALM_VARIANTS := 3
const REED_VARIANTS := 2
const ROCK_VARIANTS := 3


## Date palm; variants differ in height, lean and crown size.
static func palm(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 26, 16)
	match posmod(variant, PALM_VARIANTS):
		0: Kit.palm(m, 7, 0, 7, 14, 6, 1, 11)
		1: Kit.palm(m, 7, 0, 7, 18, 6, 3, 13)
		_: Kit.palm(m, 7, 0, 6, 10, 5, 0, 17)
	# root flare
	m.box_if_empty(6, 0, 7, 4, 1, 2, P.TRUNK_DARK)
	m.box_if_empty(7, 0, 6, 2, 1, 4, P.TRUNK_DARK)
	return m


## Clump of marsh reeds.
static func reed_clump(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(8, 10, 8)
	if posmod(variant, REED_VARIANTS) == 0:
		Kit.stalks(m, 1, 0, 1, 6, 6, 3, 7, 0.42, 211, P.GREEN_DARK, P.GREEN, P.REED_LIGHT)
		Kit.stalks(m, 2, 0, 2, 4, 4, 5, 9, 0.35, 223, P.GREEN_DARK, P.GREEN, P.GREEN_LIGHT)
	else:
		Kit.stalks(m, 0, 0, 2, 5, 5, 2, 6, 0.4, 227, P.GREEN_DARK, P.GREEN, P.GREEN_LIGHT)
		Kit.stalks(m, 4, 0, 0, 4, 5, 3, 8, 0.4, 229, P.GREEN_DARK, P.GREEN_LIGHT, P.REED_LIGHT)
	return m


## Weathered rocks.
static func rock(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(8, 6, 8)
	match posmod(variant, ROCK_VARIANTS):
		0:
			m.box(1, 0, 2, 5, 2, 4, P.STONE)
			m.box(2, 2, 3, 3, 1, 2, P.STONE)
			m.box(5, 0, 1, 2, 1, 2, P.STONE_DARK)
			m.carve(1, 1, 2, 1, 1, 1)
			m.carve(5, 1, 5, 1, 1, 1)
		1:
			m.box(2, 0, 1, 4, 3, 5, P.STONE_DARK)
			m.box(3, 3, 2, 2, 1, 3, P.STONE)
			m.box(0, 0, 4, 2, 1, 2, P.STONE)
			m.carve(2, 2, 1, 1, 1, 1)
			m.carve(5, 2, 5, 1, 1, 1)
			m.carve(2, 2, 5, 1, 1, 1)
		_:
			m.box(1, 0, 1, 3, 1, 3, P.STONE)
			m.box(4, 0, 4, 3, 2, 3, P.STONE_DARK)
			m.box(5, 2, 5, 1, 1, 1, P.STONE)
	m.speckle_all(P.STONE, P.STONE_DARK, 0.2, 233 + variant)
	m.speckle_all(P.STONE_DARK, P.STONE, 0.15, 239 + variant)
	return m


## Scattered broken mudbrick.
static func rubble(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(8, 4, 8)
	m.box(1, 0, 1, 3, 1, 2, P.MUD)
	m.box(4, 0, 3, 2, 2, 2, P.MUD_DARK)
	m.box(2, 0, 5, 3, 1, 2, P.MUD_LIGHT)
	m.box(5, 0, 6, 2, 1, 1, P.MUD)
	if variant % 2 == 1:
		m.box(1, 1, 1, 2, 1, 1, P.MUD_LIGHT)
		m.box(6, 0, 1, 1, 1, 2, P.MUD_DARK)
	return m


## Neat pile of new bricks (also used on building sites).
static func brick_pile(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(8, 5, 8)
	Kit.brick_stack(m, 1, 0, 1, 6, 3, 4, 241 + variant)
	Kit.brick_stack(m, 2, 0, 5, 4, 2, 2, 251 + variant)
	return m


## One crop tuft (white: tinted per instance by the building view).
static func crop_tuft(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(4, 6, 4)
	var heights: Array[int] = [3, 5, 4, 3, 2]
	var spots: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 2), Vector2i(3, 1), Vector2i(2, 3), Vector2i(0, 3)]
	if variant % 2 == 1:
		heights = [4, 3, 5, 2, 3]
		spots = [Vector2i(1, 0), Vector2i(3, 2), Vector2i(0, 2), Vector2i(2, 1), Vector2i(3, 3)]
	for i in spots.size():
		m.box(spots[i].x, 0, spots[i].y, 1, heights[i], 1, P.WHITE)
	return m


## Construction scaffold around a w x d voxel site, h voxels tall: poles, rails and a couple
## of plank decks. Encoded for the mesh cache as level = h, variant = w | (d << 8).
static func scaffold(w: int, d: int, h: int) -> VoxelModel:
	w = maxi(w, 4)
	d = maxi(d, 4)
	h = maxi(h, 4)
	var m := VoxelModel.new(w, h, d)
	var spacing := 6 if maxi(w, d) > 12 else 5
	# poles
	for i in range(0, w, 1):
		var k := mini(i, w - 1 - i)
		if k % spacing == 0:
			m.box(i, 0, 0, 1, h, 1, P.TRUNK)
			m.box(i, 0, d - 1, 1, h, 1, P.TRUNK)
	for i in range(0, d, 1):
		var k := mini(i, d - 1 - i)
		if k % spacing == 0:
			m.box(0, 0, i, 1, h, 1, P.TRUNK)
			m.box(w - 1, 0, i, 1, h, 1, P.TRUNK)
	# rails every 5 voxels, plank decks on alternate levels of the front and one side
	var level := 0
	for y in range(4, h, 5):
		m.ring(0, y, 0, w, 1, d, P.TRUNK_DARK)
		if level % 2 == 0:
			m.box(1, y, d - 2, w - 2, 1, 1, P.REED_LIGHT)
		else:
			m.box(w - 2, y, 1, 1, 1, d - 2, P.REED_LIGHT)
			m.box(1, y, 1, 1, 1, d - 2, P.REED_LIGHT)
		level += 1
	return m


## Building-site foundation for a w x d voxel footprint: trench outline, sand, brick piles.
## Encoded for the mesh cache as variant = w | (d << 8).
static func foundation(w: int, d: int) -> VoxelModel:
	var m := VoxelModel.new(w, 4, d)
	m.ring(1, 0, 1, w - 2, 1, d - 2, P.MUD_DARK, 2)
	m.speckle(0, 0, 0, w, 1, d, P.MUD_DARK, P.MUD_DEEP, 0.3, 257, 2)
	m.speckle(0, 0, 0, w, 1, d, P.MUD_DARK, P.MUD, 0.2, 263, 2)
	# corner pegs
	for cx: int in [1, w - 2]:
		for cz: int in [1, d - 2]:
			m.box(cx, 0, cz, 1, 3, 1, P.TRUNK)
	if w >= 12 and d >= 12:
		Kit.brick_stack(m, 4, 0, 4, 4, 2, 2, 269)
		m.box(w - 7, 0, d - 6, 3, 1, 2, P.MUD_LIGHT)
		m.box(w - 6, 1, d - 6, 2, 1, 1, P.MUD_LIGHT)
	return m
