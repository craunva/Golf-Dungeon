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
