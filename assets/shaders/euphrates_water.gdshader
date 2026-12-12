shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert, specular_schlick_ggx;

// Euphrates / canal / Deluge water (scripts/world/basin_view.gd + terrain_mesher.gd).
// One material draws three kinds of geometry, told apart by UV2.x:
//   0  canal water quad: static, hidden while its tile (UV = tile centre / 64) carries no
//      flow or once the flood has risen above it (UV2.y = its surface height)
//   1  river / flood body vertex: follows `water_y`
//   2  static vertex of the body's side sheets, clamped below `water_y`

uniform sampler2D data_tex : filter_nearest, repeat_disable;
uniform sampler2D layout_tex : filter_nearest, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
// Animated world Y of the river / flood surface (BasinView lerps it towards the sim level).
uniform float water_y = -0.125;
// 0..1: darker, rougher, faster water for the Deluge.
uniform float storm : hint_range(0.0, 1.0) = 0.0;
// 0 = none, 1 = hydrology, 2 = elevation.
uniform int lens_mode = 0;
uniform float lens_amount : hint_range(0.0, 1.0) = 0.0;
// Downstream direction in world XZ (north-west -> south-east).
uniform vec2 flow_dir = vec2(0.7071, 0.7071);

uniform vec3 shallow_color : source_color = vec3(0.31, 0.64, 0.647);
uniform vec3 deep_color : source_color = vec3(0.18, 0.435, 0.451);
uniform vec3 abyss_color : source_color = vec3(0.10, 0.34, 0.50);
uniform vec3 foam_color : source_color = vec3(0.94, 0.97, 0.95);
uniform vec3 storm_color : source_color = vec3(0.13, 0.21, 0.29);

varying vec3 w_pos;
varying vec3 w_nrm;
varying float v_mode;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 srgb(vec3 c) {
	return pow(c, vec3(2.2));
}

// Dry land as far as the water body is concerned: not river and above the water level
// (`level` in elevation units).
bool is_land(vec2 uv, float level) {
	vec4 l = textureLod(layout_tex, uv, 0.0);
	return int(l.b * 4.0 + 0.5) != 1 && l.r * 5.0 > level;
}

void vertex() {
	vec3 v = VERTEX;
	float mode = UV2.x;
	if (mode < 0.5) {
		float flow = textureLod(data_tex, UV, 0.0).a;
		// Hidden while dry, and once the flood body has risen over the trench rims
		// (UV2.y is the canal surface, 0.12 below the ground; the body takes over 0.05 above).
		if (flow < 0.004 || UV2.y + 0.17 <= water_y + 0.001) {
			v = vec3(0.0, -100.0, 0.0);
		}
	} else if (mode < 1.5) {
		v.y = water_y;
	} else {
		v.y = min(v.y, water_y);
	}
	VERTEX = v;
	v_mode = mode;
	w_pos = (MODEL_MATRIX * vec4(v, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	bool side = abs(w_nrm.y) < 0.5;
	bool canal = v_mode < 0.5;
	float t = TIME * (1.0 + storm * 0.9);

	// Voxel-quantised surface coordinates: every ripple, streak and foam cell is a 1/8 block.
	vec2 q = floor(w_pos.xz * 8.0 + 0.001) / 8.0 + 0.0625;
	if (side) {
		q = floor(vec2(w_pos.x + w_pos.z, w_pos.y) * 8.0 + 0.001) / 8.0 + 0.0625;
	}
	float along = dot(q, flow_dir);
	float across = dot(q, vec2(-flow_dir.y, flow_dir.x));

	// --- shoreline distance from the tile layout (crisp, view independent) ----------------
	float shore = 1.0;
	if (!canal && !side) {
		vec2 tile = floor(w_pos.xz);
		vec2 ts = vec2(1.0 / 64.0);
		vec2 c = (tile + 0.5) * ts;
		float level = water_y * 2.0;
		vec4 own = textureLod(layout_tex, c, 0.0);
		// Canal trenches hold their own water quads until the flood covers them.
		if (int(own.b * 4.0 + 0.5) >= 2 && level < own.r * 5.0 + 0.1) {
			discard;
		}
		vec2 f = q - tile;
		if (is_land(c + vec2(-ts.x, 0.0), level)) shore = min(shore, f.x);
		if (is_land(c + vec2(ts.x, 0.0), level)) shore = min(shore, 1.0 - f.x);
		if (is_land(c + vec2(0.0, -ts.y), level)) shore = min(shore, f.y);
		if (is_land(c + vec2(0.0, ts.y), level)) shore = min(shore, 1.0 - f.y);
		if (is_land(c + vec2(-ts.x, -ts.y), level)) shore = min(shore, length(f));
		if (is_land(c + vec2(ts.x, -ts.y), level)) shore = min(shore, length(vec2(1.0 - f.x, f.y)));
		if (is_land(c + vec2(-ts.x, ts.y), level)) shore = min(shore, length(vec2(f.x, 1.0 - f.y)));
		if (is_land(c + vec2(ts.x, ts.y), level)) shore = min(shore, length(1.0 - f));
	}

	// --- vertical water depth from the depth buffer -----------------------------------------
	float depth_raw = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
	view_pos.xyz /= view_pos.w;
	vec3 scene_pos = (INV_VIEW_MATRIX * vec4(view_pos.xyz, 1.0)).xyz;
	float vdepth = clamp(w_pos.y - scene_pos.y, 0.0, 4.0);

	// --- stepped ripples travelling downstream ----------------------------------------------
	float ph1 = along * 2.6 - t * 1.7 + sin(across * 1.9 + t * 0.3) * 1.4;
	float ph2 = along * 6.1 - t * 2.9 + across * 3.3;
	float wave = sin(ph1) * 0.65 + sin(ph2) * 0.35;
	float stepped = floor((wave * 0.5 + 0.5) * 3.999) / 3.0;
	float slope = cos(ph1) * 0.65 * 2.6 + cos(ph2) * 0.35 * 6.1;

	// Short bright dashes drifting with the current: stair-stepped diagonal lanes of voxels.
	vec2 vx = floor(w_pos.xz * 8.0 + 0.001);
	float lane = floor((vx.x - vx.y) / 2.0);
	float seg = (vx.x + vx.y - t * 7.0) / 15.0 + hash21(vec2(lane, 1.0)) * 9.0;
	float dash_f = fract(seg);
	float dash_len = 0.18 + 0.3 * hash21(vec2(lane, floor(seg)) + 4.0);
	float streak = step(0.86, hash21(vec2(lane, floor(seg)) + 11.0)) * step(dash_f, dash_len);

	// --- colour ------------------------------------------------------------------------------
	vec3 col = mix(shallow_color, deep_color, smoothstep(0.08, 0.55, vdepth));
	col = mix(col, abyss_color, smoothstep(0.6, 2.2, vdepth) * 0.85);
	float alpha = mix(0.58, 0.94, smoothstep(0.0, 0.6, vdepth));
	if (side) {
		float under = water_y - w_pos.y;
		col = mix(deep_color, abyss_color, smoothstep(0.0, 1.2, under)) * 0.9;
		alpha = 0.9;
		stepped = 0.5;
		streak = 0.0;
		if (canal) {
			// Little fall where a trench steps down: streaky white water.
			float fall = step(0.45, fract(w_pos.y * 4.0 + t * 2.0 + hash21(vec2(q.x, 0.0))));
			col = mix(shallow_color, foam_color, 0.35 + 0.4 * fall);
			alpha = 0.85;
		}
	}
	col *= 0.92 - 0.1 * storm + (0.14 + 0.3 * storm) * stepped;
	col = mix(col, storm_color, storm * 0.62);
	alpha = mix(alpha, max(alpha, 0.9), storm);

	// --- foam --------------------------------------------------------------------------------
	float foam = 0.0;
	if (!side) {
		float pulse = 0.5 + 0.5 * sin(t * 1.3 + along * 3.1 + across * 2.3);
		float jitter = hash21(q * 8.0 + floor(t * 2.0));
		float foam_width = 0.05 + 0.13 * pulse + 0.05 * jitter + storm * 0.1;
		foam = step(shore, foam_width);
		// A faint contour ring drifting away from the bank.
		float ring_t = fract(t * 0.2 + hash21(floor(w_pos.xz)) * 0.0);
		float ring = step(abs(shore - (0.2 + 0.3 * ring_t)), 0.065) * (1.0 - ring_t) * step(shore, 0.6);
		foam = max(foam, ring * 0.45);
		// Anything else standing in the water (quays, flooded walls).
		foam = max(foam, step(vdepth, 0.035) * 0.9);
		foam = max(foam, streak * (0.26 + 0.2 * storm));
		// Whitecaps on the highest crests during the storm.
		float cap = step(0.95, wave) * step(0.6, hash21(floor(q * 2.0) + floor(t * 0.7)));
		foam = max(foam, storm * cap * 0.5);
	}
	col = mix(col, foam_color, foam);
	alpha = mix(alpha, 0.96, foam);

	// --- lenses: flat, readable water -------------------------------------------------------
	float rough = mix(0.14, 0.6, foam) + storm * 0.2;
	float spec = 0.55;
	vec3 emission = vec3(0.0);
	if (lens_amount > 0.001) {
		vec3 lc = srgb(vec3(0.10, 0.30, 0.72));
		float la = 0.92;
		if (lens_mode == 1) {
			if (canal) {
				float flow = textureLod(data_tex, UV, 0.0).a;
				lc = srgb(vec3(0.30, 0.86, 0.96)) * (0.55 + 0.45 * flow);
			}
		} else {
			float hatch = step(0.5, fract((w_pos.x + w_pos.z) * 2.0 + 0.001));
			lc = srgb(vec3(0.16, 0.32, 0.78)) * (0.85 + 0.15 * hatch);
			la = side ? 0.9 : 0.5;
		}
		col = mix(col, lc * 0.85, lens_amount);
		emission = lc * 0.2 * lens_amount;
		alpha = mix(alpha, la, lens_amount);
		rough = mix(rough, 1.0, lens_amount);
		spec = mix(spec, 0.0, lens_amount);
		slope *= 1.0 - lens_amount;
	}

	// Faceted normals so the sun glints off individual ripple blocks.
	if (!side) {
		float amp = 0.035 + 0.06 * storm;
		vec3 n_world = normalize(vec3(-flow_dir.x * slope * amp, 1.0, -flow_dir.y * slope * amp));
		NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	}

	// A little self-illumination keeps the turquoise alive where a bank shades the river.
	emission += col * 0.14 * (1.0 - 0.7 * storm) * (1.0 - lens_amount);

	ALBEDO = col;
	ALPHA = alpha;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = 0.0;
	EMISSION = emission;
}
