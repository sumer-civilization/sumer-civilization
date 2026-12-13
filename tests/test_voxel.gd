extends "res://tests/test_case.gd"
## Voxel toolkit: model primitives, mesher (culling, greedy merge, AO), model registry
## (every building id / level fits its footprint), mesh cache, rampart variants.

const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const VoxelMesher := preload("res://scripts/voxel/voxel_mesher.gd")
const VoxelLibrary := preload("res://scripts/voxel/voxel_library.gd")
const Models := preload("res://scripts/voxel/models.gd")
const Palette := preload("res://scripts/voxel/palette.gd")
const Defense := preload("res://scripts/voxel/models/defense.gd")
const GreatBarge := preload("res://scripts/voxel/models/great_barge.gd")
const Citizens := preload("res://scripts/voxel/models/citizens.gd")
const CitizenMesh := preload("res://scripts/voxel/citizen_mesh.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const BuildingView := preload("res://scripts/world/building_view.gd")
const SceneryView := preload("res://scripts/world/scenery_view.gd")


## The slice of GameSim the views rely on.
class MockSim:
	extends RefCounted
	signal building_added(b)
	signal building_changed(b)
	signal building_removed(b)
	var grid: BasinGrid = BasinGrid.new()
	var buildings: Dictionary = {}
	var next_id := 1

	func place(type: StringName, x: int, y: int, rot: int = 0) -> BuildingInstance:
		var b := BuildingInstance.new()
		b.id = next_id
		next_id += 1
		b.type = type
		b.x = x
		b.y = y
		b.rot = rot
		buildings[b.id] = b
		var r := b.rect(ContentDB.building(type))
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				grid.building[BasinGrid.idx(tx, ty)] = b.id
		building_added.emit(b)
		return b

	func remove(b: BuildingInstance) -> void:
		var r := b.rect(ContentDB.building(b.type))
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				grid.building[BasinGrid.idx(tx, ty)] = 0
		buildings.erase(b.id)
		building_removed.emit(b)


func _solid_box(size: int) -> VoxelModel:
	var m := VoxelModel.new(size, size, size)
	m.box(0, 0, 0, size, size, size, Palette.MUD)
	return m


func test_palette_is_locked_and_small() -> void:
	check(Palette.COUNT <= 36, "palette stays around 32 colours")
	check_eq(Palette.colors().size(), Palette.COUNT)
	check_eq(Palette.NAMES.size(), Palette.COUNT)
	check(Palette.is_emissive(Palette.FLAME))
	check(not Palette.is_emissive(Palette.MUD))
	check(Palette.color(Palette.MUD).is_equal_approx(Color("#C89258")), "GDD mudbrick")
	check(Palette.color(Palette.LAPIS_DARK).is_equal_approx(Color("#1D3E8A")), "GDD lapis")
	check(Palette.color(Palette.GOLD).is_equal_approx(Color("#D9A441")), "GDD gold")


func test_primitives() -> void:
	var m := VoxelModel.new(8, 8, 8)
	m.box(1, 0, 1, 4, 3, 2, Palette.MUD)
	check_eq(m.count(), 24)
	check_eq(m.at(1, 0, 1), Palette.MUD)
	check_eq(m.at(0, 0, 0), 0)
	check_eq(m.at(-1, 0, 0), 0, "out of range reads as empty")
	m.box(6, 6, 6, 10, 10, 10, Palette.LAPIS)
	check_eq(m.at(7, 7, 7), Palette.LAPIS, "boxes are clipped to the volume")
	m.carve(0, 0, 0, 8, 8, 8)
	check_eq(m.count(), 0)
	m.hollow_box(0, 0, 0, 6, 4, 6, Palette.MUD, 1)
	check_eq(m.at(0, 0, 0), Palette.MUD)
	check_eq(m.at(2, 1, 2), 0, "hollow interior")
	check_eq(m.at(2, 3, 2), Palette.MUD, "roof")
	var b := m.bounds()
	check_eq(b[0], Vector3i(0, 0, 0))
	check_eq(b[1], Vector3i(5, 3, 5))
	check_eq(m.height(), 4)
	var p := VoxelModel.new(9, 6, 9)
	p.pyramid(0, 0, 0, 9, 9, 3, 2, 2, Palette.MUD)
	check_eq(p.column_height(0, 0), 2)
	check_eq(p.column_height(2, 2), 4)
	check_eq(p.column_height(4, 4), 6)
	var c := VoxelModel.new(9, 3, 9)
	c.cylinder(4.5, 0, 4.5, 4.0, 3, Palette.STONE)
	check_eq(c.at(4, 0, 4), Palette.STONE)
	check_eq(c.at(0, 0, 0), 0, "cylinder corners stay empty")
	var s := VoxelModel.new(4, 4, 4)
	s.stairs(0, 0, 0, 4, 4, 4, 0, Palette.MUD)
	check_eq(s.column_height(0, 0), 1)
	check_eq(s.column_height(0, 3), 4)


func test_speckle_is_deterministic() -> void:
	var a := _solid_box(8)
	var b := _solid_box(8)
	a.speckle_all(Palette.MUD, Palette.MUD_DARK, 0.3, 42)
	b.speckle_all(Palette.MUD, Palette.MUD_DARK, 0.3, 42)
	check(a.data == b.data, "same seed, same result")
	var changed := 0
	for v in a.data:
		if v == Palette.MUD_DARK:
			changed += 1
	check(changed > 60 and changed < 260, "roughly 30%% recoloured (got %d of 512)" % changed)
	var c := _solid_box(8)
	c.speckle_all(Palette.MUD, Palette.MUD_DARK, 0.3, 43)
	check(a.data != c.data, "a different seed differs")


func test_stamp_mirror_rotate() -> void:
	var part := VoxelModel.new(2, 2, 2)
	part.box(0, 0, 0, 2, 2, 2, Palette.GOLD)
	var m := VoxelModel.new(8, 4, 6)
	m.stamp(part, 1, 0, 0)
	check_eq(m.at(1, 0, 0), Palette.GOLD)
	check_eq(m.at(2, 1, 1), Palette.GOLD)
	check_eq(m.count(), 8)
	m.add_anchor(&"light", 1.0, 2.0, 0.0)
	# front (+Z) corner marker
	m.put(0, 0, 5, Palette.LAPIS)
	var r: VoxelModel = m.rotated(1)
	check_eq(Vector3i(r.sx, r.sy, r.sz), Vector3i(6, 4, 8), "quarter turn swaps the footprint")
	check_eq(r.at(0, 0, 0), Palette.LAPIS, "front-left goes to back-left (front +Z -> -X)")
	check_eq(r.count(), m.count())
	check_eq(r.anchors[&"light"][0], Vector3(6.0, 2.0, 1.0))
	var back: VoxelModel = m.rotated(1).rotated(1).rotated(1).rotated(1)
	check(back.data == m.data, "four quarter turns are the identity")
	var f: VoxelModel = m.flipped_x()
	check_eq(f.at(7, 0, 5), Palette.LAPIS)
	m.mirror_x()
	check_eq(m.at(6, 0, 0), Palette.GOLD, "mirror copies the low-x half")


func test_mesh_arrays_are_consistent() -> void:
	var m := VoxelModel.new(8, 8, 8)
	m.box(1, 0, 1, 5, 4, 5, Palette.MUD)
	m.box(2, 4, 2, 2, 2, 2, Palette.LAPIS)
	m.box(3, 6, 3, 1, 1, 1, Palette.FLAME)
	var arrays := VoxelMesher.build_arrays(m)
	for key: String in ["opaque", "emissive"]:
		var part: Dictionary = arrays[key]
		var n: int = part["vertices"].size()
		check(n > 0, key + " surface is not empty")
		check_eq(part["normals"].size(), n, key + " normals")
		check_eq(part["colors"].size(), n, key + " colours")
		check_eq(n % 4, 0, key + " quads")
		check_eq(part["indices"].size(), n / 4 * 6, key + " indices")
		for i: int in part["indices"]:
			if i < 0 or i >= n:
				check(false, key + " index out of range")
				break
		for normal: Vector3 in part["normals"]:
			if not is_equal_approx(normal.length(), 1.0) or absf(absf(normal.x) + absf(normal.y) + absf(normal.z) - 1.0) > 0.001:
				check(false, key + " normals are flat axis normals")
				break
	var mesh := VoxelMesher.build(m)
	check_eq(mesh.get_surface_count(), 2, "opaque + emissive surfaces")
	check(VoxelMesher.triangle_count(mesh) > 0)
	check(VoxelMesher.build(VoxelModel.new(4, 4, 4)) == null, "empty model gives no mesh")


func test_winding_faces_outward() -> void:
	var m := VoxelModel.new(4, 4, 4)
	m.box(1, 1, 1, 2, 2, 2, Palette.MUD)
	var part: Dictionary = VoxelMesher.build_arrays(m, {"ground_ao": false})["opaque"]
	var v: PackedVector3Array = part["vertices"]
	var n: PackedVector3Array = part["normals"]
	var idx: PackedInt32Array = part["indices"]
	var ok := true
	for t in idx.size() / 3:
		var a := v[idx[t * 3]]
		var b := v[idx[t * 3 + 1]]
		var c := v[idx[t * 3 + 2]]
		# Godot front faces are clockwise: (b - a) x (c - a) points against the normal.
		if (b - a).cross(c - a).dot(n[idx[t * 3]]) >= 0.0:
			ok = false
	check(ok, "triangles are wound clockwise seen from outside")
	# the cube is centred: x in [-1, 1] voxels, y in [1, 3] voxels
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for p in v:
		lo = lo.min(p)
		hi = hi.max(p)
	check(lo.is_equal_approx(Vector3(-0.125, 0.125, -0.125)), "mesh min %s" % lo)
	check(hi.is_equal_approx(Vector3(0.125, 0.375, 0.125)), "mesh max %s" % hi)


func test_greedy_merges_and_interior_is_culled() -> void:
	var m := _solid_box(8)
	var naive := VoxelMesher.build_arrays(m, {"greedy": false, "ground_ao": false})
	var greedy := VoxelMesher.build_arrays(m, {"greedy": true, "ground_ao": false})
	# only the 6 x 8 x 8 outer faces exist: the 8^3 interior is culled
	check_eq(naive["quads"], 6 * 8 * 8, "naive = one quad per visible face")
	check_eq(greedy["quads"], 6, "a solid box merges to six quads")
	check(greedy["quads"] < naive["quads"])
	# without the underside (props) the bottom is dropped
	var no_bottom := VoxelMesher.build_arrays(m, {"underside": false})
	var has_down := false
	for normal: Vector3 in no_bottom["opaque"]["normals"]:
		if normal.y < -0.5:
			has_down = true
	check(not has_down, "underside faces are optional")
	# two colours cannot merge across the seam (the hidden underside is one flat colour)
	var two := _solid_box(4)
	two.box(0, 0, 0, 2, 4, 4, Palette.LAPIS)
	check_eq(VoxelMesher.build_arrays(two, {"ground_ao": false})["quads"], 9)
	check_eq(VoxelMesher.build_arrays(two, {"ground_ao": false, "underside": false})["quads"], 8)


func test_ambient_occlusion_is_baked() -> void:
	# a floor with a wall: floor vertices next to the wall are darker than open ones
	var m := VoxelModel.new(8, 4, 8)
	m.box(0, 0, 0, 8, 1, 8, Palette.PLASTER)
	m.box(0, 1, 0, 8, 3, 1, Palette.PLASTER)
	var part: Dictionary = VoxelMesher.build_arrays(m, {"ground_ao": false})["opaque"]
	var v: PackedVector3Array = part["vertices"]
	var n: PackedVector3Array = part["normals"]
	var c: PackedColorArray = part["colors"]
	var crease := 1.0
	var open := 0.0
	for i in v.size():
		if n[i].y > 0.5 and is_equal_approx(v[i].y, 0.125):
			# floor top face (model is 8 deep: z from -0.5 to 0.5; the wall is at z = -0.5..-0.375)
			if is_equal_approx(v[i].z, -0.375):
				crease = minf(crease, c[i].r)
			if v[i].z > 0.2:
				open = maxf(open, c[i].r)
	check(crease < open * 0.9, "crease %.3f should be darker than open floor %.3f" % [crease, open])
	# AO keeps merges exact: the crease strip merges along the wall into one quad
	check(part["vertices"].size() / 4 < 40, "AO-aware greedy keeps the quad count low (%d)" % (part["vertices"].size() / 4))


func test_every_building_has_models_that_fit_the_footprint() -> void:
	var ids := ContentDB.building_ids()
	check(ids.size() >= 12, "buildings.json lists the buildings")
	for id: StringName in ids:
		var def := ContentDB.building(id)
		check(Models.BUILDING_IDS.has(id), "%s has a model" % id)
		var fp: Array = def["footprint"]
		var w := int(fp[0]) * Models.VOXELS_PER_TILE
		var d := int(fp[1]) * Models.VOXELS_PER_TILE
		var max_level := int(def.get("max_level", 1))
		check(Models.max_level(id) >= max_level, "%s models cover max_level" % id)
		var previous_height := 0
		for level in range(1, max_level + 1):
			for variant in Models.variant_count(id, level):
				var m: VoxelModel = Models.build(id, level, variant)
				check(m.count() > 0, "%s L%d v%d is not empty" % [id, level, variant])
				check_eq(Vector2i(m.sx, m.sz), Vector2i(w, d), "%s L%d volume = footprint x 8" % [id, level])
				var b := m.bounds()
				check(b[0].x >= 0 and b[0].z >= 0 and b[1].x < w and b[1].z < d and b[0].y == 0, "%s L%d v%d stays inside %dx%d and stands on the ground" % [id, level, variant, w, d])
			var h: int = Models.build(id, level, 0).height()
			check(h >= previous_height, "%s grows with level (L%d: %d voxels)" % [id, level, h])
			previous_height = h


## The storage and Deluge models exist in the registry whether or not data/buildings.json
## lists them yet; the registry's own footprint table matches the data when it does.
func test_granary_and_great_barge_models() -> void:
	for id: StringName in [&"granary", &"great_barge"]:
		check(Models.BUILDING_IDS.has(id) and Models.has_model(id) and not Models.is_prop(id), "%s is a registered building model" % id)
		var tiles := Models.footprint_tiles(id)
		var def := ContentDB.building(id)
		if not def.is_empty():
			check_eq(tiles, Vector2i(int(def["footprint"][0]), int(def["footprint"][1])), "%s registry footprint matches buildings.json" % id)
		var m: VoxelModel = Models.build(id)
		check_eq(Vector2i(m.sx, m.sz), tiles * Models.VOXELS_PER_TILE, "%s volume = footprint x 8" % id)
		var b := m.bounds()
		check(m.count() > 500 and b[0].y == 0 and b[0].x >= 0 and b[0].z >= 0 and b[1].x < m.sx and b[1].z < m.sz, "%s stands on the ground inside its footprint" % id)
		check(VoxelLibrary.mesh(id) != null and VoxelLibrary.triangle_count(id) > 100)
	check_eq(Models.footprint_tiles(&"granary"), Vector2i(2, 2))
	check_eq(Models.footprint_tiles(&"great_barge"), Vector2i(6, 3))
	for id: StringName in Models.BUILDING_IDS:
		var def := ContentDB.building(id)
		if not def.is_empty():
			check_eq(Models.footprint_tiles(id), Vector2i(int(def["footprint"][0]), int(def["footprint"][1])), "%s footprint" % id)
	# the Great Barge: slipway and hull halves, the most imposing silhouette after the ziggurat
	var full: VoxelModel = Models.build(&"great_barge")
	var slip: VoxelModel = Models.build(&"great_barge", 1, 0, &"slipway")
	var hull: VoxelModel = Models.build(&"great_barge", 1, 0, &"hull")
	check(slip.count() > 300 and hull.count() > slip.count() * 3, "the hull dwarfs its slipway: %d / %d" % [hull.count(), slip.count()])
	check(full.count() > hull.count() and absi(slip.count() + hull.count() - full.count()) * 50 < full.count(), "the full model is slipway plus hull: %d + %d vs %d" % [slip.count(), hull.count(), full.count()])
	check(slip.height() < full.height() and hull.height() == full.height(), "the ship towers over the slip")
	check(hull.bounds()[0].y >= GreatBarge.KEEL_Y, "the hull rests on the cradle, keel %d voxels up" % GreatBarge.KEEL_Y)
	check(GreatBarge.DRAFT > 0 and GreatBarge.KEEL_Y + GreatBarge.DRAFT < GreatBarge.DECK_Y, "the waterline is below the deck")
	check(VoxelLibrary.mesh(&"great_barge", 1, 0, &"hull") != VoxelLibrary.mesh(&"great_barge"), "states are distinct cached meshes")
	check(not VoxelLibrary.anchors(&"great_barge", 1, 0, &"light").is_empty(), "the shrine brazier carries a light anchor")
	for id: StringName in Models.BUILDING_IDS:
		if id == &"ziggurat" or id == &"great_barge":
			continue
		var other: VoxelModel = Models.build(id, Models.max_level(id))
		check(full.count() > other.count() and full.height() >= other.height(), "the Great Barge is bigger than the %s" % id)
	check(Models.build(&"ziggurat", 7).height() > full.height(), "only the ziggurat stands taller")


func test_citizen_spearman_and_cart_models() -> void:
	for id: StringName in [&"citizen", &"spearman", &"battle_cart"]:
		check(Models.PROP_IDS.has(id) and Models.is_prop(id), "%s is a registered prop" % id)
	check_eq(Models.variant_count(&"citizen"), Citizens.BODY_VARIANTS)
	check_eq(Models.variant_count(&"barge"), 4, "plain and crewed barges")
	var bare: VoxelModel = Models.build(&"citizen", Citizens.Carry.NONE, 0)
	var bounds := bare.bounds()
	check(bare.height() >= 6 and bare.height() <= 8, "a villager is 6-8 voxels tall: %d" % bare.height())
	check(bounds[1].x - bounds[0].x + 1 <= 5, "and chunky: %d wide with the arms" % (bounds[1].x - bounds[0].x + 1))
	for variant in Citizens.BODY_VARIANTS:
		var plain: VoxelModel = Models.build(&"citizen", Citizens.Carry.NONE, variant)
		check(plain.count() > 20 and plain.bounds()[0].y == 0, "body %d stands on the ground" % variant)
		for carry in range(1, Citizens.CARRY_COUNT):
			var loaded: VoxelModel = Models.build(&"citizen", carry, variant)
			check(loaded.count() > plain.count(), "body %d carrying item %d has more voxels" % [variant, carry])
	for variant in Models.variant_count(&"spearman"):
		var soldier: VoxelModel = Models.build(&"spearman", 1, variant)
		check(soldier.height() > bare.height(), "the spear tops the spearman %d" % variant)
	var cart: VoxelModel = Models.build(&"battle_cart")
	check(cart.count() > 200 and cart.sx > cart.sz, "a battle-cart with its team, longer than wide")
	check(Models.build(&"barge", 1, 2).count() > Models.build(&"barge", 1, 0).count(), "crewed barges carry a punter")
	check_eq(Models.build(&"barge", 1, 2).height() >= Models.build(&"barge", 1, 0).height(), true)
	# the animated mesh: every part tagged for the shader, light enough for 400 instances
	var parts := Citizens.citizen_parts()
	var groups := {}
	var carries := {}
	for part: Dictionary in parts:
		groups[int(part["group"])] = true
		carries[int(part["carry"])] = true
		check((part["model"] as VoxelModel).count() > 0, "no empty parts")
	check_eq(groups.size(), 4, "body, two legs and carried items")
	check_eq(carries.size(), Citizens.CARRY_COUNT, "a part for every carried item (and the always-on parts)")
	var mesh := CitizenMesh.citizen_mesh()
	var arrays := mesh.surface_get_arrays(0)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	check_eq(uvs.size(), (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "one tag per vertex")
	var legs := 0
	for uv in uvs:
		check(uv.x >= 0.0 and uv.x <= 3.0 and uv.y >= 0.0 and uv.y < Citizens.CARRY_COUNT, "tags in range")
		if uv.x == 1.0 or uv.x == 2.0:
			legs += 1
	check(legs > 16, "leg vertices are tagged for the walk swing")
	var tinted := 0
	for uv2 in uv2s:
		if uv2.x > 0.0:
			tinted += 1
	check(tinted > 8, "tunics take the per-villager tint")
	check(CitizenMesh.triangle_count(mesh) <= 700, "%d triangles per villager" % CitizenMesh.triangle_count(mesh))


func test_ziggurat_tiers_stack() -> void:
	var lower: VoxelModel = Models.build(&"ziggurat", 3)
	var upper: VoxelModel = Models.build(&"ziggurat", 4)
	var stage := Models.stage_box(&"ziggurat", 4)
	check(Models.upgrades_stack(&"ziggurat"))
	check(int(stage["y"]) > 0 and int(stage["h"]) > 0)
	# below the summit dressing of level 3 the two levels are identical on the outer faces
	var same := true
	for y in range(0, int(stage["y"]) - 1):
		for z in 48:
			for x: int in [0, 1, 46, 47]:
				if lower.at(x, y, z) != upper.at(x, y, z):
					same = false
	check(same, "level 4 keeps the lower three tiers of level 3")
	check(upper.height() > lower.height())


func test_mesh_cache_returns_same_instance() -> void:
	var a := VoxelLibrary.mesh(&"house", 2, 0)
	var b := VoxelLibrary.mesh(&"house", 2, 0)
	check(a == b and a != null, "cached")
	check(VoxelLibrary.mesh(&"house", 2, 1) != a, "variants are distinct meshes")
	check(VoxelLibrary.mesh(&"house", 3, 0) != a, "levels are distinct meshes")
	check(VoxelLibrary.height(&"house", 2) > 0.5)
	check(VoxelLibrary.triangle_count(&"house", 2) > 12)
	check(VoxelLibrary.opaque_material() == VoxelLibrary.opaque_material(), "shared material")
	check(a.surface_get_material(0) == VoxelLibrary.opaque_material(), "surface 0 uses the shared opaque material")
	check(not VoxelLibrary.anchors(&"kiln", 1, 0, &"smoke").is_empty(), "kiln exposes a smoke anchor")
	var gate := VoxelLibrary.mesh(&"lapis_gate")
	check_eq(gate.get_surface_count(), 2, "gate has an emissive surface")
	check(gate.surface_get_material(1) == VoxelLibrary.emissive_material())


func test_rampart_variant_by_neighbour_mask() -> void:
	var n := Defense.N
	var e := Defense.E
	var s := Defense.S
	var w := Defense.W
	check_eq(Defense.variant_for_mask(0), Vector2i(Defense.Variant.PILLAR, 0))
	check_eq(Defense.variant_for_mask(n), Vector2i(Defense.Variant.END, 0))
	check_eq(Defense.variant_for_mask(e), Vector2i(Defense.Variant.END, 1))
	check_eq(Defense.variant_for_mask(w), Vector2i(Defense.Variant.END, 3))
	check_eq(Defense.variant_for_mask(n | s), Vector2i(Defense.Variant.STRAIGHT, 0))
	check_eq(Defense.variant_for_mask(e | w), Vector2i(Defense.Variant.STRAIGHT, 1))
	check_eq(Defense.variant_for_mask(n | e), Vector2i(Defense.Variant.CORNER, 0))
	check_eq(Defense.variant_for_mask(e | s), Vector2i(Defense.Variant.CORNER, 1))
	check_eq(Defense.variant_for_mask(s | w), Vector2i(Defense.Variant.CORNER, 2))
	check_eq(Defense.variant_for_mask(w | n), Vector2i(Defense.Variant.CORNER, 3))
	check_eq(Defense.variant_for_mask(n | e | s), Vector2i(Defense.Variant.TEE, 0))
	check_eq(Defense.variant_for_mask(n | e | w).x, Defense.Variant.TEE)
	check_eq(Defense.variant_for_mask(n | e | s | w), Vector2i(Defense.Variant.CROSS, 0))
	# every mask maps to a variant whose rotated canonical mask reproduces it, and the
	# rotated model really reaches the tile edge on exactly the connected sides
	for mask in 16:
		var vr := Defense.variant_for_mask(mask)
		check_eq(Defense.rotate_mask(Defense.CANONICAL_MASK[vr.x], vr.y), mask, "mask %d" % mask)
		var m: VoxelModel = Models.build(&"rampart", 1, vr.x).rotated(vr.y)
		var reach := 0
		if m.at(3, 6, 0) != 0: reach |= n
		if m.at(7, 6, 3) != 0: reach |= e
		if m.at(3, 6, 7) != 0: reach |= s
		if m.at(0, 6, 3) != 0: reach |= w
		check_eq(reach, mask, "wall reaches the edges of mask %d" % mask)
	check_eq(Defense.gate_rotation(e | w, 1), 0, "gate passage crosses an east-west wall")
	check_eq(Defense.gate_rotation(n | s, 0), 1, "gate passage crosses a north-south wall")


func _model_mesh(view: BuildingView, id: int) -> Mesh:
	return (view.node_for(id).get_node("Model") as MeshInstance3D).mesh


func test_building_view_follows_the_sim() -> void:
	var sim := MockSim.new()
	for i in BasinGrid.TILE_COUNT:
		sim.grid.elevation[i] = 2
	var view := BuildingView.new()
	var first := sim.place(&"rampart", 10, 10)
	view.setup(sim)
	check(view.node_for(first.id) != null, "existing buildings get a node on setup")
	check(_model_mesh(view, first.id) == VoxelLibrary.mesh(&"rampart", 1, Defense.Variant.PILLAR), "lone rampart is a pillar")
	# a neighbour to the east turns both into wall ends
	var second := sim.place(&"rampart", 11, 10)
	check(_model_mesh(view, first.id) == VoxelLibrary.mesh(&"rampart", 1, Defense.Variant.END), "neighbour re-evaluated on add")
	var third := sim.place(&"rampart", 12, 10)
	check(_model_mesh(view, second.id) == VoxelLibrary.mesh(&"rampart", 1, Defense.Variant.STRAIGHT), "middle segment is straight")
	var spur := sim.place(&"lapis_gate", 11, 11)
	check(_model_mesh(view, second.id) == VoxelLibrary.mesh(&"rampart", 1, Defense.Variant.TEE), "gates connect like ramparts")
	sim.remove(spur)
	sim.remove(third)
	check(view.node_for(third.id) == null, "removed buildings lose their node")
	check(_model_mesh(view, second.id) == VoxelLibrary.mesh(&"rampart", 1, Defense.Variant.END), "neighbour re-evaluated on removal")
	# placement: centre of the rotated footprint on the ground of the tile's elevation
	var quay := sim.place(&"quay", 20, 20, 1)
	var node := view.node_for(quay.id)
	check(node.position.is_equal_approx(Vector3(21.0, 1.0 + BuildingView.LIFT, 21.5)), "3x2 quay rotated once covers 2x3 tiles: %s" % node.position)
	check_near((node.get_node("Model") as Node3D).rotation.y, -PI * 0.5, 0.0001, "rot is clockwise quarter turns")
	# construction and upgrade states
	var house := sim.place(&"house", 30, 30)
	house.progress = 0.5
	sim.building_changed.emit(house)
	check(view.node_for(house.id).get_node_or_null("Scaffold") != null, "building sites get a scaffold")
	house.progress = 1.0
	house.upgrade_progress = 0.4
	sim.building_changed.emit(house)
	check(view.node_for(house.id).get_node_or_null("NextLevel") != null, "upgrades show the next level rising")
	house.upgrade_progress = 0.0
	house.level = 2
	sim.building_changed.emit(house)
	var leftover := view.node_for(house.id).get_node_or_null("NextLevel")
	check(leftover == null or leftover.is_queued_for_deletion(), "finished upgrade drops the construction nodes")
	check(_model_mesh(view, house.id) == VoxelLibrary.mesh(&"house", 2, view._entries[house.id].variant), "and shows the new level")
	view.show_ghost(&"house", 40, 40, 0, true)
	view.hide_ghost()
	view.set_light_boost(0.0)
	# the finished Great Barge leaves its slipway when the flood is deep enough to carry it
	var ark := sim.place(&"great_barge", 40, 10)
	var ark_node := view.node_for(ark.id)
	check(_model_mesh(view, ark.id) == VoxelLibrary.mesh(&"great_barge"), "on the slip: one model")
	check(ark_node.get_node_or_null("Hull") == null)
	sim.grid.flood_level = 2.5
	sim.grid.notify_changed(&"flood")
	check(_model_mesh(view, ark.id) == VoxelLibrary.mesh(&"great_barge"), "shallow water does not lift it yet")
	check_near(float(VoxelLibrary.opaque_material().get_shader_parameter("flood_y")), WorldSpace.water_y(2.5), 0.0001, "flooded models are drawn wet below the waterline")
	sim.grid.flood_level = 4.5
	sim.grid.notify_changed(&"flood")
	var hull := ark_node.get_node_or_null("Hull") as MeshInstance3D
	check(hull != null and hull.visible and hull.mesh == VoxelLibrary.mesh(&"great_barge", 1, 0, &"hull"), "deep water floats the hull")
	check(_model_mesh(view, ark.id) == VoxelLibrary.mesh(&"great_barge", 1, 0, &"slipway"), "the slipway stays on the ground")
	var waterline := ark_node.position.y + hull.position.y + (GreatBarge.KEEL_Y + GreatBarge.DRAFT) * 0.125
	check_near(waterline, WorldSpace.water_y(4.5), 0.03, "the hull rides at its draft")
	sim.grid.flood_level = -0.25
	sim.grid.notify_changed(&"flood")
	check(not hull.visible and _model_mesh(view, ark.id) == VoxelLibrary.mesh(&"great_barge"), "and settles back when the water falls")
	check(float(VoxelLibrary.opaque_material().get_shader_parameter("flood_y")) < -100.0, "no wet tint without a flood")
	view.free()


func test_scenery_scatter_is_deterministic_and_avoids_water_and_buildings() -> void:
	var sim := MockSim.new()
	var grid := sim.grid
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var i := BasinGrid.idx(x, y)
			grid.elevation[i] = clampi(absi(y - 32) / 4, 0, 5)
			if y >= 31 and y <= 33:
				grid.river[i] = 1
	var a := SceneryView.new()
	a.setup(sim)
	var b := SceneryView.new()
	b.setup(sim)
	check(a.instance_count() > 20, "scenery is placed (%d)" % a.instance_count())
	check_eq(a.instance_count(), b.instance_count(), "same grid, same scatter")
	var same := true
	for key: String in a._layers:
		var la: MultiMeshInstance3D = a._layers[key]
		var lb: MultiMeshInstance3D = b._layers[key]
		if la.multimesh.buffer != lb.multimesh.buffer:
			same = false
		# nothing stands on a river tile
		for n in la.multimesh.instance_count:
			var origin := la.multimesh.get_instance_transform(n).origin
			if grid.is_river(int(origin.x), int(origin.z)):
				check(false, "%s placed on the river at %s" % [key, origin])
	check(same, "transforms are identical across rebuilds")
	# covering the land with buildings removes the props there
	var before := a.instance_count()
	for y in range(20, 30, 3):
		for x in range(2, 60, 3):
			sim.place(&"barley_terrace", x, y)
	a.rebuild()
	check(a.instance_count() < before, "props never share a tile with a building")
	for key: String in a._layers:
		var layer: MultiMeshInstance3D = a._layers[key]
		for n in layer.multimesh.instance_count:
			var origin := layer.multimesh.get_instance_transform(n).origin
			if grid.building_at(int(origin.x), int(origin.z)) != 0:
				check(false, "%s placed on a building tile" % key)
	a.free()
	b.free()
