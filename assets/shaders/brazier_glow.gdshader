// Emissive voxels: brazier flames, furnace mouths, lit windows.
// Vertex alpha = "day glow": 1 for flames (always burning), 0 for windows (dark by day, lit
// when `boost` rises at night / in storms). `boost` is driven by BuildingView.set_light_boost.
shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform float boost : hint_range(0.0, 1.0) = 0.0;
uniform float day_energy = 1.6;
uniform float night_energy = 4.5;
uniform vec3 unlit_color : source_color = vec3(0.16, 0.10, 0.06);
instance uniform float clip_min = -1000.0;
instance uniform float clip_max = 1000.0;

varying float v_height;
varying flat float v_phase;

void vertex() {
	v_height = VERTEX.y;
	vec3 origin = MODEL_MATRIX[3].xyz;
	v_phase = origin.x * 3.7 + origin.z * 5.3 + floor(VERTEX.x * 4.0) * 1.3 + floor(VERTEX.z * 4.0) * 2.1;
}

void fragment() {
	if (v_height > clip_max || v_height < clip_min) {
		discard;
	}
	float lit = mix(boost, 1.0, COLOR.a);
	float flicker = 1.0 + COLOR.a * (0.16 * sin(TIME * 11.0 + v_phase) + 0.10 * sin(TIME * 23.0 + v_phase * 1.7));
	float energy = mix(day_energy, night_energy, boost) * flicker;
	ALBEDO = mix(unlit_color, COLOR.rgb * 0.5, lit);
	EMISSION = COLOR.rgb * energy * lit;
	ROUGHNESS = 0.9;
}
