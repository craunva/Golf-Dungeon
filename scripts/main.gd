extends Node3D
## Entry point. Builds the hole, spawns the ball, picks desktop or VR controls
## and keeps score.
##
## Run with `-- --desktop` to force desktop mode even with a headset connected.

signal stroke_taken(strokes: int)
signal holed(strokes: int)

var hole: HoleData
var ball: GolfBall
var strokes := 0
var is_holed := false
var is_vr := false
var player: Node

var _hud_label: Label
var _hud_3d: Label3D


func _ready() -> void:
	hole = HoleData.test_hole()
	_build_environment()
	var built := HoleBuilder.build(hole, self)
	(built.cup_sensor as Area3D).body_entered.connect(_on_cup_body_entered)

	ball = GolfBall.new()
	ball.name = "Ball"
	add_child(ball)
	ball.place(hole.tee)
	ball.fell_out.connect(_on_ball_fell_out)

	is_vr = _try_start_xr()
	if is_vr:
		player = preload("res://scripts/vr_player.gd").new()
	else:
		player = preload("res://scripts/desktop_player.gd").new()
	player.name = "Player"
	player.set("game", self)
	add_child(player)

	_build_hud()
	_refresh_hud()


func _try_start_xr() -> bool:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return false
	var xr := XRServer.find_interface("OpenXR")
	if xr and xr.is_initialized():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		return true
	return false


## Called by whichever player controller hits the ball.
func take_putt(direction: Vector3, speed: float) -> bool:
	if is_holed or not ball.at_rest:
		return false
	strokes += 1
	ball.putt(direction, speed)
	stroke_taken.emit(strokes)
	_refresh_hud()
	return true


func can_putt() -> bool:
	return not is_holed and ball.at_rest


func reset_hole() -> void:
	strokes = 0
	is_holed = false
	ball.place(hole.tee)
	_refresh_hud()


func _on_cup_body_entered(body: Node) -> void:
	if body != ball or is_holed:
		return
	is_holed = true
	holed.emit(strokes)
	_refresh_hud()


func _on_ball_fell_out() -> void:
	# Out of bounds: one-stroke penalty, ball goes back to where it was hit from.
	strokes += 1
	_refresh_hud()


func score_text() -> String:
	if is_holed:
		var diff := strokes - hole.par
		var names := {-2: "Eagle", -1: "Birdie", 0: "Par", 1: "Bogey", 2: "Double bogey"}
		var name: String = "Hole in one!" if strokes == 1 else names.get(diff, "+%d" % diff)
		return "%s  %d strokes (par %d)" % [name, strokes, hole.par]
	return "%s  Par %d  Strokes: %d" % [hole.hole_name, hole.par, strokes]


func _build_hud() -> void:
	# Floating text above the cup works in both modes; the 2D HUD is desktop only.
	_hud_3d = Label3D.new()
	_hud_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hud_3d.font_size = 48
	_hud_3d.pixel_size = 0.002
	_hud_3d.outline_size = 12
	_hud_3d.position = hole.cup + Vector3(0, 1.35, 0)
	add_child(_hud_3d)
	if not is_vr:
		var layer := CanvasLayer.new()
		add_child(layer)
		_hud_label = Label.new()
		_hud_label.position = Vector2(16, 12)
		_hud_label.add_theme_font_size_override("font_size", 22)
		_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_hud_label.add_theme_constant_override("outline_size", 6)
		layer.add_child(_hud_label)


func _refresh_hud() -> void:
	if _hud_3d:
		_hud_3d.text = score_text()
	if _hud_label:
		var help := "\nLeft-drag back to fill the power meter, release to putt\nRight-drag or A/D to aim, wheel to zoom, R to reset"
		_hud_label.text = score_text() + help


func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 20.0
	add_child(sun)

	# Big ground plane under the course so VR players are not floating in a void.
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	ground.position = Vector3(0, -0.4, -2.5)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.42, 0.25)
	ground.material_override = gm
	add_child(ground)
