class_name BallFire
## The "Fireball" ball style (Casey, 2026-12-14, from a reference picture): a
## dimpled golf ball made of fire. Bright yellow flame on the land between
## the dimples, darker red swirls turning in each dimple, flames licking off
## the edges, and dark lettering "K♥C" (Casey, changed from "Casey ♥") printed on two sides. Looks only.
##
## Quest 2 cost: an opaque emissive shader (four texture samples) plus one
## additive pass (next_pass) on the same mesh, blown up to CORONA times the
## radius, that draws the flame licks round the silhouette. No lights.
##
## FIRE_PATH (RGBA, on SphereMesh's UVs, baked by tools/make_ball_look.gd):
##   R  dimple depth (0 on the land, 1 at a dimple's middle)
##   G, B  cos and sin of a spiral phase round each dimple's centre, so the
##         shader turns the swirls by rotating that pair with TIME
##   A  turbulence noise (worked out in 3D, so it can be sampled turned)
## LETTERS_PATH: the lettering mask, made from tools/ball_letters/kc.png.

const FIRE_PATH := "res://assets/ball/fire_map.res"
const LETTERS_PATH := "res://assets/ball/fire_letters.res"
const LETTERS_SOURCE := "res://tools/ball_letters/kc.png"
const W := 512
const H := 256
const SEED := 20261216
## Turns of the spiral from a dimple's rim to its middle.
const TWIST := 1.6
const ARMS := 2
## The flame shell's size as a share of the ball's radius.
const CORONA := 1.45

static var _fire: Texture2D
static var _letters: Texture2D
static var _noise: FastNoiseLite
static var _mat: ShaderMaterial

## Shared by both passes: sample a sphere map by a 3D direction without a
## seam line where atan wraps (pick whichever u has the smaller derivative).
const SPHERE_LOOKUP := """
vec4 sphere_tex(sampler2D t, vec3 q) {
	float u = atan(q.x, q.z) / 6.2831853;
	float v = acos(clamp(q.y, -1.0, 1.0)) / 3.1415927;
	float u1 = fract(u);
	float u2 = fract(u + 0.5) - 0.5;
	return texture(t, vec2(fwidth(u1) <= fwidth(u2) + 0.0001 ? u1 : u2, v));
}

vec3 heat_colour(float h) {
	vec3 c = mix(vec3(0.18, 0.01, 0.0), vec3(0.75, 0.1, 0.01), smoothstep(0.0, 0.35, h));
	c = mix(c, vec3(1.0, 0.42, 0.04), smoothstep(0.3, 0.65, h));
	return mix(c, vec3(1.0, 0.88, 0.55), smoothstep(0.65, 1.0, h));
}
"""

const SHADER := """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform sampler2D fire_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D dimples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D letters : filter_linear_mipmap;
uniform float swirl_speed = 2.2;
uniform float flow_speed = 0.35;
uniform float glow = 1.1;

varying vec3 obj_pos;
%s
mat3 turn_y(float a) { return mat3(vec3(cos(a), 0.0, -sin(a)), vec3(0.0, 1.0, 0.0), vec3(sin(a), 0.0, cos(a))); }
mat3 turn_x(float a) { return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(a), sin(a)), vec3(0.0, -sin(a), cos(a))); }

void vertex() {
	obj_pos = VERTEX;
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
	vec4 f = texture(fire_map, UV);
	float t = TIME * swirl_speed;
	float swirl = (f.g * 2.0 - 1.0) * cos(t) + (f.b * 2.0 - 1.0) * sin(t);
	float turb = sphere_tex(fire_map, turn_y(TIME * flow_speed) * p).a;
	float turb2 = sphere_tex(fire_map, turn_x(-TIME * flow_speed * 0.8) * p.zxy).a;
	float flame = turb * 0.6 + turb2 * 0.4;
	float depth = smoothstep(0.05, 0.6, f.r);
	// Land: bright yellow flame, flickering. Dimple: dark red with a swirl.
	float land = 0.42 + flame * 0.5;
	float pit = 0.03 + 0.28 * (swirl * 0.5 + 0.5) * f.r * flame + flame * 0.08;
	float h = mix(land, pit, depth);
	// The rim burns brightest.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	h = clamp(h + rim * 0.2, 0.0, 1.0);
	vec3 col = heat_colour(h);
	float ink = lettering(p);
	ALBEDO = mix(col * 0.25, vec3(0.02, 0.01, 0.005), ink);
	EMISSION = col * glow * (1.0 - ink * 0.97);
	NORMAL_MAP = texture(dimples, UV).xyz;
	ROUGHNESS = mix(0.5, 0.8, ink);
	SPECULAR = 0.3;
}
"""

## The flame licks: the mesh blown up to CORONA, additive, lit only where
## the view ray passes just outside the ball, taller on the top side.
const CORONA_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D fire_map : filter_linear_mipmap, repeat_enable;
uniform float grow = 1.45;
uniform float radius = 0.021335;
uniform float rise = 0.9;
%s
void vertex() {
	VERTEX *= grow;
}

void fragment() {
	vec3 c = (VIEW_MATRIX * vec4(NODE_POSITION_WORLD, 1.0)).xyz;
	vec3 r = normalize(VERTEX);
	// Where the ray passes closest to the centre, in ball radii.
	vec3 off = r * dot(r, c) - c;
	float x = length(off) / radius;
	vec3 dir = off / max(length(off), 1e-6);
	// Up on screen: flames reach further upward.
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	float upness = dot(dir, up) * 0.5 + 0.5;
	float reach = mix(0.2, grow - 1.0, upness);
	float out_t = (x - 1.0) / max(reach, 0.01);
	// The licks: turbulence on a ring that scrolls outward.
	float ang = atan(dot(dir, cross(up, normalize(c))), dot(dir, up));
	vec3 q = normalize(vec3(cos(ang), sin(ang) * 0.7, (x - 1.0) * 3.0 - TIME * rise));
	float n = sphere_tex(fire_map, q).a;
	float tongue = smoothstep(0.45, 0.75, n - out_t * 0.5);
	float fade = (1.0 - smoothstep(0.0, 1.0, out_t)) * smoothstep(0.9, 1.0, x);
	float h = clamp(tongue * fade, 0.0, 1.0);
	ALBEDO = heat_colour(0.3 + h * 0.5) * h * 1.5;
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
		corona.set_shader_parameter("fire_map", fire_texture())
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
	var depth := 1.0 - smoothstep(rad * 0.5, rad * 1.05, d)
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
