// A conveyor belt of iron slats (BeltLane, chapter 5). The strip lies still:
// the slats run through it. UV.y is metres along the belt (0 at the end it
// runs from as laid, `along` at the other), UV.x -1..1 across. The slats are
// bent into shallow arrows that point the way the belt runs, so its
// direction reads standing still too.
shader_type spatial;

uniform float flow = 0.8;        // m/s, + = the way it was laid, - = back
uniform float along = 2.0;
uniform float half_width = 0.5;
uniform vec3 iron : source_color = vec3(0.29, 0.28, 0.3);
uniform vec3 worn : source_color = vec3(0.5, 0.47, 0.45);
uniform vec3 gap : source_color = vec3(0.07, 0.06, 0.06);

const float PITCH = 0.17;
const float EDGE = 0.045;        // the chain along each side (m)
const float END = 0.1;           // the comb plate at each end (m)

float hash(float n) {
	return fract(sin(n * 91.7) * 4373.3);
}

void fragment() {
	float x = UV.x * half_width;
	float from_edge = half_width - abs(x);
	float from_end = min(UV.y, along - UV.y);
	float way = flow < 0.0 ? -1.0 : 1.0;
	float s = (UV.y + way * abs(x) * 0.42 - TIME * flow) / PITCH;
	float cell = floor(s);
	float u = fract(s);
	float px = clamp(fwidth(s), 0.0, 1.0);
	// The slat between its two gaps, its edges rounded over.
	float body = smoothstep(0.03, 0.09 + px, u) * (1.0 - smoothstep(0.91 - px, 0.97, u));
	float round_over = (smoothstep(0.2, 0.05, u) - smoothstep(0.8, 0.95, u)) * (1.0 - px);
	float seed = hash(mod(cell, 64.0));
	vec3 slat = mix(iron, worn, 0.12 + 0.3 * seed);
	// Worn bright along the middle where everything rides.
	slat = mix(slat, worn, 0.45 * smoothstep(0.75, 0.0, abs(UV.x)) * smoothstep(0.25, 0.5, u) * smoothstep(0.8, 0.5, u));
	vec3 c = mix(gap, slat, mix(body, 0.8, px * 0.7));
	float tilt = round_over * 0.5;
	// The chain at each side, link by link.
	float link = fract((UV.y - TIME * flow) / (PITCH * 0.5));
	float chain = smoothstep(EDGE, EDGE - 0.006, from_edge);
	vec3 links = iron * (0.55 + 0.45 * smoothstep(0.1, 0.3, link) * smoothstep(0.95, 0.75, link));
	c = mix(c, links, chain);
	// The comb plate the belt runs in under, still.
	float plate = smoothstep(END + 0.004, END - 0.004, from_end);
	float rivet = smoothstep(0.012, 0.007, length(vec2(mod(x + 0.1, 0.2) - 0.1, from_end - 0.045)));
	c = mix(c, mix(iron * 0.9, worn, rivet * 0.6) * mix(0.55, 1.0, smoothstep(END, END - 0.02, from_end)), plate);
	tilt *= (1.0 - plate) * (1.0 - chain);
	ALBEDO = c;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, tilt, 0.0)).xyz);
	ROUGHNESS = 0.62;
	METALLIC = 0.0;
	SPECULAR = 0.35;
}
