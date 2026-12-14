class_name BallSnow
extends Node3D
## The "Snow globe" ball style (Casey, 2026-12-14, from a reference picture):
## clear glass round a snowy island with pine trees and a log cabin whose
## window glows warm. As with the flower globe (BallGarden), only the
## dimples roll: the glass colours follow world height and the scene's
## vertex shader undoes the ball's turn so it always stands upright.
##
## Snow (Casey): moving the ball stirs up a flurry that takes a while to die
## down; the faster it moves, the more flakes fly and the higher and faster
## they swirl; the snow stays above the snowy ground. This node (BallLook.extra puts it in the ball's look) watches its
## own world position: speed and sudden changes of velocity (a putt, a bounce)
## add to `stir`, which fades with a time constant of SETTLE seconds, and
## `swirl` is the integrated swirl angle (so flakes never jump when the speed
## changes). Both go to the flakes as instance uniforms, so every ball has
## its own flurry with one shared material. At rest a light snowfall goes on.
## The flakes are FLAKES camera-facing cards in one mesh, placed entirely in
## the vertex shader, alpha scissor so they sit in the opaque pass behind the
## glass. Quest 2 cost: three draws (glass, scene, flakes), no lights.

const ATLAS_PATH := "res://assets/ball/snow_atlas.res"
const ATLAS := 256
const SEED := 20261218
const FLAKES := 160
## Seconds for a flurry to fall to about a third.
const SETTLE := 4.5
## The flurry follows the ball's speed (Casey: it settles as the ball slows):
## FULL_SPEED m/s or more is a full flurry, slower is a share of it. Stir
## rises to that level within about STIR_RISE seconds and, when the ball slows
## or stops, sinks back towards it over SETTLE. A sudden change of velocity
## (a hit, a wall) adds STIR_PER_KICK per m/s on top.
const FULL_SPEED := 2.5
const STIR_RISE := 0.35
const STIR_PER_KICK := 0.22
const ISLAND_Y := -0.1
## Casey: the inside below the snow plane is solid snow, a bowl just inside
## the glass (FILL_R) that the island's top meets.
const FILL_R := 0.965
const ISLAND_R := 0.96
const MOUND := 0.12

const TOP := Color(0.86, 0.94, 1.0)
const BOTTOM := Color(0.6, 0.86, 0.96)
## The snow inside darkens to this blue at the bottom of the ball (Casey).
const DEEP := Color(0.08, 0.22, 0.55)

## Atlas regions (pixels).
const SNOW_RECT := Rect2i(0, 0, 128, 128)
const LOG_RECT := Rect2i(128, 0, 64, 64)
const STONE_RECT := Rect2i(192, 0, 32, 32)
const WINDOW_RECT := Rect2i(224, 0, 32, 32)
const ROOF_RECT := Rect2i(128, 64, 64, 32)
const EDGE_RECT := Rect2i(192, 64, 64, 32)
const PINE_RECT := Rect2i(0, 128, 64, 128)

static var _atlas: Texture2D
static var _glass: ShaderMaterial
static var _scene_mat: ShaderMaterial
static var _flake_mat: ShaderMaterial
static var _scene_mesh: ArrayMesh
static var _flake_mesh: ArrayMesh

var stir := 0.0
var swirl := 0.0
var _target := 0.0
var flakes: MeshInstance3D
var _last := Vector3.INF
var _last_v := Vector3.ZERO

const SCENE_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform vec4 window_rect;
uniform float radius = 0.021335;
uniform float horizon = -0.1;
uniform float bottom = -0.965;
uniform vec3 deep_colour : source_color;

varying float below;

void vertex() {
	// Undo the ball's turn (it has no scale), so the scene stays upright.
	mat3 back = transpose(mat3(MODEL_MATRIX));
	// Upright height in radii: how far down the snow fill this point is.
	below = clamp((horizon - VERTEX.y / radius) / (horizon - bottom), 0.0, 1.0);
	VERTEX = back * VERTEX;
	NORMAL = back * NORMAL;
}

void fragment() {
	vec4 c = texture(atlas, UV);
	// The snow below the island deepens to blue towards the bottom.
	// Subtle (Casey): at most about two thirds of the way to the blue, at the very bottom.
	float blue = smoothstep(0.0, 1.0, below) * 0.65;
	c.rgb = mix(c.rgb, deep_colour, blue);
	ALBEDO = c.rgb;
	// The snow fill is always solid (from a distance its mipmaps would take
	// in the clear pixels round the snow and the scissor would cut it away).
	ALPHA = max(c.a, step(0.001, below));
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.85;
	bool lit = UV.x > window_rect.x && UV.y > window_rect.y && UV.x < window_rect.z && UV.y < window_rect.w;
	// The cabin window glows warm; the rest has a little light of its own.
	EMISSION = lit ? c.rgb * 2.5 : c.rgb * 0.3 * (1.0 - blue * 0.5);
}
"""

const FLAKE_SHADER := """
shader_type spatial;
render_mode skip_vertex_transform, unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;

instance uniform float stir = 0.0;
instance uniform float swirl = 0.0;
uniform float radius = 0.021335;
uniform float ground = -0.02;
uniform float size = 0.045;

varying vec2 corner;

void vertex() {
	// Per flake: COLOR = (angle, height, speed, wobble phase), UV2 = (spread, calm share).
	vec4 s = COLOR;
	corner = UV * 2.0 - 1.0;
	float a = clamp(stir, 0.0, 1.0);
	// Calm: a light snowfall from the top down to the snow, over and over.
	float calm_y = mix(ground, 0.8, fract(s.y - TIME * (0.03 + 0.02 * s.z)));
	// Stirred: spread through the globe, bobbing.
	// Stirred: spread up through the globe (higher the harder), bobbing.
	float stir_y = ground + 0.03 + s.y * mix(0.35, 0.8, a) + sin(TIME * 1.7 + s.w * 6.2831853) * 0.06 * a;
	// Never below the snowy ground (Casey).
	float y = max(ground, mix(calm_y, stir_y, smoothstep(0.0, 0.5, a)));
	float ang = s.x * 6.2831853 + swirl * (0.6 + 0.4 * s.z);
	float r = sqrt(max(0.0, 1.0 - y * y)) * 0.85 * sqrt(UV2.x);
	vec3 c = vec3(cos(ang) * r, y, sin(ang) * r) * radius;
	// How many flakes fly follows the stir (Casey: speed sets the flurry):
	// a quarter fall gently when calm, all of them in a hard flurry.
	float vis = step(UV2.y, 0.25 + 0.75 * smoothstep(0.0, 0.7, a));
	c = transpose(mat3(MODEL_MATRIX)) * c;
	VERTEX = (MODELVIEW_MATRIX * vec4(c, 1.0)).xyz + vec3(corner * size * radius * vis, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	// A round white flake (Casey: bigger, plain white).
	float d = length(corner);
	ALBEDO = vec3(1.0);
	ALPHA = 1.0 - smoothstep(0.55, 1.0, d);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
"""


## The glass on the ball: the flower globe's shader in winter colours.
static func material() -> ShaderMaterial:
	if _glass == null:
		_glass = BallGarden.material().duplicate()
		_glass.set_shader_parameter("top_colour", TOP)
		_glass.set_shader_parameter("bottom_colour", BOTTOM)
		_glass.set_shader_parameter("horizon", ISLAND_Y)
		# Clearer glass, so the blue snow fill below shows through.
		_glass.set_shader_parameter("low_alpha", 0.12)
		_glass.set_shader_parameter("rim_alpha", 0.4)
	return _glass


static func scene_material() -> ShaderMaterial:
	if _scene_mat == null:
		var sh := Shader.new()
		sh.code = SCENE_SHADER
		_scene_mat = ShaderMaterial.new()
		_scene_mat.shader = sh
		_scene_mat.set_shader_parameter("atlas", atlas_texture())
		_scene_mat.set_shader_parameter("radius", GolfBall.RADIUS)
		_scene_mat.set_shader_parameter("horizon", ISLAND_Y)
		_scene_mat.set_shader_parameter("bottom", -FILL_R)
		_scene_mat.set_shader_parameter("deep_colour", DEEP)
		var w := WINDOW_RECT
		_scene_mat.set_shader_parameter("window_rect", Vector4(float(w.position.x) / ATLAS, float(w.position.y) / ATLAS,
			float(w.end.x) / ATLAS, float(w.end.y) / ATLAS))
	return _scene_mat


static func flake_material() -> ShaderMaterial:
	if _flake_mat == null:
		var sh := Shader.new()
		sh.code = FLAKE_SHADER
		_flake_mat = ShaderMaterial.new()
		_flake_mat.shader = sh
	return _flake_mat


## The node inside one ball: the scene and the flakes (meshes shared).
static func make_node(radius: float) -> BallSnow:
	var n := BallSnow.new()
	n.name = "SnowGlobe"
	var box := AABB(Vector3.ONE * -radius, Vector3.ONE * radius * 2)
	var scene := MeshInstance3D.new()
	scene.name = "Scene"
	scene.mesh = scene_mesh(radius)
	scene.material_override = scene_material()
	scene.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.custom_aabb = box
	n.add_child(scene)
	var f := MeshInstance3D.new()
	f.name = "Flakes"
	f.mesh = flake_mesh()
	f.material_override = flake_material()
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.custom_aabb = box
	f.set_instance_shader_parameter("radius", radius)
	n.add_child(f)
	n.flakes = f
	return n


func _process(dt: float) -> void:
	step(global_position, dt)


## One step of the flurry: the ball is at `pos` after `dt` seconds.
func step(pos: Vector3, dt: float) -> void:
	if dt <= 0.0:
		return
	if _last != Vector3.INF:
		var v := (pos - _last) / dt
		if v.length() > 15.0:
			v = Vector3.ZERO   # a reset or a teleport, not a throw
		var kick := (v - _last_v).length()
		var level := clampf(v.length() / FULL_SPEED, 0.0, 1.0)
		if level > stir:
			stir = lerpf(level, stir, exp(-dt / STIR_RISE))
		stir = minf(1.0, stir + kick * STIR_PER_KICK)
		_target = level
		_last_v = v
	_last = pos
	# Above the speed's level the snow settles back down slowly.
	if stir > _target:
		stir = _target + (stir - _target) * exp(-dt / SETTLE)
	swirl += dt * (0.12 + 2.2 * stir)
	if flakes:
		flakes.set_instance_shader_parameter("stir", stir)
		flakes.set_instance_shader_parameter("swirl", swirl)


static func atlas_texture() -> Texture2D:
	if _atlas == null:
		if ResourceLoader.exists(ATLAS_PATH):
			_atlas = load(ATLAS_PATH)
		else:
			_atlas = ImageTexture.create_from_image(bake())
	return _atlas


static func _uv(r: Rect2i, u: float, v: float) -> Vector2:
	return Vector2((r.position.x + u * r.size.x) / ATLAS, (r.position.y + v * r.size.y) / ATLAS)


static func mound_y(d: float) -> float:
	var k := clampf(d / ISLAND_R, 0, 1)
	return ISLAND_Y + MOUND * (1.0 - k * k)


## The flakes: FLAKES cards, each with its own seeds in COLOR and UV2.
static func flake_mesh() -> ArrayMesh:
	if _flake_mesh:
		return _flake_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in FLAKES:
		var seed := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		var s2 := Vector2(rng.randf(), rng.randf())
		var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
		for c: Vector2 in corners:
			st.set_color(seed)
			st.set_uv(c)
			st.set_uv2(s2)
			st.set_normal(Vector3.BACK)
			st.add_vertex(Vector3.ZERO)
	_flake_mesh = st.commit()
	return _flake_mesh


## Island, cabin and pines, one surface (built once per radius).
static func scene_mesh(radius: float) -> ArrayMesh:
	if _scene_mesh and is_equal_approx(_scene_mesh.get_meta("radius", 0.0), radius):
		return _scene_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 6
	var segs := 28
	for ri in rings:
		var d0 := ISLAND_R * ri / rings
		var d1 := ISLAND_R * (ri + 1) / rings
		for si in segs:
			var a0 := TAU * si / segs
			var a1 := TAU * (si + 1) / segs
			var pts := [Vector2(cos(a0), sin(a0)) * d0, Vector2(cos(a1), sin(a1)) * d0,
				Vector2(cos(a1), sin(a1)) * d1, Vector2(cos(a0), sin(a0)) * d1]
			var vs := []
			var uvs := []
			for p2: Vector2 in pts:
				vs.append(Vector3(p2.x, mound_y(p2.length()), p2.y) * radius)
				# Kept off the region's border: mipmaps there blend in the clear
				# pixels next door and the alpha scissor would cut holes.
				uvs.append(_uv(SNOW_RECT, p2.x / ISLAND_R * 0.4 + 0.5, p2.y / ISLAND_R * 0.4 + 0.5))
			BallGarden._quad(st, vs, uvs, Vector3.UP)
	# Solid snow filling the ball below the island: a bowl of FILL_R from the
	# island's rim down to the bottom, seen through the glass.
	var bands := 8
	var y_top := ISLAND_Y
	for bi in bands:
		var y0 := lerpf(y_top, -FILL_R, float(bi) / bands)
		var y1 := lerpf(y_top, -FILL_R, float(bi + 1) / bands)
		var r0 := sqrt(maxf(0.0, FILL_R * FILL_R - y0 * y0))
		var r1 := sqrt(maxf(0.0, FILL_R * FILL_R - y1 * y1))
		for si in segs:
			var a0 := TAU * si / segs
			var a1 := TAU * (si + 1) / segs
			var q := [Vector3(cos(a0) * r0, y0, sin(a0) * r0), Vector3(cos(a1) * r0, y0, sin(a1) * r0),
				Vector3(cos(a1) * r1, y1, sin(a1) * r1), Vector3(cos(a0) * r1, y1, sin(a0) * r1)]
			var vs := []
			var uvs := []
			for p: Vector3 in q:
				vs.append(p * radius)
				uvs.append(_uv(SNOW_RECT, p.x / FILL_R * 0.4 + 0.5, p.z / FILL_R * 0.4 + 0.5))
			BallGarden._quad(st, vs, uvs, (q[0] + q[2]).normalized())
	_cabin(st, Vector3(0.18, mound_y(0.2) - 0.02, 0.1), radius)
	for pine: Array in [[-0.18, -0.1, 0.72], [-0.52, 0.12, 0.42], [0.62, -0.04, 0.42], [0.3, -0.45, 0.32]]:
		var d := Vector2(pine[0], pine[1]).length()
		_card(st, Vector3(pine[0], mound_y(d) - 0.015, pine[1]), pine[2], PINE_RECT, radius, 0.3)
	_scene_mesh = st.commit()
	_scene_mesh.set_meta("radius", radius)
	return _scene_mesh


## Two crossed cards standing at `foot`, `h` tall (radii).
static func _card(st: SurfaceTool, foot: Vector3, h: float, r: Rect2i, radius: float, turn: float) -> void:
	var w := h * float(r.size.x) / r.size.y
	for k in 2:
		var ang := turn + k * PI * 0.5
		var side := Vector3(cos(ang), 0, sin(ang)) * w * 0.5
		BallGarden._quad(st, [(foot - side + Vector3(0, h, 0)) * radius, (foot + side + Vector3(0, h, 0)) * radius,
			(foot + side) * radius, (foot - side) * radius],
			[_uv(r, 0, 0), _uv(r, 1, 0), _uv(r, 1, 1), _uv(r, 0, 1)], Vector3.UP)


## A log cabin facing +z: walls, a snowy gable roof, chimney, lit window.
static func _cabin(st: SurfaceTool, at: Vector3, radius: float) -> void:
	var hw := 0.19   # half width (x)
	var hd := 0.14   # half depth (z)
	var wall := 0.2
	var ridge := 0.13
	var o := at
	var ls := LOG_RECT
	# Walls (log texture), each with its outward normal.
	var c := [Vector3(-hw, 0, hd), Vector3(hw, 0, hd), Vector3(hw, 0, -hd), Vector3(-hw, 0, -hd)]
	for i in 4:
		var a: Vector3 = c[i]
		var b: Vector3 = c[(i + 1) % 4]
		var n := ((a + b) * 0.5).normalized()
		_box_face(st, [o + a + Vector3(0, wall, 0), o + b + Vector3(0, wall, 0), o + b, o + a], ls, radius, n)
	# Gables (log texture) on the left and right ends.
	for sx: float in [-1.0, 1.0]:
		var e := hw * sx
		BallGarden._tri(st, [(o + Vector3(e, wall, hd)) * radius, (o + Vector3(e, wall + ridge, 0)) * radius,
			(o + Vector3(e, wall, -hd)) * radius], [_uv(ls, 0, 1), _uv(ls, 0.5, 0), _uv(ls, 1, 1)], Vector3(sx, 0, 0))
	# Roof: two snowy slopes with a little overhang.
	var oh := 0.035
	for sz: float in [-1.0, 1.0]:
		var eave := Vector3(0, wall - 0.01, (hd + oh) * sz)
		var top := Vector3(0, wall + ridge + 0.012, 0)
		_box_face(st, [o + top + Vector3(-hw - oh, 0, 0), o + top + Vector3(hw + oh, 0, 0),
			o + eave + Vector3(hw + oh, 0, 0), o + eave + Vector3(-hw - oh, 0, 0)], ROOF_RECT, radius,
			Vector3(0, 1, sz).normalized())
	# A window on the front and back walls, a hair proud of them, so one
	# shows from most sides.
	var wy := 0.065
	for sz: float in [-1.0, 1.0]:
		var wz := (hd + 0.003) * sz
		_box_face(st, [o + Vector3(-0.055 * sz, wy + 0.075, wz), o + Vector3(0.055 * sz, wy + 0.075, wz),
			o + Vector3(0.055 * sz, wy, wz), o + Vector3(-0.055 * sz, wy, wz)], WINDOW_RECT, radius, Vector3(0, 0, sz))
	# Chimney: a stone box through the back slope.
	var ch := o + Vector3(0.1, wall + 0.03, -0.05)
	var cw := 0.03
	var chh := 0.12
	var cc := [Vector3(-cw, 0, cw), Vector3(cw, 0, cw), Vector3(cw, 0, -cw), Vector3(-cw, 0, -cw)]
	for i in 4:
		var a: Vector3 = cc[i]
		var b: Vector3 = cc[(i + 1) % 4]
		_box_face(st, [ch + a + Vector3(0, chh, 0), ch + b + Vector3(0, chh, 0), ch + b, ch + a], STONE_RECT, radius,
			((a + b) * 0.5).normalized())
	_box_face(st, [ch + Vector3(-cw, chh, -cw), ch + Vector3(cw, chh, -cw), ch + Vector3(cw, chh, cw),
		ch + Vector3(-cw, chh, cw)], ROOF_RECT, radius, Vector3.UP)


static func _box_face(st: SurfaceTool, v: Array, r: Rect2i, radius: float, n: Vector3) -> void:
	var vs := []
	for p: Vector3 in v:
		vs.append(p * radius)
	BallGarden._quad(st, vs, [_uv(r, 0, 0), _uv(r, 1, 0), _uv(r, 1, 1), _uv(r, 0, 1)], n)


## The atlas (RGBA8, mipmapped): snow, logs, stone, window, roof, pine.
static func bake() -> Image:
	var img := Image.create(ATLAS, ATLAS, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.frequency = 0.09
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	# Snow: white with soft blue shadows and sparkles.
	for y in SNOW_RECT.size.y:
		for x in SNOW_RECT.size.x:
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var c := Color(0.82, 0.88, 0.97).lerp(Color(0.98, 0.99, 1.0), n)
			if rng.randf() < 0.03:
				c = Color(1, 1, 1)
			img.set_pixel(SNOW_RECT.position.x + x, SNOW_RECT.position.y + y, c)
	# Island edge: a snow cap over packed blue-white snow.
	for y in EDGE_RECT.size.y:
		for x in EDGE_RECT.size.x:
			var n := noise.get_noise_2d(x * 2.0 + 500, y * 2.0) * 0.5 + 0.5
			var c := Color(0.72, 0.8, 0.92).lerp(Color(0.88, 0.92, 0.99), n)
			if y < 7 + int(n * 5):
				c = Color(0.97, 0.98, 1.0)
			img.set_pixel(EDGE_RECT.position.x + x, EDGE_RECT.position.y + y, c)
	# Logs: horizontal rounded bands with dark gaps.
	for y in LOG_RECT.size.y:
		var band := fposmod(y, 8.0) / 8.0
		var shade := 0.55 + 0.45 * sin(band * PI)
		for x in LOG_RECT.size.x:
			var n := noise.get_noise_2d(x * 3.0, y * 0.5 + 900) * 0.15
			var c := Color(0.5, 0.32, 0.17) * (shade + n)
			c.a = 1.0
			img.set_pixel(LOG_RECT.position.x + x, LOG_RECT.position.y + y, c)
	# Stone: grey blocks.
	for y in STONE_RECT.size.y:
		for x in STONE_RECT.size.x:
			var joint := (y % 8 == 0) or ((x + (y / 8) * 5) % 10 == 0)
			var g := 0.55 + noise.get_noise_2d(x * 4.0 + 50, y * 4.0) * 0.12
			var c := Color(g, g, g * 1.03) if not joint else Color(0.3, 0.3, 0.32)
			img.set_pixel(STONE_RECT.position.x + x, STONE_RECT.position.y + y, c)
	# Window: warm glowing panes in a dark wooden frame.
	for y in WINDOW_RECT.size.y:
		for x in WINDOW_RECT.size.x:
			var frame := x < 3 or y < 3 or x > 28 or y > 28 or absi(x - 16) < 2 or absi(y - 16) < 2
			var c := Color(0.22, 0.13, 0.07) if frame else Color(1.0, 0.72, 0.3)
			img.set_pixel(WINDOW_RECT.position.x + x, WINDOW_RECT.position.y + y, c)
	# Roof: thick snow with a faint blue underside line.
	for y in ROOF_RECT.size.y:
		for x in ROOF_RECT.size.x:
			var n := noise.get_noise_2d(x * 2.0 + 1500, y * 2.0) * 0.5 + 0.5
			var c := Color(0.86, 0.91, 0.98).lerp(Color(1, 1, 1), n)
			if y > ROOF_RECT.size.y - 4:
				c = Color(0.7, 0.78, 0.9)
			img.set_pixel(ROOF_RECT.position.x + x, ROOF_RECT.position.y + y, c)
	_draw_pine(img, PINE_RECT, rng)
	img.generate_mipmaps()
	return img


## A snowy pine: a trunk and five tiers of green, each with a white top edge.
static func _draw_pine(img: Image, r: Rect2i, rng: RandomNumberGenerator) -> void:
	var w := r.size.x
	var h := r.size.y
	var cx := w * 0.5
	for y in range(h - 14, h):
		for x in range(int(cx) - 3, int(cx) + 3):
			img.set_pixel(r.position.x + x, r.position.y + y, Color(0.35, 0.22, 0.12))
	var tiers := 5
	for t in tiers:
		var top := 4.0 + t * (h - 22.0) / tiers * 0.85
		var bottom := top + (h - 18.0) / tiers * 1.5
		var half := 7.0 + t * 5.0
		for y in range(int(top), mini(int(bottom), h - 8)):
			var k := (y - top) / (bottom - top)
			var span := half * k
			for x in range(int(cx - span), int(cx + span) + 1):
				if x < 0 or x >= w:
					continue
				var edge := absf(x - cx) / maxf(span, 1.0)
				var green := Color(0.1, 0.3, 0.18).lerp(Color(0.18, 0.42, 0.25), rng.randf() * 0.6)
				# Snow lies on the top of each tier and its outer tips.
				var snow := k < 0.3 or (edge > 0.75 and rng.randf() < 0.6)
				img.set_pixel(r.position.x + x, r.position.y + y, Color(0.95, 0.97, 1.0) if snow else green)
