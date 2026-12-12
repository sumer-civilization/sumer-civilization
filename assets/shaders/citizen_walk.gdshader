// Living micro-citizens: one MultiMesh instance = one villager walking one straight segment.
// The instance does not carry a pose but a *segment*; this shader moves the figure along it,
// turns it into its direction of travel, swings the legs, steps it up and down terraces and
// shows the right body variant / carried item. The CPU only rewrites an instance when its
// segment ends, and everything freezes when `sim_time` stops (paused game).
//
// Instance layout (the MultiMeshInstance3D itself must sit at the world origin):
//   MODEL_MATRIX[3].xyz = A, start of the segment (world space, feet on the ground)
//   MODEL_MATRIX[0].xyz = D, the segment (end = A + D)
//   MODEL_MATRIX[1].xyz = (t0, duration, scale)
//   MODEL_MATRIX[2].xyz = (yaw while standing, flags, walk phase 0..1)
//   INSTANCE_CUSTOM     = (carried item, body variant, pose, tint index)
// Flags: 1 = fade in at the start, 2 = shrink away at the start and stay hidden, 4 = hidden.
// Poses (only while standing): 0 idle, 1 working (bending), 2 cheering (hopping), 3 cowering.
//
// Vertex channels (scripts/voxel/citizen_mesh.gd): UV.x = animation group (0 body, 1 left
// leg, 2 right leg, 3 carried item), UV.y = item that shows the part (0 = always),
// UV2.x = tint weight, UV2.y = bitmask of body variants that show the part (0 = all).
shader_type spatial;
render_mode cull_back, diffuse_burley, skip_vertex_transform;

uniform float sim_time = 0.0;
uniform float grain_strength : hint_range(0.0, 0.4) = 0.05;
uniform float roughness : hint_range(0.0, 1.0) = 0.94;
uniform float voxel_size = 0.125;
uniform float hip_height = 0.25;
uniform float fade_time = 0.3;
// walk cycles per world unit travelled
uniform float stride_rate = 2.3;
uniform float leg_swing = 0.75;
uniform vec3 cell_offset = vec3(0.5, 0.0, 0.0);
uniform vec4 tints[8];

varying vec3 v_cell;
varying flat vec3 v_seed;
varying flat vec4 v_tint;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	vec3 a = MODEL_MATRIX[3].xyz;
	vec3 d = MODEL_MATRIX[0].xyz;
	float t0 = MODEL_MATRIX[1].x;
	float duration = max(MODEL_MATRIX[1].y, 0.0001);
	float scale = MODEL_MATRIX[1].z;
	float yaw = MODEL_MATRIX[2].x;
	float flags = MODEL_MATRIX[2].y;
	float phase = MODEL_MATRIX[2].z;
	int carry = int(INSTANCE_CUSTOM.x + 0.5);
	int variant = int(INSTANCE_CUSTOM.y + 0.5);
	int pose = int(INSTANCE_CUSTOM.z + 0.5);
	int tint = clamp(int(INSTANCE_CUSTOM.w + 0.5), 0, 7);

	int group = int(UV.x + 0.5);
	int need = int(UV.y + 0.5);
	int mask = int(UV2.y + 0.5);
	bool shown = (need == 0 || need == carry) && (mask == 0 || ((mask >> variant) & 1) == 1);

	v_cell = VERTEX / voxel_size - NORMAL * 0.5 + cell_offset;
	v_seed = vec3(floor(phase * 251.0), float(tint), floor(phase * 37.0));
	v_tint = vec4(tints[tint].rgb, UV2.x);

	float elapsed = sim_time - t0;
	float u = clamp(elapsed / duration, 0.0, 1.0);
	float run = length(d.xz);
	bool walking = run > 0.001;
	vec2 heading = walking ? d.xz / run : vec2(sin(yaw), cos(yaw));
	// climb at the start of a segment, drop at its end: the feet clear the terrace edge
	float uy = d.y > 0.0 ? smoothstep(0.0, 0.55, u) : smoothstep(0.45, 1.0, u);
	vec3 pos = a + vec3(d.x * u, d.y * uy, d.z * u);

	vec3 p = VERTEX;
	vec3 n = NORMAL;
	float turn = phase * 6.2831853;
	if (walking) {
		float w = sim_time * (run / duration) * stride_rate * 6.2831853 + turn;
		if (group == 1 || group == 2) {
			float ang = sin(w) * leg_swing * (group == 1 ? 1.0 : -1.0);
			float c = cos(ang);
			float s = sin(ang);
			vec2 q = vec2(p.z, p.y - hip_height);
			p.z = q.x * c - q.y * s;
			p.y = hip_height + q.x * s + q.y * c;
			n = vec3(n.x, n.z * s + n.y * c, n.z * c - n.y * s);
		} else {
			p.y += abs(sin(w)) * 0.022;
		}
	} else if (pose == 1) {
		// working: bend from the hip and straighten again
		if (group == 0 || group == 3) {
			float ang = -(0.5 + 0.5 * sin(sim_time * 5.0 + turn)) * 0.6;
			float c = cos(ang);
			float s = sin(ang);
			vec2 q = vec2(p.z, p.y - hip_height);
			p.z = q.x * c - q.y * s;
			p.y = hip_height + q.x * s + q.y * c;
			n = vec3(n.x, n.z * s + n.y * c, n.z * c - n.y * s);
		}
	} else if (pose == 2) {
		p.y += max(0.0, sin(sim_time * 6.5 + turn)) * 0.09;
	} else if (pose == 3) {
		p.x += sin(sim_time * 23.0 + turn) * 0.006;
		p.y *= 0.9;
	} else if (group == 0 || group == 3) {
		p.y += sin(sim_time * 1.7 + turn) * 0.004;
	}

	float f = mod(flags, 8.0);
	float size = scale;
	if (mod(f, 2.0) >= 1.0) {
		size *= smoothstep(0.0, fade_time, elapsed);
	}
	if (mod(floor(f * 0.5), 2.0) >= 1.0) {
		size *= 1.0 - smoothstep(0.0, fade_time, elapsed);
	}
	if (f >= 4.0 || !shown) {
		size = 0.0;
	}
	p *= size;

	vec3 right = vec3(heading.y, 0.0, -heading.x);
	vec3 forward = vec3(heading.x, 0.0, heading.y);
	vec3 world = pos + right * p.x + vec3(0.0, p.y, 0.0) + forward * p.z;
	vec3 world_normal = right * n.x + vec3(0.0, n.y, 0.0) + forward * n.z;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);
}

void fragment() {
	vec3 cell = floor(v_cell + 0.001);
	float grain = hash13(cell + v_seed * 7.0 + 64.0) - 0.5;
	// every villager is a slightly different shade
	float person = hash13(v_seed + 3.0) - 0.5;
	float k = grain * 2.0 * grain_strength * COLOR.a + person * 0.16;
	vec3 albedo = COLOR.rgb * mix(vec3(1.0), v_tint.rgb, v_tint.a);
	ALBEDO = albedo * (1.0 + k);
	ROUGHNESS = roughness;
	SPECULAR = 0.12;
}
