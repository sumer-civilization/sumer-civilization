// Voxel material for foliage MultiMeshes (palms, reeds, crop tufts): voxel_opaque plus a
// gentle wind sway that grows with height above the instance origin.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform float grain_strength : hint_range(0.0, 0.4) = 0.12;
uniform float roughness : hint_range(0.0, 1.0) = 0.94;
uniform float voxel_size = 0.125;
uniform float sway_amount = 0.022;
uniform float sway_speed = 1.3;
uniform vec3 wind_direction = vec3(0.8, 0.0, 0.6);

varying vec3 v_cell;
varying flat vec3 v_seed;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	v_cell = VERTEX / voxel_size - NORMAL * 0.5;
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_seed = floor(origin * 8.0 + 0.5);
	float phase = origin.x * 0.9 + origin.z * 1.3;
	float h = max(VERTEX.y, 0.0);
	float gust = sin(TIME * sway_speed + phase) + 0.45 * sin(TIME * sway_speed * 2.7 + phase * 1.9);
	// world wind direction expressed in model space (rotation + uniform scale only)
	vec3 wind_model = normalize(wind_direction * mat3(MODEL_MATRIX));
	VERTEX += wind_model * (gust * sway_amount * h * h);
}

void fragment() {
	vec3 cell = floor(v_cell + 0.001);
	float n = hash13(cell + v_seed * 7.0 + 64.0) - 0.5;
	float k = n * 2.0 * grain_strength * COLOR.a;
	ALBEDO = COLOR.rgb * (1.0 + k);
	ROUGHNESS = roughness;
	SPECULAR = 0.1;
}
