extends RefCounted
## Mudbrick Courtyard House (E-gal), 2 x 2 tiles = 16 x 16 voxels, levels 1..3:
## reed hut -> sun-baked brick house with flat roof and ladder -> courtyard house with a
## rooftop awning and a palm. Odd variants are mirrored and swap the cloth colour.

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")

const VARIANTS := 4


static func build(level: int, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m: VoxelModel
	var alt := (variant / 2) % 2 == 1
	match clampi(level, 1, 3):
		1: m = _reed_hut(alt)
		2: m = _brick_house(alt)
		_: m = _courtyard_house(alt)
	if variant % 2 == 1:
		m = m.flipped_x()
	return m


## Level 1: arched reed house (mudhif): barrel vault of reed mats between bundled pillars.
static func _reed_hut(alt: bool) -> VoxelModel:
	var m := VoxelModel.new(16, 12, 16)
	var profile: Array[int] = [4, 6, 7, 8, 8, 8, 8, 7, 6, 4]
	var x0 := 3
	var z0 := 2
	var length := 12
	for i in profile.size():
		m.box(x0 + i, 0, z0, 1, profile[i], length, P.REED)
	# pale ridge mat, darker skirt where the vault meets the ground
	m.recolor(x0 + 3, 7, z0, 4, 1, length, P.REED, P.REED_LIGHT)
	m.recolor(x0, 0, z0, 10, 1, length, P.REED, P.REED_DARK)
	# arch ribs: flush dark bands every four voxels
	for rz: int in [z0 + 3, z0 + 4, z0 + 7, z0 + 8]:
		m.recolor(x0, 0, rz, 10, 9, 1, P.REED, P.REED_DARK)
		m.recolor(x0, 0, rz, 10, 9, 1, P.REED_LIGHT, P.REED)
	# woven end walls, set in one voxel, with a doorway at the front
	for ez: int in [z0, z0 + length - 1]:
		m.recolor(x0, 0, ez, 10, 9, 1, -1, P.REED_LIGHT)
		m.recolor(x0, 0, ez, 10, 1, 1, -1, P.REED)
	Kit.door_front(m, x0 + 4, 0, z0 + length - 1, 2, 4, P.REED_DARK)
	# bundled reed pillars at the four corners, standing proud of the eaves
	for px: int in [x0 - 1, x0 + 9]:
		for pz: int in [z0 - 1, z0 + length - 1]:
			m.box(px, 0, pz, 2, 6, 2, P.REED_DARK)
			m.box(px, 2, pz, 2, 1, 2, P.TRUNK)
			m.box(px, 6, pz, 2, 1, 2, P.REED_LIGHT)
	m.speckle_all(P.REED, P.REED_LIGHT, 0.05, 31)
	# yard: jars, a reed bundle or sheaf, a mat
	Kit.jar(m, 13, 0, 9)
	if alt:
		Kit.reed_bundle(m, 0, 0, 14, 6)
		m.box(13, 0, 4, 2, 1, 4, P.REED_LIGHT)
	else:
		Kit.reed_sheaf(m, 0, 0, 5, 6)
		m.box(13, 0, 4, 2, 1, 4, P.CLOTH_OCHRE)
		m.box(13, 0, 5, 2, 1, 1, P.PLASTER_SHADE)
	return m


## Level 2: sun-baked brick house, flat parapet roof, lower annex and a ladder.
static func _brick_house(alt: bool) -> VoxelModel:
	var m := VoxelModel.new(16, 13, 16)
	# main block x 1..10, z 1..9
	m.box(1, 0, 1, 10, 8, 9, P.MUD)
	m.recolor(1, 0, 1, 10, 1, 9, P.MUD, P.MUD_DARK)
	m.recolor(1, 7, 1, 10, 1, 9, P.MUD, P.MUD_LIGHT)
	Kit.parapet(m, 1, 8, 1, 10, 9, P.MUD_LIGHT)
	m.box(2, 7, 2, 8, 1, 7, P.MUD_DARK)
	# annex x 8..14, z 10..14
	m.box(8, 0, 10, 7, 6, 5, P.MUD_LIGHT)
	m.recolor(8, 0, 10, 7, 1, 5, P.MUD_LIGHT, P.MUD)
	Kit.parapet(m, 8, 6, 10, 7, 5, P.MUD_LIGHT)
	m.box(9, 5, 11, 5, 1, 3, P.MUD)
	# door, windows, beam ends
	Kit.door_front(m, 3, 0, 9, 2, 4, P.TRUNK_DARK)
	Kit.window_front(m, 11, 2, 14, 2, 2)
	Kit.window_side(m, 1, 4, 4, 2, 2)
	Kit.window_side(m, 10, 4, 3, 2, 2)
	Kit.window_side(m, 14, 2, 12, 2, 2)
	Kit.beam_ends_front(m, 1, 6, 9, 7, 2)
	Kit.beam_ends_side(m, 1, 6, 1, 9, 2)
	Kit.beam_ends_side(m, 10, 6, 1, 9, 2)
	# ladder to the roof, roof hatch and drying mat
	Kit.ladder_front(m, 6, 0, 10, 9)
	m.box(3, 8, 3, 2, 1, 2, P.TRUNK_DARK)
	m.box(5, 8, 5, 4, 1, 3, P.CLOTH_OCHRE if alt else P.REED_LIGHT)
	Kit.jar(m, 12, 6, 11)
	# yard
	Kit.jar(m, 12, 0, 2)
	Kit.jar(m, 12, 0, 6, P.MUD, P.PLASTER_SHADE)
	Kit.bench(m, 1, 0, 11, 4)
	m.speckle_all(P.MUD, P.MUD_DARK, 0.06, 41, 2)
	m.speckle_all(P.MUD_LIGHT, P.MUD, 0.08, 43, 2)
	return m


## Level 3: two-storey courtyard house with rooftop awning and a date palm.
static func _courtyard_house(alt: bool) -> VoxelModel:
	var m := VoxelModel.new(16, 20, 16)
	var cloth := P.CLOTH_OCHRE if alt else P.CLOTH_RED
	# two-storey back wing x 1..14, z 1..7
	m.box(1, 0, 1, 14, 11, 7, P.MUD)
	m.recolor(1, 0, 1, 14, 1, 7, P.MUD, P.MUD_DARK)
	m.recolor(1, 6, 1, 14, 1, 7, P.MUD, P.PLASTER)           # plaster string course
	m.recolor(1, 10, 1, 14, 1, 7, P.MUD, P.MUD_LIGHT)
	Kit.parapet(m, 1, 11, 1, 14, 7, P.MUD_LIGHT)
	m.box(2, 10, 2, 12, 1, 5, P.MUD_DARK)
	# corner piers give the block a chamfered, fortified silhouette
	for cx: int in [1, 13]:
		for cz: int in [1, 6]:
			m.box(cx, 11, cz, 2, 2, 2, P.MUD_LIGHT)
	# side wing x 1..7, z 8..14 (one storey)
	m.box(1, 0, 8, 7, 7, 7, P.MUD_LIGHT)
	m.recolor(1, 0, 8, 7, 1, 7, P.MUD_LIGHT, P.MUD)
	Kit.parapet(m, 1, 7, 8, 7, 7, P.MUD_LIGHT)
	m.box(2, 6, 8, 5, 1, 6, P.MUD)
	# rooftop awning on the side wing
	Kit.awning(m, 2, 7, 9, 5, 5, 4, cloth, P.PLASTER)
	# courtyard x 8..14, z 8..14: low wall with a gate gap, paving, palm
	m.box(8, 0, 8, 7, 1, 7, P.PLASTER_SHADE)
	m.speckle(8, 0, 8, 7, 1, 7, P.PLASTER_SHADE, P.MUD_LIGHT, 0.35, 47)
	m.ring(8, 1, 8, 7, 3, 7, P.MUD)
	m.carve(8, 1, 8, 7, 3, 1)                 # the house wall closes the back
	m.carve(8, 1, 9, 1, 3, 5)                 # ... and the side wing the left
	m.carve(10, 1, 14, 2, 3, 1)               # gate
	m.recolor(8, 3, 8, 7, 1, 7, P.MUD, P.MUD_LIGHT)
	Kit.palm(m, 11, 1, 10, 11, 4, 0, 5)
	Kit.jar(m, 13, 1, 9)
	# doors, windows, beams
	Kit.door_front(m, 9, 1, 7, 2, 4, P.TRUNK_DARK)
	Kit.door_front(m, 3, 0, 14, 2, 4, P.TRUNK_DARK)
	Kit.window_front(m, 12, 7, 7, 2, 2)
	Kit.window_front(m, 8, 7, 7, 2, 2)
	Kit.window_side(m, 1, 7, 3, 2, 2)
	Kit.window_side(m, 14, 7, 3, 2, 2)
	Kit.window_side(m, 14, 2, 3, 2, 2)
	Kit.window_side(m, 1, 3, 10, 2, 2)
	Kit.beam_ends_front(m, 1, 5, 14, 7, 2)
	Kit.beam_ends_side(m, 14, 9, 1, 7, 2)
	Kit.beam_ends_side(m, 1, 9, 1, 7, 2)
	# ladder from the side-wing roof to the upper roof
	Kit.ladder_front(m, 5, 7, 8, 5)
	m.speckle_all(P.MUD, P.MUD_DARK, 0.06, 53, 2)
	m.speckle_all(P.MUD_LIGHT, P.MUD, 0.07, 59, 2)
	return m
