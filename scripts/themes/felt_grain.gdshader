// Felt with slope grain: short brushed streaks that run downhill, thick at
// the uphill end and tapering to a point, so a slope's fall reads at a glance
// without an aim line (design doc "Desktop putting feel": slope hints are part
// of the map, the same for desktop and VR). Flat felt shows no streaks; they
// fade in with steepness. Used on the felt overlays of shaped tiles, ramps and
// sculpted small floor. Works in the mesh's own space, so a scaled tabletop
// model shows the same grain as life size.
shader_type spatial;
render_mode cull_back;

uniform vec4 felt_color : source_color = vec4(0.31, 0.48, 0.23, 1.0);
uniform vec4 grain_color : source_color = vec4(0.55, 0.68, 0.38, 1.0);
uniform float grain_strength = 0.3;
uniform float cell = 0.13;          // one possible streak per cell (m)
uniform float density = 0.5;        // share of cells that get a streak
uniform float streak_length = 0.2;  // m
uniform float streak_width = 0.011; // m at the thick end
uniform float slope_start = 0.025;  // sin(slope) where streaks begin to show
uniform float slope_full = 0.12;    // and where they are at full strength
uniform float fade_far = 9.0;       // streaks fade out by this distance (m)

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 n = normalize(local_normal);
	vec2 h = n.xz;                 // points downhill
	float s = length(h);
	float a = 0.0;
	if (s > slope_start) {
		vec2 d = h / s;
		vec2 across = vec2(-d.y, d.x);
		vec2 p = local_pos.xz;
		vec2 id = floor(p / cell);
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 cid = id + vec2(float(i), float(j));
				if (hash(cid + 7.31) > density) {
					continue;
				}
				vec2 c = (cid + vec2(hash(cid), hash(cid + 1.73))) * cell;
				vec2 r = p - c;
				float along = dot(r, d) / streak_length;   // -0.5 uphill .. 0.5 downhill
				if (abs(along) > 0.5) {
					continue;
				}
				float off = dot(r, across);
				float w = max(streak_width * (0.5 - along), 1e-4);
				float aa = fwidth(off);
				// Streaks thinner than about a pixel would only shimmer: fade them.
				float legible = 1.0 - smoothstep(streak_width * 0.4, streak_width * 1.2, aa);
				a = max(a, (1.0 - smoothstep(w - aa, w + aa, abs(off))) * legible);
			}
		}
		a *= smoothstep(slope_start, slope_full, s);
		a *= 1.0 - smoothstep(fade_far * 0.6, fade_far, length(VERTEX));
	}
	ALBEDO = mix(felt_color.rgb, grain_color.rgb, a * grain_strength);
	ROUGHNESS = 0.95;
}
