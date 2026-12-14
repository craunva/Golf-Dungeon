class_name BallGarden
## The "Flower globe" ball style (Casey, 2026-12-14, from a reference
## picture): a clear glass golf ball, lilac above and mint below, with a
## little grass island of wildflowers (pink cosmos, daisies, blue flowers)
## floating in the middle. Looks only: physics never change.
##
## Casey: only the dimples move when the ball rolls. So:
##  - the glass (SHADER, on the ball mesh) takes its dimples from the mesh's
##    UVs, which roll, but its colour from the world-space height of each
##    point, so lilac stays on top and mint below;
##  - the garden is its own small mesh, a child of the ball's look
##    (GolfBall.apply_look asks BallLook.extra for it), whose vertex shader
##    undoes the ball's turn, so it always stands upright at the ball's
##    centre. No script follows the ball, and the shadow pass agrees.
## Quest 2 cost: two draws (glass, garden), the garden one material with an
## alpha-scissor atlas (ATLAS_PATH, 256 px, baked by tools/make_ball_look.gd).

const ATLAS_PATH := "res://assets/ball/garden_atlas.res"
const ATLAS := 256
const SEED := 20261217
## Island top as a share of the ball's radius (below the middle, like the
## picture), its rim radius, and how high its mound rises in the middle.
const ISLAND_Y := -0.12
const ISLAND_R := 0.86
const MOUND := 0.22
const SOIL := 0.07
const FLOWERS := 13
const TUFTS := 8

const TOP := Color(0.78, 0.62, 0.98)
## Darker teal below (Casey, after the first look).
const BOTTOM := Color(0.12, 0.5, 0.46)

## Atlas regions (pixels): grass top, soil, and four 64x128 sprites.
const GRASS_RECT := Rect2i(0, 0, 128, 128)
const SOIL_RECT := Rect2i(128, 0, 128, 64)
const SPRITES := ["cosmos", "daisy", "blue", "tuft"]

static var _atlas: Texture2D
static var _glass: ShaderMaterial
static var _garden_mat: ShaderMaterial
static var _mesh: ArrayMesh

const GLASS_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;

uniform sampler2D dimples : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 top_colour : source_color;
uniform vec3 bottom_colour : source_color;
uniform float horizon = -0.12;
uniform float dimple_strength = 1.5;
// How see-through the glass is below the horizon and at the rim (the snow
// globe clears them so its snow fill shows).
uniform float low_alpha = 0.42;
uniform float rim_alpha = 0.65;

varying float world_up;

void vertex() {
	// Height of this point in the world, in ball radii: the colours stay put
	// while the ball (and its dimples) roll.
	world_up = (mat3(MODEL_MATRIX) * VERTEX).y / length(VERTEX);
}

void fragment() {
	vec3 tn = texture(dimples, UV).xyz * 2.0 - 1.0;
	tn.xy *= dimple_strength;
	vec3 n = normalize(TANGENT * tn.x + BINORMAL * tn.y + NORMAL * tn.z);
	float fres = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 2.5);
	float t = smoothstep(horizon - 0.05, horizon + 0.12, world_up);
	vec3 tint = mix(bottom_colour, top_colour, t);
	ALBEDO = tint;
	// Clear enough to see the garden; the mint below is a little denser.
	ALPHA = clamp(mix(low_alpha, 0.2, t) + fres * rim_alpha, 0.0, 1.0);
	// Bright crescents on the dimple walls, tinted, and a soft glow.
	EMISSION = tint * (0.12 + fres * 0.5);
	NORMAL_MAP = texture(dimples, UV).xyz;
	NORMAL_MAP_DEPTH = dimple_strength;
	ROUGHNESS = 0.05;
	SPECULAR = 0.7;
}
"""

const GARDEN_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D atlas : source_color, filter_linear_mipmap;

void vertex() {
	// Undo the ball's turn (it has no scale), so the garden stays upright.
	mat3 back = transpose(mat3(MODEL_MATRIX));
	VERTEX = back * VERTEX;
	NORMAL = back * NORMAL;
}

void fragment() {
	vec4 c = texture(atlas, UV);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.9;
	// A little light of its own so it reads inside the glass in a dark crypt.
	EMISSION = c.rgb * 0.35;
}
"""


static func material() -> ShaderMaterial:
	if _glass == null:
		var sh := Shader.new()
		sh.code = GLASS_SHADER
		_glass = ShaderMaterial.new()
		_glass.shader = sh
		_glass.set_shader_parameter("dimples", BallLook.normal_texture())
		_glass.set_shader_parameter("top_colour", TOP)
		_glass.set_shader_parameter("bottom_colour", BOTTOM)
		_glass.set_shader_parameter("horizon", ISLAND_Y)
	return _glass


static func garden_material() -> ShaderMaterial:
	if _garden_mat == null:
		var sh := Shader.new()
		sh.code = GARDEN_SHADER
		_garden_mat = ShaderMaterial.new()
		_garden_mat.shader = sh
		_garden_mat.set_shader_parameter("atlas", atlas_texture())
	return _garden_mat


## The garden node for one ball (the mesh and material are shared).
static func make_node(radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Garden"
	mi.mesh = garden_mesh(radius)
	mi.material_override = garden_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Whatever way it is drawn, it stays inside the ball.
	mi.custom_aabb = AABB(Vector3.ONE * -radius, Vector3.ONE * radius * 2)
	return mi


static func atlas_texture() -> Texture2D:
	if _atlas == null:
		if ResourceLoader.exists(ATLAS_PATH):
			_atlas = load(ATLAS_PATH)
		else:
			_atlas = ImageTexture.create_from_image(bake())
	return _atlas


static func _uv(r: Rect2i, u: float, v: float) -> Vector2:
	return Vector2((r.position.x + u * r.size.x) / ATLAS, (r.position.y + v * r.size.y) / ATLAS)


static func sprite_rect(i: int) -> Rect2i:
	return Rect2i(i * 64, 128, 64, 128)


## Mound height (radii) at distance d (radii) from the island's middle.
static func mound_y(d: float) -> float:
	var k := clampf(d / ISLAND_R, 0, 1)
	return ISLAND_Y + MOUND * (1.0 - k * k)


## The island and its flowers, one surface (built once per radius).
static func garden_mesh(radius: float) -> ArrayMesh:
	if _mesh and is_equal_approx(_mesh.get_meta("radius", 0.0), radius):
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 6
	var segs := 28
	# Mound top: rings from the middle out, grass from the atlas.
	for ri in rings:
		var d0 := ISLAND_R * ri / rings
		var d1 := ISLAND_R * (ri + 1) / rings
		for si in segs:
			var a0 := TAU * si / segs
			var a1 := TAU * (si + 1) / segs
			var pts := [Vector2(cos(a0), sin(a0)) * d0, Vector2(cos(a1), sin(a1)) * d0,
				Vector2(cos(a1), sin(a1)) * d1, Vector2(cos(a0), sin(a0)) * d1]
			var vs: Array[Vector3] = []
			var uvs: Array[Vector2] = []
			for p2: Vector2 in pts:
				vs.append(Vector3(p2.x, mound_y(p2.length()), p2.y) * radius)
				uvs.append(_uv(GRASS_RECT, p2.x / ISLAND_R * 0.5 + 0.5, p2.y / ISLAND_R * 0.5 + 0.5))
			_quad(st, vs, uvs, Vector3.UP)
	# Soil rim round the edge and a soil floor underneath.
	for si in segs:
		var a0 := TAU * si / segs
		var a1 := TAU * (si + 1) / segs
		var p0 := Vector3(cos(a0), 0, sin(a0)) * ISLAND_R
		var p1 := Vector3(cos(a1), 0, sin(a1)) * ISLAND_R
		var top := ISLAND_Y
		var bot := ISLAND_Y - SOIL
		var u0 := float(si) / segs
		var u1 := float(si + 1) / segs
		_quad(st, [(p0 + Vector3(0, top, 0)) * radius, (p1 + Vector3(0, top, 0)) * radius,
			(p1 + Vector3(0, bot, 0)) * radius, (p0 + Vector3(0, bot, 0)) * radius],
			[_uv(SOIL_RECT, u0, 0.0), _uv(SOIL_RECT, u1, 0.0), _uv(SOIL_RECT, u1, 1.0), _uv(SOIL_RECT, u0, 1.0)],
			((p0 + p1) * 0.5).normalized())
		_tri(st, [Vector3(0, bot, 0) * radius, (p1 + Vector3(0, bot, 0)) * radius, (p0 + Vector3(0, bot, 0)) * radius],
			[_uv(SOIL_RECT, 0.5, 0.5), _uv(SOIL_RECT, u1, 0.9), _uv(SOIL_RECT, u0, 0.9)], Vector3.DOWN)
	# Flowers and tufts: two crossed cards each, planted on the mound. The
	# tallest stand near the middle, as in the picture.
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for i in FLOWERS + TUFTS:
		var tuft := i >= FLOWERS
		var kind: int = 3 if tuft else [0, 0, 1, 1, 2][i % 5]
		var d := ISLAND_R * (rng.randf_range(0.3, 0.92) if tuft else sqrt(rng.randf()) * 0.5)
		var a := rng.randf() * TAU
		var base := Vector2(cos(a), sin(a)) * d
		var h := (rng.randf_range(0.12, 0.2) if tuft else rng.randf_range(0.4, 0.68) * (1.0 - d / ISLAND_R * 0.4))
		var w := h * 0.5
		var yb := mound_y(d) - 0.01
		var turn := rng.randf() * PI
		for k in 2:
			var ang := turn + k * PI * 0.5
			var side := Vector3(cos(ang), 0, sin(ang)) * w * 0.5
			var c := Vector3(base.x, yb, base.y)
			var r := sprite_rect(kind)
			_quad(st, [(c - side + Vector3(0, h, 0)) * radius, (c + side + Vector3(0, h, 0)) * radius,
				(c + side) * radius, (c - side) * radius],
				[_uv(r, 0, 0), _uv(r, 1, 0), _uv(r, 1, 1), _uv(r, 0, 1)], Vector3.UP)
	_mesh = st.commit()
	_mesh.set_meta("radius", radius)
	return _mesh


static func _quad(st: SurfaceTool, v: Array, uv: Array, n: Vector3) -> void:
	_tri(st, [v[0], v[1], v[2]], [uv[0], uv[1], uv[2]], n)
	_tri(st, [v[0], v[2], v[3]], [uv[0], uv[2], uv[3]], n)


static func _tri(st: SurfaceTool, v: Array, uv: Array, n: Vector3) -> void:
	for i in 3:
		st.set_normal(n)
		st.set_uv(uv[i])
		st.add_vertex(v[i])


## The atlas (RGBA8, mipmapped): grass, soil and the flower cards.
static func bake() -> Image:
	var img := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.frequency = 0.08
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	# Grass: mottled green with lighter blades and tiny white flowers.
	for y in GRASS_RECT.size.y:
		for x in GRASS_RECT.size.x:
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var c := Color(0.35, 0.68, 0.16).lerp(Color(0.62, 0.88, 0.28), n)
			if rng.randf() < 0.12:
				c = c.lightened(0.25)
			img.set_pixel(GRASS_RECT.position.x + x, GRASS_RECT.position.y + y, c)
	for i in 60:
		var p := Vector2i(rng.randi_range(2, 125), rng.randi_range(2, 125))
		var col := Color(1, 1, 0.95) if i % 3 else Color(1, 0.85, 0.95)
		for o in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			img.set_pixelv(GRASS_RECT.position + p + o, col)
	# Soil: brown with a grass lip along the top.
	for y in SOIL_RECT.size.y:
		for x in SOIL_RECT.size.x:
			var n := noise.get_noise_2d(x * 2.0 + 300, y * 2.0) * 0.5 + 0.5
			var c := Color(0.36, 0.22, 0.12).lerp(Color(0.5, 0.33, 0.18), n)
			if y < 8 + int(n * 6):
				c = Color(0.3, 0.6, 0.15)
			img.set_pixel(SOIL_RECT.position.x + x, SOIL_RECT.position.y + y, c)
	_draw_flower(img, sprite_rect(0), 8, Color(0.98, 0.55, 0.8), Color(1.0, 0.82, 0.2), 0.46, rng)
	_draw_flower(img, sprite_rect(1), 14, Color(1, 1, 0.97), Color(1.0, 0.8, 0.1), 0.38, rng)
	_draw_flower(img, sprite_rect(2), 5, Color(0.45, 0.5, 1.0), Color(0.95, 0.95, 1.0), 0.36, rng)
	_draw_tuft(img, sprite_rect(3), rng)
	img.generate_mipmaps()
	return img


## A stem with two leaves and a flower head of `petals` petals near the top.
static func _draw_flower(img: Image, r: Rect2i, petals: int, petal: Color, middle: Color,
		size: float, rng: RandomNumberGenerator) -> void:
	var w := r.size.x
	var hc := Vector2(w * 0.5, w * 0.5)
	var head := w * size
	var stem := Color(0.3, 0.6, 0.2)
	# Stem: a gentle curve from the head down to the foot.
	for y in range(int(hc.y), r.size.y):
		var t := (y - hc.y) / (r.size.y - hc.y)
		var x := hc.x + sin(t * 2.5) * 3.0
		for dx in range(-1, 2):
			img.set_pixel(r.position.x + clampi(int(x) + dx, 0, w - 1), r.position.y + y, stem)
	# Leaves: thin ellipses off the stem.
	for leaf in [[0.55, -1.0], [0.75, 1.0]]:
		var ly: float = hc.y + (r.size.y - hc.y) * leaf[0]
		var lx: float = hc.x + sin(leaf[0] * 2.5) * 3.0
		for y in range(-5, 6):
			for x in range(0, 14):
				var px: float = lx + x * float(leaf[1])
				var py: float = ly + y - x * 0.6
				if pow(x / 14.0 - 0.5, 2) * 4.0 + pow(y / 3.0, 2) < 1.0:
					img.set_pixel(r.position.x + clampi(int(px), 0, w - 1), r.position.y + clampi(int(py), 0, r.size.y - 1), stem)
	# Head: petals round a middle, seen a little from the side.
	for y in range(int(hc.y - head - 2), int(hc.y + head + 2)):
		for x in range(int(hc.x - head - 2), int(hc.x + head + 2)):
			if x < 0 or x >= w or y < 0:
				continue
			var o := Vector2(x + 0.5, y + 0.5) - hc
			o.y /= 0.8
			var d := o.length() / head
			var a := atan2(o.y, o.x)
			var shape := 0.55 + 0.45 * absf(cos(a * petals * 0.5))
			var c := Color(0, 0, 0, 0)
			if d < 0.28:
				c = middle
			elif d < shape:
				c = petal.darkened(0.15 * (1.0 - d / shape))
			if c.a > 0:
				img.set_pixel(r.position.x + x, r.position.y + y, c)


## A tuft of grass blades fanning up from the foot.
static func _draw_tuft(img: Image, r: Rect2i, rng: RandomNumberGenerator) -> void:
	var w := r.size.x
	var h := r.size.y
	for b in 9:
		var lean := rng.randf_range(-0.5, 0.5)
		var tall := rng.randf_range(0.55, 1.0) * h
		var col := Color(0.25, 0.58, 0.15).lerp(Color(0.5, 0.8, 0.25), rng.randf())
		for s in int(tall):
			var t := s / tall
			var x := w * 0.5 + (b - 4) * 2.0 + lean * t * t * w * 0.6
			var half := maxf(0.5, 2.0 * (1.0 - t))
			for dx in range(int(-half), int(half) + 1):
				img.set_pixel(r.position.x + clampi(int(x) + dx, 0, w - 1), r.position.y + h - 1 - s, col)
