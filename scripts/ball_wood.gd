class_name BallWood
## The "Jewelled oak" ball style (Casey, 2026-12-14, a test of what the ball
## look can do): turned wood with lots of knots, irregular in place and size,
## most of them holding a small white faceted jewel.
##
## Everything is worked out in 3D on the unit sphere and laid out on
## SphereMesh's UVs, like the dimples, so there is no seam or pole pinch.
## Two textures, baked by tools/make_ball_look.gd to res://assets/ball/:
##   ALBEDO_PATH  RGBA: wood and jewel colour, alpha = roughness (jewels glossy)
##   NORMAL_PATH  tangent space: grain grooves, raised knots, jewel facets
## The bake is seeded, so it is the same every time; sample() gives one texel
## so a test can check the files are not stale without baking it all.

const ALBEDO_PATH := "res://assets/ball/wood_albedo.res"
const NORMAL_PATH := "res://assets/ball/wood_normal.res"
const W := 1024
const H := 512
const SEED := 20261214
const KNOTS := 16
## Share of knots that hold a jewel.
const JEWEL_CHANCE := 0.7
## Grain rings per unit of distance from the turning axis.
const RINGS := 9.0

const LIGHT := Color(0.80, 0.58, 0.34)
const DARK := Color(0.50, 0.30, 0.15)
const KNOT := Color(0.28, 0.15, 0.07)
const JEWEL := Color(0.96, 0.97, 1.0)
const SETTING := Color(0.15, 0.09, 0.04)

static var _knots: Array = []
static var _noise: FastNoiseLite
static var _albedo: Texture2D
static var _normal: Texture2D


static func albedo_texture() -> Texture2D:
	if _albedo == null:
		if ResourceLoader.exists(ALBEDO_PATH) and ResourceLoader.exists(NORMAL_PATH):
			_albedo = load(ALBEDO_PATH)
			_normal = load(NORMAL_PATH)
		else:
			var imgs := bake()
			_albedo = ImageTexture.create_from_image(imgs[0])
			_normal = ImageTexture.create_from_image(imgs[1])
	return _albedo


static func normal_texture() -> Texture2D:
	albedo_texture()
	return _normal


## Knots: {dir, size, jewel (radius, 0 for none), turn (facet angle)}.
static func knots() -> Array:
	if _knots.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		var tries := 0
		while _knots.size() < KNOTS and tries < 2000:
			tries += 1
			var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			var size := rng.randf_range(0.07, 0.19)
			var ok := true
			for k in _knots:
				if acos(clampf(d.dot(k.dir), -1, 1)) < (size + k.size) * 1.3:
					ok = false
					break
			if not ok:
				continue
			var jewel := 0.0
			if rng.randf() < JEWEL_CHANCE:
				jewel = size * rng.randf_range(0.22, 0.5)
			_knots.append({"dir": d, "size": size, "jewel": jewel, "turn": rng.randf() * TAU,
				"facets": rng.randi_range(5, 8)})
	return _knots


static func _get_noise() -> FastNoiseLite:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.seed = SEED
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		_noise.frequency = 1.6
		_noise.fractal_octaves = 3
	return _noise


## One texel: [albedo with roughness in alpha, tangent-space normal 0..1].
static func sample(x: int, y: int) -> Array:
	var u := (x + 0.5) / W
	var v := (y + 0.5) / H
	var n := BallLook.uv_direction(u, v)
	var noise := _get_noise()
	# Turned along X: rings are distance from the X axis, wobbled by noise,
	# with fine streaks along the grain.
	var warp := noise.get_noise_3dv(n * 1.0) * 0.35
	var ring := Vector2(n.y, n.z).length() * RINGS + warp * 3.0
	var streak := noise.get_noise_3d(n.x * 3.0, n.y * 40.0, n.z * 40.0) * 0.5 + 0.5
	# Gradient of the rings, for the grain grooves in the normal map.
	var ring_dir := Vector3(0, n.y, n.z)
	var groove := 0.0
	var col: Color
	var rough := 0.62
	var tilt := Vector3.ZERO   # surface-space push of the normal
	var knot_hit := false
	for k in knots():
		var kdir: Vector3 = k.dir
		var cd: float = n.dot(kdir)
		var d := acos(clampf(cd, -1, 1))
		var reach: float = k.size * 2.6
		if d > reach:
			continue
		# Rings swirl round the knot as they near it.
		var w := 1.0 - smoothstep(k.size * 0.9, reach, d)
		ring = lerpf(ring, d / k.size * 2.2 + warp, w)
		var out_dir: Vector3 = n * cd - kdir
		if out_dir.length_squared() > 1e-12:
			out_dir = out_dir.normalized()
			ring_dir = ring_dir.lerp(out_dir, w)
		if d < k.size:
			knot_hit = true
			var jr: float = k.jewel
			if jr > 0.0 and d < jr:
				# Faceted jewel: sectors round the centre, each facet tilting
				# out its own way so they catch light differently.
				var turn: float = k.turn
				var side: Vector3 = kdir.cross(Vector3.UP if absf(kdir.y) < 0.9 else Vector3.RIGHT).normalized()
				var up: Vector3 = kdir.cross(side)
				var ang: float = atan2(out_dir.dot(up), out_dir.dot(side)) - turn
				var f: int = k.facets
				var sector: float = floorf(fposmod(ang, TAU) / TAU * f)
				var mid_ang: float = (sector + 0.5) / f * TAU + turn
				var facet_dir: Vector3 = side * cos(mid_ang) + up * sin(mid_ang)
				var table := jr * 0.4   # flat top in the middle
				if d > table:
					tilt = facet_dir * 0.8
				var shade := 0.9 + 0.1 * sin(sector * 2.3 + turn)
				col = JEWEL * shade
				col.a = 1.0
				rough = 0.06
				if d > jr * 0.88:
					col = JEWEL.lerp(SETTING, 0.5)   # a dark rim sets it off
					rough = 0.4
					tilt = -out_dir * 0.6
				return [Color(col.r, col.g, col.b, rough), _pack(n, tilt)]
			elif jr > 0.0 and d < jr * 1.25:
				# The setting: a dark lip round the jewel.
				col = SETTING
				tilt = out_dir * 0.7
				return [Color(col.r, col.g, col.b, 0.5), _pack(n, tilt)]
			# Knot core: dark, raised a little, with its own tight rings.
			var t := 0.5 + 0.5 * sin(d / k.size * 14.0 + warp * 4.0)
			col = KNOT.lerp(DARK, t * 0.5 * smoothstep(0.0, k.size, d))
			tilt = out_dir * 0.25 * (d / k.size)
			rough = 0.5
			return [Color(col.r, col.g, col.b, rough), _pack(n, tilt)]
	# Plain wood: early and late wood bands with a soft edge, plus streaks.
	var fr := fposmod(ring, 1.0)
	var band := smoothstep(0.0, 0.18, fr) * (1.0 - smoothstep(0.55, 0.8, fr))
	col = DARK.lerp(LIGHT, band * 0.85 + streak * 0.15)
	col = col.darkened((1.0 - streak) * 0.08)
	if knot_hit:
		col = col.darkened(0.1)
	# A shallow groove along each dark band.
	groove = (1.0 - band) * 0.18
	var gd := ring_dir - n * ring_dir.dot(n)
	if gd.length_squared() > 1e-10:
		tilt = gd.normalized() * groove * (1.0 if fr > 0.5 else -1.0)
	return [Color(col.r, col.g, col.b, rough), _pack(n, tilt)]


## Normal pushed by `tilt` (in surface directions), in SphereMesh's tangent
## frame, as a 0..1 colour.
static func _pack(n: Vector3, tilt: Vector3) -> Color:
	var pn := (n + tilt - n * tilt.dot(n)).normalized()
	var t := Vector3(n.z, 0, -n.x)
	t = t.normalized() if t.length_squared() > 1e-8 else Vector3(1, 0, 0)
	var b := n.cross(t)
	return Color(pn.dot(t) * 0.5 + 0.5, pn.dot(b) * 0.5 + 0.5, pn.dot(n) * 0.5 + 0.5)


## [albedo RGBA8, normal RGB8], both mipmapped.
static func bake() -> Array:
	var a := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var nm := Image.create(W, H, false, Image.FORMAT_RGB8)
	for y in H:
		for x in W:
			var s := sample(x, y)
			a.set_pixel(x, y, s[0])
			nm.set_pixel(x, y, s[1])
	a.generate_mipmaps()
	nm.generate_mipmaps(true)
	return [a, nm]
