// Shared opaque material of every voxel model.
// Albedo = vertex colour (palette colour x baked ambient occlusion). Vertex alpha carries the
// palette "grain": how strongly the per-voxel sun-baked brightness variation is applied.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform float grain_strength : hint_range(0.0, 0.4) = 0.06;
uniform float roughness : hint_range(0.0, 1.0) = 0.94;
uniform float voxel_size = 0.125;

varying vec3 v_cell;
varying flat vec3 v_seed;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	// voxel-space position pushed half a voxel inside the face, so floor() picks the voxel
	v_cell = VERTEX / voxel_size - NORMAL * 0.5;
	v_seed = floor(MODEL_MATRIX[3].xyz * 2.0 + 0.5);
}

void fragment() {
	vec3 cell = floor(v_cell + 0.001);
	float n = hash13(cell + v_seed * 7.0 + 64.0) - 0.5;
	// broader blotches (4-voxel cells) on top of the per-voxel grain
	float n2 = hash13(floor(cell * 0.25) + v_seed * 3.0 + 11.0) - 0.5;
	float k = (n * 2.0 + n2 * 0.7) * grain_strength * COLOR.a;
	vec3 albedo = COLOR.rgb * (1.0 + k);
	// warm/cool drift: lighter voxels lean slightly yellow
	albedo.b *= 1.0 - k * 0.35;
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	SPECULAR = 0.15;
}
