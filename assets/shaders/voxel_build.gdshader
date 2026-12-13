// Voxel material for buildings under construction / being upgraded.
// Same look as voxel_opaque, plus a per-instance clip range in model space: fragments
// outside [clip_min, clip_max] (metres above the model origin) are discarded, and back faces
// seen through the cut are drawn as a flat dark fill so the model reads as solid brickwork.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform float grain_strength : hint_range(0.0, 0.4) = 0.06;
uniform float roughness : hint_range(0.0, 1.0) = 0.94;
uniform float voxel_size = 0.125;
// World height of the flood surface: geometry below it is drawn wet (dark, glossy).
// Far below the map while nothing is flooded (VoxelLibrary.set_flood_height).
uniform float flood_y = -1000.0;
instance uniform float clip_min = -1000.0;
instance uniform float clip_max = 1000.0;

varying vec3 v_cell;
varying flat vec3 v_seed;
varying float v_world_y;
varying float v_height;
varying vec3 v_up;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	v_cell = VERTEX / voxel_size - NORMAL * 0.5;
	v_seed = floor(MODEL_MATRIX[3].xyz * 2.0 + 0.5);
	v_world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	v_height = VERTEX.y;
	v_up = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	if (v_height > clip_max || v_height < clip_min) {
		discard;
	}
	vec3 cell = floor(v_cell + 0.001);
	float n = hash13(cell + v_seed * 7.0 + 64.0) - 0.5;
	float n2 = hash13(floor(cell * 0.25) + v_seed * 3.0 + 11.0) - 0.5;
	float k = (n * 2.0 + n2 * 0.7) * grain_strength * COLOR.a;
	vec3 albedo = COLOR.rgb * (1.0 + k);
	albedo.b *= 1.0 - k * 0.35;
	if (!FRONT_FACING) {
		// cut surface: fresh brick core, lit as if it were a horizontal course
		albedo = mix(COLOR.rgb, vec3(0.43, 0.25, 0.12), 0.65) * 0.8;
		NORMAL = v_up;
	}
	// soaked below the waterline, with a damp fringe one voxel above it
	float wet = 1.0 - smoothstep(flood_y, flood_y + 0.125, v_world_y);
	ALBEDO = mix(albedo, albedo * vec3(0.50, 0.60, 0.62), wet);
	ROUGHNESS = mix(roughness, 0.4, wet);
	SPECULAR = 0.15;
}
