extends Node3D
## Start menu: lists every hole file and loads the one picked. The highlighted
## hole is built behind the menu with a slowly orbiting camera as a preview.
##
## Holes come from res://holes (shipped) and user://holes (player-made, where
## the map designer will save). Mouse, keyboard (arrows + Enter) and gamepad
## all work through normal UI focus. Running with `--hole=<path>` skips the
## menu once and goes straight into that hole.
## Desktop only for now: in VR the game starts on the default hole.

const GAME_SCENE := "res://main.tscn"
const HOLE_DIRS := ["res://holes", "user://holes"]

## Set after the first run so a `--hole` argument only skips the menu once.
static var _skipped_once := false
## Tests set this to exercise the skip path without command line args or a headset.
static var force_skip := false

var entries: Array[Dictionary] = []   # {path, hole, report}
var _preview_root: Node3D
var _camera: Camera3D
var _target := Vector3.ZERO
var _distance := 10.0
var _yaw := 0.6
var _list: VBoxContainer
var _details: Label
var _preview_path := ""


func _ready() -> void:
	if not _skipped_once or force_skip:
		_skipped_once = true
		if force_skip or _cmdline_hole() != "" or _xr_available():
			# Deferred: at boot the root is still busy adding this scene, so
			# adding the game right now fails and leaves a black screen in VR.
			start_game.call_deferred(_cmdline_hole())
			return
	_camera = Camera3D.new()
	_camera.fov = 50
	add_child(_camera)
	entries = list_holes()
	_build_ui()
	if entries.is_empty():
		_details.text = "No hole files found in res://holes or user://holes."


## Every readable hole file, shipped ones first, sorted by name within each folder.
static func list_holes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for dir in HOLE_DIRS:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		var files := Array(DirAccess.get_files_at(dir))
		files.sort()
		for f in files:
			if not f.ends_with(".json"):
				continue
			var path: String = dir + "/" + f
			var hole := HoleData.load_json(path)
			if hole == null:
				continue
			out.append({"path": path, "hole": hole, "report": HoleValidator.check(hole)})
	return out


## Replace the menu with the game scene playing `path` ("" = default hole).
func start_game(path: String) -> Node:
	var game: Node = load(GAME_SCENE).instantiate()
	game.hole_path = path
	var tree := get_tree()
	tree.root.add_child(game)
	tree.current_scene = game
	queue_free()
	return game


func _cmdline_hole() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hole="):
			return arg.trim_prefix("--hole=")
	return ""


func _xr_available() -> bool:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return false
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 24
	panel.offset_top = 24
	panel.offset_bottom = -24
	panel.custom_minimum_size = Vector2(380, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1E1B2E", 0.88)
	style.border_color = Color("#D4AF37")
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var title := Label.new()
	title.text = "Golf Dungeon"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color("#D4AF37"))
	col.add_child(title)
	var sub := Label.new()
	sub.text = "Pick a hole"
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color("#8C8478"))
	col.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

	for e in entries:
		var hole: HoleData = e.hole
		var b := Button.new()
		b.text = "%s   ·   par %d" % [hole.hole_name, hole.par]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 20)
		b.custom_minimum_size = Vector2(0, 44)
		b.disabled = not e.report.ok
		if e.path.begins_with("user://"):
			b.text += "   (yours)"
		b.focus_entered.connect(_preview.bind(e))
		b.mouse_entered.connect(func(): b.grab_focus())
		b.pressed.connect(func(): start_game(e.path))
		_list.add_child(b)

	_details = Label.new()
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.add_theme_font_size_override("font_size", 15)
	_details.add_theme_color_override("font_color", Color(0.85, 0.83, 0.8))
	col.add_child(_details)
	var hint := Label.new()
	hint.text = "Arrows + Enter, mouse or gamepad.  In a hole, press M to come back here."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color("#8C8478"))
	col.add_child(hint)

	for child in _list.get_children():
		if not (child as Button).disabled:
			(child as Button).grab_focus.call_deferred()
			break


func _preview(e: Dictionary) -> void:
	if e.path == _preview_path:
		return
	_preview_path = e.path
	if _preview_root:
		_preview_root.queue_free()
	_preview_root = Node3D.new()
	add_child(_preview_root)
	var hole: HoleData = e.hole
	var theme := HoleTheme.get_theme(hole.theme)
	theme.build_environment(_preview_root, hole)
	HoleBuilder.build(hole, _preview_root, theme)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c in (e.report.layout as HoleLayout).cells:
		var p := HoleData.cell_center(c.x, c.y, c.z)
		lo = lo.min(p)
		hi = hi.max(p)
	_target = (lo + hi) / 2
	_distance = maxf(7.0, (hi - lo).length() * 1.15 + 4.0)
	var lines := PackedStringArray()
	lines.append("%d tiles%s" % [hole.tiles.size(), ("  ·  by " + hole.author) if hole.author != "" else ""])
	lines.append_array(e.report.errors)
	lines.append_array(e.report.warnings)
	_details.text = "\n".join(lines)


func _process(delta: float) -> void:
	if _camera == null:
		return
	_yaw += delta * 0.12
	# Look at the hole from the right of the panel so it is not hidden behind it.
	var pos := _target + Basis.from_euler(Vector3(deg_to_rad(-45), _yaw, 0)) * Vector3(0, 0, _distance)
	_camera.global_position = pos
	_camera.look_at(_target, Vector3.UP)
	_camera.h_offset = -_distance * 0.18
