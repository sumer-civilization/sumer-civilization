extends RefCounted
## Turns a VoxelModel into an ArrayMesh.
##
## * Hidden faces are culled.
## * Coplanar faces of one colour are merged greedily, but only where that keeps the baked
##   ambient occlusion exact: faces whose four AO values are equal merge in both directions,
##   faces whose AO is constant along one axis merge along that axis, the rest stay single.
## * Classic per-vertex voxel AO (side/side/corner) is multiplied into the vertex colour and
##   the quad diagonal is flipped where needed so the gradient stays symmetric.
## * Flat normals. Vertex colour alpha carries the palette "grain" for the voxel shader.
## * Emissive palette entries go to a second surface (index 1).
##
## Mesh space: x/z centred on the model (integer voxel offset), y = 0 at the bottom layer,
## `VOXEL_SIZE` world units per voxel.

const Palette := preload("res://scripts/voxel/palette.gd")

const VOXEL_SIZE := 0.125
## Vertex brightness for AO levels 0 (fully occluded corner) .. 3 (open).
const AO_CURVE: Array[float] = [0.48, 0.66, 0.83, 1.0]
## Colour used for the (normally invisible) underside at y = 0.
const UNDERSIDE_COLOR := Palette.MUD_DEEP


## Builds the mesh. Options:
##   greedy     (true)  merge faces
##   ground_ao  (true)  treat the ground below y = 0 as an occluder (contact shadow)
##   underside  (true)  emit the faces under y = 0 (needed for the construction cut-away cap)
## Surface 0 = opaque, surface 1 = emissive (only present when the model has emissive voxels).
## Returns null for an empty model.
static func build(model, options: Dictionary = {}) -> ArrayMesh:
	var arrays := build_arrays(model, options)
	var mesh := ArrayMesh.new()
	for key: String in ["opaque", "emissive"]:
		var part: Dictionary = arrays[key]
		if (part["vertices"] as PackedVector3Array).is_empty():
			continue
		var surface: Array = []
		surface.resize(Mesh.ARRAY_MAX)
		surface[Mesh.ARRAY_VERTEX] = part["vertices"]
		surface[Mesh.ARRAY_NORMAL] = part["normals"]
		surface[Mesh.ARRAY_COLOR] = part["colors"]
		surface[Mesh.ARRAY_INDEX] = part["indices"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
		mesh.surface_set_name(mesh.get_surface_count() - 1, key)
	if mesh.get_surface_count() == 0:
		return null
	return mesh


## Raw arrays: { "opaque": {vertices, normals, colors, indices}, "emissive": {...},
## "quads": int, "has_opaque": bool, "has_emissive": bool }.
static func build_arrays(model, options: Dictionary = {}) -> Dictionary:
	var greedy: bool = options.get("greedy", true)
	var ground_ao: bool = options.get("ground_ao", true)
	var underside: bool = options.get("underside", true)

	var sx: int = model.sx
	var sy: int = model.sy
	var sz: int = model.sz
	var src: PackedByteArray = model.data
	var px := sx + 2
	var py := sy + 2
	var pz := sz + 2
	# Padded copies: `vox` for culling/colour, `occ` for ambient occlusion.
	var vox := PackedByteArray()
	vox.resize(px * py * pz)
	var occ := PackedByteArray()
	occ.resize(px * py * pz)
	var lo := Vector3i(sx, sy, sz)
	var hi := Vector3i(-1, -1, -1)
	var si := 0
	for y in sy:
		for z in sz:
			var row := 1 + px * ((z + 1) + pz * (y + 1))
			for x in sx:
				var v := src[si]
				si += 1
				if v == 0:
					continue
				vox[row + x] = v
				if v < Palette.FIRST_EMISSIVE or v > Palette.LAST_EMISSIVE:
					occ[row + x] = 1
				if x < lo.x: lo.x = x
				if y < lo.y: lo.y = y
				if z < lo.z: lo.z = z
				if x > hi.x: hi.x = x
				if y > hi.y: hi.y = y
				if z > hi.z: hi.z = z
	var out_opaque := {"vertices": PackedVector3Array(), "normals": PackedVector3Array(), "colors": PackedColorArray(), "indices": PackedInt32Array()}
	var out_emissive := {"vertices": PackedVector3Array(), "normals": PackedVector3Array(), "colors": PackedColorArray(), "indices": PackedInt32Array()}
	var result := {"opaque": out_opaque, "emissive": out_emissive, "quads": 0, "has_opaque": false, "has_emissive": false}
	if hi.x < 0:
		return result
	if ground_ao:
		for z in pz:
			for x in px:
				occ[x + px * z] = 1

	var palette := Palette.colors()
	var strides: Array[int] = [1, px * pz, px]            # x, y, z
	var sizes: Array[int] = [sx, sy, sz]
	var lows: Array[int] = [lo.x, lo.y, lo.z]
	var highs: Array[int] = [hi.x, hi.y, hi.z]
	var unit: Array[Vector3] = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
	var origin := Vector3(-(sx / 2), 0, -(sz / 2))

	var o_v: PackedVector3Array = out_opaque["vertices"]
	var o_n: PackedVector3Array = out_opaque["normals"]
	var o_c: PackedColorArray = out_opaque["colors"]
	var o_i: PackedInt32Array = out_opaque["indices"]
	var e_v: PackedVector3Array = out_emissive["vertices"]
	var e_n: PackedVector3Array = out_emissive["normals"]
	var e_c: PackedColorArray = out_emissive["colors"]
	var e_i: PackedInt32Array = out_emissive["indices"]
	var quads := 0
	var first_emissive := Palette.FIRST_EMISSIVE
	var last_emissive := Palette.LAST_EMISSIVE

	# axis d with in-plane axes (u, v) chosen so that e_u x e_v = +e_d.
	for d in 3:
		var u := (d + 1) % 3
		var v_axis := (d + 2) % 3
		var sd := strides[d]
		var su := strides[u]
		var sv := strides[v_axis]
		var nu := sizes[u]
		var nv := sizes[v_axis]
		var u0 := lows[u]
		var u1 := highs[u]
		var v0 := lows[v_axis]
		var v1 := highs[v_axis]
		var ed := unit[d]
		var eu := unit[u]
		var ev := unit[v_axis]
		var mask := PackedInt32Array()
		mask.resize(nu * nv)
		for sign_i in 2:
			var positive := sign_i == 1
			var step := sd if positive else -sd
			var normal := ed if positive else -ed
			for i in range(lows[d], highs[d] + 1):
				# --- build the face mask of this slice
				var any := false
				var forced_bottom := d == 1 and not positive and i == 0
				if forced_bottom and not underside:
					continue
				var slice_base := (strides[0] + strides[1] + strides[2]) + i * sd
				for b in range(v0, v1 + 1):
					var p := slice_base + u0 * su + b * sv
					var m := u0 + b * nu
					for a in range(u0, u1 + 1):
						var c := vox[p]
						if c != 0:
							if forced_bottom:
								mask[m] = UNDERSIDE_COLOR | 0xFF00
								any = true
							elif vox[p + step] == 0:
								var q := p + step
								var s_um := occ[q - su]
								var s_up := occ[q + su]
								var s_vm := occ[q - sv]
								var s_vp := occ[q + sv]
								var a00 := 0 if (s_um + s_vm == 2) else 3 - s_um - s_vm - occ[q - su - sv]
								var a10 := 0 if (s_up + s_vm == 2) else 3 - s_up - s_vm - occ[q + su - sv]
								var a11 := 0 if (s_up + s_vp == 2) else 3 - s_up - s_vp - occ[q + su + sv]
								var a01 := 0 if (s_um + s_vp == 2) else 3 - s_um - s_vp - occ[q - su + sv]
								mask[m] = c | (a00 << 8) | (a10 << 10) | (a11 << 12) | (a01 << 14)
								any = true
						p += su
						m += 1
				if not any:
					continue
				# --- merge and emit
				var plane := float(i + (1 if positive else 0))
				for b in range(v0, v1 + 1):
					var a := u0
					while a <= u1:
						var m := a + b * nu
						var k := mask[m]
						if k == 0:
							a += 1
							continue
						var a00 := (k >> 8) & 3
						var a10 := (k >> 10) & 3
						var a11 := (k >> 12) & 3
						var a01 := (k >> 14) & 3
						var w := 1
						var h := 1
						if greedy:
							var along_u := a00 == a10 and a01 == a11
							var along_v := a00 == a01 and a10 == a11
							if along_u:
								while a + w <= u1 and mask[m + w] == k:
									w += 1
							if along_v:
								var grow := true
								while grow and b + h <= v1:
									var row := m + h * nu
									for t in w:
										if mask[row + t] != k:
											grow = false
											break
									if grow:
										h += 1
						for hh in h:
							var row := m + hh * nu
							for t in w:
								mask[row + t] = 0
						# emit quad
						var c := k & 0xFF
						var col := palette[c]
						var base := origin + ed * plane + eu * float(a) + ev * float(b)
						var p00 := base * VOXEL_SIZE
						var p10 := (base + eu * float(w)) * VOXEL_SIZE
						var p11 := (base + eu * float(w) + ev * float(h)) * VOXEL_SIZE
						var p01 := (base + ev * float(h)) * VOXEL_SIZE
						var flip_diag := a00 + a11 < a01 + a10
						if c >= first_emissive and c <= last_emissive:
							var n0 := e_v.size()
							e_v.append(p00); e_v.append(p10); e_v.append(p11); e_v.append(p01)
							e_n.append(normal); e_n.append(normal); e_n.append(normal); e_n.append(normal)
							e_c.append(col); e_c.append(col); e_c.append(col); e_c.append(col)
							if positive:
								e_i.append(n0); e_i.append(n0 + 2); e_i.append(n0 + 1)
								e_i.append(n0); e_i.append(n0 + 3); e_i.append(n0 + 2)
							else:
								e_i.append(n0); e_i.append(n0 + 1); e_i.append(n0 + 2)
								e_i.append(n0); e_i.append(n0 + 2); e_i.append(n0 + 3)
						else:
							var n0 := o_v.size()
							o_v.append(p00); o_v.append(p10); o_v.append(p11); o_v.append(p01)
							o_n.append(normal); o_n.append(normal); o_n.append(normal); o_n.append(normal)
							var f := AO_CURVE[a00]
							o_c.append(Color(col.r * f, col.g * f, col.b * f, col.a))
							f = AO_CURVE[a10]
							o_c.append(Color(col.r * f, col.g * f, col.b * f, col.a))
							f = AO_CURVE[a11]
							o_c.append(Color(col.r * f, col.g * f, col.b * f, col.a))
							f = AO_CURVE[a01]
							o_c.append(Color(col.r * f, col.g * f, col.b * f, col.a))
							if flip_diag:
								# diagonal 10-01
								if positive:
									o_i.append(n0); o_i.append(n0 + 3); o_i.append(n0 + 1)
									o_i.append(n0 + 1); o_i.append(n0 + 3); o_i.append(n0 + 2)
								else:
									o_i.append(n0); o_i.append(n0 + 1); o_i.append(n0 + 3)
									o_i.append(n0 + 1); o_i.append(n0 + 2); o_i.append(n0 + 3)
							else:
								# diagonal 00-11
								if positive:
									o_i.append(n0); o_i.append(n0 + 2); o_i.append(n0 + 1)
									o_i.append(n0); o_i.append(n0 + 3); o_i.append(n0 + 2)
								else:
									o_i.append(n0); o_i.append(n0 + 1); o_i.append(n0 + 2)
									o_i.append(n0); o_i.append(n0 + 2); o_i.append(n0 + 3)
						quads += 1
						a += w
	out_opaque["vertices"] = o_v
	out_opaque["normals"] = o_n
	out_opaque["colors"] = o_c
	out_opaque["indices"] = o_i
	out_emissive["vertices"] = e_v
	out_emissive["normals"] = e_n
	out_emissive["colors"] = e_c
	out_emissive["indices"] = e_i
	result["quads"] = quads
	result["has_opaque"] = not o_v.is_empty()
	result["has_emissive"] = not e_v.is_empty()
	return result


## Triangle count of a mesh built by this mesher (all surfaces).
static func triangle_count(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		total += idx.size() / 3
	return total
