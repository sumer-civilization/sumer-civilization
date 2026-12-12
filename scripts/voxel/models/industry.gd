extends RefCounted
## Production buildings: barley terrace, brick kiln, reed yard, bronze foundry, river quay
## (plus the reed barge that moors at it).

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")


## Irrigated Barley Terrace, 3 x 3 tiles: low mud bunds around an open plot (the soil and
## crop colour is drawn by the terrain shader, crop tufts by the building view) with an
## irrigation notch in the middle of the front bund.
static func barley_terrace(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(24, 5, 24)
	m.ring(0, 0, 0, 24, 2, 24, P.MUD_DARK, 2)
	m.ring(0, 1, 0, 24, 1, 24, P.MUD, 2)
	m.speckle(0, 1, 0, 24, 1, 24, P.MUD, P.MUD_LIGHT, 0.25, 61, 2)
	m.speckle(0, 0, 0, 24, 1, 24, P.MUD_DARK, P.MUD_DEEP, 0.15, 67, 2)
	# rounded corners: knock the outer corner voxel off, add a sturdy corner post
	for cx: int in [0, 21]:
		for cz: int in [0, 21]:
			m.box(cx, 0, cz, 3, 3, 3, P.MUD)
			m.box(cx, 2, cz, 3, 1, 3, P.MUD_LIGHT)
	for cx: int in [0, 23]:
		for cz: int in [0, 23]:
			m.carve(cx, 0, cz, 1, 3, 1)
	# irrigation notch with stone cheeks
	m.carve(10, 0, 22, 4, 2, 2)
	m.box(8, 0, 22, 2, 3, 2, P.STONE)
	m.box(14, 0, 22, 2, 3, 2, P.STONE)
	m.box(8, 2, 22, 2, 1, 2, P.STONE_DARK)
	m.box(14, 2, 22, 2, 1, 2, P.STONE_DARK)
	return m


## Brick Kiln & Clay Pit, 2 x 2 tiles: beehive kiln with fire mouth, chimney, clay pit and
## stacks of drying bricks.
static func kiln(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 18, 16)
	# beehive
	m.dome(6.0, 0, 6.0, 5.0, 9, P.MUD_DARK, 1.4)
	m.brick_courses(0, 0, 0, 12, 9, 12, P.MUD_DARK, P.MUD, 3, 1)
	m.speckle(0, 0, 0, 12, 9, 12, P.MUD_DARK, P.MUD_DEEP, 0.1, 71)
	# glowing vent on the crown
	m.box(5, 8, 5, 2, 1, 2, P.EMBER)
	# fire mouth porch at the front
	m.box(4, 0, 10, 4, 5, 2, P.MUD_LIGHT)
	m.box(4, 4, 10, 4, 1, 2, P.MUD)
	m.carve(5, 0, 11, 2, 3, 1)
	m.box(5, 0, 10, 2, 3, 1, P.EMBER)
	m.box(5, 0, 10, 2, 1, 1, P.FLAME)
	m.add_anchor(&"light", 6.0, 2.0, 13.0)
	# chimney at the back right, tied to the dome by a flue
	m.box(10, 0, 2, 3, 4, 3, P.MUD_DARK)
	m.box(11, 0, 1, 4, 5, 4, P.MUD)
	m.box(12, 5, 2, 3, 9, 3, P.MUD_DARK)
	m.brick_courses(12, 5, 2, 3, 9, 3, P.MUD_DARK, P.MUD, 3)
	m.ring(12, 14, 2, 3, 1, 3, P.MUD_LIGHT)
	m.put(13, 14, 3, P.BITUMEN)
	m.add_anchor(&"smoke", 13.5, 15.0, 3.5)
	# clay pit, front right
	m.ellipse(12.5, 0, 12.5, 3.4, 3.4, 1, P.MUD_DARK)
	m.ellipse(12.5, 0, 12.5, 2.2, 2.2, 1, P.MUD_DEEP)
	m.box(12, 0, 12, 2, 1, 1, P.TEAL_DARK)
	m.box(14, 1, 10, 2, 1, 2, P.MUD_DEEP)   # heap of dug clay
	m.box(14, 0, 9, 2, 1, 4, P.MUD_DEEP)
	# drying bricks and stacks, left side
	Kit.brick_stack(m, 0, 0, 12, 4, 3, 3, 73)
	Kit.brick_stack(m, 0, 0, 9, 2, 2, 2, 79)
	for i in 3:
		m.box(0, 0, 1 + i * 2, 2, 1, 1, P.MUD_LIGHT)
	return m


## Bitumen Seep & Reed Yard, 2 x 2 tiles: black seep pool, reed sheaves, drying rack.
static func reed_yard(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 12, 16)
	# bitumen seep
	m.ellipse(5.5, 0, 10.5, 5.4, 4.4, 1, P.MUD_DEEP)
	m.ellipse(5.5, 0, 10.5, 4.3, 3.3, 1, P.BITUMEN)
	m.speckle(0, 0, 6, 11, 1, 10, P.BITUMEN, P.BITUMEN_LIGHT, 0.2, 83)
	m.box(3, 0, 9, 2, 1, 1, P.STONE_DARK)
	# skimming pots
	Kit.jar(m, 10, 0, 13, P.BITUMEN_LIGHT, P.BITUMEN)
	Kit.jar(m, 12, 0, 11, P.BITUMEN_LIGHT, P.MUD_DARK)
	# reed shelter at the back left: woven walls, sloping roof
	m.box(1, 0, 1, 7, 4, 5, P.REED)
	m.stripes(1, 0, 1, 7, 4, 5, P.REED, P.REED_DARK, 0, 3, 1)
	Kit.door_front(m, 3, 0, 5, 2, 3)
	for i in 6:
		m.box(0, 4 + (5 - i) / 2, i, 9, 1, 1, P.REED_LIGHT if i % 2 == 0 else P.REED)
	m.box(0, 4, 5, 9, 1, 1, P.REED_DARK)
	# standing sheaves
	Kit.reed_sheaf(m, 9, 0, 0, 8)
	Kit.reed_sheaf(m, 13, 0, 1, 7)
	# drying rack on the right with stacked bundles underneath
	for px: int in [10, 15]:
		for pz: int in [5, 9]:
			m.box(px, 0, pz, 1, 5, 1, P.TRUNK_DARK)
	for i in 6:
		m.box(10 + i, 5, 5, 1, 1, 5, P.REED_LIGHT if i % 2 == 0 else P.REED)
	Kit.reed_bundle(m, 11, 0, 6, 4, P.REED_DARK)
	Kit.reed_bundle(m, 11, 2, 6, 4, P.REED)
	# live reeds fringe the seep
	Kit.stalks(m, 13, 0, 13, 3, 3, 3, 6, 0.8, 89)
	Kit.stalks(m, 0, 0, 14, 4, 2, 2, 5, 0.7, 97)
	return m


## Bronze Foundry, 2 x 2 tiles: workshop, tall furnace with glowing mouth, bellows, ingots.
static func foundry(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(16, 18, 16)
	# workshop x 1..9, z 1..9
	m.box(1, 0, 1, 9, 7, 9, P.MUD)
	m.recolor(1, 0, 1, 9, 2, 9, P.MUD, P.MUD_DARK)
	m.recolor(1, 5, 1, 9, 1, 9, P.MUD, P.BRONZE)
	Kit.parapet(m, 1, 7, 1, 9, 9, P.MUD_LIGHT)
	m.box(2, 6, 2, 7, 1, 7, P.MUD_DARK)
	m.crenellate(1, 8, 1, 9, 9, 1, P.MUD_LIGHT, 2, 3, 1)
	Kit.door_front(m, 2, 0, 9, 2, 4, P.TRUNK_DARK)
	Kit.window_side(m, 1, 3, 4, 2, 2)
	# bronze sun-disc over the door
	m.box(6, 2, 10, 2, 3, 1, P.GOLD)
	m.box(5, 3, 10, 4, 1, 1, P.GOLD)
	m.put(6, 3, 10, P.GOLD_LIGHT)
	m.put(7, 3, 10, P.GOLD_LIGHT)
	# furnace: stone base, tapering stack, bronze bands, glowing mouth and throat
	m.box(9, 0, 2, 6, 5, 7, P.STONE_DARK)
	m.speckle(9, 0, 2, 6, 5, 7, P.STONE_DARK, P.STONE, 0.25, 101, 2)
	m.box(10, 5, 3, 4, 4, 4, P.MUD_DARK)
	m.box(10, 9, 3, 4, 1, 4, P.BRONZE)
	m.box(10, 10, 3, 4, 4, 4, P.MUD_DARK)
	m.ring(10, 14, 3, 4, 1, 4, P.GOLD)
	m.box(11, 14, 4, 2, 1, 2, P.FLAME_CORE)
	m.box(9, 5, 2, 6, 1, 7, P.BRONZE)
	m.carve(11, 1, 8, 2, 3, 1)
	m.box(11, 1, 7, 2, 3, 1, P.EMBER)
	m.box(11, 1, 7, 2, 1, 1, P.FLAME_CORE)
	m.box(11, 2, 7, 2, 1, 1, P.FLAME)
	m.add_anchor(&"light", 12.0, 3.0, 11.0)
	m.add_anchor(&"smoke", 12.0, 15.0, 5.0)
	# bellows: hide bag on a timber frame with a bronze nozzle towards the mouth
	m.box(13, 0, 10, 2, 2, 4, P.TRUNK_DARK)
	m.box(13, 2, 11, 2, 1, 3, P.CLOTH_OCHRE)
	m.box(13, 1, 9, 2, 1, 1, P.BRONZE)
	# anvil stone and quench trough
	m.box(10, 0, 11, 2, 2, 2, P.STONE)
	m.box(10, 0, 14, 4, 1, 2, P.STONE_DARK)
	m.box(11, 0, 14, 2, 1, 1, P.TEAL_DARK)
	# ingot stack by the door
	m.box(2, 0, 12, 5, 1, 3, P.GOLD)
	m.box(2, 1, 12, 4, 1, 2, P.GOLD_LIGHT)
	m.box(3, 2, 12, 2, 1, 1, P.GOLD)
	m.speckle(2, 0, 12, 5, 2, 3, P.GOLD, P.BRONZE, 0.3, 103)
	m.speckle_all(P.MUD, P.MUD_DARK, 0.07, 107, 2)
	return m


## River Quay, 3 x 2 tiles (24 x 16 voxels); the long front side (+Z) faces the water.
## Stone-faced wharf with a brick deck, toll house, mooring posts, crates and a hoist.
static func quay(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(24, 14, 16)
	# wharf deck x 0..23, z 3..15, 3 high; ramp up from the landward side
	m.box(0, 0, 3, 24, 3, 13, P.STONE_DARK)
	m.speckle(0, 0, 3, 24, 2, 13, P.STONE_DARK, P.STONE, 0.3, 109, 2)
	m.box(0, 2, 3, 24, 1, 13, P.MUD_LIGHT)
	m.speckle(1, 2, 4, 22, 1, 11, P.MUD_LIGHT, P.MUD, 0.3, 113, 2)
	m.ring(0, 2, 3, 24, 1, 13, P.STONE)
	m.slope(9, 0, 0, 6, 3, 3, 0, P.MUD_LIGHT)
	m.box(8, 0, 0, 1, 3, 3, P.STONE_DARK)
	m.box(15, 0, 0, 1, 3, 3, P.STONE_DARK)
	# water stairs cut into the front edge
	m.carve(15, 2, 14, 4, 1, 2)
	m.carve(15, 1, 15, 4, 1, 1)
	m.box(15, 1, 14, 4, 1, 1, P.STONE)
	m.box(15, 0, 15, 4, 1, 1, P.STONE)
	# mooring posts with rope collars along the front
	for px: int in [1, 10, 21]:
		m.box(px, 3, 14, 2, 3, 2, P.TRUNK_DARK)
		m.box(px, 4, 14, 2, 1, 2, P.REED_LIGHT)
	# toll house on the deck, back left
	m.box(1, 3, 3, 8, 6, 6, P.MUD)
	m.recolor(1, 7, 3, 8, 1, 6, P.MUD, P.PLASTER)
	Kit.parapet(m, 1, 9, 3, 8, 6, P.MUD_LIGHT)
	m.box(2, 8, 4, 6, 1, 4, P.MUD_DARK)
	Kit.door_front(m, 4, 3, 8, 2, 4, P.TRUNK_DARK)
	Kit.window_side(m, 8, 5, 5, 2, 2)
	Kit.lean_to(m, 2, 3, 9, 6, 3, 5, P.CLOTH_RED, P.PLASTER)
	# cargo
	Kit.crate(m, 10, 3, 4, 3, 3, 3)
	Kit.crate(m, 13, 3, 4, 3, 2, 3)
	Kit.crate(m, 11, 6, 5, 2, 2, 2)
	Kit.jar(m, 14, 3, 8)
	Kit.jar(m, 16, 3, 9, P.MUD, P.PLASTER_SHADE)
	Kit.reed_bundle(m, 10, 3, 11, 4)
	m.box(17, 3, 4, 2, 2, 2, P.GOLD)          # copper ingots from Dilmun
	m.box(17, 5, 4, 2, 1, 1, P.BRONZE)
	Kit.jar(m, 5, 3, 13, P.BITUMEN_LIGHT, P.BITUMEN)
	# hoist: post with a jib reaching over the water
	m.box(21, 3, 6, 2, 7, 2, P.TRUNK)
	m.box(21, 9, 3, 1, 1, 12, P.TRUNK_DARK)
	m.box(21, 7, 13, 1, 2, 1, P.REED_LIGHT)
	m.box(21, 6, 13, 1, 1, 1, P.BRONZE)
	m.box(21, 8, 3, 1, 1, 1, P.STONE_DARK)
	m.speckle_all(P.MUD, P.MUD_DARK, 0.06, 127, 2)
	return m


## Reed barge (prop, floats beside the quay): bitumen-sealed hull, upturned reed prow and
## stern, cargo amidships. 22 long (X, bow at -X) x 8 wide; the waterline is one voxel above
## y = 0. Variants 0 / 1 differ in cargo; 2 / 3 are the same boats with a crew aboard.
static func barge(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(22, 12, 8)
	# hull: three stacked ellipses, hollowed deck
	m.ellipse(11.0, 0, 4.0, 8.5, 2.6, 1, P.BITUMEN)
	m.ellipse(11.0, 1, 4.0, 9.6, 3.4, 1, P.BITUMEN_LIGHT)
	m.ellipse(11.0, 2, 4.0, 10.4, 3.9, 1, P.REED_DARK)
	m.ellipse(11.0, 2, 4.0, 8.6, 2.6, 1, P.REED)
	# upturned bundled prow and stern
	for sign_x: int in [0, 1]:
		var bx := 0 if sign_x == 0 else 20
		var step := 1 if sign_x == 0 else -1
		m.box(bx, 2, 3, 2, 2, 2, P.REED_DARK)
		m.box(bx, 4, 3, 2, 2, 2, P.REED)
		m.box(bx + step, 3, 3, 2, 1, 2, P.REED_DARK)
		m.box(bx, 6, 3, 2, 1, 2, P.REED_LIGHT)
		m.box(bx, 5, 3, 2, 1, 2, P.REED_DARK)
	# cargo
	if variant % 2 == 0:
		Kit.crate(m, 6, 3, 2, 3, 2, 4)
		m.box(10, 3, 2, 3, 2, 2, P.GOLD)
		m.box(10, 3, 4, 3, 1, 2, P.BRONZE)
		Kit.jar(m, 14, 3, 3)
	else:
		Kit.reed_bundle(m, 5, 3, 2, 6)
		Kit.reed_bundle(m, 5, 3, 4, 6, P.REED_LIGHT)
		Kit.jar(m, 12, 3, 2)
		Kit.jar(m, 14, 3, 4, P.MUD, P.PLASTER_SHADE)
	# steering oar
	m.box(17, 3, 6, 1, 3, 1, P.TRUNK_DARK)
	m.box(18, 2, 7, 3, 1, 1, P.TRUNK)
	if variant >= 2:
		# crew (river traffic): a punter standing aft with his pole, a boy squatting in the bow
		m.box(16, 3, 2, 2, 2, 1, P.MUD_DARK)
		m.box(16, 3, 4, 2, 2, 1, P.MUD_DARK)
		m.box(16, 5, 2, 2, 3, 3, P.CLOTH_OCHRE if variant == 2 else P.PLASTER)
		m.box(16, 8, 2, 2, 1, 3, P.MUD_DARK)
		m.box(16, 9, 2, 2, 1, 3, P.BITUMEN)
		m.box(15, 6, 1, 1, 1, 2, P.MUD_DARK)
		m.box(14, 1, 1, 1, 11, 1, P.TRUNK)
		m.box(3, 3, 3, 2, 2, 2, P.PLASTER_SHADE if variant == 2 else P.CLOTH_OCHRE)
		m.box(3, 5, 3, 2, 1, 2, P.MUD_DARK)
		m.box(3, 6, 3, 2, 1, 2, P.BITUMEN)
	return m
