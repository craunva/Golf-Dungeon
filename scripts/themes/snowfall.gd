class_name Snowfall
extends Node3D
## Slow snowfall round the viewer (The Longest Night): a small box of flakes
## that follows the camera, so it snows wherever the golfer stands and costs
## the same on any hole. One draw of a few hundred tiny unshaded quads; no
## collision, nothing lands (the green's snow is HoleData.snow).

## Flakes alive at once, the box they fall through (m) and how fast. GUESSes.
const FLAKES := 260
const BOX := Vector3(18.0, 9.0, 18.0)
const FALL := 0.75

var _p: CPUParticles3D


func _ready() -> void:
	top_level = true
	_p = CPUParticles3D.new()
	_p.name = "Flakes"
	_p.amount = FLAKES
	_p.lifetime = BOX.y / FALL
	_p.preprocess = _p.lifetime   # already snowing when the hole appears
	_p.local_coords = false
	_p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_p.emission_box_extents = Vector3(BOX.x / 2.0, 0.2, BOX.z / 2.0)
	_p.position = Vector3(0, BOX.y * 0.6, 0)
	_p.direction = Vector3(0.25, -1, 0.1)
	_p.spread = 6.0
	_p.gravity = Vector3.ZERO
	_p.initial_velocity_min = FALL * 0.8
	_p.initial_velocity_max = FALL * 1.25
	_p.scale_amount_min = 0.6
	_p.scale_amount_max = 1.4
	var quad := QuadMesh.new()
	quad.size = Vector2(0.045, 0.045)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.93, 0.95, 1.0, 0.8)
	# A soft round flake (a bare quad reads as a square pixel).
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 16
	tex.height = 16
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.disable_fog = true
	quad.material = m
	_p.mesh = quad
	_p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_p)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		global_position = Vector3(cam.global_position.x, cam.global_position.y, cam.global_position.z)
