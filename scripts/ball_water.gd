class_name BallWater
## The "Water" ball style (Casey, 2026-12-14, from a reference picture): a
## translucent golf ball made of water, dimpled, with sinuous swirl lines and
## small bubbles drifting inside it. Looks only: physics never change.
##
## One spatial shader, alpha blended, three texture samples, no screen read
## (refraction would copy the screen, too dear on Quest 2):
##  - the shared dimple normal map, applied by hand so the Fresnel rim and
##    the bright crescents on the dimple walls follow the dents;
##  - INSIDE_PATH twice, as two shells inside the ball (radius SWIRL_DEPTH and
##    BUBBLE_DEPTH) found along the view ray, so the swirls and bubbles sit at
##    different depths and slide against each other as you move your head.
##    Each shell turns slowly on its own, so the water keeps moving at rest.
## The inside map (RGB: swirl line, bubble ring, bubble glint) is laid out on
## SphereMesh's UVs like the dimples and baked by tools/make_ball_look.gd;
## sample() gives one texel so a test can check the file is not stale.

const INSIDE_PATH := "res://assets/ball/water_inside.res"
const W := 512
const H := 256
const SEED := 20261215
const BUBBLES := 70
## Inner shells as a share of the ball's radius.
const SWIRL_DEPTH := 0.82
const BUBBLE_DEPTH := 0.6

const DEEP := Color(0.03, 0.32, 0.6)
const SHALLOW := Color(0.45, 0.85, 1.0)

static var _bubbles: Array = []
static var _noise: FastNoiseLite
static var _inside: Texture2D
static var _mat: ShaderMaterial

const SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;

uniform sampler2D dimples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D inside : filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
// How far the rim fades to pale glass (1) or stays the water colour (0).
uniform float rim_white = 1.0;
uniform float swirl_depth = 0.82;
uniform float bubble_depth = 0.6;
uniform float swirl_speed = 0.025;
uniform float bubble_speed = -0.04;
uniform float dimple_strength = 1.4;
// 1 makes the water clearer, for a ball with something inside (the goldfish).
uniform float clarity = 0.0;

varying vec3 obj_pos;
varying vec3 obj_cam;

void vertex() {
	obj_pos = VERTEX;
	// The ball has no scale, so the model's inverse is its transposed turn.
	obj_cam = transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
}

// Where the view ray from surface point p (unit sphere) meets the shell of
// radius r, turned by angle a round the ball's axis; then its UV.
vec2 shell_uv(vec3 p, vec3 d, float r, float a) {
	float b = dot(p, d);
	float disc = b * b - (1.0 - r * r);
	// Missing the shell (looking through the rim): where the ray leaves the ball.
	float t = disc > 0.0 ? -b - sqrt(disc) : -2.0 * b;
	vec3 q = normalize(p + d * t);
	float u = atan(q.x, q.z) / 6.2831853 + a;
	float v = acos(clamp(q.y, -1.0, 1.0)) / 3.1415927;
	// Where atan wraps, take the other unwrapped u so mipmaps leave no seam line.
	float u1 = fract(u);
	float u2 = fract(u + 0.5) - 0.5;
	return vec2(fwidth(u1) <= fwidth(u2) + 0.0001 ? u1 : u2, v);
}

void fragment() {
	vec3 p = normalize(obj_pos);
	vec3 d = normalize(obj_pos - obj_cam);
	// Dimples, worked out by hand too so the rim glow follows them.
	vec3 tn = texture(dimples, UV).xyz * 2.0 - 1.0;
	tn.xy *= dimple_strength;
	vec3 n = normalize(TANGENT * tn.x + BINORMAL * tn.y + NORMAL * tn.z);
	// Lighting gets the same dents through Godot's own normal map path.
	NORMAL_MAP = texture(dimples, UV).xyz;
	NORMAL_MAP_DEPTH = dimple_strength;
	float facing = clamp(dot(n, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - facing, 3.0);

	float swirl = texture(inside, shell_uv(p, d, swirl_depth, TIME * swirl_speed)).r;
	vec3 bub = texture(inside, shell_uv(p, d, bubble_depth, TIME * bubble_speed + 0.37)).gbr;
	// Light gathers toward the middle like a lens, deeper blue at the edge.
	vec3 water = mix(shallow, deep, smoothstep(0.2, 1.0, 1.0 - facing));
	vec3 col = water + vec3(0.75, 0.92, 1.0) * swirl * 0.8 + vec3(0.8, 0.95, 1.0) * (bub.x * 0.6 + bub.y);
	ALBEDO = mix(col, vec3(0.85, 0.95, 1.0), fres * 0.6 * rim_white);
	ALPHA = clamp(mix(0.5, 0.2, clarity) + fres * 0.5 + (swirl * 0.25 + bub.x * 0.4 + bub.y * 0.5) * (1.0 - 0.5 * clarity), 0.0, 1.0);
	ROUGHNESS = 0.04;
	SPECULAR = 0.8;
	METALLIC = 0.0;
	// A soft glow so it still reads in dark crypts, brightest on the rims.
	EMISSION = (shallow * 0.12 + mix(shallow, vec3(0.6, 0.85, 1.0), rim_white) * (fres * 0.35 + swirl * 0.25 + bub.y * 0.3));
}
"""


## The shared material (one for every water ball).
static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_mat.set_shader_parameter("dimples", BallLook.normal_texture())
		_mat.set_shader_parameter("inside", inside_texture())
		_mat.set_shader_parameter("deep", DEEP)
		_mat.set_shader_parameter("shallow", SHALLOW)
		_mat.set_shader_parameter("swirl_depth", SWIRL_DEPTH)
		_mat.set_shader_parameter("bubble_depth", BUBBLE_DEPTH)
	return _mat


static func inside_texture() -> Texture2D:
	if _inside == null:
		if ResourceLoader.exists(INSIDE_PATH):
			_inside = load(INSIDE_PATH)
		else:
			_inside = ImageTexture.create_from_image(bake())
	return _inside


## Bubbles: {dir, size (angle), glint (direction on the bubble's face)}.
static func bubbles() -> Array:
	if _bubbles.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		for i in BUBBLES:
			var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			# Mostly tiny, a few bigger ones, like the reference.
			var size := 0.014 + pow(rng.randf(), 3.0) * 0.08
			_bubbles.append({"dir": d, "size": size})
	return _bubbles


static func _get_noise() -> FastNoiseLite:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.seed = SEED
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		_noise.frequency = 1.2
		_noise.fractal_octaves = 2
	return _noise


## One texel: Color(swirl line, bubble ring, bubble glint).
static func sample(x: int, y: int) -> Color:
	var n := BallLook.uv_direction((x + 0.5) / W, (y + 0.5) / H)
	var noise := _get_noise()
	# Swirl: thin wavy lines round the ball, bent by noise, faded in and out
	# along their length so they read as currents, not stripes.
	var warp := noise.get_noise_3dv(n) * 1.3
	var band := sin((n.y + 0.22 * sin(atan2(n.x, n.z) * 2.0 + n.y * 3.0)) * 5.0 + warp * 2.5)
	var line := pow(maxf(0.0, band), 24.0)
	var fade := smoothstep(0.0, 0.5, noise.get_noise_3dv(n * 1.7 + Vector3(9, 4, 2)) + 0.25)
	var swirl := line * fade
	var ring := 0.0
	var glint := 0.0
	for b in bubbles():
		var bd: Vector3 = b.dir
		var cd := n.dot(bd)
		var s: float = b.size
		if cd < cos(s * 1.2):
			continue
		var a := acos(clampf(cd, -1, 1)) / s   # 0 at the middle, 1 at the edge
		# A bright rim, a clear middle and one glint up-left of centre.
		ring = maxf(ring, smoothstep(0.55, 0.92, a) * (1.0 - smoothstep(0.92, 1.08, a)))
		var off := n - bd * cd
		var up := Vector3.UP - bd * bd.y
		if up.length_squared() > 1e-6:
			var g := (off / s - up.normalized() * 0.45).length()
			glint = maxf(glint, 1.0 - smoothstep(0.12, 0.25, g))
	return Color(clampf(swirl, 0, 1), ring, glint)


## Bakes the inside map (RGB8, mipmapped).
static func bake() -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	for y in H:
		for x in W:
			img.set_pixel(x, y, sample(x, y))
	img.generate_mipmaps()
	return img
