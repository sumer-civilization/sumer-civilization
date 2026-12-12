shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

// Terrain of the basin diorama (scripts/world/basin_view.gd + terrain_mesher.gd).
// Per-tile state comes from two 64 x 64 nearest-filtered textures, looked up with UV = centre
// of the owning tile / 64 (identical to world XZ / 64 on top faces, stable on walls):
//   data_tex   R moisture, G salinity, B flood depth / 4, A water_flow on channel tiles
//   layout_tex R elevation / 5, G farm_mode / 3, B channel kind / 4, A building present
// Vertex COLOR: r = per-tile variation, g = baked occlusion, a = (material id + 0.5) / 8.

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
uniform vec3 col_dry : source_color = vec3(0.78, 0.615, 0.395);
uniform vec3 col_dry_pale : source_color = vec3(0.865, 0.735, 0.515);
uniform vec3 col_damp : source_color = vec3(0.52, 0.38, 0.24);
uniform vec3 col_marsh_a : source_color = vec3(0.42, 0.52, 0.25);
uniform vec3 col_marsh_b : source_color = vec3(0.56, 0.62, 0.30);
uniform vec3 col_packed : source_color = vec3(0.80, 0.63, 0.41);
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
uniform vec3 col_riverbed : source_color = vec3(0.62, 0.55, 0.38);
uniform vec3 col_wood : source_color = vec3(0.36, 0.24, 0.14);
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

// Smooth value noise, used at tile resolution for slow colour drift across plateaus.
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Distance between the two nearest feature points of a jittered grid (cell = 4 voxels):
// small values trace the borders of irregular plates. `v` is in voxels.
float plate_edge(vec2 v) {
	vec2 g = v / 4.0;
	vec2 cell = floor(g);
	float f1 = 9.0;
	float f2 = 9.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 o = cell + vec2(float(i), float(j));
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
	float n_fine = hash21(vox);
	float n_coarse = hash21(floor(pc * 2.0 + 0.001) + 31.7);
	float n_blot = mix(n_coarse, n_fine, 0.45);

	float wet = smoothstep(0.06, 0.75, moisture);
	float roughness = 0.95;
	float spec = 0.08;

	// --- bare ground: sun-baked ochre -> damp silt -> marsh green near the water -----------
	vec2 tile_xy = UV * 64.0;
	float drift = vnoise(tile_xy / 5.5) * 0.65 + vnoise(tile_xy / 2.1 + 40.0) * 0.35;
	vec3 dry = mix(col_dry, col_dry_pale, smoothstep(0.25, 0.8, drift));
	vec3 ground = mix(dry, col_damp, wet * 0.78);
	// Higher terraces are a little more sun-bleached.
	ground *= 0.93 + 0.03 * elev;
	ground *= 0.93 + 0.14 * tvar;
	ground *= 0.96 + 0.08 * n_fine;
	// Scattered pebbles and scuffs on dry ground.
	ground *= 1.0 - 0.12 * step(0.94, n_fine) * (1.0 - wet);
	ground *= 1.0 + 0.06 * step(0.96, hash21(vox + 71.3)) * (1.0 - wet);
	float marsh = wet * (1.0 - smoothstep(0.6, 1.7, elev));
	float marsh_mask = step(1.0 - marsh * 0.8, n_blot);
	ground = mix(ground, mix(col_marsh_a, col_marsh_b, n_fine), marsh_mask * 0.88);
	if (built && farm == 0) {
		ground = mix(ground, col_packed * (0.95 + 0.08 * n_fine), 0.75);
	}

	// Salt creeps in as pale blotches, then takes over the tile.
	float crust = clamp((sal - 0.15) / 0.55, 0.0, 1.0);
	float salt_mask = step(n_blot, crust * 1.18) * step(0.001, crust);

	vec3 albedo = ground;
	if (mat == 0) {
		if (farm != 0) {
			vec2 tp = fract(w_pos.xz);
			vec2 ts = vec2(1.0 / 64.0);
			// One-voxel bare ridge where the plot ends.
			float margin = 0.0;
			if (tp.x < 0.125 && textureLod(layout_tex, UV - vec2(ts.x, 0.0), 0.0).g < 0.1) margin = 1.0;
			if (tp.x > 0.875 && textureLod(layout_tex, UV + vec2(ts.x, 0.0), 0.0).g < 0.1) margin = 1.0;
			if (tp.y < 0.125 && textureLod(layout_tex, UV - vec2(0.0, ts.y), 0.0).g < 0.1) margin = 1.0;
			if (tp.y > 0.875 && textureLod(layout_tex, UV + vec2(0.0, ts.y), 0.0).g < 0.1) margin = 1.0;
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
		// Cliff face: the owning tile's earth, darker, in voxel layers.
		vec3 earth = mix(col_strata_a, col_damp, 0.15 + wet * 0.6) * (0.94 + 0.12 * tvar);
		albedo = mix(ground * 0.8, earth, 0.75);
		albedo *= 0.86 + 0.08 * mod(vox.y, 2.0) + 0.08 * (n_fine - 0.5);
		salt_mask *= 0.5;
	} else if (mat == 2) {
		// Slab skirt: cut-earth strata.
		float surface = (kind == 1) ? -0.6 : elev * 0.5;
		float shift = (hash21(vec2(floor(pc.x * 2.0 + 0.001), 3.0)) - 0.5) * 0.25;
		float yy = floor((w_pos.y + shift) * 8.0 + 0.001) / 8.0;
		vec3 strata;
		if (surface - w_pos.y < 0.13) {
			strata = mix(col_dry, col_damp, 0.3 + wet * 0.5) * 0.86;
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
		albedo = mix(col_dry * 0.78, col_damp * 0.62, running) * (0.92 + 0.14 * n_fine);
		albedo *= top ? 1.0 : 0.85;
		salt_mask = 0.0;
		crust = 0.0;
	} else {
		albedo = col_wood * (0.85 + 0.3 * mod(vox.x, 2.0) * 0.5 + 0.15 * n_fine);
		salt_mask = 0.0;
		crust = 0.0;
	}

	// --- voxel edge shading on ground tops: contact shadow under higher neighbours, a
	// one-voxel highlight along drop-offs (keeps terraces readable from the far overview) --
	if (top && mat == 0) {
		vec2 ts = vec2(1.0 / 64.0);
		vec2 vq = (floor(fract(w_pos.xz) * 8.0 + 0.001) + 0.5) / 8.0;
		vec4 dist = vec4(vq.x, 1.0 - vq.x, vq.y, 1.0 - vq.y);
		vec4 nb[4];
		nb[0] = textureLod(layout_tex, UV - vec2(ts.x, 0.0), 0.0);
		nb[1] = textureLod(layout_tex, UV + vec2(ts.x, 0.0), 0.0);
		nb[2] = textureLod(layout_tex, UV - vec2(0.0, ts.y), 0.0);
		nb[3] = textureLod(layout_tex, UV + vec2(0.0, ts.y), 0.0);
		float occ = 0.0;
		float rim = 0.0;
		for (int k = 0; k < 4; k++) {
			float ne = nb[k].r * 5.0;
			bool n_river = int(nb[k].b * 4.0 + 0.5) == 1;
			if (ne > elev + 0.5 && !n_river) {
				occ = max(occ, 1.0 - dist[k] / 0.4);
			} else if (ne < elev - 0.5 || n_river) {
				rim = max(rim, step(dist[k], 0.125));
			}
		}
		albedo *= 1.0 - 0.3 * clamp(occ, 0.0, 1.0);
		albedo *= 1.0 + 0.09 * rim;
	}

	// --- salt crust ------------------------------------------------------------------------
	if (crust > 0.0) {
		vec3 salt = col_salt * (0.93 + 0.09 * n_fine);
		// Cracked plates: voxel-wide dark joints between irregular cells.
		float crack = step(plate_edge(vox + 0.5), 0.2);
		salt *= 1.0 - 0.2 * crack * smoothstep(0.3, 0.8, crust);
		albedo = mix(albedo, salt, crust * 0.3);
		albedo = mix(albedo, salt, salt_mask * 0.92);
		// Sparkle: the odd crystal catches the sun.
		float twinkle = step(0.988, hash21(vox + floor(TIME * 2.5) * 3.71));
		albedo += vec3(0.22) * twinkle * salt_mask;
		roughness = mix(roughness, 0.7, salt_mask);
	}

	// --- water line: damp just above the surface, tinted and darker below -----------------
	float below = water_y - w_pos.y;
	albedo *= mix(1.0, 0.74, smoothstep(-0.1, -0.01, below));
	albedo = mix(albedo, albedo * vec3(0.6, 0.82, 0.8), smoothstep(0.0, 0.3, below));

	// Rain-soaked ground during the storm.
	albedo *= 1.0 - 0.22 * storm;
	roughness = mix(roughness, min(roughness, 0.45), storm);
	spec = mix(spec, 0.4, storm);

	albedo *= mix(0.68, 1.0, ao);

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
