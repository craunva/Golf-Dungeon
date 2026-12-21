// A wind lane's sheet on the felt (WindLane, chapter 2, 2026-12-21): a pale
// blue-green wash over the lane with soft streaks sliding the way the wind
// blows, and a slightly stronger line round its edge so the lane's extent
// is exact. UV is the lane's own metres (x across, y along, + = upwind).
// Lit as if level, like the felt, so it sits in the scene's light and does
// not glow at night.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled, specular_disabled;

uniform vec2 half_size = vec2(1.0, 1.0);
uniform vec2 flow = vec2(0.0, -1.0);    // the wind in the lane's frame
uniform float strength = 1.0;            // 1 = BallPhysics.WIND_ACCEL
uniform vec4 tint : source_color = vec4(0.62, 0.86, 0.88, 1.0);
uniform float wash = 0.36;
uniform float streaks = 0.5;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise1(float x, float row) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash(vec2(i, row)), hash(vec2(i + 1.0, row)), f);
}

void fragment() {
	vec2 f = normalize(flow);
	float along = dot(UV, f);
	float across = dot(UV, vec2(-f.y, f.x));
	// Rows of streaks across the lane, each sliding downwind at its own pace.
	float row = across * 8.0;
	float id = floor(row);
	float off = abs(fract(row) - 0.5);
	float pace = 0.8 + 0.5 * hash(vec2(id, 3.0));
	float n = noise1((along - TIME * pace * (0.7 + 0.6 * strength)) * 1.4 + id * 17.0, id);
	float streak = smoothstep(0.6, 0.8, n) * smoothstep(0.3, 0.1, off);
	vec2 e = half_size - abs(UV);
	float edge = 1.0 - smoothstep(0.0, 0.045, min(e.x, e.y));
	ALBEDO = mix(tint.rgb, vec3(0.97, 1.0, 1.0), streak * 0.7);
	ALPHA = clamp(wash + streak * streaks + edge * 0.3, 0.0, 0.92);
	ROUGHNESS = 0.95;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
