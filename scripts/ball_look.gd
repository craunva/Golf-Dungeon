class_name BallLook
## How a golf ball looks: the same sphere, with dimples drawn by a normal map
## (Casey, 2026-12-14). Looks only: the collider and physics never change.
##
## The map is laid out on SphereMesh's own UVs (u around the equator, v from
## the top pole down). Dimples sit on a Fibonacci spiral and are measured in
## 3D on the sphere, so they stay round at the poles and the seam has no join.
## tools/make_ball_look.gd bakes it once to NORMAL_PATH (an uncompressed
## ImageTexture with mipmaps, so it loads with no import step and exports as
## is); if that file is missing the map is baked at first use.

const NORMAL_PATH := "res://assets/ball/golf_ball_normal.res"
const DIMPLES := 300
## Dimple radius as a share of the spacing between neighbours (under 0.5
## leaves a land between them, like a real ball).
const DIMPLE_SIZE := 0.42
## Wall slope at the dimple's rim (tangent of the tilt).
const RIM_SLOPE := 0.75
const BAKE_W := 1024
const BAKE_H := 512

static var _tex: Texture2D

## Ball styles the player picks from (Casey, 2026-12-14): plain white, three
## solid colours, and the same three as one stripe round a white ball. The
## stripe is the band |y| < STRIPE_HALF of the radius, which is exactly that
## share of the ball's surface (a quarter). Only your own ball wears it;
## other players' balls keep their player colour so you can tell them apart.
const WHITE := Color(0.97, 0.95, 0.9)
const STYLES := [
	{"name": "White", "color": WHITE, "stripe": false},
	{"name": "Red", "color": Color(0.85, 0.12, 0.12), "stripe": false},
	{"name": "Blue", "color": Color(0.15, 0.35, 0.92), "stripe": false},
	{"name": "Pink", "color": Color(0.95, 0.38, 0.68), "stripe": false},
	{"name": "Red stripe", "color": Color(0.85, 0.12, 0.12), "stripe": true},
	{"name": "Blue stripe", "color": Color(0.15, 0.35, 0.92), "stripe": true},
	{"name": "Pink stripe", "color": Color(0.95, 0.38, 0.68), "stripe": true},
	# Wood with knots and white jewels (BallWood), Casey 2026-12-14.
	{"name": "Jewelled oak", "color": Color(0.8, 0.58, 0.34), "stripe": false, "wood": true},
	# Translucent water with swirls and bubbles (BallWater), Casey 2026-12-14.
	{"name": "Water", "color": Color(0.55, 0.85, 1.0), "stripe": false, "water": true},
	# Burning, with dark K♥C lettering (BallFire), Casey 2026-12-14.
	{"name": "Fireball", "color": Color(1.0, 0.45, 0.05), "stripe": false, "fire": true},
	# Glass with an upright flower island inside (BallGarden), Casey 2026-12-14.
	{"name": "Flower globe", "color": Color(0.78, 0.62, 0.98), "stripe": false, "garden": true},
	# Snowy cabin with a flurry when it moves (BallSnow), Casey 2026-12-14.
	{"name": "Snow globe", "color": Color(0.86, 0.94, 1.0), "stripe": false, "snow": true},
	# Water with a goldfish that swims where the ball goes (BallFish), Casey 2026-12-14.
	{"name": "Goldfish", "color": Color(1.0, 0.5, 0.1), "stripe": false, "fish": true},
]
const STRIPE_HALF := 0.25
## Saved in user://settings.cfg [display] ball_style, next to the trail switch.
const SETTINGS_SECTION := "display"
const SETTINGS_KEY := "ball_style"
## Balls join this group so a new pick repaints them at once.
const GROUP := "ball_look"

static var style := 0
## Tests and shot tools point this at a scratch file.
static var settings_path := "user://settings.cfg"
static var _loaded := false
static var _mats := {}


## Read the saved style once per run.
static func load_setting() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		style = clampi(int(cfg.get_value(SETTINGS_SECTION, SETTINGS_KEY, 0)), 0, STYLES.size() - 1)


static func style_name(i := -1) -> String:
	return STYLES[style if i < 0 else i].name


## Pick a style, save it and repaint every ball in the scene.
static func set_style(i: int) -> void:
	style = posmod(i, STYLES.size())
	_loaded = true
	var cfg := ConfigFile.new()
	cfg.load(settings_path)   # keep any other saved settings
	cfg.set_value(SETTINGS_SECTION, SETTINGS_KEY, style)
	cfg.save(settings_path)
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group(GROUP, "apply_look")


## Anything a style puts inside the ball besides its material (a child of
## the ball's look, freed when the style changes), or null.
static func extra(radius: float, i := -1) -> Node3D:
	load_setting()
	var k := style if i < 0 else clampi(i, 0, STYLES.size() - 1)
	if STYLES[k].get("garden", false):
		return BallGarden.make_node(radius)
	if STYLES[k].get("snow", false):
		return BallSnow.make_node(radius)
	if STYLES[k].get("fish", false):
		return BallFish.make_node(radius)
	return null


## What ties a see-through style to the ground (BallGround), or null. Its
## alpha-blended skin casts no shadow, so the ball seemed to hover outdoors
## (Casey, 2026-12-17): the Fireball gets a warm glow pool, the glass and
## water styles a soft dark contact shadow. Opaque styles cast their own.
static func ground(radius: float, i := -1) -> Node3D:
	load_setting()
	var k := style if i < 0 else clampi(i, 0, STYLES.size() - 1)
	var st: Dictionary = STYLES[k]
	if st.get("fire", false):
		return BallGround.glow()
	for key in ["water", "garden", "snow", "fish"]:
		if st.get(key, false):
			return BallGround.shadow(radius)
	return null


## The next style in the list (menus cycle through them).
static func next_style() -> void:
	set_style(style + 1)


## The shared material for a style: dimples, colour (or the stripe texture)
## and the faint glow that keeps the ball visible in crypt shadows.
static func material(i := -1) -> Material:
	load_setting()
	var k := style if i < 0 else clampi(i, 0, STYLES.size() - 1)
	if _mats.has(k):
		return _mats[k]
	var st: Dictionary = STYLES[k]
	if st.get("fish", false):
		_mats[k] = BallFish.material()
		return _mats[k]   # clear water; the fish comes from extra()
	if st.get("snow", false):
		_mats[k] = BallSnow.material()
		return _mats[k]   # glass; the scene and snow inside come from extra()
	if st.get("garden", false):
		_mats[k] = BallGarden.material()
		return _mats[k]   # glass; the garden inside comes from extra()
	if st.get("fire", false):
		_mats[k] = BallFire.material()
		return _mats[k]   # its own shader plus a flame pass
	if st.get("water", false):
		_mats[k] = BallWater.material()
		return _mats[k]   # its own shader (translucent, dimpled, moving inside)
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.35
	mat.emission_enabled = true
	mat.emission_energy_multiplier = 0.25
	if st.get("wood", false):
		var tex := BallWood.albedo_texture()
		mat.albedo_texture = tex
		mat.roughness = 1.0
		mat.roughness_texture = tex
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_ALPHA
		mat.emission_texture = tex
		mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		mat.emission = Color.WHITE
		mat.emission_energy_multiplier = 0.2
		mat.normal_enabled = true
		mat.normal_texture = BallWood.normal_texture()
		_mats[k] = mat
		return mat   # no dimples: the wood has its own normal map
	if st.stripe:
		var tex := stripe_texture(st.color)
		mat.albedo_texture = tex
		mat.emission_texture = tex   # the glow follows the stripe too
		# The default operator adds the texture to the colour, which washed
		# the stripe out to a pastel.
		mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		mat.albedo_color = Color.WHITE
		mat.emission = Color.WHITE
	else:
		mat.albedo_color = st.color
		# White glows warm white; colours glow their own colour so it stays rich.
		mat.emission = Color(1, 0.97, 0.9) if k == 0 else st.color
	add_dimples(mat)
	_mats[k] = mat
	return mat


## A white ball's colours with one band of `color` round the equator, laid
## out on SphereMesh's v (4 x 256 texels, made once per striped style).
static func stripe_texture(color: Color) -> Texture2D:
	var h := 256
	var img := Image.create(4, h, false, Image.FORMAT_RGB8)
	for y in h:
		var v := (y + 0.5) / h
		# SphereMesh: height on the ball is cos(PI v). A one-texel soft edge.
		var hy := cos(PI * v)
		var edge := PI / h
		var t := 1.0 - smoothstep(STRIPE_HALF - edge, STRIPE_HALF + edge, absf(hy))
		var c := WHITE.lerp(color, t)
		for x in 4:
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## The dimple normal map, loaded or baked once and shared by every ball.
static func normal_texture() -> Texture2D:
	if _tex == null:
		if ResourceLoader.exists(NORMAL_PATH):
			_tex = load(NORMAL_PATH)
		else:
			_tex = ImageTexture.create_from_image(bake())
	return _tex


## A ball mesh: SphereMesh at the ball's radius (64 x 32, the default).
static func mesh(radius: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2
	return m


## Puts the dimples on a ball material.
static func add_dimples(mat: StandardMaterial3D, strength := 1.0) -> void:
	mat.normal_enabled = true
	mat.normal_texture = normal_texture()
	mat.normal_scale = strength


## Fibonacci-spiral dimple centres (unit vectors).
static func dimple_centres(n := DIMPLES) -> PackedVector3Array:
	var out := PackedVector3Array()
	var golden := PI * (3.0 - sqrt(5.0))
	for i in n:
		var y := 1.0 - (i + 0.5) * 2.0 / n
		var r := sqrt(1.0 - y * y)
		var a := golden * i
		out.append(Vector3(sin(a) * r, y, cos(a) * r))
	return out


## Unit direction of SphereMesh's surface at a UV.
static func uv_direction(u: float, v: float) -> Vector3:
	var w := sin(PI * v)
	return Vector3(sin(u * TAU) * w, cos(PI * v), cos(u * TAU) * w)


## Bakes the tangent-space normal map (RGB8, mipmapped).
static func bake(w := BAKE_W, h := BAKE_H) -> Image:
	var data := PackedByteArray()
	data.resize(w * h * 3)
	for i in w * h:
		data[i * 3] = 128
		data[i * 3 + 1] = 128
		data[i * 3 + 2] = 255
	var centres := dimple_centres()
	# Angle between neighbours for n points evenly spread on the sphere.
	var spacing := sqrt(4.0 * PI / DIMPLES) * 1.05
	var rad := spacing * DIMPLE_SIZE
	var cos_rad := cos(rad)
	var edge := TAU / w * 1.5
	for c in centres:
		var vc := acos(clampf(c.y, -1, 1)) / PI
		var uc := fposmod(atan2(c.x, c.z) / TAU, 1.0)
		var y0 := maxi(0, int(floor((vc - rad / PI) * h)))
		var y1 := mini(h - 1, int(ceil((vc + rad / PI) * h)))
		for y in range(y0, y1 + 1):
			var v := (y + 0.5) / h
			var sv := sin(PI * v)
			var du := 0.5 if sv < 1e-3 else minf(0.5, asin(minf(1.0, sin(rad) / sv)) / TAU + 1.5 / w)
			var x0 := int(floor((uc - du) * w))
			var x1 := int(ceil((uc + du) * w))
			if x1 - x0 >= w:
				x0 = 0
				x1 = w - 1
			for xx in range(x0, x1 + 1):
				var x := posmod(xx, w)
				var u := (x + 0.5) / w
				var n := uv_direction(u, v)
				var cd := n.dot(c)
				if cd <= cos_rad:
					continue
				var d := acos(clampf(cd, -1, 1))   # angle from the centre
				# Outward along the surface, away from the dimple's centre.
				var out_dir := (n * cd - c)
				if out_dir.length_squared() < 1e-12:
					continue
				out_dir = out_dir.normalized()
				# Spherical-cap dimple: slope grows linearly to the rim, so the
				# wall tilts the normal toward the centre.
				# The last texel or two fades out so the rim isn't a staircase.
				var slope := RIM_SLOPE * d / rad * (1.0 - smoothstep(rad - edge, rad, d))
				var pn := (n - out_dir * slope).normalized()
				# Tangent frame as Godot builds it for SphereMesh.
				var t := Vector3(n.z, 0, -n.x)
				if t.length_squared() < 1e-8:
					t = Vector3(1, 0, 0)
				t = t.normalized()
				var b := n.cross(t)
				var tx := pn.dot(t)
				var ty := pn.dot(b)
				var tz := pn.dot(n)
				var i := (y * w + x) * 3
				data[i] = clampi(int(round((tx * 0.5 + 0.5) * 255)), 0, 255)
				data[i + 1] = clampi(int(round((ty * 0.5 + 0.5) * 255)), 0, 255)
				data[i + 2] = clampi(int(round((tz * 0.5 + 0.5) * 255)), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, data)
	img.generate_mipmaps(true)
	return img
