// Placement ghost: translucent tinted model (green = valid, red = invalid).
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back, unshaded, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.45, 1.0, 0.55, 0.6);

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float light = 0.62 + 0.38 * clamp(dot(n, normalize(vec3(0.35, 0.8, 0.5))), 0.0, 1.0);
	float luma = dot(COLOR.rgb, vec3(0.35, 0.5, 0.15));
	vec3 base = mix(vec3(luma), COLOR.rgb, 0.5) * 1.6 + 0.12;
	float pulse = 0.92 + 0.08 * sin(TIME * 4.0);
	ALBEDO = mix(base, tint.rgb, 0.62) * light * pulse;
	ALPHA = tint.a;
}
