extends RefCounted
## Civic and sacred buildings: Edubba (tablet house), Temple Infirmary, Brewery & Festival
## Plaza.

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")


## Edubba, 2 x 2 tiles: lapis-trimmed scribe school, U-shaped around a courtyard with tablet
## shelves and a lecture stele.
static func edubba(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 15, 16)
	# main hall x 1..14, z 1..7
	m.box(1, 0, 1, 14, 9, 7, P.MUD_LIGHT)
	m.recolor(1, 0, 1, 14, 1, 7, P.MUD_LIGHT, P.MUD)
	m.recolor(1, 7, 1, 14, 1, 7, P.MUD_LIGHT, P.LAPIS)         # glazed frieze
	m.recolor(1, 8, 1, 14, 1, 7, P.MUD_LIGHT, P.PLASTER)
	m.crenellate(1, 9, 1, 14, 7, 1, P.PLASTER, 2, 2, 1)
	m.box(2, 8, 2, 12, 1, 5, P.MUD)
	# corner piers
	for cx: int in [1, 13]:
		for cz: int in [1, 6]:
			m.box(cx, 0, cz, 2, 10, 2, P.MUD)
			m.box(cx, 7, cz, 2, 1, 2, P.LAPIS_DARK)
			m.box(cx, 10, cz, 2, 1, 2, P.LAPIS)
	# wings x 1..4 and x 11..14, z 8..14
	for wx: int in [1, 11]:
		m.box(wx, 0, 8, 4, 6, 7, P.MUD_LIGHT)
		m.recolor(wx, 0, 8, 4, 1, 7, P.MUD_LIGHT, P.MUD)
		m.recolor(wx, 5, 8, 4, 1, 7, P.MUD_LIGHT, P.LAPIS)
		Kit.parapet(m, wx, 6, 8, 4, 7, P.PLASTER)
		m.box(wx + 1, 5, 8, 2, 1, 6, P.MUD)
		Kit.window_front(m, wx + 1, 2, 14, 2, 2)
	# courtyard x 5..10, z 8..15: paving, lapis-framed great door
	m.box(5, 0, 8, 6, 1, 8, P.PLASTER_SHADE)
	m.speckle(5, 0, 8, 6, 1, 8, P.PLASTER_SHADE, P.MUD_LIGHT, 0.3, 131, 2)
	Kit.door_front(m, 7, 1, 7, 2, 4, P.LAPIS_DARK)
	m.box(6, 6, 7, 4, 1, 1, P.GOLD)                             # gilded lintel
	# tablet shelves along the wings' inner walls
	for sx_: int in [5, 10]:
		for i in 3:
			m.box(sx_, 1 + i * 2, 9, 1, 1, 5, P.TRUNK_DARK)
		for zz in range(9, 14):
			m.put(sx_, 2, zz, P.MUD if zz % 2 == 0 else P.PLASTER_SHADE)
			m.put(sx_, 4, zz, P.PLASTER_SHADE if zz % 2 == 0 else P.MUD_LIGHT)
	# lecture stele and scribe benches
	m.box(7, 1, 12, 2, 3, 1, P.PLASTER)
	m.box(7, 3, 12, 2, 1, 1, P.LAPIS)
	m.box(7, 1, 14, 2, 1, 1, P.TRUNK)
	m.speckle_all(P.MUD_LIGHT, P.MUD, 0.07, 137, 2)
	return m


## Temple Infirmary, 2 x 2 tiles: small white-plastered temple with a teal band (Enki's
## healing waters), a purification basin and a walled herb garden.
static func infirmary(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 16, 16)
	# plinth and cella x 1..10, z 1..10
	m.box(0, 0, 0, 12, 1, 13, P.PLASTER_SHADE)
	m.box(1, 1, 1, 10, 9, 10, P.PLASTER)
	# engaged pilasters stand one voxel proud of the walls
	for i: int in [1, 9]:
		m.box(i, 1, 11, 2, 8, 1, P.PLASTER_SHADE)
		m.box(i, 1, 0, 2, 8, 1, P.PLASTER_SHADE)
	for i: int in [1, 5, 9]:
		m.box(0, 1, i, 1, 8, 2, P.PLASTER_SHADE)
		m.box(11, 1, i, 1, 8, 2, P.PLASTER_SHADE)
	m.recolor(1, 8, 1, 10, 1, 10, P.PLASTER, P.TEAL)
	m.recolor(1, 1, 1, 10, 1, 10, P.PLASTER, P.PLASTER_SHADE)
	m.crenellate(1, 10, 1, 10, 10, 1, P.PLASTER, 2, 2, 1)
	m.box(2, 9, 2, 8, 1, 8, P.PLASTER_SHADE)
	# teal-glazed lantern dome on the roof
	m.box(4, 10, 4, 4, 1, 4, P.PLASTER)
	m.dome(6.0, 11, 6.0, 2.4, 3, P.TEAL, 1.0)
	m.box(5, 14, 5, 2, 1, 2, P.GOLD)
	# door with steps and gilded lintel
	Kit.door_front(m, 5, 1, 10, 2, 5, P.TEAL_DARK)
	m.box(4, 7, 10, 4, 1, 1, P.GOLD)
	m.box(4, 0, 13, 4, 1, 1, P.PLASTER_SHADE)
	Kit.window_side(m, 10, 4, 5, 2, 3)
	Kit.window_side(m, 1, 4, 5, 2, 3)
	# purification basin by the steps
	m.box(0, 0, 13, 4, 2, 3, P.STONE)
	m.box(1, 1, 14, 2, 1, 1, P.TEAL)
	m.add_anchor(&"light", 6.0, 4.0, 13.0)
	# herb garden on the right: low wall, soil beds, rows of herbs
	m.box(12, 0, 1, 4, 1, 14, P.MUD_DEEP)
	m.ring(12, 0, 0, 4, 2, 16, P.MUD)
	m.carve(12, 1, 15, 2, 1, 1)
	m.recolor(12, 1, 0, 4, 1, 16, P.MUD, P.MUD_LIGHT)
	for row in 4:
		var z := 2 + row * 3
		Kit.stalks(m, 13, 1, z, 2, 2, 1, 3, 0.9, 139 + row, P.GREEN_DARK, P.GREEN, P.GREEN_LIGHT if row % 2 == 0 else P.CLOTH_RED)
	# medicinal shrubs by the path
	Kit.stalks(m, 8, 0, 14, 3, 2, 1, 2, 0.8, 151)
	return m


## Brewery & Festival Plaza, 3 x 3 tiles: brew house with vent, a row of big beer vats and
## an open paved plaza with awnings, benches and a festival brazier.
static func brewery(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(24, 16, 24)
	# plaza paving (inset one voxel, chamfered corners)
	m.box(1, 0, 1, 22, 1, 22, P.PLASTER_SHADE)
	for cx: int in [1, 22]:
		for cz: int in [1, 22]:
			m.carve(cx, 0, cz, 1, 1, 1)
	m.speckle(1, 0, 1, 22, 1, 22, P.PLASTER_SHADE, P.MUD_LIGHT, 0.4, 157, 2)
	m.ring(1, 0, 1, 22, 1, 22, P.MUD)
	# brew house x 1..12, z 1..9
	m.box(1, 0, 1, 12, 9, 9, P.MUD)
	m.recolor(1, 0, 1, 12, 2, 9, P.MUD, P.MUD_DARK)
	m.recolor(1, 6, 1, 12, 1, 9, P.MUD, P.CLOTH_OCHRE)
	m.recolor(1, 8, 1, 12, 1, 9, P.MUD, P.MUD_LIGHT)
	Kit.parapet(m, 1, 9, 1, 12, 9, P.MUD_LIGHT)
	m.box(2, 8, 2, 10, 1, 7, P.MUD_DARK)
	Kit.door_front(m, 6, 1, 9, 2, 4, P.TRUNK_DARK)
	Kit.window_front(m, 2, 3, 9, 2, 2)
	Kit.window_front(m, 10, 3, 9, 2, 2)
	Kit.window_side(m, 12, 3, 4, 2, 2)
	Kit.beam_ends_front(m, 1, 7, 9, 12, 2)
	# malting vent
	m.box(2, 9, 2, 3, 4, 3, P.MUD_DARK)
	m.ring(2, 13, 2, 3, 1, 3, P.MUD_LIGHT)
	m.put(3, 13, 3, P.BITUMEN)
	m.add_anchor(&"smoke", 3.5, 14.0, 3.5)
	# roof: drying grain mats
	m.box(6, 9, 3, 5, 1, 2, P.GOLD_LIGHT)
	m.box(6, 9, 6, 5, 1, 2, P.REED_LIGHT)
	# big beer vats along the back right
	Kit.vat(m, 14, 1, 2, 5, P.PLASTER)
	Kit.vat(m, 19, 1, 2, 5, P.CLOTH_OCHRE)
	Kit.vat(m, 16, 1, 7, 4, P.PLASTER)
	Kit.jar(m, 21, 1, 8)
	Kit.jar(m, 14, 1, 8, P.MUD, P.PLASTER_SHADE)
	# festival awnings
	Kit.awning(m, 15, 1, 12, 7, 6, 5, P.CLOTH_RED, P.PLASTER)
	Kit.bench(m, 16, 1, 14, 5)
	m.box(17, 3, 14, 2, 1, 2, P.MUD_DARK)       # jar on the table
	Kit.awning(m, 2, 1, 14, 6, 6, 5, P.CLOTH_OCHRE, P.LAPIS)
	Kit.bench(m, 3, 1, 16, 4)
	# benches around the festival brazier
	Kit.bench(m, 9, 1, 20, 6)
	Kit.brazier(m, 11, 1, 15, 2, P.STONE_DARK)
	m.add_anchor(&"light", 12.0, 5.0, 16.0)
	# banner poles at the plaza entrance
	for px: int in [2, 21]:
		m.box(px, 1, 21, 1, 9, 1, P.TRUNK_DARK)
		m.box(px, 7, 19, 1, 3, 2, P.LAPIS if px == 2 else P.CLOTH_RED)
		m.put(px, 10, 21, P.GOLD)
	m.speckle_all(P.MUD, P.MUD_DARK, 0.06, 163, 2)
	return m
