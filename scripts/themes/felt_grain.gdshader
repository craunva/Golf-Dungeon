// Felt with slope lines (Casey's sketch, 2026-12-01): light stripes across a
// slope at equal height steps, like contour lines, each with a row of small
// teeth hanging off its downhill side, so the stripes are closer together the
// steeper the slope and the teeth point the way the ball will roll. Flat felt
// shows nothing. Used on the felt overlays of shaped tiles, ramps and sculpted
// small floor (design doc "Desktop putting feel": slope hints are part of the
// map, the same for desktop and VR). Works in the mesh's own space, so the
// workshop's scaled tabletop model shows the same lines as life size.
shader_type spatial;
render_mode cull_back;

uniform vec4 felt_color : source_color = vec4(0.31, 0.48, 0.23, 1.0);
uniform vec4 line_color : source_color = vec4(0.55, 0.68, 0.38, 1.0);
uniform float line_strength = 0.55;
uniform float height_step = 0.06;   // a stripe every this much height (m)
uniform float line_width = 0.012;   // stripe thickness (m)
uniform float tooth_width = 0.06;   // m along the stripe
uniform float tooth_depth = 0.045;  // m downhill
uniform float slope_start = 0.03;   // sin(slope) where stripes begin to show
uniform float slope_full = 0.08;    // and where they are at full strength
uniform float fade_far = 10.0;      // stripes fade out by this distance (m)

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	vec3 n = normalize(local_normal);
	if (n.y < 0.0) {
		n = -n;   // whichever way a mesh was wound, read the slope from above
	}
	float s = length(n.xz);
	float a = 0.0;
	if (s > slope_start && n.y > 0.2) {
		vec2 d = n.xz / s;                // downhill
		vec2 across = vec2(-d.y, d.x);
		float tan_slope = s / n.y;
		// Height in stripe units; stripes sit half a step off so level floor
		// heights (multiples of 0.125 m) never carry one.
		float f = local_pos.y / height_step - 0.5;
		float above = ceil(f);
		// Metres downhill from the stripe above, and to the nearest stripe.
		float down = (above - f) * height_step / tan_slope;
		float near = min(down, height_step / tan_slope - down);
		float along = dot(local_pos.xz, across) / tooth_width;
		// From the continuous height, not `down`, which jumps at each stripe.
		float aa = max(fwidth(f) * height_step / tan_slope, 1e-5);
		// A stripe never drawn thinner than two pixels; when it would be, it is
		// widened and dimmed by the same amount, so it fades with distance
		// instead of breaking up.
		float lw = max(line_width, 2.0 * aa);
		float line = (1.0 - smoothstep(lw * 0.5 - aa, lw * 0.5 + aa, near)) * line_width / lw;
		// Teeth: a triangle under the stripe every tooth_width, its point downhill.
		float half_w = 0.5 * (1.0 - down / tooth_depth);
		float u = abs(fract(along) - 0.5) * tooth_width;
		float tooth = 0.0;
		if (down < tooth_depth) {
			float aa_u = max(fwidth(along) * tooth_width, 1e-5);
			tooth = 1.0 - smoothstep(half_w * tooth_width - aa_u, half_w * tooth_width + aa_u, u);
			// Teeth only a pixel or two deep would just sparkle.
			tooth *= 1.0 - smoothstep(tooth_depth * 0.2, tooth_depth * 0.45, max(aa, aa_u));
		}
		a = max(line, tooth);
		// Stripes packed closer than a few pixels apart become noise: fade.
		float spacing = height_step / tan_slope;
		a *= 1.0 - smoothstep(spacing * 0.12, spacing * 0.25, aa);
		a *= smoothstep(slope_start, slope_full, s);
		a *= 1.0 - smoothstep(fade_far * 0.6, fade_far, length(VERTEX));
	}
	ALBEDO = mix(felt_color.rgb, line_color.rgb, a * line_strength);
	ROUGHNESS = 0.95;
}
