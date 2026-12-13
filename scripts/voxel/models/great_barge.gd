extends RefCounted
## Ziusudra's Great Barge (the Ark), 6 x 3 tiles = 48 x 24 voxels: a monumental reed-and-cedar
## hull sealed with black bitumen on a timber slipway. The long front side (+Z) faces the
## river, the gangway climbs from the landward side (-Z).
##
## The default model holds slipway and ship together, so the construction clip reveals it
## bottom-up: sleepers and shores, the bitumen hull, the reed gunwale and the upturned ends,
## then three decks and the brazier shrine. States &"slipway" and &"hull" return the two
## halves separately (the building view floats the hull when the Deluge reaches it).

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Kit := preload("res://scripts/voxel/models/kit.gd")

const LENGTH := 48
const WIDTH := 24
const HEIGHT := 32
const KEEL_Y := 2          ## the hull rests on the cradle this high above the ground
const DECK_Y := 12         ## main deck (top of the hull)
## Height of the floating waterline above the keel, in voxels (a flat, shallow hull).
const DRAFT := 3


static func build(_level: int = 1, _variant: int = 0, state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(LENGTH, HEIGHT, WIDTH)
	if state != &"hull":
		_slipway(m)
	if state != &"slipway":
		_hull(m)
	return m


static func _slipway(m: VoxelModel) -> void:
	# sleepers across the slip, running down to the water side
	for x in range(3, 45, 5):
		m.box(x, 0, 1, 2, 1, 23, P.TRUNK_DARK)
		m.box(x, 1, 6, 2, 1, 12, P.TRUNK)
	# launching rails under the keel
	m.box(2, 0, 10, 44, 1, 1, P.TRUNK)
	m.box(2, 0, 13, 44, 1, 1, P.TRUNK)
	# shores propping the hull on both sides
	for x: int in [6, 15, 24, 32, 41]:
		for z: int in [2, 21]:
			m.box(x, 0, z, 1, 9, 1, P.TRUNK)
			m.box(x, 8, mini(z, z + (1 if z < 12 else -2)), 1, 1, 3, P.TRUNK_DARK)
	# gangway from the landward side
	m.stairs(21, 0, 0, 5, DECK_Y, 5, 0, P.TRUNK, P.TRUNK_DARK)
	m.box(20, 0, 0, 1, DECK_Y + 2, 1, P.TRUNK_DARK)
	m.box(26, 0, 0, 1, DECK_Y + 2, 1, P.TRUNK_DARK)
	# shipwrights' stores: cedar logs, reed bundles, bitumen pots
	m.box(33, 0, 0, 9, 1, 3, P.TRUNK)
	m.box(34, 1, 0, 7, 1, 2, P.TRUNK)
	m.box(35, 2, 0, 5, 1, 1, P.TRUNK_DARK)
	Kit.reed_bundle(m, 4, 0, 0, 7)
	Kit.reed_bundle(m, 5, 2, 0, 6, P.REED_LIGHT)
	Kit.reed_sheaf(m, 12, 0, 0, 7)
	Kit.jar(m, 28, 0, 0, P.BITUMEN_LIGHT, P.BITUMEN)
	Kit.jar(m, 30, 0, 1, P.BITUMEN_LIGHT, P.BITUMEN)
	m.box(44, 0, 20, 3, 1, 3, P.BITUMEN)                      # spilled pitch
	m.box(0, 0, 21, 3, 2, 2, P.STONE_DARK)                    # mooring stone


static func _hull(m: VoxelModel) -> void:
	var cx := LENGTH * 0.5
	var cz := WIDTH * 0.5
	var sides := DECK_Y - KEEL_Y
	# bitumen-black hull flaring up from the keel, bound with a reed gunwale
	for i in sides:
		var t := sqrt(float(i) / float(sides - 1))
		var rx := lerpf(16.5, 21.6, t)
		var rz := lerpf(4.2, 8.6, t)
		var c := P.BITUMEN
		if i == sides - 3:
			c = P.REED_DARK
		elif i >= sides - 2:
			c = P.REED
		m.ellipse(cx, KEEL_Y + i, cz, rx, rz, 1, c)
	m.speckle(0, KEEL_Y, 0, LENGTH, sides - 3, WIDTH, P.BITUMEN, P.BITUMEN_LIGHT, 0.16, 293, 2)
	m.stripes(0, DECK_Y - 2, 0, LENGTH, 2, WIDTH, P.REED, P.REED_DARK, 0, 4, 1)
	# cedar deck inside a low reed bulwark
	m.ellipse(cx, DECK_Y - 1, cz, 20.4, 7.4, 1, P.TRUNK)
	m.stripes(0, DECK_Y - 1, 0, LENGTH, 1, WIDTH, P.TRUNK, P.TRUNK_DARK, 2, 4, 1)
	m.ellipse(cx, DECK_Y, cz, 21.6, 8.6, 1, P.REED_LIGHT)
	for zz in WIDTH:
		for xx in LENGTH:
			if m.at(xx, DECK_Y, zz) != 0 and m.at(xx, DECK_Y - 1, zz) != P.REED:
				m.put(xx, DECK_Y, zz, 0)
	# upturned bundled ends, lashed every third course, gilded finials
	for y in range(DECK_Y - 4, 25):
		var k := float(y - (DECK_Y - 4)) / float(24 - (DECK_Y - 4))
		var x := 1 + int(round(k * k * 4.0))
		var depth := 6 if k < 0.35 else (4 if k < 0.8 else 2)
		var width := 4 if k < 0.5 else 3
		var c := P.REED if y % 3 != 0 else P.REED_DARK
		if y < DECK_Y - 2:
			c = P.BITUMEN
		m.box(x, y, int(cz) - depth / 2, width, 1, depth, c)
	m.box(5, 25, int(cz) - 1, 3, 1, 2, P.GOLD)
	m.box(6, 26, int(cz) - 1, 2, 1, 2, P.GOLD_LIGHT)
	m.mirror_x()

	# --- three decks amidships -------------------------------------------------------
	_deck(m, 11, DECK_Y, 6, 26, 5, 12, 311)
	_deck(m, 15, DECK_Y + 6, 8, 18, 4, 8, 313)
	# shrine deck: lime-plastered cabin, lapis frieze, gold cornice, fire bowl
	var sy := DECK_Y + 11
	m.box(20, sy, 9, 8, 3, 6, P.PLASTER)
	m.recolor(20, sy + 1, 9, 8, 1, 6, P.PLASTER, P.LAPIS)
	m.box(22, sy, 14, 4, 2, 1, P.BITUMEN_LIGHT)
	m.box(19, sy + 3, 8, 10, 1, 8, P.GOLD)
	m.box(20, sy + 3, 9, 8, 1, 6, P.TRUNK_DARK)
	Kit.brazier(m, 23, sy + 4, 11, 1, P.STONE_DARK)
	m.add_anchor(&"light", 24.0, float(sy + 7), 12.0)
	# stern steering oars and a deck cargo of jars, crates and penned animals
	for z: int in [5, 18]:
		m.box(40, DECK_Y + 1, z, 6, 1, 1, P.TRUNK_DARK)
		m.box(45, DECK_Y - 2, z, 1, 3, 1, P.TRUNK)
	Kit.jar(m, 6, DECK_Y, 9)
	Kit.jar(m, 6, DECK_Y, 13, P.MUD, P.PLASTER_SHADE)
	Kit.crate(m, 8, DECK_Y, 10, 2, 2, 3)
	Kit.crate(m, 38, DECK_Y, 9, 3, 2, 3)
	Kit.reed_bundle(m, 38, DECK_Y, 13, 4)
	# penned animals on the first roof: onagers and sheep
	var roof := DECK_Y + 6
	m.ring(33, roof, 8, 4, 1, 8, P.TRUNK_DARK)
	m.box(34, roof, 9, 2, 2, 3, P.STONE)
	m.put(35, roof + 2, 9, P.STONE_DARK)
	m.box(34, roof, 13, 2, 1, 2, P.PLASTER)
	m.put(34, roof + 1, 13, P.PLASTER_SHADE)
	# a date palm seedling in a tub: the seed of all living things
	m.box(12, roof, 11, 2, 1, 2, P.MUD_DARK)
	m.box(12, roof + 1, 11, 1, 2, 1, P.TRUNK)
	m.box(11, roof + 3, 10, 3, 1, 3, P.GREEN)
	m.put(12, roof + 4, 11, P.GREEN_LIGHT)


## One deckhouse: pitch-black sill, reed-mat walls between cedar posts, a row of windows
## and a planked roof with a darker edge that overhangs by one voxel.
static func _deck(m: VoxelModel, x: int, y: int, z: int, w: int, h: int, d: int, seed_value: int) -> void:
	m.box(x, y, z, w, h, d, P.REED_LIGHT)
	m.recolor(x, y, z, w, 1, d, P.REED_LIGHT, P.BITUMEN)
	m.stripes(x, y + 1, z, w, h - 1, d, P.REED_LIGHT, P.TRUNK, 0, 5, 1)
	m.recolor(x, y + 1, z + 1, w, h - 1, d - 2, P.TRUNK, P.REED_LIGHT)
	for cz: int in [z, z + d - 1]:
		m.recolor(x, y + 1, cz, w, h - 1, 1, P.REED_LIGHT, P.REED)
		m.recolor(x, y + 1, cz, 1, h - 1, 1, -1, P.TRUNK)
		m.recolor(x + w - 1, y + 1, cz, 1, h - 1, 1, -1, P.TRUNK)
	m.speckle(x, y + 1, z, w, h - 1, d, P.REED, P.REED_LIGHT, 0.2, seed_value)
	# windows along both long sides, a door in the landward wall
	for wx in range(x + 2, x + w - 2, 5):
		m.box(wx, y + h - 3, z + d - 1, 2, 1, 1, P.WINDOW)
		m.box(wx, y + h - 3, z, 2, 1, 1, P.WINDOW)
	m.box(x + w / 2 - 1, y + 1, z, 2, h - 2, 1, P.BITUMEN_LIGHT)
	m.box(x + w - 1, y + 2, z + d / 2 - 1, 1, 1, 2, P.WINDOW)
	m.box(x, y + 2, z + d / 2 - 1, 1, 1, 2, P.WINDOW)
	# roof
	m.box(x - 1, y + h, z - 1, w + 2, 1, d + 2, P.TRUNK)
	m.ring(x - 1, y + h, z - 1, w + 2, 1, d + 2, P.TRUNK_DARK)
	m.stripes(x, y + h, z, w, 1, d, P.TRUNK, P.TRUNK_DARK, 0, 6, 1)
