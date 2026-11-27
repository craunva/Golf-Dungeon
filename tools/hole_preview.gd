extends Node3D
## Overview of a hole file with no player, for checking tiles and themes.
## Run tools/hole_preview.tscn. 1-9 pick a hole from res://holes, arrows or
## A/D orbit, W/S tilt, wheel or Q/E zooms. Starts on the first file alphabetically.

var files: PackedStringArray = []
var index := 0
var yaw := deg_to_rad(35.0)
var pitch := deg_to_rad(-48.0)
var distance := 12.0
var target := Vector3.ZERO
var camera: Camera3D
var _content: Node3D
var _label: Label


func _ready() -> void:
	for f in DirAccess.get_files_at("res://holes"):
		if f.ends_with(".json"):
			files.append("res://holes/" + f)
	camera = Camera3D.new()
	camera.fov = 50
	add_child(camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_constant_override("outline_size", 6)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_label)
	_show(0)


func _show(i: int) -> void:
	if files.is_empty():
		return
	index = clampi(i, 0, files.size() - 1)
	if _content:
		_content.queue_free()
	_content = Node3D.new()
	add_child(_content)
	var hole := HoleData.load_json(files[index])
	var theme := HoleTheme.get_theme(hole.theme)
	theme.build_environment(_content, hole)
	HoleBuilder.build(hole, _content, theme)
	var report := HoleValidator.check(hole)
	# Frame the whole hole.
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c in (report.layout as HoleLayout).cells:
		var p := HoleData.cell_center(c.x, c.y, c.z)
		lo = lo.min(p)
		hi = hi.max(p)
	target = (lo + hi) / 2
	distance = maxf(6.0, (hi - lo).length() * 1.1 + 4.0)
	_label.text = "%s  (par %d)  %d tiles\n%s\n%s" % [hole.hole_name, hole.par, hole.tiles.size(),
		"Valid" if report.ok else "Errors: " + ", ".join(report.errors), "\n".join(report.warnings)]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		_show(event.keycode - KEY_1)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance *= 0.9
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance *= 1.1


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		yaw -= delta
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		yaw += delta
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pitch = clampf(pitch - delta, deg_to_rad(-85), deg_to_rad(-10))
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pitch = clampf(pitch + delta, deg_to_rad(-85), deg_to_rad(-10))
	if Input.is_key_pressed(KEY_Q):
		distance *= 1.0 - delta
	if Input.is_key_pressed(KEY_E):
		distance *= 1.0 + delta
	camera.global_position = target + Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3(0, 0, distance)
	camera.look_at(target, Vector3.UP)
