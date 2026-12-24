// An attack drawn on the ground (ZonePatch, 2026-12-24): scorched turf with a
// chalked line round it, broken up by noise so no edge is ruler-straight,
// embers glowing just inside, and hand-chalked runes and arrows lying on it.
// UV2.x says what a triangle is: 0 = ground, UV.x being the metres in from
// the edge; 1 = a chalked glyph, UV being its place in the glyph sheet and
// UV2.y the moment in the pulse at which it lights up.
// The boss's zones (`area`) work the distance out here instead, from the
// wedge and the cut-outs, so their edges stay clean on a coarse floor mesh.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.95, 0.2, 0.15, 1.0);
uniform sampler2D glyphs : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float scorch = 1.0;     // 1 = burnt ground (danger), 0 = a light wash (heal, revive, safe)
uniform float inner_line = 0.0; // metres in from the edge of a second, thinner line; 0 = none
uniform float line_width = 0.02;
uniform float shown = 1.0;      // 0 to 1: how much of the drawing is there yet
uniform float strike = 0.0;     // 1 = the attack lands

uniform bool area = false;
uniform vec4 wedge = vec4(0.0); // direction x and z, half angle (radians, 0 = no wedge), radius
uniform int cut_count = 0;
uniform vec4 cuts[16];          // a.x, a.z, b.x, b.z from the patch's middle; a circle's z is 1 when gold
uniform float cut_half[16];     // half a strip's width; a circle's radius, negative

varying vec2 local;
varying vec2 ground;

void vertex() {
	local = VERTEX.xz;
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

// Metres in from the nearest edge, negative outside. `edge` is 0 where that
// is a gold ring's edge: the ring draws its own gold line there.
float inside_area(vec2 p, out float edge) {
	edge = 1.0;
	float d = 10.0;
	if (wedge.z > 0.0) {
		vec2 q = vec2(dot(p, wedge.xy), abs(p.x * wedge.y - p.y * wedge.x));
		d = min(q.x * sin(wedge.z) - q.y * cos(wedge.z), wedge.w - length(p));
	}
	for (int i = 0; i < cut_count; i++) {
		vec2 a = cuts[i].xy;
		float h = cut_half[i];
		float away;
		if (h < 0.0) {
			away = length(p - a) + h;
			edge = away < d && cuts[i].z > 0.5 ? 0.0 : (away < d ? 1.0 : edge);
		} else {
			vec2 ab = cuts[i].zw - a;
			float len = max(length(ab), 1e-4);
			vec2 u = ab / len;
			vec2 q = p - a;
			vec2 o = vec2(abs(dot(q, u) - len * 0.5) - len * 0.5, abs(q.x * u.y - q.y * u.x) - h);
			away = length(max(o, vec2(0.0))) + min(max(o.x, o.y), 0.0);
			edge = away < d ? 1.0 : edge;
		}
		d = min(d, away);
	}
	return d;
}

// A chalk line `at` metres in, `w` wide, soft over at least a pixel.
float chalk(float d, float at, float w, float px) {
	return (1.0 - smoothstep(w * 0.5, w * 0.5 + max(px, 0.004), abs(d - at))) * min(1.0, w / max(px, 1e-4));
}

void fragment() {
	float rough = texture(noise, ground * 0.9).r;
	vec3 hot = mix(tint.rgb, vec3(1.0, 0.86, 0.7), 0.1);
	float beat = 0.5 + 0.5 * sin(TIME * 2.2);
	float ink;       // chalk, 0 to 1
	float glow = 0.0;
	float wash = 0.0;
	if (UV2.x > 0.5) {
		float wave = pow(0.5 + 0.5 * cos((TIME * 0.45 - UV2.y) * TAU), 3.0);
		ink = texture(glyphs, UV).r * mix(0.72, 1.0, wave);
	} else {
		float edge = 1.0;
		float d = area ? inside_area(local, edge) : UV.x;
		float px = fwidth(d);
		if (area && d < -0.001) {
			discard;
		}
		float fine = texture(noise, ground * 3.7).r;
		float e = d + (rough - 0.5) * 0.035;   // the hand's wobble
		float w = line_width * mix(0.65, 1.5, fine);
		ink = chalk(e, 0.012 + line_width, w, px) * mix(0.62, 1.0, smoothstep(0.25, 0.5, fine)) * edge;
		if (inner_line > 0.0) {
			ink = max(ink, chalk(e, inner_line, w * 0.6, px) * mix(0.35, 0.8, smoothstep(0.35, 0.5, fine)));
		}
		float rim = smoothstep(-0.004, 0.02, e) * smoothstep(0.0, 0.012, d);
		glow = exp(-max(e, 0.0) / 0.1) * mix(0.4, 0.62, beat) * rim * edge;
		// Slow smoke over the middle, so it is never a flat sheet.
		float smoke = texture(noise, ground * 0.33 + vec2(TIME * 0.012, -TIME * 0.009)).r;
		wash = mix(0.46, 0.6, smoothstep(0.15, 0.85, smoke)) * rim;
		wash *= area ? 1.12 : 1.0;   // no edge in sight from the middle of a boss's field
		wash = mix(wash * 0.45, wash, scorch);
	}
	vec3 burnt = mix(hot * 0.55, tint.rgb * (area ? 0.24 : 0.17), scorch);
	float lit = clamp(max(ink, glow), 0.0, 1.0);
	vec3 col = mix(burnt, hot, clamp(lit * 1.25, 0.0, 1.0));
	float a = UV2.x > 0.5 ? ink * 0.92 : max(wash, lit);
	// The blow: the whole patch flares, glyphs with it.
	col = mix(col, mix(tint.rgb, vec3(1.0, 0.95, 0.85), clamp(ink * 0.85 + glow * 0.3, 0.0, 1.0)), strike);
	a = mix(a, max(a, UV2.x > 0.5 ? ink : 0.72), strike);
	// Drawn in and burnt away in patches, not faded like a slide.
	a *= smoothstep(0.0, 0.25, shown * 1.25 - rough * 0.98);
	ALBEDO = col;
	ALPHA = a;
}
