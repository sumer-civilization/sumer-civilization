extends RefCounted
## Storage buildings: the Granary (barley store).

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")


## Granary, 2 x 2 tiles: three beehive mudbrick silos of different sizes on a paved yard,
## a ladder to the filling hatch of the biggest one, grain jars, sacks and a threshed heap.
static func granary(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 16, 16)
	# paved yard with chamfered corners
	m.box(0, 0, 0, 16, 1, 16, P.PLASTER_SHADE)
	for cx: int in [0, 15]:
		for cz: int in [0, 15]:
			m.carve(cx, 0, cz, 1, 1, 1)
	m.speckle(0, 0, 0, 16, 1, 16, P.PLASTER_SHADE, P.MUD_LIGHT, 0.4, 271, 2)
	m.ring(0, 0, 0, 16, 1, 16, P.MUD)
	for cx: int in [0, 15]:
		for cz: int in [0, 15]:
			m.carve(cx, 0, cz, 1, 1, 1)
	_silo(m, 5.5, 5.5, 4.7, 12, 277)
	_silo(m, 12.0, 4.5, 3.4, 9, 281)
	_silo(m, 12.0, 11.5, 2.9, 7, 283)
	# ladder up the big silo to its filling hatch
	Kit.ladder_front(m, 4, 1, 10, 8)
	m.box(4, 9, 8, 2, 2, 1, P.BITUMEN_LIGHT)
	m.box(3, 9, 9, 4, 1, 1, P.TRUNK_DARK)
	# low doors for drawing grain
	m.box(11, 1, 14, 2, 2, 1, P.BITUMEN_LIGHT)
	m.box(8, 1, 3, 1, 2, 2, P.BITUMEN_LIGHT)
	# yard: grain jars, sacks, a threshed heap on a reed mat
	Kit.jar(m, 0, 1, 11)
	Kit.jar(m, 1, 1, 13, P.MUD, P.PLASTER_SHADE)
	m.box(2, 1, 12, 1, 1, 1, P.GOLD_LIGHT)
	m.box(6, 1, 12, 4, 1, 3, P.REED_LIGHT)
	m.box(7, 1, 12, 2, 2, 2, P.GOLD_LIGHT)
	m.box(6, 2, 13, 3, 1, 2, P.GOLD_LIGHT)
	m.put(7, 3, 13, P.GOLD)
	m.box(3, 1, 14, 2, 2, 2, P.CLOTH_OCHRE)
	m.box(3, 3, 14, 2, 1, 1, P.CLOTH_OCHRE)
	m.put(4, 3, 15, P.REED_DARK)
	return m


## One beehive silo: corbelled mudbrick dome with darker brick courses, a pale lime-washed
## shoulder and a capped vent on the crown.
static func _silo(m: VoxelModel, cx: float, cz: float, radius: float, h: int, seed_value: int) -> void:
	var x := int(floor(cx - radius)) - 1
	var z := int(floor(cz - radius)) - 1
	var span := int(ceil(radius * 2.0)) + 3
	m.dome(cx, 1, cz, radius, h, P.MUD_LIGHT, 1.7)
	m.brick_courses(x, 1, z, span, h, span, P.MUD_LIGHT, P.MUD, 3, 1)
	m.recolor(x, 1, z, span, 1, span, -1, P.MUD_DARK)
	m.recolor(x, h - 1, z, span, 2, span, P.MUD_LIGHT, P.PLASTER_SHADE)
	m.recolor(x, h - 1, z, span, 2, span, P.MUD, P.PLASTER_SHADE)
	m.speckle(x, 2, z, span, h - 3, span, P.MUD_LIGHT, P.MUD, 0.08, seed_value)
	m.box(int(floor(cx - 0.5)), h + 1, int(floor(cz - 0.5)), 1, 1, 1, P.MUD_DARK)
