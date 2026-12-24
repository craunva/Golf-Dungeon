// The Club Forge's molten lake (MoltenLake, chapter 5): dark crust plates
// drifting apart very slowly, dull orange metal in the cracks between them.
// Unshaded, two reads of one small texture (Quest). Deliberately dull: the
// lake is ground, not a light show.
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform sampler2D crust : filter_linear_mipmap, repeat_enable;
uniform vec3 plate : source_color = vec3(0.105, 0.075, 0.07);
uniform vec3 warm : source_color = vec3(0.22, 0.062, 0.035);
uniform vec3 hot : source_color = vec3(0.50, 0.19, 0.07);
uniform float scale = 0.034;     // textures a metre

varying vec2 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 uv = at * scale;
	float broad = texture(crust, uv * 0.23 + vec2(TIME * 0.0011, 0.37)).g;
	vec3 t = texture(crust, uv + vec2(TIME * 0.0016, TIME * 0.0007)).rgb;
	// Thin crust: wide cracks; thick crust: hairlines, half of them shut.
	float open = mix(0.03, 0.2, smoothstep(0.45, 0.9, broad));
	float c = 1.0 - smoothstep(open * 0.25, open, t.r + (t.b - 0.5) * 0.12);
	vec3 skin = plate * (0.65 + 0.8 * t.b);
	skin = mix(skin, warm * 0.55, smoothstep(open + 0.28, open, t.r) * 0.5);
	ALBEDO = mix(skin, mix(warm, hot, smoothstep(0.35, 1.0, c)), c);
}
