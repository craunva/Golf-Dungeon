// A cardboard enemy (Cutout) in one draw instead of three: its picture, the
// picture's back and the wooden stand are one mesh, told apart by UV2.x
// (0 front, 1 back, 2 wood). Lit as the StandardMaterial3Ds it had were.
shader_type spatial;
render_mode cull_back;

uniform sampler2D front : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D back : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 wood : source_color = vec4(0.45, 0.3, 0.18, 1.0);

varying flat float side;

void vertex() {
	side = UV2.x;
}

void fragment() {
	vec4 f = texture(front, UV);
	vec4 b = texture(back, UV);
	bool stand = side > 1.5;
	vec4 c = stand ? vec4(wood.rgb, 1.0) : (side > 0.5 ? b : f);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = stand ? 0.85 : 0.9;
}
