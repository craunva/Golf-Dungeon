// A thin stream of molten metal and the light where it lands (MoltenPour,
// chapter 5). Unshaded, one read of the lake's own texture. Dull like the
// lake: the brightest part is only the middle of the stream.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D crust : filter_linear_mipmap, repeat_enable;
uniform vec3 skin : source_color = vec3(0.52, 0.17, 0.06);
uniform vec3 core : source_color = vec3(0.93, 0.50, 0.17);
uniform float pool = 1.7;      // MoltenPour.POOL

varying float tall;
varying float face;

void vertex() {
	float r = length(MODEL_MATRIX[0].xyz);
	tall = length(MODEL_MATRIX[1].xyz);
	if (UV2.x > 0.5) {
		VERTEX.xz *= pool / r;
		VERTEX.y = 0.05 / tall;
	} else {
		// Fuller at the ladle, drawn thin as it falls, never quite still.
		float t = VERTEX.y;
		float sway = sin(t * tall * 1.7 + TIME * 5.0 + MODEL_MATRIX[3].x) * 0.12;
		VERTEX.xz *= mix(0.62, 1.0, t * t) + sway * (1.0 - t);
	}
}

void fragment() {
	if (UV2.x > 0.5) {
		float beat = 0.88 + 0.12 * sin(TIME * 3.1);
		float d = 1.0 - UV.x;
		ALBEDO = mix(skin, core, smoothstep(0.72, 1.0, d));
		ALPHA = d * d * 0.8 * beat;
	} else {
		float run = texture(crust, vec2(0.21, UV.y * tall * 0.07 + TIME * 0.42)).b;
		float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
		ALBEDO = mix(skin, core, smoothstep(0.35, 0.95, facing) * mix(0.55, 1.0, run));
		ALPHA = 1.0;
	}
}
