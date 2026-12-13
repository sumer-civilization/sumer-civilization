extends Node3D
## Renders the sim's buildings as procedural voxel models, plus the placement ghost.
##
## * One small node tree per building, created / refreshed / removed from the sim signals
##   `building_added`, `building_changed`, `building_removed`. Meshes and materials are
##   shared through VoxelLibrary, so hundreds of buildings (ramparts!) batch.
## * Construction: `progress < 1` shows a foundation + scaffold and the model rising from the
##   ground (clip height in voxel_build.gdshader); `upgrade_progress > 0` shows the next level
##   rising (ziggurat tiers stack, other types grow through the old model).
## * Ramparts pick a straight / corner / T / cross / end variant from their neighbours and
##   are re-evaluated whenever a neighbouring rampart or gate appears or disappears.
## * Barley terraces get voxel crop tufts driven by the grid (moisture, salinity, farm mode).
## * A capped number of flickering warm lights; `set_light_boost()` raises them at night.
##
## Only reads the sim: `buildings`, `grid`, the three building signals and `grid.changed`.

const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const VoxelLibrary := preload("res://scripts/voxel/voxel_library.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Models := preload("res://scripts/voxel/models.gd")
const Defense := preload("res://scripts/voxel/models/defense.gd")
const GreatBarge := preload("res://scripts/voxel/models/great_barge.gd")
const Palette := preload("res://scripts/voxel/palette.gd")

## Hard cap on OmniLight3D count.
const MAX_LIGHTS := 10
## Seconds between cheap polls of progress / workers / flooded on every building.
const POLL_INTERVAL := 0.25
## Minimum seconds between crop tuft rebuilds.
const CROP_REFRESH_INTERVAL := 0.4
## Models float this far above the ground so their underside never z-fights the terrain.
const LIFT := 0.01
## Fraction of `progress` spent on the foundation before walls start to rise.
const FOUNDATION_PHASE := 0.1
const CROP_SLOTS := 8          ## tufts per plot axis (8 x 8 per terrace)
const VOXEL := 0.125

enum Mode { DONE, CONSTRUCTING, UPGRADING }

const LIGHT_SPECS := {
	&"ziggurat": {"priority": 0, "range": 9.0, "energy": 2.4, "color": Color("#FFC56B")},
	&"lapis_gate": {"priority": 1, "range": 4.5, "energy": 1.3, "color": Color("#FFB45A")},
	&"foundry": {"priority": 2, "range": 4.0, "energy": 1.7, "color": Color("#FF8E3C")},
	&"brewery": {"priority": 3, "range": 4.5, "energy": 1.2, "color": Color("#FFB45A")},
	&"kiln": {"priority": 4, "range": 3.5, "energy": 1.1, "color": Color("#FF8E3C")},
	&"infirmary": {"priority": 5, "range": 3.5, "energy": 0.9, "color": Color("#FFD9A0")},
	&"great_barge": {"priority": 1, "range": 7.0, "energy": 1.8, "color": Color("#FFC56B")},
}
const SMOKE_TYPES: Array[StringName] = [&"kiln", &"foundry", &"brewery"]
const GREAT_BARGE := &"great_barge"


class Entry:
	extends RefCounted
	var b                              ## BuildingInstance
	var type: StringName
	var root: Node3D
	var mesh_node: MeshInstance3D
	var next_node: MeshInstance3D      ## next level while upgrading (non-stacking types)
	var scaffold: MeshInstance3D
	var foundation: MeshInstance3D
	var smoke: CPUParticles3D
	var barge: MeshInstance3D
	var barge_base := Vector3.ZERO
	var hull: MeshInstance3D           ## Great Barge: the hull once the flood lifts it
	var hull_lift := 0.0
	var level := 0
	var variant := -1
	var turns := -1
	var mode := -1
	var clip := 0.0                    ## displayed clip height (smoothed)
	var clip_target := 0.0
	var clip_from := 0.0               ## clip height at progress 0 / 1 of the current mode
	var clip_to := 0.0
	var flooded := false
	var working := false
	var tween: Tween


var sim
var _entries: Dictionary = {}            ## building id -> Entry
var _active: Dictionary = {}             ## ids whose clip height is animating
var _poll_timer := 0.0
var _time := 0.0

var _lights: Array[OmniLight3D] = []
var _light_data: Array = []              ## per light: { "base": float, "phase": float }
var _lights_dirty := false
var _light_boost := 0.0

var _crops: MultiMeshInstance3D
var _crops_dirty := false
var _crop_cooldown := 0.0

var _ghost: Node3D
var _ghost_mesh: MeshInstance3D
var _ghost_outline: MeshInstance3D
var _ghost_material: ShaderMaterial
var _ghost_outline_material: StandardMaterial3D
var _ghost_key := ""
var _ghost_valid := -1
var _smoke_mesh: BoxMesh
var _smoke_material: StandardMaterial3D


# --- Public API ----------------------------------------------------------------------------

## Binds to a GameSim (or anything with the same buildings / grid / signals). Safe to call
## again with a new sim (new campaign, loaded save).
func setup(p_sim) -> void:
	_unbind()
	sim = p_sim
	if sim == null:
		return
	sim.building_added.connect(_on_added)
	sim.building_changed.connect(_on_changed)
	sim.building_removed.connect(_on_removed)
	sim.grid.changed.connect(_on_grid_changed)
	for b in sim.buildings.values():
		_add_entry(b, false)
	# neighbours only exist once everything is added
	for e: Entry in _entries.values():
		if _is_wall_type(e.type):
			_refresh_entry(e)
	_lights_dirty = true
	_crops_dirty = true
	_crop_cooldown = 0.0
	_update_flood_tint()


## Shows a translucent preview of `type` at tile (x, y); tinted red when `valid` is false.
## Cheap to call every frame.
func show_ghost(type: StringName, x: int, y: int, rot: int, valid: bool) -> void:
	if sim == null:
		return
	_ensure_ghost()
	var def := ContentDB.building(type)
	var size := BuildingInstance.rotated_footprint(def, rot)
	var variant := 0
	var turns := posmod(rot, 4)
	if type == &"rampart":
		var vr := Defense.variant_for_mask(_wall_mask(x, y, 0))
		variant = vr.x
		turns = vr.y
	elif type == &"lapis_gate":
		turns = Defense.gate_rotation(_wall_mask(x, y, 0), rot)
	var key := "%s|%d|%d|%d|%d" % [type, variant, turns, size.x, size.y]
	if key != _ghost_key:
		_ghost_key = key
		_ghost_mesh.mesh = VoxelLibrary.mesh(type, 1, variant)
		_ghost_mesh.rotation.y = -turns * PI * 0.5
		_ghost_outline.mesh = _outline_mesh(size)
	var cx := clampi(x, 0, BasinGrid.SIZE - 1)
	var cy := clampi(y, 0, BasinGrid.SIZE - 1)
	var e := _rect_elevation(Rect2i(Vector2i(cx, cy), size))
	_ghost.position = WorldSpace.rect_center(Rect2i(Vector2i(x, y), size), e) + Vector3(0, LIFT * 2.0, 0)
	_ghost.visible = true
	var v := 1 if valid else 0
	if v != _ghost_valid:
		_ghost_valid = v
		var tint := Color(0.42, 1.0, 0.5, 0.62) if valid else Color(1.0, 0.25, 0.2, 0.62)
		_ghost_material.set_shader_parameter("tint", tint)
		_ghost_outline_material.albedo_color = Color(tint.r, tint.g, tint.b, 0.85)


func hide_ghost() -> void:
	if _ghost != null:
		_ghost.visible = false


## 0 = full daylight, 1 = night / storm: raises the brazier lights and lights the windows.
func set_light_boost(amount: float) -> void:
	_light_boost = clampf(amount, 0.0, 1.0)
	VoxelLibrary.set_glow_boost(_light_boost)
	if not _lights.is_empty():
		_lights[0].shadow_enabled = _light_boost > 0.35 and _lights[0].visible


## The scene node of a building (or null), e.g. for selection highlights or camera focus.
func node_for(building_id: int) -> Node3D:
	var e: Entry = _entries.get(building_id)
	return e.root if e != null else null


## World-space top-centre of a building's model (for floating labels / icons).
func top_of(building_id: int) -> Vector3:
	var e: Entry = _entries.get(building_id)
	if e == null:
		return Vector3.ZERO
	return e.root.position + Vector3(0, VoxelLibrary.height(e.type, maxi(e.level, 1), maxi(e.variant, 0)), 0)


## Plays the short scale "pop" on a building (also used internally on placement/completion).
func pop(building_id: int, strength: float = 0.08) -> void:
	var e: Entry = _entries.get(building_id)
	if e != null:
		_pop(e, 1.0 + strength, 1.0)


func light_count() -> int:
	var n := 0
	for l in _lights:
		if l.visible:
			n += 1
	return n


# --- Sim signals ---------------------------------------------------------------------------

func _on_added(b) -> void:
	_add_entry(b, true)
	_lights_dirty = true


func _on_changed(b) -> void:
	var e: Entry = _entries.get(b.id)
	if e == null:
		_add_entry(b, false)
		return
	e.b = b
	_refresh_entry(e)
	if e.type == &"barley_terrace":
		_crops_dirty = true
	_lights_dirty = true


func _on_removed(b) -> void:
	var e: Entry = _entries.get(b.id)
	if e == null:
		return
	_entries.erase(b.id)
	_active.erase(b.id)
	if e.tween != null:
		e.tween.kill()
	e.root.queue_free()
	if _is_wall_type(e.type):
		_refresh_wall_neighbours(b, b.id)
	if e.type == &"barley_terrace":
		_crops_dirty = true
	_lights_dirty = true


func _on_grid_changed(kind: StringName) -> void:
	match kind:
		&"hydrology":
			_crops_dirty = true
		&"flood":
			_update_barges()
			_update_flood_tint()
			for e: Entry in _entries.values():
				if e.type == GREAT_BARGE:
					_float_hull(e)
		&"terrain":
			# ground heights or channels may have moved under the buildings
			for e: Entry in _entries.values():
				_place_root(e)
				if e.type == &"quay":
					_place_barge(e)
			_crops_dirty = true


func _unbind() -> void:
	if sim != null:
		if sim.building_added.is_connected(_on_added):
			sim.building_added.disconnect(_on_added)
		if sim.building_changed.is_connected(_on_changed):
			sim.building_changed.disconnect(_on_changed)
		if sim.building_removed.is_connected(_on_removed):
			sim.building_removed.disconnect(_on_removed)
		if sim.grid != null and sim.grid.changed.is_connected(_on_grid_changed):
			sim.grid.changed.disconnect(_on_grid_changed)
	for e: Entry in _entries.values():
		if e.tween != null:
			e.tween.kill()
		e.root.queue_free()
	_entries.clear()
	_active.clear()
	sim = null


# --- Entries -------------------------------------------------------------------------------

func _add_entry(b, announce: bool) -> void:
	if _entries.has(b.id):
		return
	var e := Entry.new()
	e.b = b
	e.type = b.type
	e.root = Node3D.new()
	e.root.name = "%s_%d" % [b.type, b.id]
	add_child(e.root)
	e.mesh_node = MeshInstance3D.new()
	e.mesh_node.name = "Model"
	e.root.add_child(e.mesh_node)
	_entries[b.id] = e
	_refresh_entry(e)
	if _is_wall_type(e.type):
		_refresh_wall_neighbours(b, 0)
	if e.type == &"barley_terrace":
		_crops_dirty = true
	if announce:
		if e.mode == Mode.CONSTRUCTING:
			_pop(e, 0.86, 1.0)
		else:
			_pop(e, 0.72, 1.0)


## Re-reads level / variant / rotation / construction state of one building.
func _refresh_entry(e: Entry) -> void:
	var b = e.b
	var level: int = clampi(b.level, 1, Models.max_level(e.type))
	var variant := 0
	var turns: int = posmod(b.rot, 4)
	match e.type:
		&"rampart":
			var vr := Defense.variant_for_mask(_wall_mask(b.x, b.y, 0))
			variant = vr.x
			turns = vr.y
		&"lapis_gate":
			turns = Defense.gate_rotation(_wall_mask(b.x, b.y, 0), b.rot)
		_:
			var count := Models.variant_count(e.type, level)
			if count > 1:
				variant = VoxelModel.hash3(b.id, b.x, b.y, 7) % count
	var mode := Mode.DONE
	if b.progress < 1.0:
		mode = Mode.CONSTRUCTING
	elif _is_upgrading(b) and level < Models.max_level(e.type):
		mode = Mode.UPGRADING
	var changed := level != e.level or variant != e.variant or turns != e.turns or mode != e.mode
	var was_mode := e.mode
	var was_level := e.level
	e.level = level
	e.variant = variant
	e.turns = turns
	e.mode = mode
	e.flooded = b.flooded
	_place_root(e)
	if changed:
		_apply_mode(e)
		if was_mode != -1 and mode == Mode.DONE and (was_mode != Mode.DONE or level > was_level):
			_pop(e, 1.07, 1.0)
		_lights_dirty = true
	_update_clip_target(e, changed)
	_update_working(e)
	if e.type == &"quay":
		_place_barge(e)
	elif e.type == GREAT_BARGE:
		_float_hull(e)


func _place_root(e: Entry) -> void:
	var def := ContentDB.building(e.type)
	var rect: Rect2i = e.b.rect(def)
	e.root.position = WorldSpace.rect_center(rect, _rect_elevation(rect)) + Vector3(0, LIFT, 0)
	e.mesh_node.rotation.y = -e.turns * PI * 0.5


## Swaps meshes / materials for the entry's current mode.
func _apply_mode(e: Entry) -> void:
	var lib_level := e.level
	var stack := Models.upgrades_stack(e.type)
	if e.mode == Mode.UPGRADING and stack:
		lib_level = e.level + 1
	var mesh := VoxelLibrary.mesh(e.type, lib_level, e.variant)
	e.mesh_node.mesh = mesh
	var clipped := e.mode != Mode.DONE
	_set_clip_material(e.mesh_node, clipped)
	if not clipped:
		_free_construction_nodes(e)
		_active.erase(e.b.id)
		return
	var full_h := VoxelLibrary.height(e.type, lib_level, e.variant)
	var size := _model_footprint_voxels(e.type)
	var site := AABB(Vector3(-size.x * 0.5, 0, -size.y * 0.5) * VOXEL, Vector3(size.x * VOXEL, full_h, size.y * VOXEL))
	match e.mode:
		Mode.CONSTRUCTING:
			e.clip_from = 0.0
			e.clip_to = full_h + 0.02
			_set_range(e.mesh_node, -1000.0, 0.0)
			_ensure_foundation(e, size)
		Mode.UPGRADING:
			if stack:
				var box := Models.stage_box(e.type, e.level + 1)
				site = VoxelLibrary.box_to_local(e.type, box)
				e.clip_from = site.position.y
				e.clip_to = full_h + 0.02
				# the scaffold only needs to wrap the new tier (plus what stands on it)
				site.size.y = full_h - site.position.y
			else:
				var next_mesh := VoxelLibrary.mesh(e.type, e.level + 1, e.variant)
				var next_h := VoxelLibrary.height(e.type, e.level + 1, e.variant)
				if e.next_node == null:
					e.next_node = MeshInstance3D.new()
					e.next_node.name = "NextLevel"
					e.root.add_child(e.next_node)
				e.next_node.mesh = next_mesh
				e.next_node.rotation.y = e.mesh_node.rotation.y
				_set_clip_material(e.next_node, true)
				e.clip_from = 0.0
				e.clip_to = maxf(next_h, full_h) + 0.02
				site.size.y = next_h
			if e.foundation != null:
				e.foundation.queue_free()
				e.foundation = null
	_ensure_scaffold(e, site)
	e.clip = -1.0
	_active[e.b.id] = true


func _free_construction_nodes(e: Entry) -> void:
	for node: Node in [e.next_node, e.scaffold, e.foundation]:
		if node != null:
			node.queue_free()
	e.next_node = null
	e.scaffold = null
	e.foundation = null


func _ensure_scaffold(e: Entry, site: AABB) -> void:
	if e.scaffold == null:
		e.scaffold = MeshInstance3D.new()
		e.scaffold.name = "Scaffold"
		e.root.add_child(e.scaffold)
	var w := clampi(int(round(site.size.x / VOXEL)), 4, 255)
	var d := clampi(int(round(site.size.z / VOXEL)), 4, 255)
	var h := clampi(int(ceil(site.size.y / VOXEL / 5.0)) * 5 + 2, 7, 80)
	e.scaffold.mesh = VoxelLibrary.mesh(&"scaffold", h, w | (d << 8))
	_set_clip_material(e.scaffold, true)
	# slightly oversized so its poles never share a plane with the walls
	e.scaffold.scale = Vector3(1.03, 1.0, 1.03)
	e.scaffold.rotation.y = e.mesh_node.rotation.y
	var centre := site.position + Vector3(site.size.x * 0.5, 0, site.size.z * 0.5)
	e.scaffold.position = e.mesh_node.basis * centre
	e.scaffold.set_meta(&"base_y", site.position.y)


func _ensure_foundation(e: Entry, size: Vector2i) -> void:
	if e.foundation == null:
		e.foundation = MeshInstance3D.new()
		e.foundation.name = "Foundation"
		e.root.add_child(e.foundation)
	e.foundation.mesh = VoxelLibrary.mesh(&"foundation", 1, size.x | (size.y << 8))
	e.foundation.rotation.y = e.mesh_node.rotation.y
	e.foundation.visible = true


## Recomputes the clip height the entry should show for the sim's current progress.
func _update_clip_target(e: Entry, snap: bool) -> void:
	if e.mode == Mode.DONE:
		return
	var p := 0.0
	if e.mode == Mode.CONSTRUCTING:
		p = clampf((e.b.progress - FOUNDATION_PHASE) / (1.0 - FOUNDATION_PHASE), 0.0, 1.0)
	else:
		p = clampf(e.b.upgrade_progress, 0.0, 1.0)
	e.clip_target = lerpf(e.clip_from, e.clip_to, p)
	if snap or e.clip < 0.0:
		e.clip = e.clip_target
		_apply_clip(e)
	_active[e.b.id] = true


func _apply_clip(e: Entry) -> void:
	var c := e.clip
	match e.mode:
		Mode.CONSTRUCTING:
			_set_range(e.mesh_node, -1000.0, c)
			if e.foundation != null:
				e.foundation.visible = c < VOXEL * 1.5
		Mode.UPGRADING:
			if e.next_node != null:
				# the old level stays visible above the rising new one
				_set_range(e.mesh_node, c, 1000.0)
				_set_range(e.next_node, -1000.0, c)
			else:
				_set_range(e.mesh_node, -1000.0, c)
	if e.scaffold != null:
		var base_y: float = e.scaffold.get_meta(&"base_y", 0.0)
		e.scaffold.position.y = base_y
		_set_range(e.scaffold, -1000.0, maxf(c - base_y, 0.0) + 0.45)


func _set_range(node: MeshInstance3D, lo: float, hi: float) -> void:
	node.set_instance_shader_parameter(&"clip_min", lo)
	node.set_instance_shader_parameter(&"clip_max", hi)


## Uses the clipping construction material on the opaque surface (or restores the shared one).
func _set_clip_material(node: MeshInstance3D, clipped: bool) -> void:
	var s := VoxelLibrary.surface_index(node.mesh, "opaque")
	if s >= 0:
		node.set_surface_override_material(s, VoxelLibrary.build_material() if clipped else null)
	if not clipped:
		_set_range(node, -1000.0, 1000.0)


func _update_working(e: Entry) -> void:
	var b = e.b
	var working: bool = e.mode != Mode.CONSTRUCTING and b.workers > 0 and not b.flooded
	if not SMOKE_TYPES.has(e.type):
		return
	if working and e.smoke == null:
		var points := VoxelLibrary.anchors(e.type, e.level, e.variant, &"smoke")
		if points.is_empty():
			return
		e.smoke = _make_smoke(e.type)
		# positioned before entering the tree: the pre-processed puffs start at the chimney
		e.smoke.position = e.mesh_node.basis * (points[0] as Vector3)
		e.root.add_child(e.smoke)
	if e.smoke != null:
		e.smoke.emitting = working
	e.working = working


func _pop(e: Entry, from: float, to: float) -> void:
	if not is_inside_tree():
		return
	if e.tween != null:
		e.tween.kill()
	e.root.scale = Vector3(from, from, from)
	e.tween = create_tween()
	e.tween.tween_property(e.root, "scale", Vector3(to, to, to), 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --- Frame loop ----------------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	if sim == null:
		return
	_poll_timer -= delta
	if _poll_timer <= 0.0:
		_poll_timer = POLL_INTERVAL
		_poll()
	if not _active.is_empty():
		_animate_clips(delta)
	if _lights_dirty:
		_lights_dirty = false
		_rebuild_lights()
	_flicker_lights()
	_crop_cooldown -= delta
	if _crops_dirty and _crop_cooldown <= 0.0:
		_crops_dirty = false
		_crop_cooldown = CROP_REFRESH_INTERVAL
		_rebuild_crops()
	_bob_barges()


## Cheap change detection for fields the sim may update without a signal.
func _poll() -> void:
	for e: Entry in _entries.values():
		var b = e.b
		var mode := Mode.DONE
		if b.progress < 1.0:
			mode = Mode.CONSTRUCTING
		elif _is_upgrading(b) and e.level < Models.max_level(e.type):
			mode = Mode.UPGRADING
		if mode != e.mode or clampi(b.level, 1, Models.max_level(e.type)) != e.level:
			_refresh_entry(e)
			if e.type == &"barley_terrace":
				_crops_dirty = true
			continue
		if mode != Mode.DONE:
			_update_clip_target(e, false)
		if b.flooded != e.flooded:
			e.flooded = b.flooded
			_lights_dirty = true
			if e.type == &"barley_terrace":
				_crops_dirty = true
		if e.smoke != null or (b.workers > 0) != e.working:
			_update_working(e)


func _animate_clips(delta: float) -> void:
	var done: Array = []
	for id in _active:
		var e: Entry = _entries.get(id)
		if e == null or e.mode == Mode.DONE:
			done.append(id)
			continue
		if is_equal_approx(e.clip, e.clip_target):
			done.append(id)
			continue
		var speed := maxf(absf(e.clip_target - e.clip) * 4.0, 0.15)
		e.clip = move_toward(e.clip, e.clip_target, speed * delta)
		_apply_clip(e)
	for id in done:
		_active.erase(id)


# --- Lights --------------------------------------------------------------------------------

func _rebuild_lights() -> void:
	var candidates: Array = []
	for e: Entry in _entries.values():
		if not LIGHT_SPECS.has(e.type) or e.mode == Mode.CONSTRUCTING or e.flooded:
			continue
		var points := VoxelLibrary.anchors(e.type, e.level, e.variant, &"light")
		if points.is_empty():
			continue
		var spec: Dictionary = LIGHT_SPECS[e.type]
		candidates.append([int(spec["priority"]) * 100000 + int(e.b.id), e, points[0]])
	candidates.sort_custom(func(a, b): return a[0] < b[0])
	var count := mini(candidates.size(), MAX_LIGHTS)
	while _lights.size() < count:
		var light := OmniLight3D.new()
		light.name = "BrazierLight%d" % _lights.size()
		light.shadow_enabled = false
		light.omni_attenuation = 1.4
		add_child(light)
		_lights.append(light)
		_light_data.append({"base": 1.0, "phase": 0.0})
	for i in _lights.size():
		var light := _lights[i]
		if i >= count:
			light.visible = false
			continue
		var e: Entry = candidates[i][1]
		var spec: Dictionary = LIGHT_SPECS[e.type]
		light.visible = true
		light.position = e.root.position + e.mesh_node.basis * (candidates[i][2] as Vector3)
		if e.hull != null and e.hull.visible:
			light.position.y += e.hull_lift
		light.omni_range = spec["range"]
		light.light_color = spec["color"]
		_light_data[i] = {"base": float(spec["energy"]), "phase": float(e.b.id) * 1.71}
	if not _lights.is_empty():
		_lights[0].shadow_enabled = _light_boost > 0.35 and _lights[0].visible


func _flicker_lights() -> void:
	var level := lerpf(0.3, 1.7, _light_boost)
	for i in _lights.size():
		var light := _lights[i]
		if not light.visible:
			continue
		var data: Dictionary = _light_data[i]
		var ph: float = data["phase"]
		var flicker := 1.0 + 0.11 * sin(_time * 9.0 + ph) + 0.07 * sin(_time * 17.3 + ph * 2.1) + 0.04 * sin(_time * 31.0 + ph * 0.7)
		light.light_energy = float(data["base"]) * level * flicker


# --- Ramparts ------------------------------------------------------------------------------

static func _is_wall_type(type: StringName) -> bool:
	return type == &"rampart" or type == &"lapis_gate"


## Neighbour mask (Defense.N/E/S/W) of rampart / gate tiles around tile (x, y).
func _wall_mask(x: int, y: int, ignore_id: int) -> int:
	var mask := 0
	if _wall_at(x, y - 1, ignore_id):
		mask |= Defense.N
	if _wall_at(x + 1, y, ignore_id):
		mask |= Defense.E
	if _wall_at(x, y + 1, ignore_id):
		mask |= Defense.S
	if _wall_at(x - 1, y, ignore_id):
		mask |= Defense.W
	return mask


func _wall_at(x: int, y: int, ignore_id: int) -> bool:
	if not BasinGrid.in_bounds(x, y):
		return false
	var id: int = sim.grid.building_at(x, y)
	if id == 0 or id == ignore_id:
		return false
	var other = sim.buildings.get(id)
	return other != null and _is_wall_type(other.type)


func _refresh_wall_neighbours(b, ignore_id: int) -> void:
	for offset: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var nx: int = b.x + offset.x
		var ny: int = b.y + offset.y
		if not BasinGrid.in_bounds(nx, ny):
			continue
		var id: int = sim.grid.building_at(nx, ny)
		if id == 0 or id == ignore_id:
			continue
		var e: Entry = _entries.get(id)
		if e != null and _is_wall_type(e.type):
			_refresh_entry(e)


# --- Crops ---------------------------------------------------------------------------------

func _ensure_crops() -> void:
	if _crops != null:
		return
	_crops = MultiMeshInstance3D.new()
	_crops.name = "CropTufts"
	_crops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = VoxelLibrary.mesh(&"crop_tuft", 1, 0)
	_crops.multimesh = mm
	# terraces are spread over the whole basin: skip per-frame AABB updates
	_crops.custom_aabb = AABB(Vector3(0, -1, 0), Vector3(BasinGrid.SIZE, 6, BasinGrid.SIZE))
	add_child(_crops)


## Rebuilds the crop tuft MultiMesh from grid moisture / salinity and each terrace's mode.
func _rebuild_crops() -> void:
	_ensure_crops()
	var grid = sim.grid
	var buffer := PackedFloat32Array()
	var lush_a := Palette.color(Palette.GREEN).srgb_to_linear()
	var lush_b := Palette.color(Palette.GREEN_LIGHT).srgb_to_linear()
	var gold_a := Palette.color(Palette.GOLD_LIGHT).srgb_to_linear()
	var gold_b := Palette.color(Palette.REED_LIGHT).srgb_to_linear()
	var dry := Palette.color(Palette.REED_DARK).srgb_to_linear()
	var withered := Color("#B8AC92").srgb_to_linear()
	var span := 3.0 - 0.9
	for e: Entry in _entries.values():
		if e.type != &"barley_terrace" or e.mode == Mode.CONSTRUCTING or e.b.flooded:
			continue
		var b = e.b
		var mode: int = b.farm_mode
		if mode == BasinGrid.FarmMode.FALLOW or mode == BasinGrid.FarmMode.NONE:
			continue
		var def := ContentDB.building(e.type)
		var rect: Rect2i = b.rect(def)
		var base_y := e.root.position.y
		var cell_w := (rect.size.x - 0.9) / CROP_SLOTS
		var cell_d := (rect.size.y - 0.9) / CROP_SLOTS
		for j in CROP_SLOTS:
			for i in CROP_SLOTS:
				var h := VoxelModel.hash3(rect.position.x * 16 + i, rect.position.y * 16 + j, 3, 5)
				var r0 := float(h & 0xFF) / 255.0
				var r1 := float((h >> 8) & 0xFF) / 255.0
				var r2 := float((h >> 16) & 0xFF) / 255.0
				var px := rect.position.x + 0.45 + (i + 0.25 + r0 * 0.5) * cell_w
				var pz := rect.position.y + 0.45 + (j + 0.25 + r1 * 0.5) * cell_d
				var ti := BasinGrid.idx(clampi(int(px), 0, BasinGrid.SIZE - 1), clampi(int(pz), 0, BasinGrid.SIZE - 1))
				var wet := clampf(float(grid.moisture[ti]) / 40.0, 0.0, 1.0)
				var salt := clampf((grid.salinity[ti] - 0.4) / 0.6, 0.0, 1.0)
				var density := lerpf(0.35, 1.0, wet) * (1.0 - 0.85 * salt)
				if r2 > density:
					continue
				var col: Color
				if mode == BasinGrid.FarmMode.INTENSIVE:
					col = gold_a.lerp(gold_b, r0)
				else:
					col = lush_a.lerp(lush_b, r0 * 0.8)
				col = col.lerp(dry, (1.0 - wet) * 0.75)
				col = col.lerp(withered, salt * 0.9)
				var grow := lerpf(0.55, 1.0, wet) * (1.0 - 0.45 * salt) * (1.12 if mode == BasinGrid.FarmMode.INTENSIVE else 1.0)
				var s := 0.62 + r1 * 0.2
				var sy := s * grow * (0.85 + r2 * 0.4)
				# half the tufts are turned 180 degrees (a mirror would flip the winding)
				var turn := -1.0 if ((h >> 24) & 1) == 1 else 1.0
				# rows of MultiMesh buffer: basis rows + origin, then colour
				buffer.append_array([s * turn, 0.0, 0.0, px, 0.0, sy, 0.0, base_y, 0.0, 0.0, s * turn, pz, col.r, col.g, col.b, 1.0])
	var mm := _crops.multimesh
	var count := buffer.size() / 16
	if mm.instance_count != count:
		mm.instance_count = count
	if count > 0:
		mm.buffer = buffer
	_crops.visible = count > 0


# --- Quay barges ---------------------------------------------------------------------------

## Moors a reed barge on the river beside a finished quay (front side first).
func _place_barge(e: Entry) -> void:
	var b = e.b
	if e.mode == Mode.CONSTRUCTING:
		if e.barge != null:
			e.barge.visible = false
		return
	var def := ContentDB.building(e.type)
	var rect: Rect2i = b.rect(def)
	var grid = sim.grid
	# side order: front (+Z rotated by rot), back, then the short sides
	var front := posmod(b.rot, 4)
	var best_side := -1
	var best_count := 0
	for k: int in [0, 2, 1, 3]:
		var side := (front + k) % 4
		var count := _river_tiles_along(grid, rect, side)
		if count > best_count:
			best_count = count
			best_side = side
	if best_side == -1:
		if e.barge != null:
			e.barge.visible = false
		return
	if e.barge == null:
		e.barge = MeshInstance3D.new()
		e.barge.name = "Barge"
		e.barge.mesh = VoxelLibrary.mesh(&"barge", 1, b.id % 2)
		add_child(e.barge)
		e.root.tree_exiting.connect(e.barge.queue_free)
	var centre := Vector3(rect.position.x + rect.size.x * 0.5, 0, rect.position.y + rect.size.y * 0.5)
	# side: 0 = south (+Z), 1 = west (-X), 2 = north (-Z), 3 = east (+X)
	var out := 0.62
	match best_side:
		0: centre.z = rect.end.y + out
		1: centre.x = rect.position.x - out
		2: centre.z = rect.position.y - out
		_: centre.x = rect.end.x + out
	e.barge.rotation.y = 0.0 if best_side % 2 == 0 else PI * 0.5
	e.barge_base = centre
	e.barge.visible = true
	_update_barges()


## Number of river tiles directly outside one side of a rect.
func _river_tiles_along(grid, rect: Rect2i, side: int) -> int:
	var n := 0
	if side % 2 == 0:
		var y := rect.end.y if side == 0 else rect.position.y - 1
		for x in range(rect.position.x, rect.end.x):
			if BasinGrid.in_bounds(x, y) and grid.is_river(x, y):
				n += 1
	else:
		var x := rect.position.x - 1 if side == 1 else rect.end.x
		for y in range(rect.position.y, rect.end.y):
			if BasinGrid.in_bounds(x, y) and grid.is_river(x, y):
				n += 1
	return n


func _update_barges() -> void:
	var water := WorldSpace.water_y(sim.grid.flood_level)
	for e: Entry in _entries.values():
		if e.barge != null:
			e.barge_base.y = water - VOXEL * 1.2
			e.barge.position = e.barge_base


func _bob_barges() -> void:
	for e: Entry in _entries.values():
		if e.barge != null and e.barge.visible:
			var ph := float(e.b.id) * 1.3
			e.barge.position.y = e.barge_base.y + sin(_time * 1.1 + ph) * 0.012
			e.barge.rotation.z = sin(_time * 0.8 + ph) * 0.015
		if e.hull != null and e.hull.visible:
			e.hull.position.y = e.hull_lift + sin(_time * 0.7) * 0.02
			e.hull.rotation.x = sin(_time * 0.5) * 0.006


# --- Flood -----------------------------------------------------------------------------------

## Models standing in flood water are drawn wet below the waterline (shared materials).
func _update_flood_tint() -> void:
	var level: float = sim.grid.flood_level
	VoxelLibrary.set_flood_height(WorldSpace.water_y(level) if level > 0.0 else -1000.0)


## The finished Great Barge leaves its slipway when the water is deep enough to carry it:
## the slip stays on the ground, the hull rides at its draft on the flood surface.
func _float_hull(e: Entry) -> void:
	var lift := 0.0
	if e.mode == Mode.DONE:
		var draft := float(GreatBarge.KEEL_Y + GreatBarge.DRAFT) * VOXEL
		lift = WorldSpace.water_y(sim.grid.flood_level) - e.root.position.y - draft
	var afloat := lift > 0.005
	e.hull_lift = lift
	if afloat and e.hull == null:
		e.hull = MeshInstance3D.new()
		e.hull.name = "Hull"
		e.hull.mesh = VoxelLibrary.mesh(e.type, e.level, e.variant, &"hull")
		e.root.add_child(e.hull)
	if e.hull != null:
		e.hull.visible = afloat
		e.hull.rotation.y = e.mesh_node.rotation.y
		e.hull.position.y = lift
	if e.mode == Mode.DONE:
		var mesh := VoxelLibrary.mesh(e.type, e.level, e.variant, &"slipway" if afloat else &"")
		if e.mesh_node.mesh != mesh:
			e.mesh_node.mesh = mesh
	if afloat:
		_lights_dirty = true


# --- Ghost ---------------------------------------------------------------------------------

func _ensure_ghost() -> void:
	if _ghost != null:
		return
	_ghost = Node3D.new()
	_ghost.name = "Ghost"
	add_child(_ghost)
	_ghost_material = VoxelLibrary.new_ghost_material()
	_ghost_mesh = MeshInstance3D.new()
	_ghost_mesh.material_override = _ghost_material
	_ghost_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(_ghost_mesh)
	_ghost_outline_material = StandardMaterial3D.new()
	_ghost_outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_outline_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_outline_material.no_depth_test = false
	_ghost_outline = MeshInstance3D.new()
	_ghost_outline.material_override = _ghost_outline_material
	_ghost_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(_ghost_outline)


## Flat frame around a footprint of `size` tiles (centred on the origin), cached per size.
var _outline_cache: Dictionary = {}
func _outline_mesh(size: Vector2i) -> ArrayMesh:
	if _outline_cache.has(size):
		return _outline_cache[size]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var t := 0.07
	var y := 0.03
	# four strips: north, south, west, east
	var strips: Array = [
		[Vector3(-hx, y, -hz), Vector3(hx, y, -hz + t)],
		[Vector3(-hx, y, hz - t), Vector3(hx, y, hz)],
		[Vector3(-hx, y, -hz + t), Vector3(-hx + t, y, hz - t)],
		[Vector3(hx - t, y, -hz + t), Vector3(hx, y, hz - t)],
	]
	for strip: Array in strips:
		var a: Vector3 = strip[0]
		var c: Vector3 = strip[1]
		var b := Vector3(c.x, y, a.z)
		var d := Vector3(a.x, y, c.z)
		for v: Vector3 in [a, b, c, a, c, d]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mesh := st.commit()
	_outline_cache[size] = mesh
	return mesh


# --- Helpers -------------------------------------------------------------------------------

## True while level + 1 is being built (`upgrade_progress` > 0, or the sim's optional
## `upgrading` flag, which is already set before the first progress tick).
static func _is_upgrading(b) -> bool:
	return b.upgrade_progress > 0.0 or b.get(&"upgrading") == true


## Highest ground elevation under a rect (footprints are level, this is just robust).
func _rect_elevation(rect: Rect2i) -> int:
	var best := 0
	for ty in range(rect.position.y, rect.end.y):
		for tx in range(rect.position.x, rect.end.x):
			if BasinGrid.in_bounds(tx, ty):
				best = maxi(best, sim.grid.elevation_at(tx, ty))
	return best


## Unrotated model footprint in voxels.
func _model_footprint_voxels(type: StringName) -> Vector2i:
	var fp: Array = ContentDB.building(type).get("footprint", [1, 1])
	return Vector2i(int(fp[0]) * Models.VOXELS_PER_TILE, int(fp[1]) * Models.VOXELS_PER_TILE)


func _make_smoke(type: StringName) -> CPUParticles3D:
	if _smoke_mesh == null:
		_smoke_mesh = BoxMesh.new()
		_smoke_mesh.size = Vector3(0.14, 0.14, 0.14)
		_smoke_material = StandardMaterial3D.new()
		_smoke_material.vertex_color_use_as_albedo = true
		_smoke_material.roughness = 1.0
		_smoke_mesh.material = _smoke_material
	var p := CPUParticles3D.new()
	p.name = "Smoke"
	p.mesh = _smoke_mesh
	p.amount = 12 if type == &"brewery" else 18
	p.lifetime = 3.2
	p.preprocess = 3.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.05
	p.direction = Vector3(0.25, 1.0, 0.1)
	p.spread = 14.0
	p.gravity = Vector3(0.12, 0.1, 0.05)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.5
	p.angular_velocity_min = -40.0
	p.angular_velocity_max = 40.0
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.5
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35))
	curve.add_point(Vector2(0.35, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	if type == &"brewery":
		ramp.set_color(0, Color("#D9D2C4"))
		ramp.set_color(1, Color("#F2EEE6"))
	else:
		ramp.set_color(0, Color("#544A42"))
		ramp.set_color(1, Color("#CFC6B8"))
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
