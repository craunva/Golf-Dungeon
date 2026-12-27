// Every plain-coloured part of a hole in one mesh and one draw
// (HoleBuilder.merge_static): the colour is in the corners (COLOR), and so is
// what else its own material said: UV.x how strongly it glows in its colour,
// UV2 its metallic and roughness. Lit as a StandardMaterial3D would be.
shader_type spatial;
render_mode cull_back;

varying flat vec2 surface;
varying flat float glow;

void vertex() {
	surface = UV2;
	glow = UV.x;
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	METALLIC = surface.x;
	ROUGHNESS = surface.y;
	EMISSION = COLOR.rgb * glow;
}
