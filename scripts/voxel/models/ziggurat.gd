extends RefCounted
## Great Ziggurat (E-temen), 6 x 6 tiles = 48 x 48 voxels, levels 1..7.
## Level N shows N stacked tiers: the lower N-1 tiers of level N are identical to level N-1,
## so an upgrade can be revealed by clipping the next level's mesh from the new tier upward.
## A forecourt in front (+Z) carries the central processional staircase.

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")

const SIZE := 48
const MAX_LEVEL := 7
const TIER_H: Array[int] = [7, 6, 6, 5, 5, 4, 4]
const SIDE_INSET := 3      ## each tier is this much narrower per side (x)
const BACK_INSET := 2      ## ... and steps in this much at the back
const FRONT_INSET := 3     ## ... and this much at the front
const FORECOURT := 5       ## voxels in front of tier 0 left for the first flight
const STAIR_X := 21        ## the flight is 6 wide with 2-wide balustrades (x 19..28)
const STAIR_W := 6


## Outline of tier `i` (0-based): Rect2i(x, z, w, d) in voxels.
static func tier_rect(i: int) -> Rect2i:
	var x := SIDE_INSET * i
	var z := BACK_INSET * i
	var front := SIZE - 1 - FORECOURT - FRONT_INSET * i
	return Rect2i(x, z, SIZE - 2 * x, front - z + 1)


## Y (voxels) of the base of tier `i`; tier_base(level) is the top terrace of that level.
static func tier_base(i: int) -> int:
	var y := 0
	for k in mini(i, MAX_LEVEL):
		y += TIER_H[k]
	return y


## Box that level `level` adds on top of level - 1: { x, y, z, w, h, d } in voxels.
static func stage_box(level: int) -> Dictionary:
	var i := clampi(level, 1, MAX_LEVEL) - 1
	var r := tier_rect(i)
	return {"x": r.position.x, "y": tier_base(i), "z": r.position.y, "w": r.size.x, "h": TIER_H[i], "d": r.size.y}


static func build(level: int, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	level = clampi(level, 1, MAX_LEVEL)
	var m := VoxelModel.new(SIZE, 56, SIZE)
	# processional pavement on the forecourt
	m.box(15, 0, SIZE - FORECOURT, 18, 1, FORECOURT, P.MUD_LIGHT)
	m.speckle(15, 0, SIZE - FORECOURT, 18, 1, FORECOURT, P.MUD_LIGHT, P.PLASTER_SHADE, 0.3, 5, 2)

	for i in level:
		var r := tier_rect(i)
		var y := tier_base(i)
		var h := TIER_H[i]
		var trim := P.MUD_LIGHT
		if level >= 5 and i == level - 1:
			trim = P.LAPIS_DARK
		elif level >= 3 and i == level - 1:
			trim = P.PLASTER_SHADE
		m.tier(r.position.x, y, r.position.y, r.size.x, h, r.size.y, P.MUD_DARK, P.MUD, trim, P.MUD_LIGHT, 5, 3)
		# worn terrace floor
		m.speckle(r.position.x + 1, y + h - 1, r.position.y + 1, r.size.x - 2, 1, r.size.y - 2, P.MUD_LIGHT, P.PLASTER_SHADE, 0.1, 17 + i, 1)
		_flight(m, i)

	# sun-baked variation on the big wall panels (2-voxel blotches keep the mesh light)
	m.speckle_all(P.MUD, P.MUD_LIGHT, 0.06, 23, 2)

	var top := tier_rect(level - 1)
	var top_y := tier_base(level)
	_summit(m, level, top, top_y)
	return m


## Staircase of tier i: it stands on the terrace below (or the forecourt) in front of the
## tier's face and climbs towards -Z.
static func _flight(m: VoxelModel, i: int) -> void:
	var r := tier_rect(i)
	var front := r.position.y + r.size.y - 1
	var run := FORECOURT if i == 0 else FRONT_INSET
	var y := tier_base(i)
	var rise := TIER_H[i]
	for k in run:
		var z := front + run - k
		var col_h := int(ceil(rise * float(k + 1) / float(run)))
		m.box(STAIR_X, y, z, STAIR_W, col_h, 1, P.PLASTER_SHADE if k % 2 == 0 else P.PLASTER)
		m.box(STAIR_X - 2, y, z, 2, mini(col_h + 1, rise + 1), 1, P.MUD)
		m.box(STAIR_X + STAIR_W, y, z, 2, mini(col_h + 1, rise + 1), 1, P.MUD)
	# newel posts where the flight meets the terrace
	m.box(STAIR_X - 2, y + rise, front, 2, 1, 1, P.MUD_DARK)
	m.box(STAIR_X + STAIR_W, y + rise, front, 2, 1, 1, P.MUD_DARK)
	# the flight breaks the cornice: open the landing
	m.box(STAIR_X, y + rise - 1, front, STAIR_W, 1, 1, P.PLASTER_SHADE)


static func _summit(m: VoxelModel, level: int, top: Rect2i, y: int) -> void:
	var tx := top.position.x
	var tz := top.position.y
	var tw := top.size.x
	var td := top.size.y
	# --- sanctuary
	var sw := clampi(tw - 4, 8, 16)
	if (tw - sw) % 2 == 1:
		sw -= 1
	var sd := clampi(td - 5, 8, 12)
	var sh := 6 + (1 if level >= 4 else 0) + (1 if level >= 7 else 0)
	var x0 := tx + (tw - sw) / 2
	var z0 := tz + maxi(2, (td - sd) / 2 - 2)
	var glazed := level >= 4
	var wall := P.LAPIS if glazed else P.MUD_LIGHT
	var pil := P.LAPIS_DARK if glazed else P.MUD
	var trim := P.GOLD if glazed else P.PLASTER
	# low dais under the sanctuary
	m.box(x0 - 1, y, z0 - 1, sw + 2, 1, sd + 2, P.PLASTER_SHADE if glazed else P.MUD)
	m.box(x0, y + 1, z0, sw, sh, sd, wall)
	# corner piers and niche stripes
	for cx: int in [x0, x0 + sw - 2]:
		for cz: int in [z0, z0 + sd - 2]:
			m.box(cx, y + 1, cz, 2, sh, 2, pil)
	if sw >= 12:
		m.stripes(x0 + 2, y + 2, z0, sw - 4, sh - 3, sd, wall, pil, 0, 4, 2)
	m.ring(x0, y + sh - 1, z0, sw, 1, sd, trim)
	if glazed:
		m.ring(x0, y + 1, z0, sw, 1, sd, P.LAPIS_DARK)
	m.crenellate(x0, y + sh + 1, z0, sw, sd, 1, pil if glazed else P.MUD_LIGHT, 2, 2, 1)
	m.box(x0 + 1, y + sh, z0 + 1, sw - 2, 1, sd - 2, P.LAPIS_DARK if glazed else P.MUD)
	# doorway facing the stairs
	var door_x := STAIR_X + 1
	Kit.door_front(m, door_x, y + 1, z0 + sd - 1, 4, 4, P.GOLD if glazed else P.LAPIS)
	if level >= 7:
		# horned crown of the high temple
		var cw := sw - 4
		m.box(x0 + 2, y + sh + 1, z0 + 2, cw, 2, sd - 4, P.LAPIS_LIGHT)
		m.ring(x0 + 2, y + sh + 2, z0 + 2, cw, 1, sd - 4, P.GOLD)
		m.box(x0 + 2, y + sh + 3, z0 + 2, 1, 2, 1, P.GOLD_LIGHT)
		m.box(x0 + 1 + cw, y + sh + 3, z0 + 2, 1, 2, 1, P.GOLD_LIGHT)
		m.box(x0 + 2, y + sh + 3, z0 + sd - 3, 1, 2, 1, P.GOLD_LIGHT)
		m.box(x0 + 1 + cw, y + sh + 3, z0 + sd - 3, 1, 2, 1, P.GOLD_LIGHT)
		m.box(x0 + 3, y + sh + 3, z0 + 3, 2, 1, 2, P.FLAME)
		m.put(x0 + 3, y + sh + 4, z0 + 4, P.FLAME_CORE)
	m.add_anchor(&"light", x0 + sw * 0.5, y + sh + 5.0, z0 + sd + 1.0)

	# --- braziers on the upper terrace corners
	if tw >= 16:
		for bx: int in [tx + 1, tx + tw - 3]:
			for bz: int in [tz + 1, tz + td - 3]:
				Kit.brazier(m, bx, y, bz)
	else:
		# small top terrace: two braziers flank the landing
		Kit.brazier(m, tx, y, tz + td - 2, 1)
		Kit.brazier(m, tx + tw - 2, y, tz + td - 2, 1)
	if level >= 4:
		# and on the front corners of the terrace below
		var below := tier_rect(level - 2)
		var by := tier_base(level - 1)
		Kit.brazier(m, below.position.x, by, below.position.y + below.size.y - 2)
		Kit.brazier(m, below.position.x + below.size.x - 2, by, below.position.y + below.size.y - 2)
	if level <= 3:
		# early temple: offering jars and an altar in front of the shrine
		var az := z0 + sd + 3
		m.box(STAIR_X + 1, y, az, 4, 2, 2, P.PLASTER_SHADE)
		m.box(STAIR_X + 1, y + 2, az, 4, 1, 2, P.LAPIS)
		Kit.jar(m, x0 - 4, y, z0 + sd - 2)
		Kit.jar(m, x0 + sw + 2, y, z0 + sd - 2)
	# standards flanking the stair head: tall poles with lapis pennants
	if td >= 18:
		for sxp: int in [STAIR_X - 5, STAIR_X + STAIR_W + 4]:
			var pz := tz + td - 2
			m.box(sxp, y, pz, 1, 8, 1, P.TRUNK_DARK)
			m.box(sxp, y + 5, pz - 2, 1, 3, 2, P.LAPIS)
			m.put(sxp, y + 8, pz, P.GOLD)
