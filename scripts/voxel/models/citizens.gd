extends RefCounted
## Living micro-citizens (GDD 2.2 / 5.3): chunky voxel villagers, the spearman of the
## garrison and the Kunga battle-cart.
##
## Citizens and spearmen are authored as *parts* on one small shared grid so the citizen
## mesh (scripts/voxel/citizen_mesh.gd) can animate the legs and switch carried items and
## body variants per MultiMesh instance:
##
##   { "model": VoxelModel,          voxels of this part
##     "group": Group.*,             animation group (body / left leg / right leg / item)
##     "carry": Carry.* (0 = any),   only drawn while the instance carries this item
##     "variants": bitmask (0 = any) only drawn for these body variants
##     "tint": 0 | 1 }               1 = white cloth multiplied by the instance tint
##
## The body is 3 voxels wide, 2 deep and 7 tall (legs 2, tunic 3, head 2) and faces +Z.
## `citizen()` / `spearman()` flatten the parts into an ordinary static model for the
## registry, the gallery and props such as the crewed barge.

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")

enum Group { BODY = 0, LEG_LEFT = 1, LEG_RIGHT = 2, ITEM = 3 }
enum Carry { NONE = 0, SHEAF = 1, BRICKS = 2, JAR = 3, REEDS = 4, TABLET = 5, BASKET = 6, TOOL = 7 }
## Body variants: villager, woman (long dress, braid), labourer (bare chest, kilt),
## scribe / priest (long robe, shaven head).
enum Body { VILLAGER = 0, WOMAN = 1, LABOURER = 2, ROBED = 3 }

const CARRY_COUNT := 8
const BODY_VARIANTS := 4
const CARRY_NAMES: Array[String] = ["none", "sheaf", "bricks", "jar", "reeds", "tablet", "basket", "tool"]

## Part grid and the point of it that stands on the instance origin (centre of the feet).
const GRID := Vector3i(9, 14, 10)
const PIVOT := Vector3(4.5, 0.0, 5.0)
## Voxel height of the hip joint the legs swing around.
const HIP_Y := 2.0
## Standing height of a citizen in voxels.
const HEIGHT := 7

const SKIN := P.MUD_DARK
const HAIR := P.BITUMEN
const CLOTH := P.WHITE

# body occupies x 3..5, z 4..5; the back is z = 3, the front z = 6
const X0 := 3
const Z0 := 4


static func _part(group: int, carry: int = 0, variants: int = 0, tint: int = 0) -> Dictionary:
	return {"model": VoxelModel.new(GRID.x, GRID.y, GRID.z), "group": group, "carry": carry, "variants": variants, "tint": tint}


static func _mask(variants: Array) -> int:
	var mask := 0
	for v: int in variants:
		mask |= 1 << v
	return mask


## Parts of the villager mesh: every body variant and every carried item.
static func citizen_parts() -> Array:
	var parts: Array = []
	var short_legs := _mask([Body.WOMAN, Body.ROBED])
	var long_legs := _mask([Body.VILLAGER, Body.LABOURER])
	# legs: bare to the knee for kilts, only the feet show under a long dress
	for side in 2:
		var lx := X0 if side == 0 else X0 + 2
		var group := Group.LEG_LEFT if side == 0 else Group.LEG_RIGHT
		var leg := _part(group, 0, long_legs)
		leg["model"].box(lx, 0, Z0, 1, 2, 2, SKIN)
		parts.append(leg)
		var foot := _part(group, 0, short_legs)
		foot["model"].box(lx, 0, Z0, 1, 1, 2, SKIN)
		parts.append(foot)
	# hem of the long dress / robe
	var skirt := _part(Group.BODY, 0, short_legs, 1)
	skirt["model"].box(X0, 1, Z0, 3, 1, 2, CLOTH)
	parts.append(skirt)
	# kilt (everyone) and the upper tunic
	var kilt := _part(Group.BODY, 0, 0, 1)
	kilt["model"].box(X0, 2, Z0, 3, 1, 2, CLOTH)
	parts.append(kilt)
	var tunic := _part(Group.BODY, 0, _mask([Body.VILLAGER, Body.WOMAN, Body.ROBED]), 1)
	tunic["model"].box(X0, 3, Z0, 3, 2, 2, CLOTH)
	parts.append(tunic)
	var chest := _part(Group.BODY, 0, _mask([Body.LABOURER]))
	chest["model"].box(X0, 3, Z0, 3, 2, 2, SKIN)
	chest["model"].put(X0 + 1, 3, Z0 + 1, P.MUD_DEEP)       # belt knot
	parts.append(chest)
	# arms and head
	var body := _part(Group.BODY)
	body["model"].box(X0 - 1, 3, Z0 + 1, 1, 2, 1, SKIN)
	body["model"].box(X0 + 3, 3, Z0 + 1, 1, 2, 1, SKIN)
	body["model"].box(X0, 5, Z0, 3, 1, 2, SKIN)
	parts.append(body)
	var hair := _part(Group.BODY, 0, _mask([Body.VILLAGER, Body.WOMAN, Body.LABOURER]))
	hair["model"].box(X0, 6, Z0, 3, 1, 2, HAIR)
	parts.append(hair)
	var braid := _part(Group.BODY, 0, _mask([Body.WOMAN]))
	braid["model"].box(X0 + 1, 4, Z0 - 1, 1, 3, 1, HAIR)
	parts.append(braid)
	var shaven := _part(Group.BODY, 0, _mask([Body.ROBED]))
	shaven["model"].box(X0, 6, Z0, 3, 1, 2, SKIN)
	shaven["model"].box(X0, 4, Z0 + 2, 3, 1, 1, P.LAPIS)      # sash across the chest
	parts.append(shaven)

	# --- carried items ---------------------------------------------------------------
	# barley sheaf on the back, ears above the head
	var sheaf := _part(Group.ITEM, Carry.SHEAF)
	sheaf["model"].box(X0, 3, Z0 - 2, 3, 4, 2, P.REED_LIGHT)
	sheaf["model"].box(X0, 4, Z0 - 2, 3, 1, 2, P.REED_DARK)
	sheaf["model"].box(X0, 7, Z0 - 2, 3, 1, 2, P.GOLD_LIGHT)
	sheaf["model"].box(X0 + 1, 8, Z0 - 2, 1, 1, 2, P.GOLD)
	parts.append(sheaf)
	# stack of mudbricks on the head
	var bricks := _part(Group.ITEM, Carry.BRICKS)
	bricks["model"].box(X0, 7, Z0, 3, 1, 2, P.MUD_LIGHT)
	bricks["model"].box(X0, 8, Z0, 3, 1, 2, P.MUD)
	bricks["model"].box(X0, 9, Z0, 2, 1, 2, P.MUD_LIGHT)
	parts.append(bricks)
	# water jar on the head
	var jar := _part(Group.ITEM, Carry.JAR)
	jar["model"].box(X0, 7, Z0, 3, 2, 2, P.MUD_DEEP)
	jar["model"].box(X0, 9, Z0, 3, 1, 2, P.MUD_LIGHT)
	jar["model"].box(X0 + 1, 9, Z0, 1, 1, 2, P.TEAL)
	parts.append(jar)
	# long reed bundle on the right shoulder
	var reeds := _part(Group.ITEM, Carry.REEDS)
	reeds["model"].box(X0 + 3, 5, 1, 1, 2, 8, P.REED)
	reeds["model"].box(X0 + 3, 5, 3, 1, 2, 1, P.REED_DARK)
	reeds["model"].box(X0 + 3, 5, 6, 1, 2, 1, P.REED_DARK)
	reeds["model"].box(X0 + 3, 5, 8, 1, 2, 1, P.GREEN)
	reeds["model"].box(X0 + 3, 6, 1, 1, 1, 1, P.REED_LIGHT)
	parts.append(reeds)
	# clay tablet held out in front
	var tablet := _part(Group.ITEM, Carry.TABLET)
	tablet["model"].box(X0, 3, Z0 + 2, 3, 2, 1, P.PLASTER)
	tablet["model"].put(X0, 4, Z0 + 2, P.MUD_DARK)
	tablet["model"].put(X0 + 2, 3, Z0 + 2, P.MUD_DARK)
	parts.append(tablet)
	# reed basket of produce on the head
	var basket := _part(Group.ITEM, Carry.BASKET)
	basket["model"].box(X0, 7, Z0, 3, 2, 2, P.REED_DARK)
	basket["model"].box(X0, 8, Z0, 3, 1, 2, P.REED)
	basket["model"].box(X0, 9, Z0, 3, 1, 2, P.GREEN_LIGHT)
	basket["model"].put(X0 + 1, 9, Z0 + 1, P.CLOTH_RED)
	parts.append(basket)
	# hoe / mallet over the left shoulder
	var tool := _part(Group.ITEM, Carry.TOOL)
	tool["model"].box(X0 - 1, 5, 2, 1, 1, 5, P.TRUNK)
	tool["model"].box(X0 - 1, 4, 1, 1, 3, 1, P.BRONZE)
	parts.append(tool)
	return parts


## Parts of the garrison spearman: conical copper helmet, tall riveted body shield, spear.
## The tunic is tinted per unit type.
static func spearman_parts() -> Array:
	var parts: Array = []
	for side in 2:
		var lx := X0 if side == 0 else X0 + 2
		var leg := _part(Group.LEG_LEFT if side == 0 else Group.LEG_RIGHT)
		leg["model"].box(lx, 0, Z0, 1, 2, 2, SKIN)
		leg["model"].box(lx, 0, Z0, 1, 1, 2, P.TRUNK_DARK)      # boots
		parts.append(leg)
	var tunic := _part(Group.BODY, 0, 0, 1)
	tunic["model"].box(X0, 2, Z0, 3, 3, 2, CLOTH)
	parts.append(tunic)
	var body := _part(Group.BODY)
	var m: VoxelModel = body["model"]
	m.box(X0, 4, Z0, 3, 1, 2, P.BRONZE)                        # cuirass band
	m.box(X0 + 3, 3, Z0 + 1, 1, 2, 1, SKIN)                    # spear arm
	m.box(X0, 5, Z0, 3, 1, 2, SKIN)
	m.box(X0, 6, Z0, 3, 1, 2, P.BRONZE)                        # helmet
	m.box(X0 + 1, 7, Z0, 1, 1, 2, P.GOLD)
	# shield on the left arm, covering the front left
	m.box(X0 - 1, 1, Z0 + 2, 3, 5, 1, P.BRONZE)
	m.box(X0 - 1, 1, Z0 + 2, 3, 1, 1, P.TRUNK_DARK)
	m.box(X0 - 1, 5, Z0 + 2, 3, 1, 1, P.GOLD)
	m.put(X0, 3, Z0 + 2, P.GOLD_LIGHT)
	# spear in the right hand
	m.box(X0 + 3, 0, Z0 + 2, 1, 11, 1, P.TRUNK)
	m.box(X0 + 3, 11, Z0 + 2, 1, 2, 1, P.GOLD_LIGHT)
	parts.append(body)
	return parts


## Flattens parts into one static model. `tint_color` replaces the tintable white cloth.
static func flatten(parts: Array, variant: int, carry: int, tint_color: int) -> VoxelModel:
	var out := VoxelModel.new(GRID.x, GRID.y, GRID.z)
	for part: Dictionary in parts:
		var mask: int = part["variants"]
		if mask != 0 and (mask & (1 << variant)) == 0:
			continue
		if int(part["carry"]) != 0 and int(part["carry"]) != carry:
			continue
		var m: VoxelModel = part["model"]
		if int(part["tint"]) == 1:
			m = m.duplicate_model()
			m.recolor(0, 0, 0, m.sx, m.sy, m.sz, CLOTH, tint_color)
		out.stamp(m)
	return out


## Static villager: `level` = Carry id, `variant` = Body variant.
static func citizen(level: int = 0, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var cloth: Array[int] = [P.CLOTH_OCHRE, P.PLASTER, P.MUD_LIGHT, P.LAPIS]
	var v := posmod(variant, BODY_VARIANTS)
	return flatten(citizen_parts(), v, clampi(level, 0, CARRY_COUNT - 1), cloth[v])


## Static spearman (variant picks the tunic colour).
static func spearman(_level: int = 1, variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var cloth: Array[int] = [P.CLOTH_RED, P.CLOTH_OCHRE, P.LAPIS]
	return flatten(spearman_parts(), 0, 0, cloth[posmod(variant, cloth.size())])


## Kunga battle-cart (prop): four solid wheels, high bronze-faced front, a driver with a
## javelin quiver and a pair of onagers. 26 long (X, team at +X) x 10 wide.
static func battle_cart(_level: int = 1, _variant: int = 0, _state: StringName = &"") -> VoxelModel:
	var m := VoxelModel.new(26, 13, 10)
	# wheels: solid three-plank discs
	for wx: int in [1, 7]:
		for wz: int in [1, 8]:
			m.box(wx, 0, wz, 4, 4, 1, P.TRUNK_DARK)
			m.carve(wx, 0, wz, 1, 1, 1)
			m.carve(wx + 3, 0, wz, 1, 1, 1)
			m.carve(wx, 3, wz, 1, 1, 1)
			m.carve(wx + 3, 3, wz, 1, 1, 1)
			m.box(wx + 1, 1, wz, 2, 2, 1, P.TRUNK)
		m.box(wx + 1, 1, 2, 2, 1, 6, P.TRUNK_DARK)             # axle
	# bed and side rails
	m.box(1, 3, 2, 11, 1, 6, P.TRUNK)
	m.box(1, 4, 2, 9, 2, 1, P.TRUNK_DARK)
	m.box(1, 4, 7, 9, 2, 1, P.TRUNK_DARK)
	m.box(1, 4, 2, 1, 1, 6, P.TRUNK_DARK)
	# high front shield faced with bronze, gold bosses
	m.box(10, 4, 2, 2, 5, 6, P.TRUNK)
	m.box(11, 4, 2, 1, 5, 6, P.BRONZE)
	m.box(11, 8, 2, 1, 1, 6, P.GOLD)
	m.put(11, 6, 3, P.GOLD_LIGHT)
	m.put(11, 6, 6, P.GOLD_LIGHT)
	# javelin quiver on the front left
	m.box(9, 4, 2, 1, 4, 1, P.REED_DARK)
	m.box(9, 8, 2, 1, 3, 1, P.TRUNK)
	m.put(9, 11, 2, P.GOLD_LIGHT)
	m.put(8, 8, 2, P.TRUNK)
	m.put(8, 9, 2, P.GOLD_LIGHT)
	# driver
	m.box(5, 4, 4, 2, 2, 2, P.MUD_DARK)
	m.box(5, 6, 4, 2, 3, 2, P.CLOTH_RED)
	m.box(5, 8, 4, 2, 1, 2, P.BRONZE)
	m.box(5, 9, 4, 2, 1, 2, P.MUD_DARK)
	m.box(5, 10, 4, 2, 1, 2, P.BRONZE)
	m.put(6, 11, 4, P.GOLD)
	m.box(7, 7, 4, 3, 1, 1, P.MUD_DARK)                       # arms on the reins
	# draught pole, yoke and reins
	m.box(12, 4, 4, 9, 1, 2, P.TRUNK_DARK)
	m.box(20, 5, 1, 1, 1, 8, P.TRUNK)
	m.box(12, 7, 4, 8, 1, 1, P.REED_DARK)
	# the team: two onagers
	for oz: int in [1, 6]:
		m.box(15, 3, oz, 7, 3, 3, P.STONE)
		m.box(15, 5, oz, 7, 1, 3, P.STONE_DARK)
		for lx: int in [15, 21]:
			m.box(lx, 0, oz, 1, 3, 1, P.STONE_DARK)
			m.box(lx, 0, oz + 2, 1, 3, 1, P.STONE_DARK)
		m.box(21, 5, oz, 2, 3, 3, P.STONE)                     # neck
		m.box(22, 7, oz, 3, 2, 3, P.STONE)                     # head
		m.box(24, 7, oz, 1, 1, 3, P.PLASTER_SHADE)             # muzzle
		m.put(22, 9, oz, P.STONE_DARK)                         # ears
		m.put(22, 9, oz + 2, P.STONE_DARK)
		m.box(20, 6, oz + 1, 2, 2, 1, P.BITUMEN_LIGHT)         # mane
		m.box(14, 4, oz + 1, 1, 2, 1, P.BITUMEN_LIGHT)         # tail
		m.box(18, 3, oz, 1, 3, 3, P.CLOTH_RED)                 # harness girth
		m.put(18, 6, oz + 1, P.GOLD)
	return m
