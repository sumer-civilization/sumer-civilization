extends RefCounted
## Shared detail pieces for the procedural models (braziers, jars, doors, awnings, palms...).
## Every function draws into a VoxelModel `m` at voxel coordinates; +Z is the model's front.

const P := preload("res://scripts/voxel/palette.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")


## Gold fire bowl on a pedestal with an emissive flame. Registers a &"flame" anchor.
static func brazier(m: VoxelModel, x: int, y: int, z: int, pedestal: int = 2, pedestal_c: int = P.MUD_DEEP) -> void:
	m.box(x, y, z, 2, pedestal, 2, pedestal_c)
	m.box(x, y + pedestal, z, 2, 1, 2, P.GOLD)
	m.box(x, y + pedestal + 1, z, 2, 1, 2, P.FLAME)
	m.put(x, y + pedestal + 2, z + 1, P.FLAME_CORE)
	m.put(x + 1, y + pedestal + 2, z, P.FLAME)
	m.add_anchor(&"flame", x + 1.0, y + pedestal + 2.0, z + 1.0)


## Small storage jar (2 x 2 x 3).
static func jar(m: VoxelModel, x: int, y: int, z: int, body: int = P.MUD_DARK, rim: int = P.MUD_LIGHT) -> void:
	m.box(x, y, z, 2, 2, 2, body)
	m.box(x, y + 2, z, 2, 1, 2, rim)


## Big half-buried vat (4 x 4 footprint): rounded body, light rim, coloured contents.
static func vat(m: VoxelModel, x: int, y: int, z: int, h: int = 4, contents: int = P.PLASTER) -> void:
	m.box(x, y, z + 1, 4, h, 2, P.MUD_DARK)
	m.box(x + 1, y, z, 2, h, 4, P.MUD_DARK)
	m.box(x, y + h - 1, z + 1, 4, 1, 2, P.MUD_LIGHT)
	m.box(x + 1, y + h - 1, z, 2, 1, 4, P.MUD_LIGHT)
	m.box(x + 1, y + h - 1, z + 1, 2, 1, 2, contents)
	m.recolor(x, y + 1, z, 4, 1, 4, P.MUD_DARK, P.MUD)


## Wooden crate with darker lid edges.
static func crate(m: VoxelModel, x: int, y: int, z: int, w: int = 3, h: int = 3, d: int = 3) -> void:
	m.box(x, y, z, w, h, d, P.TRUNK)
	m.ring(x, y + h - 1, z, w, 1, d, P.TRUNK_DARK)
	m.box(x, y, z, w, 1, d, P.TRUNK_DARK)


## Dark doorway recessed one voxel into a wall whose outer face is at z (facing +Z).
static func door_front(m: VoxelModel, x: int, y: int, z: int, w: int = 2, h: int = 4, frame: int = -1) -> void:
	if frame != -1:
		m.box(x - 1, y, z, w + 2, h + 1, 1, frame)
	m.carve(x, y, z, w, h, 1)
	m.box(x, y, z - 1, w, h, 1, P.BITUMEN_LIGHT)


## Doorway on a wall facing -X (dir = -1) or +X (dir = +1), outer face at x.
static func door_side(m: VoxelModel, x: int, y: int, z: int, dir: int, w: int = 2, h: int = 4, frame: int = -1) -> void:
	if frame != -1:
		m.box(x, y, z - 1, 1, h + 1, w + 2, frame)
	m.carve(x, y, z, 1, h, w)
	m.box(x - dir, y, z, 1, h, w, P.BITUMEN_LIGHT)


## Window flush in a +Z facing wall (emissive at night).
static func window_front(m: VoxelModel, x: int, y: int, z: int, w: int = 2, h: int = 2) -> void:
	m.box(x, y, z, w, h, 1, P.WINDOW)


static func window_side(m: VoxelModel, x: int, y: int, z: int, d: int = 2, h: int = 2) -> void:
	m.box(x, y, z, 1, h, d, P.WINDOW)


## Flat roof finish on a block whose top layer is at y - 1: a parapet ring one voxel high.
static func parapet(m: VoxelModel, x: int, y: int, z: int, w: int, d: int, c: int, h: int = 1) -> void:
	m.ring(x, y, z, w, h, d, c)


## Row of dark roof-beam ends flush in a +Z facing wall.
static func beam_ends_front(m: VoxelModel, x: int, y: int, z: int, w: int, every: int = 3) -> void:
	for i in range(1, w - 1, every):
		m.put(x + i, y, z, P.TRUNK_DARK)


static func beam_ends_side(m: VoxelModel, x: int, y: int, z: int, d: int, every: int = 3) -> void:
	for i in range(1, d - 1, every):
		m.put(x, y, z + i, P.TRUNK_DARK)


## Ladder leaning flat against a +Z facing wall (2 wide, 1 deep).
static func ladder_front(m: VoxelModel, x: int, y: int, z: int, h: int) -> void:
	for i in h:
		m.box(x, y + i, z, 2, 1, 1, P.TRUNK if i % 2 == 0 else P.TRUNK_DARK)


## Striped cloth awning on four poles. Stripes run along Z when `stripes_along_x` is false.
static func awning(m: VoxelModel, x: int, y: int, z: int, w: int, d: int, pole_h: int, c1: int, c2: int, sag: bool = true) -> void:
	for px: int in [x, x + w - 1]:
		for pz: int in [z, z + d - 1]:
			m.box(px, y, pz, 1, pole_h, 1, P.TRUNK_DARK)
	for i in w:
		var c := c1 if (i / 2) % 2 == 0 else c2
		m.box(x + i, y + pole_h, z, 1, 1, d, c)
	if sag and d >= 5:
		# the front edge hangs one voxel lower: reads as a draped valance
		for i in w:
			var c := c1 if (i / 2) % 2 == 0 else c2
			m.box(x + i, y + pole_h - 1, z + d - 1, 1, 1, 1, c)


## Cloth lean-to: attached to a wall at the back (low z), sloping down towards +Z on two poles.
static func lean_to(m: VoxelModel, x: int, y: int, z: int, w: int, d: int, high: int, c1: int, c2: int) -> void:
	for i in w:
		var c := c1 if (i / 2) % 2 == 0 else c2
		for k in d:
			var drop := (k * 2) / maxi(d, 1)
			m.box(x + i, y + high - drop, z + k, 1, 1, 1, c)
	var low := high - ((d - 1) * 2) / maxi(d, 1)
	m.box(x, y, z + d - 1, 1, low, 1, P.TRUNK_DARK)
	m.box(x + w - 1, y, z + d - 1, 1, low, 1, P.TRUNK_DARK)


## Bench: plank on two legs along X.
static func bench(m: VoxelModel, x: int, y: int, z: int, w: int = 5) -> void:
	m.box(x, y + 1, z, w, 1, 2, P.TRUNK)
	m.box(x, y, z, 1, 1, 2, P.TRUNK_DARK)
	m.box(x + w - 1, y, z, 1, 1, 2, P.TRUNK_DARK)


## Standing reed sheaf (3 x 3 base tapering to 2 x 2).
static func reed_sheaf(m: VoxelModel, x: int, y: int, z: int, h: int = 7) -> void:
	var lower := h - 3
	m.box(x, y, z, 3, lower, 3, P.REED)
	m.carve(x, y, z, 1, lower, 1)
	m.carve(x + 2, y, z + 2, 1, lower, 1)
	m.box(x, y + lower - 1, z, 3, 1, 3, P.REED_DARK)
	m.box(x, y + lower, z, 2, 2, 2, P.REED)
	m.box(x + 1, y + lower, z + 1, 2, 3, 2, P.REED_LIGHT)


## Horizontal bundle of reeds along X.
static func reed_bundle(m: VoxelModel, x: int, y: int, z: int, w: int = 6, c: int = P.REED) -> void:
	m.box(x, y, z, w, 2, 2, c)
	m.box(x + 1, y, z, 1, 2, 2, P.REED_DARK)
	m.box(x + w - 2, y, z, 1, 2, 2, P.REED_DARK)


## Stack of bricks: courses alternate tone, the top course is incomplete.
static func brick_stack(m: VoxelModel, x: int, y: int, z: int, w: int, h: int, d: int, seed_value: int = 3) -> void:
	for i in h:
		m.box(x, y + i, z, w, 1, d, P.MUD_LIGHT if i % 2 == 0 else P.MUD)
	# knock a few bricks off the top course
	for xx in range(x, x + w, 2):
		if VoxelModel.rand3(xx, y, z, seed_value) < 0.45:
			m.carve(xx, y + h - 1, z, 2, 1, d)
	m.speckle(x, y, z, w, h, d, P.MUD_LIGHT, P.MUD_DARK, 0.08, seed_value)


## Date palm. (x, z) is the trunk's min corner (trunk is 2 x 2), `h` the trunk height,
## `reach` the frond length. `lean` shifts the trunk by one voxel part-way up (dir 0..3).
static func palm(m: VoxelModel, x: int, y: int, z: int, h: int, reach: int = 5, lean: int = -1, seed_value: int = 1) -> void:
	var tx := x
	var tz := z
	for i in h:
		if lean >= 0 and (i == h / 3 or (h > 12 and i == (2 * h) / 3)):
			match lean:
				0: tz += 1
				1: tx += 1
				2: tz -= 1
				_: tx -= 1
		m.box(tx, y + i, tz, 2, 1, 2, P.TRUNK if (i % 3) != 2 else P.TRUNK_DARK)
	var top := y + h
	# crown: a small knot of young fronds, then eight arcing fronds
	m.box(tx, top, tz, 2, 1, 2, P.GREEN_DARK)
	m.box(tx - 1, top - 1, tz, 4, 1, 2, P.GREEN_DARK)
	m.box(tx, top - 1, tz - 1, 2, 1, 4, P.GREEN_DARK)
	m.box(tx, top + 1, tz, 2, 1, 2, P.GREEN_LIGHT)
	# date clusters
	m.put(tx - 1, top - 2, tz, P.CLOTH_OCHRE)
	m.put(tx + 2, top - 2, tz + 1, P.CLOTH_OCHRE)
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	for k in dirs.size():
		var dir := dirs[k]
		var diagonal := dir.x != 0 and dir.y != 0
		var length := reach - (1 if diagonal else 0) - (VoxelModel.hash3(k, h, 0, seed_value) % 2)
		for i in range(1, length + 1):
			var t := float(i) / float(length)
			var rise := int(round(1.6 * sin(t * PI * 0.8) - 2.6 * t * t))
			var fx := tx + (1 if dir.x > 0 else 0) + dir.x * i
			var fz := tz + (1 if dir.y > 0 else 0) + dir.y * i
			var fy := top + rise
			var c := P.GREEN if t < 0.7 else P.GREEN_LIGHT
			if (i + k) % 3 == 0:
				c = P.GREEN_DARK
			if diagonal:
				m.put(fx, fy, fz, c)
				m.put(fx - dir.x, fy, fz, c)
			elif dir.x != 0:
				m.box(fx, fy, tz, 1, 1, 2, c)
			else:
				m.box(tx, fy, fz, 2, 1, 1, c)
			# drooping tip gets a second voxel underneath
			if i == length:
				if diagonal:
					m.put(fx, fy - 1, fz, P.GREEN_DARK)
				elif dir.x != 0:
					m.box(fx, fy - 1, tz, 1, 1, 2, P.GREEN_DARK)
				else:
					m.box(tx, fy - 1, fz, 2, 1, 1, P.GREEN_DARK)


## Tuft of live reeds / herbs: thin stalks of varying height inside a w x d patch.
static func stalks(m: VoxelModel, x: int, y: int, z: int, w: int, d: int, min_h: int, max_h: int, density: float, seed_value: int, c_low: int = P.GREEN_DARK, c_mid: int = P.GREEN, c_tip: int = P.GREEN_LIGHT) -> void:
	for zz in d:
		for xx in w:
			if VoxelModel.rand3(xx, 7, zz, seed_value) > density:
				continue
			var h := min_h + VoxelModel.hash3(xx, 13, zz, seed_value) % (max_h - min_h + 1)
			for i in h:
				var c := c_low if i < h / 3 else c_mid
				if i == h - 1:
					c = c_tip
				m.put(x + xx, y + i, z + zz, c)
