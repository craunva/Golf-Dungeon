// Fresh snow on the green (SnowLayer, 2026-12-20): a thin sheet just above
// the felt, cut to the snow mask (R = snow, G = packed by a ball). Fresh snow
// is near white with soft drifts; a ploughed track is a darker blue-grey
// groove with a little felt showing through, its walls lit on one side and
// shaded on the other so it reads as pressed in. Lit as if level, like the
// felt, so a snowy slope keeps the snow's colour.
shader_type spatial;
render_mode cull_back;

uniform sampler2D mask : filter_linear, repeat_disable, hint_default_black;
uniform vec2 texel = vec2(0.01, 0.01);   // one mask texel in UV
uniform vec4 snow_color : source_color = vec4(0.94, 0.96, 1.0, 1.0);
uniform vec4 shade_color : source_color = vec4(0.72, 0.81, 0.93, 1.0);
uniform vec4 packed_color : source_color = vec4(0.70, 0.77, 0.88, 1.0);
uniform vec4 felt_color : source_color = vec4(0.31, 0.48, 0.23, 1.0);
uniform float felt_show = 0.12;     // how much felt shows through a track
uniform float groove_light = 0.13;  // how strongly a track's walls are lit and shaded

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 m = texture(mask, UV).rg;
	if (m.r < 0.5) {
		discard;
	}
	// The drift thins towards its edge: a blue shade there gives it depth.
	float body = smoothstep(0.5, 0.98, m.r);
	float drift = noise(world_pos.xz * 2.3) * 0.6 + noise(world_pos.xz * 7.0) * 0.4;
	vec3 col = mix(shade_color.rgb, snow_color.rgb, body * (0.86 + 0.14 * drift));
	// The track: packed where G is high; its walls where G changes.
	float packed = smoothstep(0.3, 0.7, m.g);
	vec2 grad = vec2(texture(mask, UV + vec2(texel.x, 0.0)).g - texture(mask, UV - vec2(texel.x, 0.0)).g,
			texture(mask, UV + vec2(0.0, texel.y)).g - texture(mask, UV - vec2(0.0, texel.y)).g);
	vec3 track = mix(packed_color.rgb, felt_color.rgb, felt_show);
	col = mix(col, track, packed);
	col += dot(grad, vec2(0.6, 0.8)) * groove_light;
	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
