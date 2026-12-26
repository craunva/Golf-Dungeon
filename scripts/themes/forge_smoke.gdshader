// Smoke over the cavern's far hearths (ForgeSmoke, chapter 5): a standing
// sheet turned to the eye, lit from below, gone before any of its edges.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 low : source_color = vec3(0.38, 0.22, 0.15);
uniform vec3 high : source_color = vec3(0.27, 0.20, 0.175);

varying float own;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec2 to = CAMERA_POSITION_WORLD.xz - at.xz;
	vec2 f = to / max(length(to), 0.01);
	float wide = length(MODEL_MATRIX[0].xyz);
	float tall = length(MODEL_MATRIX[1].xyz);
	own = fract(at.x * 0.137 + at.z * 0.071);
	// It leans and spreads as it goes up.
	float x = VERTEX.x * wide * mix(0.35, 1.0, VERTEX.y) + VERTEX.y * VERTEX.y * (own - 0.5) * wide;
	vec3 p = at + vec3(f.y * x, VERTEX.y * tall, -f.x * x);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(p, 1.0)).xyz;
}

void fragment() {
	vec2 uv = vec2(UV.x * 0.5 + own, UV.y * 0.8);
	float a = texture(noise, uv + vec2(0.0, TIME * 0.021)).g;
	float b = texture(noise, uv * 1.9 + vec2(own, TIME * 0.034)).b;
	float up = 1.0 - UV.y;
	float edge = smoothstep(0.0, 0.42, UV.x) * smoothstep(1.0, 0.58, UV.x);
	ALBEDO = mix(low, high, smoothstep(0.0, 0.4, up));
	ALPHA = edge * smoothstep(0.0, 0.05, up) * smoothstep(1.0, 0.5, up) * smoothstep(0.25, 0.85, a * 0.65 + b * 0.45) * 0.7;
}
