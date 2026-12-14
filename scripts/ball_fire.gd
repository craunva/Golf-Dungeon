class_name BallFire
## The "Fireball" ball style (Casey, 2026-12-14, from a reference picture): a
## dimpled golf ball made of fire, with dark red lettering "K♥C" (Casey,
## changed from "Casey ♥") printed on two sides. Looks only.
## Round 2 (Casey: "more translucent, multiple layers for dimension, flames
## more flame-like, a more subtle gradient to red in the dimple, letters a
## darker red"): a see-through skin over two glowing inner layers, tapering
## flame tongues, dimples that fade smoothly from orange to red.
##
## Quest 2 cost: one alpha-blended shader (five texture samples, no screen
## read) plus one additive pass (next_pass) on the same mesh, blown up to
## CORONA times the radius, for the flame tongues. No lights.
##
## FIRE_PATH (RGBA, on SphereMesh's UVs, baked by tools/make_ball_look.gd):
##   R  dimple depth (0 on the land rising smoothly to 1 at the middle)
##   G, B  cos and sin of a spiral phase round each dimple's centre, so the
##         shader turns the swirls by rotating that pair with TIME
##   A  turbulence noise (worked out in 3D, so it can be sampled turned)
## LETTERS_PATH: the lettering mask, made from tools/ball_letters/kc.png.

const FIRE_PATH := "res://assets/ball/fire_map.res"
## Tileable flame noise for the tongues (128 px, baked by make_ball_look.gd).
const FLAME_PATH := "res://assets/ball/flame_noise.res"
const LETTERS_PATH := "res://assets/ball/fire_letters.res"
const LETTERS_SOURCE := "res://tools/ball_letters/kc.png"
const W := 512
const H := 256
const SEED := 20261216
## Turns of the spiral from a dimple's rim to its middle.
const TWIST := 1.6
const ARMS := 2
## The flame shell's size as a share of the ball's radius.
const CORONA := 1.7

static var _fire: Texture2D
static var _letters: Texture2D
static var _flame: Texture2D
static var _noise: FastNoiseLite
static var _mat: ShaderMaterial

## Shared by both passes: sample a sphere map by a 3D direction without a
## seam line where atan wraps (pick whichever u has the smaller derivative),
## find where a view ray meets a shell inside the ball, and the heat ramp.
const SPHERE_LOOKUP := """
vec4 sphere_tex(sampler2D t, vec3 q) {
	float u = atan(q.x, q.z) / 6.2831853;
	float v = acos(clamp(q.y, -1.0, 1.0)) / 3.1415927;
	float u1 = fract(u);
	float u2 = fract(u + 0.5) - 0.5;
	return texture(t, vec2(fwidth(u1) <= fwidth(u2) + 0.0001 ? u1 : u2, v));
}

// Where the ray from surface point p (unit sphere) along d meets the shell
// of radius r (xyz), and how squarely it hits it (w, 0 where it misses: the
// shell's outline, which callers fade so it doesn't show as a ring).
vec4 shell_point(vec3 p, vec3 d, float r) {
	float b = dot(p, d);
	float disc = b * b - (1.0 - r * r);
	float t = disc > 0.0 ? -b - sqrt(disc) : -2.0 * b;
	return vec4(normalize(p + d * t), smoothstep(0.0, 0.12, disc));
}

vec3 heat_colour(float h) {
	// Linear colours (they show brighter on screen): ember, red, orange, yellow.
	vec3 c = mix(vec3(0.05, 0.002, 0.0), vec3(0.5, 0.02, 0.0), smoothstep(0.0, 0.3, h));
	c = mix(c, vec3(1.0, 0.16, 0.005), smoothstep(0.28, 0.62, h));
	return mix(c, vec3(1.0, 0.6, 0.15), smoothstep(0.62, 1.0, h));
}
"""

## The ball: a see-through skin of fire (dimples fading to red in the
## middle, ridges burning orange) over two glowing layers inside it, found
## along the view ray so they sit at depth and move against each other: a
## swirling orange layer at MID_DEPTH and a hot yellow core at CORE_DEPTH.
const SHADER := """
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_always, cull_back, specular_schlick_ggx;

uniform sampler2D fire_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D dimples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D letters : filter_linear_mipmap;
uniform float swirl_speed = 1.6;
uniform float flow_speed = 0.35;
uniform float glow = 1.15;
uniform float mid_depth = 0.78;
uniform float core_depth = 0.45;
uniform vec3 ink : source_color = vec3(0.28, 0.02, 0.01);

varying vec3 obj_pos;
varying vec3 obj_cam;
%s
mat3 turn_y(float a) { return mat3(vec3(cos(a), 0.0, -sin(a)), vec3(0.0, 1.0, 0.0), vec3(sin(a), 0.0, cos(a))); }
mat3 turn_x(float a) { return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(a), sin(a)), vec3(0.0, -sin(a), cos(a))); }

void vertex() {
	obj_pos = VERTEX;
	// The ball has no scale, so the model's inverse is its transposed turn.
	obj_cam = transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
}

// Lettering on the front (z+) and back (z-) of the ball, projected flat.
float lettering(vec3 p) {
	vec3 q = p.z > 0.0 ? p : vec3(-p.x, p.y, -p.z);
	if (q.z < 0.35) return 0.0;
	vec2 uv = vec2(q.x / 1.125 + 0.5, 0.5 - q.y / 0.375);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) return 0.0;
	return texture(letters, uv).r;
}

void fragment() {
	vec3 p = normalize(obj_pos);
	vec3 d = normalize(obj_pos - obj_cam);
	vec4 f = texture(fire_map, UV);
	float t = TIME * swirl_speed;
	float swirl = (f.g * 2.0 - 1.0) * cos(t) + (f.b * 2.0 - 1.0) * sin(t);
	float flick = sphere_tex(fire_map, turn_y(TIME * flow_speed) * p).a;

	// Skin: a soft gradient from orange ridges down to red in each dimple,
	// the swirl only a faint stir in the red.
	float pit = smoothstep(0.0, 1.0, f.r);
	float skin_h = mix(0.5 + flick * 0.4, 0.2 + 0.06 * swirl * f.r, pit);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.0);
	skin_h = clamp(skin_h + rim * 0.2, 0.0, 1.0);
	float skin_a = mix(0.7, 0.25, pit) + rim * 0.35;

	// Inside: swirling flame at mid depth, a hot core deeper, both turning.
	vec4 sm = shell_point(p, d, mid_depth);
	float mid = sphere_tex(fire_map, turn_x(-TIME * flow_speed * 1.3) * sm.zxy).a;
	vec4 sc = shell_point(p, d, core_depth);
	float core = sphere_tex(fire_map, turn_y(TIME * flow_speed * 0.9) * sc.xyz).a;
	// The core shows only where the ray goes deep (towards the middle).
	float deep = sc.w;
	vec3 inner = heat_colour(smoothstep(0.15, 0.85, mid) * 0.75 * mix(0.6, 1.0, sm.w));
	inner = mix(inner, heat_colour(0.6 + core * 0.35), deep * smoothstep(0.35, 0.75, core) * 0.8);

	vec3 skin = heat_colour(skin_h);
	vec3 col = mix(inner, skin, clamp(skin_a, 0.0, 1.0));
	float ink_a = lettering(p);
	// Fire makes its own light: no albedo to wash it out, only the ink is
	// lit. Premultiplied alpha: the glow is added whole and what is behind
	// shows through, dimmed, where the fire is thin.
	ALBEDO = ink * ink_a;
	EMISSION = mix(col * glow, ink * 0.3, ink_a);
	// See-through, more so in the middle; the lettering is solid.
	ALPHA = clamp(mix(0.45, 0.95, rim) + deep * core * 0.2, 0.0, 1.0);
	ALPHA = mix(ALPHA, 1.0, ink_a);
	NORMAL_MAP = texture(dimples, UV).xyz;
	ROUGHNESS = 0.45;
	SPECULAR = 0.3;
}
"""

## The flame tongues: the mesh blown up to CORONA, additive, drawn only
## where the view ray passes outside the ball. In (angle round the rim,
## distance out) a tileable noise scrolls outward in two octaves; a tongue
## is where it beats a threshold that rises with distance, so flames taper
## to points, with a yellow core and red tips. They reach furthest upward.
const CORONA_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D flame_noise : filter_linear_mipmap, repeat_enable;
uniform float grow = 1.7;
uniform float radius = 0.021335;
uniform float rise = 1.3;
%s
void vertex() {
	VERTEX *= grow;
}

void fragment() {
	vec3 c = (VIEW_MATRIX * vec4(NODE_POSITION_WORLD, 1.0)).xyz;
	vec3 r = normalize(VERTEX);
	vec3 off = r * dot(r, c) - c;
	float x = length(off) / radius;
	if (x < 0.97) discard;
	vec3 dir = off / max(length(off), 1e-6);
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 side = normalize(cross(normalize(c), up));
	float upness = dot(dir, up) * 0.5 + 0.5;
	float reach = mix(0.18, grow - 1.0, upness * upness);
	float dist = (x - 1.0) / max(reach, 0.01);
	if (dist > 1.0) discard;
	float s = atan(dot(dir, side), dot(dir, up)) / 6.2831853;
	float n1 = texture(flame_noise, vec2(s * 5.0, dist * 0.55 - TIME * rise)).r;
	float n2 = texture(flame_noise, vec2(s * 11.0 + 0.37, dist * 1.1 - TIME * rise * 1.7)).r;
	float n = n1 * 0.65 + n2 * 0.35;
	float shape = n + 0.42 - dist * 0.95;
	float tongue = smoothstep(0.5, 0.62, shape);
	float core = smoothstep(0.62, 0.85, shape);
	// Fade in from the ball's edge so the join is soft.
	float join = smoothstep(0.97, 1.03, x);
	vec3 col = mix(vec3(0.85, 0.12, 0.01), vec3(1.0, 0.55, 0.08), core);
	col = mix(col, vec3(1.0, 0.9, 0.55), smoothstep(0.85, 1.0, shape));
	ALBEDO = col * tongue * join * 1.4;
}
"""


## The shared material (both passes), one for every fireball.
static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = SHADER % SPHERE_LOOKUP
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_mat.set_shader_parameter("fire_map", fire_texture())
		_mat.set_shader_parameter("dimples", BallLook.normal_texture())
		_mat.set_shader_parameter("letters", letters_texture())
		var csh := Shader.new()
		csh.code = CORONA_SHADER % SPHERE_LOOKUP
		var corona := ShaderMaterial.new()
		corona.shader = csh
		corona.set_shader_parameter("flame_noise", flame_texture())
		corona.set_shader_parameter("grow", CORONA)
		corona.set_shader_parameter("radius", GolfBall.RADIUS)
		_mat.next_pass = corona
	return _mat


static func fire_texture() -> Texture2D:
	if _fire == null:
		if ResourceLoader.exists(FIRE_PATH):
			_fire = load(FIRE_PATH)
		else:
			_fire = ImageTexture.create_from_image(bake())
	return _fire


static func flame_texture() -> Texture2D:
	if _flame == null:
		if ResourceLoader.exists(FLAME_PATH):
			_flame = load(FLAME_PATH)
		else:
			_flame = ImageTexture.create_from_image(bake_flame())
	return _flame


## Tileable noise for the flame tongues (L8, mipmapped).
static func bake_flame() -> Image:
	var n := FastNoiseLite.new()
	n.seed = SEED + 1
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.03
	n.fractal_octaves = 3
	var img := n.get_seamless_image(128, 128, false, false, 0.1, true)
	img.convert(Image.FORMAT_L8)
	img.generate_mipmaps()
	return img


static func letters_texture() -> Texture2D:
	if _letters == null:
		if ResourceLoader.exists(LETTERS_PATH):
			_letters = load(LETTERS_PATH)
		else:
			var img := Image.create(8, 8, false, Image.FORMAT_L8)   # blank: no lettering
			_letters = ImageTexture.create_from_image(img)
	return _letters


## The lettering mask from the source picture (L8, mipmapped), or null.
static func bake_letters() -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(LETTERS_SOURCE))
	if img == null:
		return null
	img.convert(Image.FORMAT_L8)
	img.generate_mipmaps()
	return img


static func _get_noise() -> FastNoiseLite:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.seed = SEED
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		_noise.frequency = 2.2
		_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		_noise.fractal_octaves = 3
	return _noise


## Angular radius of a dimple's fire pit: a little wider than BallLook's
## dents, so the bright land between them is thin ridges, like the reference.
static func dimple_radius() -> float:
	return sqrt(4.0 * PI / BallLook.DIMPLES) * 1.05 * 0.5


## Depth and spiral at a sphere direction n inside dimple c.
static func _dimple_texel(n: Vector3, c: Vector3, rad: float) -> Color:
	var cd := n.dot(c)
	var d := acos(clampf(cd, -1, 1))
	var depth := 1.0 - smoothstep(rad * 0.15, rad * 1.05, d)
	var side := c.cross(Vector3.UP if absf(c.y) < 0.9 else Vector3.RIGHT).normalized()
	var up := c.cross(side)
	var o := n - c * cd
	var ang := atan2(o.dot(up), o.dot(side))
	var phase := ang * ARMS + d / rad * TWIST * TAU
	return Color(depth, cos(phase) * 0.5 + 0.5, sin(phase) * 0.5 + 0.5)


## One texel (Color RGBA as baked), worked out on its own for tests.
static func sample(x: int, y: int) -> Color:
	var n := BallLook.uv_direction((x + 0.5) / W, (y + 0.5) / H)
	var a := _turb(n)
	var rad := dimple_radius()
	var best := Color(0, 0.5, 0.5)
	for c in BallLook.dimple_centres():
		if n.dot(c) > cos(rad * 1.05):
			var tx := _dimple_texel(n, c, rad)
			# Overlapping pits: the deeper one wins, compared as baked bytes.
			if int(round(tx.r * 255)) > int(round(best.r * 255)):
				best = tx
	best.a = a
	return best


static func _turb(n: Vector3) -> float:
	return clampf(_get_noise().get_noise_3dv(n) * 0.5 + 0.5, 0, 1)


## Bakes the fire map (RGBA8, mipmapped).
static func bake() -> Image:
	var data := PackedByteArray()
	data.resize(W * H * 4)
	for y in H:
		for x in W:
			var i := (y * W + x) * 4
			data[i] = 0
			data[i + 1] = 128
			data[i + 2] = 128
			data[i + 3] = int(round(_turb(BallLook.uv_direction((x + 0.5) / W, (y + 0.5) / H)) * 255))
	var rad := dimple_radius()
	var reach := rad * 1.05
	for c in BallLook.dimple_centres():
		var vc := acos(clampf(c.y, -1, 1)) / PI
		var uc := fposmod(atan2(c.x, c.z) / TAU, 1.0)
		var y0 := maxi(0, int(floor((vc - reach / PI) * H)))
		var y1 := mini(H - 1, int(ceil((vc + reach / PI) * H)))
		for y in range(y0, y1 + 1):
			var v := (y + 0.5) / H
			var sv := sin(PI * v)
			var du := 0.5 if sv < 1e-3 else minf(0.5, asin(minf(1.0, sin(reach) / sv)) / TAU + 1.5 / W)
			var x0 := int(floor((uc - du) * W))
			var x1 := int(ceil((uc + du) * W))
			# A pit over a pole reaches round to the far side of it.
			if x1 - x0 >= W or vc - reach / PI < 0.0 or vc + reach / PI > 1.0:
				x0 = 0
				x1 = W - 1
			for xx in range(x0, x1 + 1):
				var x := posmod(xx, W)
				var n := BallLook.uv_direction((x + 0.5) / W, v)
				if n.dot(c) <= cos(reach):
					continue
				var tx := _dimple_texel(n, c, rad)
				var i := (y * W + x) * 4
				if int(round(tx.r * 255)) <= data[i]:
					continue
				data[i] = int(round(tx.r * 255))
				data[i + 1] = int(round(tx.g * 255))
				data[i + 2] = int(round(tx.b * 255))
	var img := Image.create_from_data(W, H, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	return img
