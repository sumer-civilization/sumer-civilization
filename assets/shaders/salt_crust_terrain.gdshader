shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

// Terrain of the basin diorama (scripts/world/basin_view.gd + terrain_mesher.gd).
// Per-tile state comes from two 64 x 64 nearest-filtered textures, looked up with UV = centre
// of the owning tile / 64 (identical to world XZ / 64 on top faces, stable on walls):
//   data_tex   R moisture, G salinity, B flood depth / 4, A water_flow on channel tiles
//   layout_tex R elevation / 5, G farm_mode / 3, B channel kind / 4, A building present
// Vertex COLOR: r = per-tile variation, g = baked occlusion, a = (material id + 0.5) / 8.
//
// Tonal structure (GDD 5.2 palette): dark moist silt and marsh green on elevation 0-1, warm
// alluvial ochre on the elevation-2 terraces, paler sun-bleached and rockier ground on 3-5,
// darker warm cliff faces in horizontal strata. Moisture is blended across tile borders (the
// three neighbours of the fragment's tile quadrant) and dithered per voxel, so irrigation
// reach shows as a soft dark, green-flecked halo around canals and the river.
// Cost per ground fragment: 8 nearest taps of the two 64 x 64 textures and ~25 hashes; the
// only loop (3 x 3 plate cells) runs on salt crust and inside cracked-earth patches.

uniform sampler2D data_tex : filter_nearest, repeat_disable;
uniform sampler2D layout_tex : filter_nearest, repeat_disable;
// Animated world Y of the river / flood surface.
uniform float water_y = -0.125;
// 0 = none, 1 = hydrology, 2 = elevation.
uniform int lens_mode = 0;
uniform float lens_amount : hint_range(0.0, 1.0) = 0.0;
// 0..1 rain wetness (Deluge).
uniform float storm : hint_range(0.0, 1.0) = 0.0;

group_uniforms ground;
// Bare dry ground per elevation level 0..5.
uniform vec3 col_e0 : source_color = vec3(0.590, 0.465, 0.300);
uniform vec3 col_e1 : source_color = vec3(0.690, 0.545, 0.350);
uniform vec3 col_e2 : source_color = vec3(0.800, 0.640, 0.415);
uniform vec3 col_e3 : source_color = vec3(0.855, 0.705, 0.470);
uniform vec3 col_e4 : source_color = vec3(0.880, 0.765, 0.560);
uniform vec3 col_e5 : source_color = vec3(0.870, 0.790, 0.630);
uniform vec3 col_damp : source_color = vec3(0.40, 0.29, 0.18);
uniform vec3 col_marsh_a : source_color = vec3(0.36, 0.47, 0.21);
uniform vec3 col_marsh_b : source_color = vec3(0.53, 0.61, 0.28);
uniform vec3 col_grass_dry : source_color = vec3(0.66, 0.62, 0.33);
uniform vec3 col_rock : source_color = vec3(0.62, 0.57, 0.50);
uniform vec3 col_packed : source_color = vec3(0.83, 0.68, 0.46);
uniform vec3 col_salt : source_color = vec3(0.91, 0.875, 0.808);
group_uniforms farm;
uniform vec3 col_soil_dry : source_color = vec3(0.60, 0.45, 0.29);
uniform vec3 col_soil_wet : source_color = vec3(0.37, 0.26, 0.17);
uniform vec3 col_barley_dark : source_color = vec3(0.43, 0.56, 0.24);
uniform vec3 col_barley_light : source_color = vec3(0.66, 0.72, 0.31);
uniform vec3 col_gold : source_color = vec3(0.85, 0.64, 0.25);
uniform vec3 col_straw : source_color = vec3(0.72, 0.62, 0.38);
uniform vec3 col_fallow : source_color = vec3(0.42, 0.52, 0.58);
group_uniforms structure;
uniform vec3 col_mudbrick : source_color = vec3(0.784, 0.573, 0.345);
uniform vec3 col_mudbrick_dark : source_color = vec3(0.604, 0.388, 0.22);
uniform vec3 col_riverbed : source_color = vec3(0.60, 0.53, 0.37);
uniform vec3 col_wood : source_color = vec3(0.36, 0.24, 0.14);
// Tint that turns a level's ground colour into its cliff face (darker, warmer).
uniform vec3 cliff_tint : source_color = vec3(0.68, 0.54, 0.43);
uniform vec3 col_strata_a : source_color = vec3(0.66, 0.47, 0.29);
uniform vec3 col_strata_b : source_color = vec3(0.53, 0.36, 0.22);
uniform vec3 col_strata_c : source_color = vec3(0.74, 0.58, 0.38);
uniform vec3 col_strata_d : source_color = vec3(0.45, 0.30, 0.19);
group_uniforms;

varying vec3 w_pos;
varying vec3 w_nrm;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 srgb(vec3 c) {
	return pow(c, vec3(2.2));
}

// Smooth value noise: slow colour drift across plateaus (sampled at voxel centres).
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Distance between the two nearest feature points of a jittered grid: small values trace the
// borders of irregular plates. `v` is in voxels, `cell` the plate size in voxels.
float plate_edge(vec2 v, float cell) {
	vec2 g = v / cell;
	vec2 c = floor(g);
	float f1 = 9.0;
	float f2 = 9.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 o = c + vec2(float(i), float(j));
			vec2 pt = o + vec2(hash21(o + 3.1), hash21(o + 7.7));
			float dist = distance(g, pt);
			if (dist < f1) {
				f2 = f1;
				f1 = dist;
			} else if (dist < f2) {
				f2 = dist;
			}
		}
	}
	return f2 - f1;
}

// Dry ground colour of an elevation (levels 0..5, fractional values blend).
vec3 elev_color(float e) {
	vec3 c = mix(col_e0, col_e1, clamp(e, 0.0, 1.0));
	c = mix(c, col_e2, clamp(e - 1.0, 0.0, 1.0));
	c = mix(c, col_e3, clamp(e - 2.0, 0.0, 1.0));
	c = mix(c, col_e4, clamp(e - 3.0, 0.0, 1.0));
	return mix(c, col_e5, clamp(e - 4.0, 0.0, 1.0));
}

// Moisture a neighbouring tile contributes to the blend on a tile of elevation `elev`:
// water does not soak up or down a cliff, the river only wets its low banks, and a channel
// can only add moisture (a dry trench does not dry the soil beside it).
float neighbour_moisture(vec4 nl, float nd_moisture, float elev, float own) {
	int nk = int(nl.b * 4.0 + 0.5);
	if (nk == 1) {
		return elev < 1.5 ? nd_moisture : own;
	}
	if (abs(nl.r * 5.0 - elev) > 0.5) {
		return own;
	}
	return nk >= 2 ? max(own, nd_moisture) : nd_moisture;
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 d = textureLod(data_tex, UV, 0.0);
	vec4 l = textureLod(layout_tex, UV, 0.0);
	float moisture = d.r;
	float sal = d.g;
	float flow = d.a;
	float elev = l.r * 5.0;
	int farm = int(l.g * 3.0 + 0.5);
	int kind = int(l.b * 4.0 + 0.5);
	bool built = l.a > 0.5;
	float tvar = COLOR.r;
	float ao = COLOR.g;
	int mat = int(COLOR.a * 8.0);
	bool top = w_nrm.y > 0.5;

	// Voxel-quantised pattern coordinates (8 voxels per tile); walls use (along, up).
	vec2 pc = top ? w_pos.xz : vec2(w_pos.x + w_pos.z, w_pos.y);
	vec2 vox = floor(pc * 8.0 + 0.001);
	// Voxel centre in tile units: every low-frequency pattern is sampled here, so gradients
	// stay stepped per voxel.
	vec2 vp = (vox + 0.5) / 8.0;
	float n_fine = hash21(vox);
	float n_coarse = hash21(floor(pc * 2.0 + 0.001) + 31.7);
	float n_blot = mix(n_coarse, n_fine, 0.45);
	// Painted detail (tufts, pebbles, grain) calms down towards the far overview, where a
	// voxel is about a pixel wide and would only shimmer.
	float detail = clamp(1.25 - length(VERTEX) / 90.0, 0.35, 1.0);

	// --- neighbourhood: the three tiles of this fragment's tile quadrant -------------------
	vec2 ts = vec2(1.0 / 64.0);
	vec2 vq = (floor(fract(w_pos.xz) * 8.0 + 0.001) + 0.5) / 8.0;
	vec2 sgn = vec2(vq.x < 0.5 ? -1.0 : 1.0, vq.y < 0.5 ? -1.0 : 1.0);
	// Distance from the voxel centre to the tile edge shared with each quadrant neighbour.
	vec2 edge = 0.5 - abs(vq - 0.5);
	vec4 l_h = l;
	vec4 l_v = l;
	vec4 l_d = l;
	float m_smooth = moisture;
	if (top) {
		vec2 uv_h = UV + vec2(sgn.x * ts.x, 0.0);
		vec2 uv_v = UV + vec2(0.0, sgn.y * ts.y);
		vec2 uv_d = UV + sgn * ts;
		l_h = textureLod(layout_tex, uv_h, 0.0);
		l_v = textureLod(layout_tex, uv_v, 0.0);
		l_d = textureLod(layout_tex, uv_d, 0.0);
		if (mat == 0) {
			float m_h = neighbour_moisture(l_h, textureLod(data_tex, uv_h, 0.0).r, elev, moisture);
			float m_v = neighbour_moisture(l_v, textureLod(data_tex, uv_v, 0.0).r, elev, moisture);
			float m_d = neighbour_moisture(l_d, textureLod(data_tex, uv_d, 0.0).r, elev, moisture);
			vec2 w = abs(vq - 0.5);
			m_smooth = mix(mix(moisture, m_h, w.x), mix(m_v, m_d, w.x), w.y);
		}
	}

	float wet = smoothstep(0.06, 0.75, moisture);
	float roughness = 0.95;
	float spec = 0.08;

	// --- bare ground -------------------------------------------------------------------------
	// Base tone of the level, with large soft patches: paler dust, ruddier hard-pan.
	float drift = vnoise(vp / 8.5) * 0.62 + vnoise(vp / 3.1 + 40.0) * 0.38;
	float hue = vnoise(vp / 5.7 + 17.3);
	vec3 ground = elev_color(elev);
	float dusty = clamp((drift - 0.54) / 0.14 + (n_fine - 0.5) * 0.5, 0.0, 1.0);
	float ruddy = clamp((0.44 - drift) / 0.14 + (n_fine - 0.5) * 0.5, 0.0, 1.0);
	ground = mix(ground, ground * vec3(1.075, 1.07, 1.05), dusty);
	ground = mix(ground, ground * vec3(0.90, 0.85, 0.79), ruddy);
	ground *= mix(vec3(1.03, 0.99, 0.94), vec3(0.98, 1.0, 1.04), hue);
	ground *= 0.985 + 0.03 * tvar;
	ground *= 1.0 + 0.05 * (n_fine - 0.5) * detail;

	// Moisture: dithered so the reach of a canal fades out in flecks instead of tile squares.
	float damp = smoothstep(0.02, 0.58, m_smooth);
	float damp_d = clamp(damp + (n_blot - 0.5) * 0.3 * step(0.02, damp), 0.0, 1.0);
	float low = 1.0 - smoothstep(0.6, 1.7, elev);          // marsh levels 0-1
	float high = smoothstep(2.4, 3.6, elev);               // rocky levels 3-5
	float yard = (built && farm == 0) ? 1.0 : 0.0;
	ground = mix(ground, col_damp * (0.94 + 0.12 * n_fine), damp_d * mix(0.56, 0.66, low));
	// Green: thick marsh on the low banks, grass flecks wherever irrigation reaches higher up.
	float green_cover = m_smooth * mix(0.56, 0.92, low) * (1.0 - 0.8 * yard);
	float n_green = mix(hash21(floor(pc * 4.0 + 0.001) + 12.9), hash21(vox + 57.1), 0.5);
	float green_mask = step(1.0 - green_cover, n_green) * step(0.03, m_smooth);
	vec3 green = mix(col_marsh_a, col_marsh_b, hash21(vox + 3.3));
	green = mix(green, col_grass_dry, (1.0 - damp) * 0.6);
	ground = mix(ground, green, green_mask * 0.9);

	// Sparse painted detail on dry ground: grass tufts, pebbles, gravel on the high mounds,
	// patches of cracked hard-pan.
	float dry_detail = (1.0 - green_mask) * (1.0 - yard * 0.7);
	{
		// Tufts: at most one per 5 x 5 voxel cell, 1-3 voxels.
		vec2 cell = floor(vox / 5.0);
		float h0 = hash21(cell + 91.7);
		float density = mix(0.20, 0.07, high) + 0.25 * damp;
		vec2 centre = cell * 5.0 + 1.0 + floor(vec2(hash21(cell + 13.1), hash21(cell + 29.9)) * 3.0);
		vec2 dv = vox - centre;
		float blade = 0.0;
		if (dv == vec2(0.0)) blade = 1.0;
		else if (dv == vec2(1.0, 0.0) && h0 < density * 0.6) blade = 0.75;
		else if (dv == vec2(0.0, -1.0) && h0 < density * 0.35) blade = 0.85;
		blade *= step(h0, density) * dry_detail * detail;
		vec3 tuft = mix(col_grass_dry, col_marsh_a, damp * 0.8) * (0.8 + 0.25 * blade);
		ground = mix(ground, tuft, blade * 0.85);

		// Pebbles: a light voxel with its shadow voxel to the north-east (away from the sun).
		vec2 pcell = floor(vox / 7.0);
		float hp = hash21(pcell + 5.5);
		float pdens = mix(0.10, 0.34, high);
		vec2 pcentre = pcell * 7.0 + 1.0 + floor(vec2(hash21(pcell + 41.3), hash21(pcell + 77.7)) * 5.0);
		vec2 pv = vox - pcentre;
		float pebble = (pv == vec2(0.0) ? 1.0 : 0.0) * step(hp, pdens) * dry_detail * detail;
		float pshadow = (pv == vec2(1.0, -1.0) ? 1.0 : 0.0) * step(hp, pdens) * dry_detail * detail;
		ground = mix(ground, col_rock * (0.95 + 0.25 * hp), pebble * 0.8);
		ground *= 1.0 - 0.2 * pshadow;

		// Gravel fields on the high mounds: cool grey speckle in mid-size patches.
		float gravel = smoothstep(0.58, 0.72, vnoise(vp * 0.9 + 63.0)) * high * dry_detail;
		ground = mix(ground, col_rock * (0.9 + 0.3 * n_fine), gravel * step(0.62, hash21(vox + 19.4)) * 0.55 * detail);

		// Cracked hard-pan in the ruddy patches of dry terraces.
		float crack_zone = ruddy * (1.0 - damp) * step(1.5, elev) * dry_detail * (1.0 - yard);
		if (crack_zone > 0.05 && top) {
			float crack = step(plate_edge(vox + 0.5, 5.0), 0.11);
			ground *= 1.0 - 0.17 * crack * crack_zone * detail;
		}
	}
	// Trodden yard under buildings.
	ground = mix(ground, col_packed * (0.96 + 0.07 * n_fine) * (0.92 + 0.03 * elev), yard * 0.62);

	// Salt creeps in as pale blotches, then takes over the tile.
	float crust = clamp((sal - 0.15) / 0.55, 0.0, 1.0);
	float salt_mask = step(n_blot, crust * 1.18) * step(0.001, crust);

	vec3 albedo = ground;
	if (mat == 0) {
		if (farm != 0) {
			// One-voxel bare ridge where the plot ends.
			float margin = 0.0;
			if (edge.x < 0.125 && l_h.g < 0.1) margin = 1.0;
			if (edge.y < 0.125 && l_v.g < 0.1) margin = 1.0;
			vec3 soil = mix(col_soil_dry, col_soil_wet, wet);
			soil *= 0.9 + 0.2 * n_fine;
			float row = step(0.5, fract(w_pos.z * 4.0 + 0.001));
			if (farm == 3) {
				// Fallow flush: standing water leaching the salt out, blue-grey sheen.
				float puddle = step(0.35, n_coarse);
				albedo = mix(soil, col_fallow * (0.92 + 0.12 * n_fine), (0.45 + 0.4 * puddle) * (1.0 - margin));
				albedo = mix(albedo, soil * 0.8, row * 0.18);
				roughness = mix(0.9, 0.22, puddle * (1.0 - margin));
				spec = 0.5;
				crust *= 0.75;
				salt_mask = step(n_blot, crust * 1.18) * step(0.001, crust) * (1.0 - puddle * 0.6);
			} else {
				vec3 lush = mix(col_barley_dark, col_barley_light, n_fine);
				if (farm == 1) {
					lush = mix(lush, col_gold * (0.9 + 0.2 * n_fine), 0.5);
				}
				vec3 parched = col_straw * (0.8 + 0.3 * n_fine);
				vec3 crop = mix(parched, lush, smoothstep(0.1, 0.45, moisture));
				// Salt stunts the crop: rows thin out and yellow before the crust wins.
				crop = mix(crop, col_straw, crust * 0.6);
				float cover = row * (1.0 - margin);
				cover *= step(crust * 0.7, hash21(vox + 5.3) + 0.25);
				albedo = mix(soil, crop, cover);
				// Fake height: crop rows a touch brighter on top of dark furrows.
				albedo *= mix(0.86, 1.06, cover);
			}
			albedo = mix(albedo, soil, margin * 0.6);
		}
	} else if (mat == 1) {
		// Cliff face: the earth of the level it cuts through, darker and warmer, in two-voxel
		// strata that line up across the map (they depend on world height only).
		float row = floor(w_pos.y * 8.0 + 0.001);
		float wobble = floor(hash21(vec2(floor(pc.x * 1.0 + 0.001), 3.0)) * 2.0);
		float band = floor((row + wobble) / 2.0);
		float tone = hash21(vec2(band, 7.0));
		vec3 earth = elev_color(clamp((row + 0.5) / 4.0 + 0.6, 0.0, 5.0)) * cliff_tint;
		earth = mix(earth, earth * vec3(0.80, 0.73, 0.66), step(0.55, tone));
		earth = mix(earth, earth * vec3(1.14, 1.11, 1.06), step(tone, 0.25));
		// Thin seam between layers and grain.
		earth *= 1.0 - 0.07 * (1.0 - mod(row + wobble, 2.0));
		earth *= 0.96 + 0.08 * n_fine;
		// Sunlit lip: the top voxel row keeps the colour of the ground above.
		float lip = step(elev * 0.5 - w_pos.y, 0.125);
		albedo = mix(earth, ground * 0.93, lip * 0.75);
		albedo = mix(albedo, col_damp, wet * 0.4);
		albedo *= 0.97 + 0.06 * tvar;
		salt_mask *= 0.5;
	} else if (mat == 2) {
		// Slab skirt: cut-earth strata.
		float surface = (kind == 1) ? -0.6 : elev * 0.5;
		float shift = (hash21(vec2(floor(pc.x * 2.0 + 0.001), 3.0)) - 0.5) * 0.25;
		float yy = floor((w_pos.y + shift) * 8.0 + 0.001) / 8.0;
		vec3 strata;
		if (surface - w_pos.y < 0.13) {
			strata = mix(elev_color(elev), col_damp, 0.25 + wet * 0.5) * 0.9;
		} else if (yy > 1.0) {
			strata = elev_color(yy * 2.0 + 0.5) * cliff_tint * (0.94 + 0.1 * mod(floor(yy * 4.0), 2.0));
		} else if (yy > -0.5) {
			strata = col_strata_a;
		} else if (yy > -0.95) {
			strata = col_strata_b;
		} else if (yy > -1.2) {
			strata = col_strata_c;
		} else if (yy > -1.75) {
			strata = col_strata_b * 0.92;
		} else {
			strata = col_strata_d;
		}
		albedo = strata * (0.92 + 0.14 * n_fine) * (0.96 + 0.08 * tvar);
		salt_mask = 0.0;
		crust = 0.0;
	} else if (mat == 3) {
		albedo = col_riverbed * (0.88 + 0.2 * n_fine) * (0.95 + 0.1 * tvar);
		salt_mask = 0.0;
		crust = 0.0;
	} else if (mat == 4) {
		float joint = mod(vox.x + vox.y, 2.0);
		albedo = (top ? col_mudbrick : col_mudbrick_dark) * (0.93 + 0.07 * joint + 0.08 * (n_fine - 0.5));
		salt_mask = 0.0;
		crust = 0.0;
	} else if (mat == 5) {
		float running = step(0.004, flow);
		albedo = mix(elev_color(elev) * 0.72, col_damp * 0.7, running) * (0.92 + 0.14 * n_fine);
		albedo *= top ? 1.0 : 0.85;
		salt_mask = 0.0;
		crust = 0.0;
	} else {
		albedo = col_wood * (0.85 + 0.3 * mod(vox.x, 2.0) * 0.5 + 0.15 * n_fine);
		salt_mask = 0.0;
		crust = 0.0;
	}

	// --- voxel edge shading on ground tops: soft contact shadow at the foot of higher
	// neighbours, a one-voxel sunlit lip along drop-offs (keeps terraces readable from afar) --
	if (top && mat == 0) {
		vec3 n_elev = vec3(l_h.r, l_v.r, l_d.r) * 5.0;
		bvec3 n_river = bvec3(int(l_h.b * 4.0 + 0.5) == 1, int(l_v.b * 4.0 + 0.5) == 1, int(l_d.b * 4.0 + 0.5) == 1);
		vec3 n_dist = vec3(edge.x, edge.y, length(edge));
		float occ = 0.0;
		float rim = 0.0;
		for (int k = 0; k < 3; k++) {
			float rise = n_river[k] ? -1.0 : n_elev[k] - elev;
			if (rise > 0.5) {
				// Taller steps throw a wider, deeper contact shadow.
				float reach = min(0.3 + 0.1 * rise, 0.5);
				float o = clamp(1.0 - n_dist[k] / reach, 0.0, 1.0);
				occ = max(occ, o * o * min(0.75 + 0.15 * rise, 1.0));
			} else if (rise < -0.5) {
				rim = max(rim, step(k == 2 ? max(edge.x, edge.y) : n_dist[k], 0.125));
			}
		}
		albedo *= 1.0 - 0.42 * occ;
		albedo *= 1.0 + 0.13 * rim * (1.0 - occ);
	}

	// --- salt crust ------------------------------------------------------------------------
	if (crust > 0.0) {
		vec3 salt = col_salt * (0.93 + 0.09 * n_fine);
		// Cracked plates: voxel-wide dark joints between irregular cells.
		float crack = step(plate_edge(vox + 0.5, 4.0), 0.2);
		salt *= 1.0 - 0.2 * crack * smoothstep(0.3, 0.8, crust);
		albedo = mix(albedo, salt, crust * 0.3);
		albedo = mix(albedo, salt, salt_mask * 0.92);
		// Sparkle: the odd crystal catches the sun.
		float twinkle = step(0.988, hash21(vox + floor(TIME * 2.5) * 3.71));
		albedo += vec3(0.22) * twinkle * salt_mask;
		roughness = mix(roughness, 0.7, salt_mask);
	}

	// --- water line: damp band just above the surface; below it the ground sinks into
	// silt-teal and darkens with depth, so a rising flood reads as water over land -----------
	float below = water_y - w_pos.y;
	albedo *= mix(1.0, 0.7, smoothstep(-0.11, -0.01, below));
	albedo = mix(albedo, albedo * vec3(0.52, 0.80, 0.80), smoothstep(0.0, 0.28, below));
	albedo *= mix(1.0, 0.42, smoothstep(0.2, 1.5, below));

	// Rain-soaked ground during the storm.
	albedo = mix(albedo, albedo * vec3(0.70, 0.66, 0.63), storm);
	roughness = mix(roughness, min(roughness, 0.45), storm);
	spec = mix(spec, 0.4, storm);

	albedo *= mix(0.58, 1.0, ao);

	// --- lenses ----------------------------------------------------------------------------
	vec3 emission = vec3(0.0);
	if (lens_amount > 0.001) {
		vec3 lc;
		vec2 tp = fract(w_pos.xz);
		float hatch = step(0.5, fract((w_pos.x + w_pos.z) * 2.0 + 0.001));
		if (lens_mode == 1) {
			// Hydrology: dry = grey, moisture = blues, salinity = white -> red hatching.
			vec3 dry_c = srgb(vec3(0.60, 0.59, 0.57));
			vec3 moist_a = srgb(vec3(0.62, 0.78, 0.92));
			vec3 moist_b = srgb(vec3(0.16, 0.42, 0.86));
			lc = mix(dry_c, moist_a, smoothstep(0.02, 0.35, moisture));
			lc = mix(lc, moist_b, smoothstep(0.35, 1.0, moisture));
			if (farm != 0) {
				lc *= 0.9 + 0.1 * step(0.5, fract(w_pos.z * 2.0 + 0.001));
			}
			float salty = smoothstep(0.1, 0.25, sal);
			vec3 salt_c = mix(srgb(vec3(1.0, 0.97, 0.92)), srgb(vec3(0.86, 0.16, 0.12)), smoothstep(0.25, 0.8, sal));
			float salt_cover = step(1.0 - (0.3 + 0.55 * sal), fract((w_pos.x + w_pos.z) * 2.0 + 0.001));
			if (top) {
				lc = mix(lc, salt_c, salty * salt_cover);
			}
			if (kind == 1) {
				lc = srgb(vec3(0.10, 0.30, 0.72));
			} else if (kind >= 2) {
				vec3 running_c = srgb(vec3(0.30, 0.86, 0.96));
				vec3 dry_canal = srgb(vec3(0.30, 0.27, 0.25));
				lc = mix(dry_canal, running_c, step(0.004, flow) * (0.55 + 0.45 * flow));
				if (kind == 4) {
					lc = mix(lc, srgb(vec3(0.95, 0.45, 0.1)), 0.75);
				}
				if (mat == 4) {
					lc *= 0.7;
				}
			}
		} else {
			// Elevation: one clear band per level, flooded tiles hatched in lapis.
			int level = int(elev + 0.5);
			if (level <= 0) lc = srgb(vec3(0.33, 0.55, 0.38));
			else if (level == 1) lc = srgb(vec3(0.62, 0.74, 0.35));
			else if (level == 2) lc = srgb(vec3(0.90, 0.82, 0.42));
			else if (level == 3) lc = srgb(vec3(0.88, 0.62, 0.26));
			else if (level == 4) lc = srgb(vec3(0.76, 0.40, 0.22));
			else lc = srgb(vec3(0.52, 0.22, 0.20));
			if (kind == 1) {
				lc = srgb(vec3(0.14, 0.30, 0.62));
			} else if (kind >= 2) {
				lc *= 0.72;
			}
			// Flood line: everything the current water level covers.
			float drowned = step(w_pos.y, water_y + 0.001);
			if (kind != 1) {
				lc = mix(lc, srgb(vec3(0.16, 0.32, 0.78)), drowned * (0.55 + 0.35 * hatch));
			}
		}
		if (top) {
			float grid_line = step(min(min(tp.x, 1.0 - tp.x), min(tp.y, 1.0 - tp.y)), 0.03);
			lc *= 1.0 - 0.22 * grid_line;
		} else {
			lc *= 0.72;
		}
		lc *= mix(0.8, 1.0, ao);
		albedo = mix(albedo, lc * 0.85, lens_amount);
		emission = lc * 0.22 * lens_amount;
		roughness = mix(roughness, 1.0, lens_amount);
		spec = mix(spec, 0.0, lens_amount);
	}

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	SPECULAR = spec;
	METALLIC = 0.0;
	EMISSION = emission;
}
