// Felt with slope lines (Casey's sketch, 2026-12-01): plain light stripes
// across a slope at equal height steps, like contour lines, so they are closer
// together the steeper the slope. (A row of sawtooth teeth on each stripe was
// tried the same day and dropped: Casey found it looked a little bad.) Flat
// felt shows nothing. Used on the felt overlays of shaped tiles, ramps and sculpted
// small floor (design doc "Desktop putting feel": slope hints are part of the
// map, the same for desktop and VR). Works in the mesh's own space, so the
// workshop's scaled tabletop model shows the same lines as life size.
// Since 2026-12-12 this is the one felt material for every floor surface,
// flat slabs included, and it is lit as if level everywhere (Casey: every
// tile the same colour, only the stripes show a slope). Lit by the real
// normal, each 2 m tile's slope gave it its own shade and the grid showed.
// Since 2026-12-24 it has a faint turf texture (Casey: "just a tiny bit",
// "the completely flat green could be improved"): short blades up close and
// soft patches further off, both from grain.png (tools/make_felt_grain.py),
// laid from above in the hole's space, so it runs on across tiles.
shader_type spatial;
render_mode cull_back;

uniform vec4 felt_color : source_color = vec4(0.31, 0.48, 0.23, 1.0);
uniform vec4 line_color : source_color = vec4(0.55, 0.68, 0.38, 1.0);
uniform float line_strength = 0.55;
uniform float height_step = 0.06;   // a stripe every this much height (m)
uniform float line_width = 0.025;   // stripe thickness (m)
uniform float slope_start = 0.05;   // sin(slope) where stripes begin to show (0.03 until 2026-12-12: stray stripes on near-flat crests)
uniform float slope_full = 0.10;    // and where they are at full strength
uniform float fade_far = 16.0;      // stripes fade out by this distance (m); 10 until 2026-12-24, when rooms grew great mounds
uniform sampler2D grain : hint_default_white, repeat_enable, filter_linear_mipmap;
uniform float blades = 0.0;         // how much the blades lighten and darken (0 = off)
uniform float patches = 0.0;        // and the patches
uniform float blade_tile = 0.7;     // metres one picture of blades covers
uniform float patch_tile = 5.3;     // and of patches
uniform bool level_light = true;    // light as if level, so slopes keep the felt colour

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	// Small floor's smooth felt carries the smooth surface's height in UV2
	// (UV2.x = 1): stripes follow it, not the flat triangles drawn.
	if (UV2.x > 0.5) {
		local_pos.y = UV2.y;
	}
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
		float tan_slope = s / n.y;
		// Height in stripe units; stripes sit half a step off so level floor
		// heights (multiples of 0.125 m) never carry one.
		float f = local_pos.y / height_step - 0.5;
		float above = ceil(f);
		// Metres downhill from the stripe above, and to the nearest stripe.
		float down = (above - f) * height_step / tan_slope;
		float near = min(down, height_step / tan_slope - down);
		// From the continuous height, not `down`, which jumps at each stripe.
		float aa = max(fwidth(f) * height_step / tan_slope, 1e-5);
		// A stripe never drawn thinner than two pixels; when it would be, it is
		// widened and dimmed by the same amount, so it fades with distance
		// instead of breaking up.
		float lw = max(line_width, 2.0 * aa);
		float line = (1.0 - smoothstep(lw * 0.5 - aa, lw * 0.5 + aa, near)) * line_width / lw;
		a = line;
		// Stripes packed closer than a few pixels apart become noise: fade.
		float spacing = height_step / tan_slope;
		a *= 1.0 - smoothstep(spacing * 0.12, spacing * 0.25, aa);
		a *= smoothstep(slope_start, slope_full, s);
		a *= 1.0 - smoothstep(fade_far * 0.6, fade_far, length(VERTEX));
	}
	// Middle grey is no change; the mipmaps fade the blades out with distance.
	float blade = (texture(grain, local_pos.xz / blade_tile).r - 0.5) * 2.0;
	float patchy = (texture(grain, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * local_pos.xz / patch_tile).g - 0.5) * 2.0;
	vec3 felt = felt_color.rgb * (1.0 + blade * blades + patchy * patches * vec3(1.25, 0.95, 0.6));
	ALBEDO = mix(felt, line_color.rgb, a * line_strength);
	if (level_light) {
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	}
	ROUGHNESS = 0.95;
}
