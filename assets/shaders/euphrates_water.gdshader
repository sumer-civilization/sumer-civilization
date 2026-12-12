shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert, specular_schlick_ggx;

// Euphrates / canal / Deluge water (scripts/world/basin_view.gd + terrain_mesher.gd).
// One material draws three kinds of geometry, told apart by UV2.x:
//   0  canal water quad: static, hidden while its tile (UV = tile centre / 64) carries no
//      flow or once the flood has risen above it (UV2.y = its surface height). COLOR.rg holds
//      the direction of the trench arm (see terrain_mesher.gd); the vertex stage turns it into
//      the downstream direction from the water_flow gradient in data_tex, so ripples and
//      drifting dashes run along every canal, away from the river.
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
// Downstream direction of the river / flood body in world XZ (north-west -> south-east).
uniform vec2 flow_dir = vec2(0.7071, 0.7071);
// World height the water must stand above a land tile before the flood body is drawn on it
// (keeps the plane from z-fighting with a terrace it is level with).
const float LAND_COVER = 0.012;

uniform vec3 shallow_color : source_color = vec3(0.31, 0.64, 0.647);
uniform vec3 deep_color : source_color = vec3(0.18, 0.435, 0.451);
uniform vec3 abyss_color : source_color = vec3(0.10, 0.34, 0.50);
uniform vec3 foam_color : source_color = vec3(0.94, 0.97, 0.95);
uniform vec3 storm_color : source_color = vec3(0.13, 0.21, 0.29);

varying vec3 w_pos;
varying vec3 w_nrm;
varying float v_mode;
varying flat vec2 v_flow;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec3 srgb(vec3 c) {
	return pow(c, vec3(2.2));
}

// Dry land as far as the water body is concerned: not river and not yet covered by the water
// surface at world height `wy`.
bool is_land(vec2 uv, float wy) {
	vec4 l = textureLod(layout_tex, uv, 0.0);
	return int(l.b * 4.0 + 0.5) != 1 && l.r * 2.5 + LAND_COVER > wy;
}

// water_flow of the channel tile at `uv` (0 on land and dry trenches).
float flow_at(vec2 uv) {
	return textureLod(data_tex, uv, 0.0).a;
}

void vertex() {
	vec3 v = VERTEX;
	float mode = UV2.x;
	v_flow = flow_dir;
	if (mode < 0.5) {
		float flow = textureLod(data_tex, UV, 0.0).a;
		// Downstream direction: water runs from the tile with more flow to the one with less.
		vec2 ts = vec2(1.0 / 64.0);
		vec2 arm = round(COLOR.rg * 2.0 - 1.0);
		if (dot(arm, arm) > 0.5) {
			float other = flow_at(UV + arm * ts);
			v_flow = other > flow ? -arm : arm;
		} else {
			vec2 grad = vec2(0.0);
			float fw = flow_at(UV - vec2(ts.x, 0.0));
			float fe = flow_at(UV + vec2(ts.x, 0.0));
			float fn = flow_at(UV - vec2(0.0, ts.y));
			float fs = flow_at(UV + vec2(0.0, ts.y));
			if (fw > 0.0) grad.x += fw - flow;
			if (fe > 0.0) grad.x -= fe - flow;
			if (fn > 0.0) grad.y += fn - flow;
			if (fs > 0.0) grad.y -= fs - flow;
			if (dot(grad, grad) > 1e-7) {
				v_flow = normalize(grad);
			}
		}
		// Hidden while dry, and once the flood body has risen over the trench rims
		// (UV2.y is the canal surface, 0.12 below the ground; the body takes over 0.05 above).
		// (UV2.y + 0.12 is the ground of the tile.) A dry trench only fills once the flood
		// stands on the land around it.
		bool dry = flow < 0.004 && water_y < UV2.y + 0.12 + LAND_COVER;
		if (dry || UV2.y + 0.17 <= water_y + 0.001) {
			v = vec3(0.0, -100.0, 0.0);
		} else {
			// A rising flood backs up into the trench: the canal surface follows it to just
			// under the rim tops (where the flood body takes over), and the little falls
			// into lower channels end at the flood surface instead of running on under it.
			v.y = max(v.y, min(water_y, UV2.y + 0.15));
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
	vec2 fd = canal ? v_flow : flow_dir;
	float along = dot(q, fd);
	float across = dot(q, vec2(-fd.y, fd.x));

	// --- shoreline distance from the tile layout (crisp, view independent) ----------------
	float shore = 1.0;
	// Depth the flat ground of this tile is expected to lie under the surface (large on the
	// river): anything clearly shallower is an object standing in the water.
	float ground_depth = 4.0;
	if (!canal && !side) {
		vec2 tile = floor(w_pos.xz);
		vec2 ts = vec2(1.0 / 64.0);
		vec2 c = (tile + 0.5) * ts;
		float level = water_y;
		vec4 own = textureLod(layout_tex, c, 0.0);
		int own_kind = int(own.b * 4.0 + 0.5);
		// Canal trenches hold their own water quads until the flood covers them; land only
		// carries the flood body once the water stands clear of its surface.
		if (own_kind >= 2 && water_y < own.r * 2.5 + 0.05) {
			discard;
		}
		if (own_kind == 0 && water_y < own.r * 2.5 + LAND_COVER) {
			discard;
		}
		if (own_kind != 1) {
			// Canal tiles: measured from their raised rims.
			ground_depth = water_y - own.r * 2.5 - (own_kind >= 2 ? 0.04 : 0.0);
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
	if (canal) {
		// One-voxel lanes along the trench.
		lane = floor(dot(vx + 0.5, vec2(-fd.y, fd.x))) + 40.0;
		seg = (dot(vx + 0.5, fd) - t * 5.0) / 11.0 + hash21(vec2(lane, 1.0)) * 9.0;
	}
	float dash_f = fract(seg);
	float dash_len = 0.18 + 0.3 * hash21(vec2(lane, floor(seg)) + 4.0);
	float streak = step(0.86, hash21(vec2(lane, floor(seg)) + 11.0)) * step(dash_f, dash_len);

	// --- colour ------------------------------------------------------------------------------
	// Clear silt-teal shallows that show the bed (and drowned land) through them, deepening
	// to opaque lapis-turquoise; stepped per 1/16 of depth to stay in the voxel idiom.
	float dq = floor(vdepth * 16.0) / 16.0;
	vec3 col = mix(shallow_color, deep_color, smoothstep(0.06, 0.6, dq));
	col = mix(col, abyss_color, smoothstep(0.6, 1.9, dq) * 0.85);
	float alpha = mix(0.4, 0.93, smoothstep(0.0, 0.7, dq));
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
	// Storm water is murkier, but a thin film creeping over a terrace still shows the land.
	alpha = mix(alpha, max(alpha, 0.72 * smoothstep(0.0, 0.22, vdepth)), storm);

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
		// Anything else standing in the water (quays, flooded walls); a thin sheet of flood
		// over flat land is not foam.
		foam = max(foam, step(vdepth, min(0.035, ground_depth * 0.5)) * 0.9);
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
		vec3 n_world = normalize(vec3(-fd.x * slope * amp, 1.0, -fd.y * slope * amp));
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
