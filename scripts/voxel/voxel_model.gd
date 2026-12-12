extends RefCounted
## Editable voxel volume: a dense grid of palette indices (0 = empty) plus the sculpting
## primitives the procedural models are built from.
##
## Axes: x = east (right), y = up, z = south (front); the model's front is +Z. A building
## model is `footprint * 8` voxels wide/deep; the mesher centres it on the footprint and puts
## y = 0 on the ground. Boxes are given as origin + size: box(x, y, z, w, h, d, colour).
## Everything is clipped to the volume, so primitives may safely overhang the edges.
## All "random" variation is a seeded integer hash: the same calls always give the same model.

var sx: int
var sy: int
var sz: int
var data: PackedByteArray
## Named attachment points in voxel coordinates (Vector3, may be fractional), e.g.
## &"light", &"smoke", &"flame". Used by the views for lights and particles.
var anchors: Dictionary = {}


func _init(p_sx: int = 8, p_sy: int = 8, p_sz: int = 8) -> void:
	sx = p_sx
	sy = p_sy
	sz = p_sz
	data = PackedByteArray()
	data.resize(sx * sy * sz)


# --- Anchors -------------------------------------------------------------------------------

func add_anchor(anchor: StringName, x: float, y: float, z: float) -> void:
	if not anchors.has(anchor):
		anchors[anchor] = []
	anchors[anchor].append(Vector3(x, y, z))


func _copy_anchors_to(m, turns: int, flip: bool) -> void:
	for key in anchors:
		var out: Array = []
		for p: Vector3 in anchors[key]:
			var q := p
			if flip:
				q.x = sx - p.x
			match turns:
				1: q = Vector3(sz - p.z, p.y, p.x)
				2: q = Vector3(sx - p.x, p.y, sz - p.z)
				3: q = Vector3(p.z, p.y, sx - p.x)
			out.append(q)
		m.anchors[key] = out


# --- Access --------------------------------------------------------------------------------

func inside(x: int, y: int, z: int) -> bool:
	return x >= 0 and y >= 0 and z >= 0 and x < sx and y < sy and z < sz


func at(x: int, y: int, z: int) -> int:
	if x < 0 or y < 0 or z < 0 or x >= sx or y >= sy or z >= sz:
		return 0
	return data[x + sx * (z + sz * y)]


func put(x: int, y: int, z: int, c: int) -> void:
	if x < 0 or y < 0 or z < 0 or x >= sx or y >= sy or z >= sz:
		return
	data[x + sx * (z + sz * y)] = c


## Number of solid voxels.
func count() -> int:
	var n := 0
	for v in data:
		if v != 0:
			n += 1
	return n


## [Vector3i min, Vector3i max] (inclusive) of the solid voxels; max < min when empty.
func bounds() -> Array[Vector3i]:
	var lo := Vector3i(sx, sy, sz)
	var hi := Vector3i(-1, -1, -1)
	var i := 0
	for y in sy:
		for z in sz:
			for x in sx:
				if data[i] != 0:
					lo.x = mini(lo.x, x)
					lo.y = mini(lo.y, y)
					lo.z = mini(lo.z, z)
					hi.x = maxi(hi.x, x)
					hi.y = maxi(hi.y, y)
					hi.z = maxi(hi.z, z)
				i += 1
	return [lo, hi]


## Height in voxels of the highest solid voxel (0 when empty).
func height() -> int:
	for y in range(sy - 1, -1, -1):
		var base := sx * sz * y
		for i in sx * sz:
			if data[base + i] != 0:
				return y + 1
	return 0


## Height of the column at (x, z): index of the highest solid voxel + 1.
func column_height(x: int, z: int) -> int:
	for y in range(sy - 1, -1, -1):
		if at(x, y, z) != 0:
			return y + 1
	return 0


func duplicate_model():
	var m = get_script().new(sx, sy, sz)
	m.data = data.duplicate()
	_copy_anchors_to(m, 0, false)
	return m


# --- Solid primitives ----------------------------------------------------------------------

## Solid box at (x, y, z) of size (w, h, d).
func box(x: int, y: int, z: int, w: int, h: int, d: int, c: int) -> void:
	var x0 := maxi(x, 0)
	var y0 := maxi(y, 0)
	var z0 := maxi(z, 0)
	var x1 := mini(x + w, sx)
	var y1 := mini(y + h, sy)
	var z1 := mini(z + d, sz)
	if x1 <= x0 or y1 <= y0 or z1 <= z0:
		return
	for yy in range(y0, y1):
		for zz in range(z0, z1):
			var base := sx * (zz + sz * yy)
			for xx in range(x0, x1):
				data[base + xx] = c


## Removes every voxel in the box.
func carve(x: int, y: int, z: int, w: int, h: int, d: int) -> void:
	box(x, y, z, w, h, d, 0)


## Box shell with walls `wall` voxels thick and no floor. `open_top` leaves the roof off.
func hollow_box(x: int, y: int, z: int, w: int, h: int, d: int, c: int, wall: int = 1, open_top: bool = false) -> void:
	box(x, y, z, w, h, d, c)
	carve(x + wall, y, z + wall, w - wall * 2, h if open_top else h - wall, d - wall * 2)


## Fills one whole horizontal layer.
func fill_layer(y: int, c: int) -> void:
	box(0, y, 0, sx, 1, sz, c)


## Only fills voxels that are currently empty.
func box_if_empty(x: int, y: int, z: int, w: int, h: int, d: int, c: int) -> void:
	for yy in range(maxi(y, 0), mini(y + h, sy)):
		for zz in range(maxi(z, 0), mini(z + d, sz)):
			var base := sx * (zz + sz * yy)
			for xx in range(maxi(x, 0), mini(x + w, sx)):
				if data[base + xx] == 0:
					data[base + xx] = c


## Recolours voxels of colour `from` (or any solid voxel when from == -1) inside the box.
func recolor(x: int, y: int, z: int, w: int, h: int, d: int, from: int, to: int) -> void:
	for yy in range(maxi(y, 0), mini(y + h, sy)):
		for zz in range(maxi(z, 0), mini(z + d, sz)):
			var base := sx * (zz + sz * yy)
			for xx in range(maxi(x, 0), mini(x + w, sx)):
				var v := data[base + xx]
				if v != 0 and (from == -1 or v == from):
					data[base + xx] = to


## Stepped pyramid: `steps` stacked boxes, each `step_h` tall and inset by `inset` per side.
func pyramid(x: int, y: int, z: int, w: int, d: int, steps: int, step_h: int, inset: int, c: int) -> void:
	for i in steps:
		var k := i * inset
		if w - 2 * k <= 0 or d - 2 * k <= 0:
			break
		box(x + k, y + i * step_h, z + k, w - 2 * k, step_h, d - 2 * k, c)


## One terrace tier in the monumental style: a recessed wall with a plinth, a cornice and
## buttress pilasters (width `pil_w`, one every `period` voxels, symmetric from the corners).
func tier(x: int, y: int, z: int, w: int, h: int, d: int, wall_c: int, pilaster_c: int, trim_c: int, top_c: int, period: int = 5, pil_w: int = 2) -> void:
	box(x + 1, y, z + 1, w - 2, h, d - 2, wall_c)
	buttresses(x, y, z, w, h - 1, d, pilaster_c, period, pil_w)
	# plinth and cornice rings reach the full outline
	ring(x, y, z, w, 1, d, pilaster_c)
	ring(x, y + h - 1, z, w, 1, d, trim_c)
	box(x + 1, y + h - 1, z + 1, w - 2, 1, d - 2, top_c)


## Pilasters one voxel proud of the box (x+1 .. x+w-2 inner wall): adds columns on the outer
## ring of the given outline, `pil_w` wide every `period`, mirrored from both corners.
func buttresses(x: int, y: int, z: int, w: int, h: int, d: int, c: int, period: int = 5, pil_w: int = 2) -> void:
	for i in w:
		var k := mini(i, w - 1 - i)
		if k % period < pil_w:
			box(x + i, y, z, 1, h, 1, c)
			box(x + i, y, z + d - 1, 1, h, 1, c)
	for i in d:
		var k := mini(i, d - 1 - i)
		if k % period < pil_w:
			box(x, y, z + i, 1, h, 1, c)
			box(x + w - 1, y, z + i, 1, h, 1, c)


## Rectangular ring (the outline of a box), `t` voxels thick.
func ring(x: int, y: int, z: int, w: int, h: int, d: int, c: int, t: int = 1) -> void:
	box(x, y, z, w, h, t, c)
	box(x, y, z + d - t, w, h, t, c)
	box(x, y, z + t, t, h, d - 2 * t, c)
	box(x + w - t, y, z + t, t, h, d - 2 * t, c)


## Merlons along the outline of a rectangle: blocks `len` long with `gap` between them,
## `t` thick and `h` tall, laid out symmetrically from the corners.
func crenellate(x: int, y: int, z: int, w: int, d: int, h: int, c: int, len: int = 2, gap: int = 2, t: int = 1) -> void:
	var period := len + gap
	for i in w:
		var k := mini(i, w - 1 - i)
		if k % period < len:
			box(x + i, y, z, 1, h, t, c)
			box(x + i, y, z + d - t, 1, h, t, c)
	for i in d:
		var k := mini(i, d - 1 - i)
		if k % period < len:
			box(x, y, z + i, t, h, 1, c)
			box(x + w - t, y, z + i, t, h, 1, c)


## Vertical cylinder with (possibly fractional) centre and radius.
func cylinder(cx: float, y: int, cz: float, radius: float, h: int, c: int) -> void:
	ellipse(cx, y, cz, radius, radius, h, c)


## Vertical elliptic column.
func ellipse(cx: float, y: int, cz: float, rx: float, rz: float, h: int, c: int) -> void:
	for zz in range(int(floor(cz - rz)) - 1, int(ceil(cz + rz)) + 1):
		for xx in range(int(floor(cx - rx)) - 1, int(ceil(cx + rx)) + 1):
			var dx := (xx + 0.5 - cx) / rx
			var dz := (zz + 0.5 - cz) / rz
			if dx * dx + dz * dz <= 1.0:
				box(xx, y, zz, 1, h, 1, c)


## Dome / beehive: stacked discs whose radius follows an ellipse profile. `power` > 1 makes
## the shoulders fuller (beehive), 1.0 gives a hemisphere.
func dome(cx: float, y: int, cz: float, radius: float, h: int, c: int, power: float = 1.0) -> void:
	for i in h:
		var t := (i + 0.5) / float(h)
		var r := radius * pow(maxf(0.0, 1.0 - pow(t, 2.0 * power)), 0.5)
		if r < 0.6:
			r = 0.6
		ellipse(cx, y + i, cz, r, r, 1, c)


## Solid wedge rising along `dir` (0 = towards +Z, 1 = +X, 2 = -Z, 3 = -X): the far end is
## `h` tall, the near end 1 voxel.
func slope(x: int, y: int, z: int, w: int, h: int, d: int, dir: int, c: int) -> void:
	var run := d if dir % 2 == 0 else w
	for i in run:
		var col_h := maxi(1, int(ceil(h * float(i + 1) / float(run))))
		match dir:
			0: box(x, y, z + i, w, col_h, 1, c)
			2: box(x, y, z + d - 1 - i, w, col_h, 1, c)
			1: box(x + i, y, z, 1, col_h, d, c)
			_: box(x + w - 1 - i, y, z, 1, col_h, d, c)


## Staircase climbing `rise` voxels over its run along `dir` (same convention as slope) with
## a tread colour and an optional different riser colour on alternate steps.
func stairs(x: int, y: int, z: int, w: int, rise: int, d: int, dir: int, c: int, c2: int = -1) -> void:
	var run := d if dir % 2 == 0 else w
	var prev := 0
	var step := 0
	for i in run:
		var col_h := maxi(1, int(ceil(rise * float(i + 1) / float(run))))
		if col_h != prev:
			step += 1
			prev = col_h
		var col := c if (c2 == -1 or step % 2 == 0) else c2
		match dir:
			0: box(x, y, z + i, w, col_h, 1, col)
			2: box(x, y, z + d - 1 - i, w, col_h, 1, col)
			1: box(x + i, y, z, 1, col_h, d, col)
			_: box(x + w - 1 - i, y, z, 1, col_h, d, col)


# --- Patterns and recolouring --------------------------------------------------------------

## Recolours every `every`-th layer (starting at y + offset) of colour `from`: brick courses.
func brick_courses(x: int, y: int, z: int, w: int, h: int, d: int, from: int, to: int, every: int = 3, offset: int = 0) -> void:
	for i in h:
		if (i + every - offset) % every == 0:
			recolor(x, y + i, z, w, 1, d, from, to)


## Recolours vertical stripes: `on` voxels of every `period` along X (axis 0) or Z (axis 2).
func stripes(x: int, y: int, z: int, w: int, h: int, d: int, from: int, to: int, axis: int, period: int = 4, on: int = 2) -> void:
	if axis == 0:
		for i in w:
			if i % period < on:
				recolor(x + i, y, z, 1, h, d, from, to)
	else:
		for i in d:
			if i % period < on:
				recolor(x, y, z + i, w, h, 1, from, to)


## Niches: recolours (carve = false) or carves `nw`-wide slots every `period` along a wall
## box, leaving `margin` solid at both ends.
func niches(x: int, y: int, z: int, w: int, h: int, d: int, axis: int, to: int, period: int = 4, nw: int = 2, margin: int = 1, carve_them: bool = false) -> void:
	var length := w if axis == 0 else d
	var usable := length - 2 * margin
	var n := (usable + (period - nw)) / period
	if n <= 0:
		return
	var start := margin + (usable - (n * period - (period - nw))) / 2
	for k in n:
		var o := start + k * period
		if axis == 0:
			if carve_them:
				carve(x + o, y, z, nw, h, d)
			else:
				recolor(x + o, y, z, nw, h, d, -1, to)
		else:
			if carve_them:
				carve(x, y, z + o, w, h, nw)
			else:
				recolor(x, y, z + o, w, h, nw, -1, to)


## Deterministic speckle: recolours voxels of colour `from` (-1 = any solid) to `to` with the
## given chance. `cell` > 1 groups voxels into cell-sized blotches (patched brickwork).
func speckle(x: int, y: int, z: int, w: int, h: int, d: int, from: int, to: int, chance: float, seed_value: int = 1, cell: int = 1) -> void:
	var threshold := int(clampf(chance, 0.0, 1.0) * 65536.0)
	for yy in range(maxi(y, 0), mini(y + h, sy)):
		for zz in range(maxi(z, 0), mini(z + d, sz)):
			var base := sx * (zz + sz * yy)
			for xx in range(maxi(x, 0), mini(x + w, sx)):
				var v := data[base + xx]
				if v == 0 or (from != -1 and v != from):
					continue
				if (hash3(xx / cell, yy / cell, zz / cell, seed_value) & 0xFFFF) < threshold:
					data[base + xx] = to


## Speckles the whole model.
func speckle_all(from: int, to: int, chance: float, seed_value: int = 1, cell: int = 1) -> void:
	speckle(0, 0, 0, sx, sy, sz, from, to, chance, seed_value, cell)


## Seeded integer hash of a lattice point (the only source of "randomness" in models).
static func hash3(x: int, y: int, z: int, seed_value: int = 0) -> int:
	var h := (x * 73856093) ^ (y * 19349663) ^ (z * 83492791) ^ (seed_value * 2654435761)
	h &= 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	return (h ^ (h >> 16)) & 0x7FFFFFFF


## Hash mapped to 0..1.
static func rand3(x: int, y: int, z: int, seed_value: int = 0) -> float:
	return float(hash3(x, y, z, seed_value) & 0xFFFFF) / 1048576.0


# --- Composition and symmetry --------------------------------------------------------------

## Copies the solid voxels of `other` into this model at an offset. With `overwrite` false
## existing voxels are kept.
func stamp(other, ox: int = 0, oy: int = 0, oz: int = 0, overwrite: bool = true) -> void:
	var i := 0
	for yy in other.sy:
		for zz in other.sz:
			for xx in other.sx:
				var v: int = other.data[i]
				i += 1
				if v == 0:
					continue
				var tx: int = xx + ox
				var ty: int = yy + oy
				var tz: int = zz + oz
				if tx < 0 or ty < 0 or tz < 0 or tx >= sx or ty >= sy or tz >= sz:
					continue
				var ti := tx + sx * (tz + sz * ty)
				if overwrite or data[ti] == 0:
					data[ti] = v


## Makes the model symmetric: copies the low-x half onto the high-x half.
func mirror_x() -> void:
	for yy in sy:
		for zz in sz:
			var base := sx * (zz + sz * yy)
			for xx in sx / 2:
				data[base + sx - 1 - xx] = data[base + xx]


## Makes the model symmetric: copies the low-z half onto the high-z half.
func mirror_z() -> void:
	for yy in sy:
		for zz in sz / 2:
			var a := sx * (zz + sz * yy)
			var b := sx * (sz - 1 - zz + sz * yy)
			for xx in sx:
				data[b + xx] = data[a + xx]


## New model flipped left-right (a cheap mirrored variant).
func flipped_x():
	var m = get_script().new(sx, sy, sz)
	for yy in sy:
		for zz in sz:
			var base := sx * (zz + sz * yy)
			for xx in sx:
				m.data[base + sx - 1 - xx] = data[base + xx]
	_copy_anchors_to(m, 0, true)
	return m


## New model rotated by quarter turns clockwise seen from above (front +Z -> -X -> -Z -> +X).
func rotated(quarter_turns: int):
	var turns := posmod(quarter_turns, 4)
	if turns == 0:
		return duplicate_model()
	var odd := turns % 2 == 1
	var m = get_script().new(sz if odd else sx, sy, sx if odd else sz)
	for yy in sy:
		for zz in sz:
			for xx in sx:
				var v := data[xx + sx * (zz + sz * yy)]
				if v == 0:
					continue
				var nx := xx
				var nz := zz
				match turns:
					1:
						nx = sz - 1 - zz
						nz = xx
					2:
						nx = sx - 1 - xx
						nz = sz - 1 - zz
					3:
						nx = zz
						nz = sx - 1 - xx
				m.data[nx + m.sx * (nz + m.sz * yy)] = v
	_copy_anchors_to(m, turns, false)
	return m
