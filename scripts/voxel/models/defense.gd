extends RefCounted
## Mudbrick Rampart and Lapis Gate, 1 x 1 tile = 8 x 8 voxels each.
##
## Ramparts connect to neighbouring rampart / gate tiles. The neighbour mask uses
## N = 1 (tile y - 1, model -Z), E = 2 (x + 1, +X), S = 4 (y + 1, +Z), W = 8 (x - 1, -X).
## Six canonical variants cover all 16 masks by rotation; see variant_for_mask().

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")

const N := 1
const E := 2
const S := 4
const W := 8

enum Variant { PILLAR, END, STRAIGHT, CORNER, TEE, CROSS }
const VARIANT_NAMES: Array[String] = ["pillar", "end", "straight", "corner", "tee", "cross"]
## Neighbour mask each variant is modelled for (before rotation).
const CANONICAL_MASK: Array[int] = [0, N, N | S, N | E, N | E | S, N | E | S | W]

const WALL_H := 7          ## walkway height of a wall run
const TOWER_H := 9         ## walkway height of towers (every variant except STRAIGHT)
const MERLON_H := 2


## Rotates a neighbour mask clockwise (seen from above) by quarter turns: N -> E -> S -> W.
static func rotate_mask(mask: int, quarter_turns: int) -> int:
	var r := posmod(quarter_turns, 4)
	return ((mask << r) | (mask >> (4 - r))) & 15


## Vector2i(variant, rot): the canonical variant and the clockwise quarter turns to apply to
## its model so that it connects to exactly the neighbours in `mask`.
static func variant_for_mask(mask: int) -> Vector2i:
	mask &= 15
	for v in CANONICAL_MASK.size():
		for r in 4:
			if rotate_mask(CANONICAL_MASK[v], r) == mask:
				return Vector2i(v, r)
	return Vector2i(Variant.PILLAR, 0)


## Quarter turns for a gate so its passage crosses the wall line: walls east/west keep the
## passage along Z (rot 0), walls north/south turn it; otherwise the placed rotation is kept.
static func gate_rotation(mask: int, placed_rot: int) -> int:
	var ew := (mask & (E | W)) != 0
	var ns := (mask & (N | S)) != 0
	if ew and not ns:
		return 0
	if ns and not ew:
		return 1
	return posmod(placed_rot, 2)


static func rampart(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	variant = clampi(variant, 0, CANONICAL_MASK.size() - 1)
	var mask := CANONICAL_MASK[variant]
	var tower := variant != Variant.STRAIGHT
	var m := VoxelModel.new(8, 14, 8)
	for z in 8:
		for x in 8:
			var core := _in_core(x, z)
			if not core and not _in_wall(x, z, mask):
				continue
			var top := WALL_H
			var merlon := false
			if tower and core:
				top = TOWER_H
				var edge_x := x <= 2 or x >= 5
				var edge_z := z <= 2 or z >= 5
				if edge_x and edge_z:
					merlon = true
				elif edge_x:
					merlon = (z - 1) % 4 < 2
				elif edge_z:
					merlon = (x - 1) % 4 < 2
			else:
				var out_x := not (_in_wall(x - 1, z, mask) and _in_wall(x - 2, z, mask) and _in_wall(x + 1, z, mask) and _in_wall(x + 2, z, mask))
				var out_z := not (_in_wall(x, z - 1, mask) and _in_wall(x, z - 2, mask) and _in_wall(x, z + 1, mask) and _in_wall(x, z + 2, mask))
				if out_x and out_z:
					merlon = true
				elif out_x:
					merlon = z % 4 < 2
				elif out_z:
					merlon = x % 4 < 2
			m.box(x, 0, z, 1, top, 1, P.MUD)
			m.box(x, 0, z, 1, 2, 1, P.MUD_DARK)
			m.put(x, top - 1, z, P.MUD_LIGHT)
			if merlon:
				m.box(x, top, z, 1, MERLON_H, 1, P.MUD_LIGHT)
	if tower:
		# stepped plinth (corners chamfered) and a light band under the parapet
		m.box_if_empty(0, 0, 1, 8, 2, 6, P.MUD_DARK)
		m.box_if_empty(1, 0, 0, 6, 2, 8, P.MUD_DARK)
		m.recolor(1, TOWER_H - 2, 1, 6, 1, 6, P.MUD, P.MUD_LIGHT)
		# arrow slits on the free faces
		if (mask & S) == 0:
			m.box(3, 4, 6, 2, 2, 1, P.BITUMEN_LIGHT)
		if (mask & N) == 0:
			m.box(3, 4, 1, 2, 2, 1, P.BITUMEN_LIGHT)
		if (mask & E) == 0:
			m.box(6, 4, 3, 1, 2, 2, P.BITUMEN_LIGHT)
		if (mask & W) == 0:
			m.box(1, 4, 3, 1, 2, 2, P.BITUMEN_LIGHT)
	else:
		# buttress pilasters on both faces of a wall run
		m.box(0, 0, 3, 1, 5, 2, P.MUD_DARK)
		m.box(7, 0, 3, 1, 5, 2, P.MUD_DARK)
		m.box(0, 4, 3, 1, 1, 2, P.MUD)
		m.box(7, 4, 3, 1, 1, 2, P.MUD)
	m.speckle_all(P.MUD, P.MUD_DARK, 0.08, 167 + variant, 2)
	return m


static func _in_core(x: int, z: int) -> bool:
	return x >= 1 and x <= 6 and z >= 1 and z <= 6


## Wall footprint for a neighbour mask; coordinates outside the tile count as wall where a
## connected neighbour continues it.
static func _in_wall(x: int, z: int, mask: int) -> bool:
	if _in_core(x, z):
		return true
	if x >= 1 and x <= 6:
		if z < 1:
			return (mask & N) != 0
		if z > 6:
			return (mask & S) != 0
	if z >= 1 and z <= 6:
		if x < 1:
			return (mask & W) != 0
		if x > 6:
			return (mask & E) != 0
	return false


## Lapis Gate: tall blue-glazed gate tower with gold trim. The passage runs along Z (front to
## back); ramparts join on the -X / +X sides.
static func lapis_gate(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(8, 18, 8)
	m.box(0, 0, 0, 8, 12, 8, P.LAPIS)
	m.recolor(0, 0, 0, 8, 2, 8, P.LAPIS, P.LAPIS_DARK)
	# glazed-brick texture: lighter blotches
	m.speckle(0, 2, 0, 8, 9, 8, P.LAPIS, P.LAPIS_LIGHT, 0.1, 173, 2)
	# gold string courses
	m.ring(0, 8, 0, 8, 1, 8, P.GOLD)
	m.ring(0, 11, 0, 8, 1, 8, P.GOLD)
	# passage with a stepped arch, gilded surround
	for z: int in [0, 7]:
		m.box(1, 0, z, 6, 7, 1, P.GOLD)
		m.box(2, 7, z, 4, 1, 1, P.GOLD_LIGHT)
		m.box(3, 9, z, 2, 2, 1, P.GOLD_LIGHT)       # rosette
	m.carve(2, 0, 0, 4, 5, 8)
	m.carve(3, 5, 0, 2, 1, 8)
	m.recolor(1, 0, 1, 6, 7, 6, P.LAPIS, P.LAPIS_DARK)
	m.recolor(1, 0, 1, 6, 7, 6, P.LAPIS_LIGHT, P.LAPIS_DARK)
	# corner turrets with gold caps and fire bowls
	for cx: int in [0, 6]:
		for cz: int in [0, 6]:
			m.box(cx, 0, cz, 2, 14, 2, P.LAPIS_DARK)
			m.box(cx, 8, cz, 2, 1, 2, P.GOLD)
			m.box(cx, 13, cz, 2, 1, 2, P.GOLD)
			m.box(cx, 14, cz, 2, 1, 2, P.FLAME)
			m.put(cx + (1 if cx == 0 else 0), 15, cz + (1 if cz == 0 else 0), P.FLAME_CORE)
	# merlons between the turrets, roof deck
	m.box(1, 11, 1, 6, 1, 6, P.LAPIS_DARK)
	for i: int in [3, 4]:
		m.box(i, 12, 0, 1, 1, 1, P.LAPIS)
		m.box(i, 12, 7, 1, 1, 1, P.LAPIS)
		m.box(0, 12, i, 1, 1, 1, P.LAPIS)
		m.box(7, 12, i, 1, 1, 1, P.LAPIS)
	m.add_anchor(&"light", 4.0, 16.0, 4.0)
	return m
