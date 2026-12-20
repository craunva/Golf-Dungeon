shader_type spatial;
// The ghost's sheet (GhostAvatar). Vertex shader only, opaque, no cloth sim:
// the head dome above rigid_y never moves (eyes and hats stay on it), the
// cloth below it bends more the lower it hangs, so the hem trails behind a
// move or turn (sway, twist: set from script by a damped spring, which gives
// the swing-back overshoot) and always ripples a little (idle). Normals are
// rebuilt per face from screen derivatives, so the flat shading stays right
// however the faces bend, on both sides of the double-sided sheet.
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D cloth_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
// Model-space height where the rigid head ends, and the hem's height.
uniform float rigid_y = 1.08;
uniform float hem_y = 0.0;
// Where the hem is pushed (model space, metres) and how far it is turned
// about the up axis (radians); both scale down to nothing at rigid_y.
uniform vec2 sway = vec2(0.0);
uniform float twist = 0.0;
// Idle ripple (metres at the hem) and the Drifter's extra billow.
uniform float ripple = 0.012;
uniform float billow = 0.0;
// Per-ghost time offset, so two ghosts never ripple in step.
uniform float phase = 0.0;
// See-through amount (SeeThrough): used only by the SEE_THROUGH variant,
// so the solid ghost stays in the opaque pass.
uniform float alpha = 1.0;

void vertex() {
	float span = max(rigid_y - hem_y, 0.05);
	float w = clamp((rigid_y - VERTEX.y) / span, 0.0, 1.0);
	float w2 = w * w;
	vec3 v = VERTEX;
	// Turn lag: the hem turns late.
	float a = twist * w2;
	float c = cos(a);
	float s = sin(a);
	v.xz = vec2(c * v.x + s * v.z, -s * v.x + c * v.z);
	// Move lag: the hem swings out behind and lifts a little as it swings
	// (a pendulum of the cloth's length).
	v.xz += sway * w2;
	v.y += dot(sway, sway) * w2 / (2.0 * span);
	// Idle: two slow waves running round the sheet, plus the billow.
	float t = TIME + phase;
	float r = length(v.xz);
	vec2 out_dir = r > 0.001 ? v.xz / r : vec2(0.0);
	float ang = atan(v.z, v.x);
	float wave = 0.6 * sin(ang * 3.0 + t * 1.7 - VERTEX.y * 4.0) + 0.4 * sin(ang * 5.0 - t * 1.1 + VERTEX.y * 3.0);
	float breathe = 0.5 + 0.5 * sin(t * 1.3 + ang * 2.0);
	v.xz += out_dir * w2 * ((ripple + billow * 0.4) * wave + billow * breathe);
	VERTEX = v;
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	ALBEDO = texture(cloth_tex, UV).rgb * tint.rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.3;
#ifdef SEE_THROUGH
	ALPHA = alpha;
#endif
}
