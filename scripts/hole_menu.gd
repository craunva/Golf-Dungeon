extends Node3D
## Start menu: lists every hole file and loads the one picked.
##
## Desktop: a 2D panel on the left, with the highlighted hole built behind it
## and a slowly orbiting camera. Mouse, keyboard (arrows + Enter) and gamepad
## all work through normal UI focus.
## VR: the same list on a floating panel, picked with a laser pointer from the
## right controller (trigger selects, stick scrolls, A brings the menu back in
## front of you). The highlighted hole sits beside it as a turning tabletop
## model. The left controller points too once its trigger is pulled.
##
## Holes come from res://holes (shipped) and user://holes (player-made, where
## the map designer will save). Running with `--hole=<path>` skips the menu
## once and goes straight into that hole.

const GAME_SCENE := "res://main.tscn"
const WORKSHOP_SCENE := "res://workshop.tscn"
const LOBBY_SCENE := "res://lobby.tscn"
const HOLE_DIRS := ["res://holes", "user://holes"]
## Tabletop model of the highlighted hole in VR: its longest side, in metres.
const DIORAMA_SIZE := 0.6
const PEDESTAL_HEIGHT := 0.95
## Where the VR panel and model stand, relative to the headset when the menu
## is placed (metres: forward, sideways, below eye height). GUESS.
const VR_PANEL_DISTANCE := 0.9
const VR_PANEL_SIDE := -0.3
const VR_PANEL_DROP := 0.15
const VR_MODEL_DISTANCE := 1.1
const VR_MODEL_SIDE := 0.55

## Set after the first run so a `--hole` argument only skips the menu once.
static var _skipped_once := false
## Tests set this to exercise the skip path without command line args or a headset.
static var force_skip := false
## Tests set this to build the VR menu without a headset.
static var force_vr := false

## Random holes. The last one generated stays at the top of the list until a
## new one replaces it (also after coming back from playing it).
static var last_generated: HoleData = null
static var difficulty := 2
## Physics runs this many times faster while the bot test-plays a new hole.
const BOT_SPEEDUP := 8
## New holes tried before giving up (each one is test-played by the bot).
const GENERATE_TRIES := 8

var _generating := false
var _difficulty_label: Label
var _generate_button: Button
var _status: Label

var entries: Array[Dictionary] = []   # {path, hole, report}
var is_vr := false
var _preview_root: Node3D
var _camera: Camera3D
var _target := Vector3.ZERO
var _distance := 10.0
var _yaw := 0.6
var _list: VBoxContainer
var _details: Label
var _preview_path := ""

# VR only
var vr_origin: XROrigin3D
var vr_camera: XRCamera3D
var vr_panel: VRPanel
var pointers: Array[VRPointer] = []
var _diorama: Node3D        # pedestal + turning holder, placed beside the panel
var _diorama_spin: Node3D   # turns slowly; the hole model is built under it
var _placed := false
var _place_wait := 0.0


func _ready() -> void:
	if not _skipped_once or force_skip:
		_skipped_once = true
		if force_skip or _cmdline_hole() != "":
			# Deferred: at boot the root is still busy adding this scene, so
			# adding the game right now fails and leaves a black screen in VR.
			start_game.call_deferred(_cmdline_hole())
			return
	entries = list_holes()
	if last_generated:
		entries.push_front(_generated_entry(last_generated))
	is_vr = force_vr or _xr_available()
	if is_vr:
		_build_vr()
	else:
		_camera = Camera3D.new()
		_camera.fov = 50
		add_child(_camera)
		var layer := CanvasLayer.new()
		add_child(layer)
		var panel := _build_list_panel()
		panel.anchor_top = 0.0
		panel.anchor_bottom = 1.0
		panel.offset_left = 24
		panel.offset_top = 24
		panel.offset_bottom = -24
		panel.custom_minimum_size = Vector2(380, 0)
		layer.add_child(panel)
	if entries.is_empty():
		_details.text = "No hole files found in res://holes or user://holes."
	_focus_first()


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
			out.append({"path": path, "hole": hole, "report": HoleValidator.check(hole, false)})
	return out


## Replace the menu with the game scene playing `path` ("" = default hole),
## or `data` when given (a generated hole).
func start_game(path: String, data: HoleData = null) -> Node:
	var game: Node = load(GAME_SCENE).instantiate()
	game.hole_path = path
	game.hole_data = data
	var tree := get_tree()
	tree.root.add_child(game)
	tree.current_scene = game
	queue_free()
	return game


## Replace the menu with the hole workshop.
func open_workshop() -> Node:
	var ws: Node = load(WORKSHOP_SCENE).instantiate()
	var tree := get_tree()
	tree.root.add_child(ws)
	tree.current_scene = ws
	queue_free()
	return ws


## Replace the menu with the multiplayer lobby.
func open_lobby() -> void:
	get_tree().change_scene_to_file(LOBBY_SCENE)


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


## The list itself, used by both modes: title, one button per hole, details.
func _build_list_panel() -> PanelContainer:
	var panel := UIStyle.frame(0.92 if is_vr else 0.88)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(UIStyle.label("Golf Dungeon", 34, UIStyle.GOLD))
	col.add_child(UIStyle.label("Pick a hole", 18, UIStyle.MUTED))
	col.add_child(_build_generator_row())
	col.add_child(_build_run_row())
	var ws := UIStyle.button("Hole workshop (build and edit holes)")
	ws.name = "WorkshopButton"
	ws.pressed.connect(open_workshop, CONNECT_DEFERRED)
	col.add_child(ws)
	if not is_vr:   # the lobby is desktop only for now
		var mp := UIStyle.button("Multiplayer (local network)")
		mp.name = "MultiplayerButton"
		mp.pressed.connect(open_lobby, CONNECT_DEFERRED)
		col.add_child(mp)
	_status = UIStyle.label("", 14, UIStyle.MUTED, true)
	col.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

	for e in entries:
		_list.add_child(_entry_button(e))

	_details = UIStyle.label("", 15, UIStyle.TEXT, true)
	col.add_child(_details)
	var hint := "Point with the controller and pull the trigger to play.  Stick up/down scrolls, A brings this menu in front of you." if is_vr \
		else "Arrows + Enter, mouse or gamepad.  In a hole, press M to come back here."
	col.add_child(UIStyle.label(hint, 13, UIStyle.MUTED, true))
	return panel


func _entry_button(e: Dictionary) -> Button:
	var hole: HoleData = e.hole
	var b := UIStyle.button("%s   ·   par %d" % [hole.hole_name, hole.par])
	b.disabled = not e.report.ok
	if e.path.begins_with("user://"):
		b.text += "   (yours)"
	b.focus_entered.connect(_preview.bind(e))
	b.mouse_entered.connect(func(): if not b.disabled: b.grab_focus())
	if e.get("generated", false):
		b.pressed.connect(func(): start_game("", e.hole), CONNECT_DEFERRED)
	else:
		b.pressed.connect(func(): start_game(e.path), CONNECT_DEFERRED)
	return b


func _generated_entry(h: HoleData) -> Dictionary:
	return {"path": "", "hole": h, "report": HoleValidator.check(h), "generated": true}


## "Random hole" row: difficulty - / + and the Generate button. Plain buttons
## (no drop-downs), so it works the same with the VR pointer.
func _build_generator_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var minus := UIStyle.button("-")
	minus.custom_minimum_size = Vector2(36, 0)
	minus.pressed.connect(func(): set_difficulty(difficulty - 1))
	row.add_child(minus)
	_difficulty_label = UIStyle.label("", 16, UIStyle.TEXT)
	_difficulty_label.custom_minimum_size = Vector2(100, 0)
	_difficulty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_difficulty_label)
	var plus := UIStyle.button("+")
	plus.custom_minimum_size = Vector2(36, 0)
	plus.pressed.connect(func(): set_difficulty(difficulty + 1))
	row.add_child(plus)
	_generate_button = UIStyle.button("Generate hole")
	_generate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_generate_button.pressed.connect(generate_hole, CONNECT_DEFERRED)
	row.add_child(_generate_button)
	set_difficulty(difficulty)
	return row


## "9-hole run" row: pick Easy (5 hearts), Normal (3) or Hard (1) and go.
## Plain buttons, so the VR pointer works.
func _build_run_row() -> Control:
	var row := HBoxContainer.new()
	row.name = "RunRow"
	row.add_theme_constant_override("separation", 6)
	var l := UIStyle.label("9-hole run:", 16, UIStyle.TEXT)
	l.custom_minimum_size = Vector2(100, 0)
	row.add_child(l)
	for mode in RunState.MODES:
		var b := UIStyle.button("%s %d%s" % [RunState.MODE_NAMES[mode], RunState.MODES[mode], CombatPlay.HEART], 17)
		b.name = "Run_" + mode
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(start_run.bind(mode), CONNECT_DEFERRED)
		row.add_child(b)
	return row


## Start a 9-hole run (hearts carry from hole to hole, holes get harder).
## The run lives in a RunDirector beside the scenes; it makes hole 1 and
## loads it.
func start_run(mode: String) -> RunDirector:
	if _generating:
		return null
	_generating = true
	_status.text = "Building hole 1 of the run..."
	var director := RunDirector.begin(get_tree(), mode, [{"id": 1, "name": "You"}])
	director.start()
	return director


func set_difficulty(d: int) -> void:
	difficulty = clampi(d, HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY)
	if _difficulty_label:
		_difficulty_label.text = "Difficulty %d" % difficulty


## Make a random hole at the chosen difficulty, have the bot test-play it with
## real physics, and put it at the top of the list. Returns the hole (null if
## none passed). Each try that fails the bot is thrown away for a new one.
func generate_hole() -> HoleData:
	if _generating:
		return null
	_generating = true
	_generate_button.disabled = true
	var found: HoleData = null
	var old := HoleBot.speed_up(BOT_SPEEDUP)
	for i in GENERATE_TRIES:
		_status.text = "Building a difficulty %d hole..." % difficulty
		await get_tree().process_frame
		# On a thread: a hard hole can take a second or two of tries, and the
		# VR menu must keep drawing frames meanwhile.
		var d := difficulty
		var seed := randi()
		var th := Thread.new()
		th.start(func(): return HoleGenerator.generate(d, seed))
		while th.is_alive():
			await get_tree().process_frame
		var h: HoleData = th.wait_to_finish()
		if h == null:
			continue
		_status.text = "Test-playing it to make sure it can be finished..."
		var bot := HoleBot.new()
		add_child(bot)
		var res: Dictionary = await bot.play(h, h.par + 2)
		bot.queue_free()
		if res.ok:
			h.get_meta("generator").bot_strokes = res.strokes
			found = h
			break
	HoleBot.restore(old)
	_generating = false
	_generate_button.disabled = false
	if found == null:
		_status.text = "Could not make a playable hole, try again."
		return null
	_status.text = "New hole ready: par %d. The test bot holed it in %d." % [found.par, found.get_meta("generator").bot_strokes]
	if not entries.is_empty() and entries[0].get("generated", false):
		entries.remove_at(0)
		var old_button := _list.get_child(0)
		_list.remove_child(old_button)
		old_button.queue_free()
	last_generated = found
	var e := _generated_entry(found)
	entries.push_front(e)
	var b := _entry_button(e)
	_list.add_child(b)
	_list.move_child(b, 0)
	b.grab_focus()
	_preview(e)
	return found


func _focus_first() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		if not (child as Button).disabled:
			(child as Button).grab_focus.call_deferred()
			break


func _preview(e: Dictionary) -> void:
	var key: String = e.path if e.path != "" else "generated:" + (e.hole as HoleData).id
	if key == _preview_path:
		return
	_preview_path = key
	if _preview_root:
		_preview_root.queue_free()
	_preview_root = Node3D.new()
	_preview_root.name = "Preview"
	var hole: HoleData = e.hole
	var theme := HoleTheme.get_theme(hole.theme)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c in (e.report.layout as HoleLayout).cells:
		var p := HoleData.cell_center(c.x, c.y, c.z)
		lo = lo.min(p)
		hi = hi.max(p)
	if is_vr:
		_diorama_spin.add_child(_preview_root)
		HoleBuilder.build(hole, _preview_root, theme)
		_make_model(_preview_root, lo, hi)
	else:
		add_child(_preview_root)
		theme.build_environment(_preview_root, hole)
		HoleBuilder.build(hole, _preview_root, theme)
		_target = (lo + hi) / 2
		_distance = maxf(7.0, (hi - lo).length() * 1.15 + 4.0)
	var lines := PackedStringArray()
	lines.append("%d tiles%s" % [hole.tiles.size(), ("  ·  by " + hole.author) if hole.author != "" else ""])
	lines.append_array(e.report.errors)
	lines.append_array(e.report.warnings)
	_details.text = "\n".join(lines)


func _process(delta: float) -> void:
	if is_vr:
		_process_vr(delta)
		return
	if _camera == null:
		return
	# Real-time spin even while the bot speeds up physics (time_scale).
	_yaw += delta / Engine.time_scale * 0.12
	# Look at the hole from the right of the panel so it is not hidden behind it.
	var pos := _target + Basis.from_euler(Vector3(deg_to_rad(-45), _yaw, 0)) * Vector3(0, 0, _distance)
	_camera.global_position = pos
	_camera.look_at(_target, Vector3.UP)
	_camera.h_offset = -_distance * 0.18


# --- VR --------------------------------------------------------------------------

func _build_vr() -> void:
	if _xr_available():
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_build_vr_room()
	vr_origin = XROrigin3D.new()
	vr_origin.name = "XROrigin"
	add_child(vr_origin)
	vr_camera = XRCamera3D.new()
	vr_camera.near = 0.02
	vr_origin.add_child(vr_camera)
	for hand in ["right_hand", "left_hand"]:
		var p := VRPointer.new()
		p.name = "Pointer_" + hand
		p.tracker = hand
		p.active = hand == "right_hand"
		p.activated.connect(_use_pointer)
		p.button_pressed.connect(_on_vr_button)
		vr_origin.add_child(p)
		pointers.append(p)

	vr_panel = VRPanel.create(Vector2(460, 600), 0.8)
	vr_panel.name = "MenuPanel"
	add_child(vr_panel)
	vr_panel.set_ui(_build_list_panel())

	_diorama = Node3D.new()
	_diorama.name = "HoleModel"
	add_child(_diorama)
	var pedestal := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = DIORAMA_SIZE * 0.55
	pm.bottom_radius = DIORAMA_SIZE * 0.62
	pm.height = PEDESTAL_HEIGHT
	pedestal.mesh = pm
	pedestal.position.y = PEDESTAL_HEIGHT * 0.5
	pedestal.material_override = HoleTheme.get_theme("dungeon").material("stone_dark")
	_diorama.add_child(pedestal)
	_diorama_spin = Node3D.new()
	_diorama_spin.position.y = PEDESTAL_HEIGHT
	_diorama.add_child(_diorama_spin)
	place_vr_menu()


## Floor, light and backdrop for the VR menu, so the player is standing
## somewhere rather than floating in a void.
func _build_vr_room() -> void:
	var theme := HoleTheme.get_theme("dungeon")
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = theme.palette.shadow
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#6A6390")
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = theme.palette.shadow
	e.fog_density = 0.08
	env.environment = e
	add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-55, 30, 0)
	key.light_color = Color("#F2D7A8")
	key.light_energy = 0.9
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 10.0
	add_child(key)
	var ground := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 6.0
	gm.bottom_radius = 6.0
	gm.height = 0.1
	ground.mesh = gm
	ground.position.y = -0.05
	ground.material_override = theme.material("stone_light", 1)
	add_child(ground)


## Stand the panel and the hole model in front of where the headset looks now.
func place_vr_menu() -> void:
	var cam := vr_camera.global_transform
	var eye := cam.origin
	if eye.y < 0.5:
		eye.y = 1.6   # not tracking yet: assume standing height
	var fwd := -cam.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var right_dir := fwd.cross(Vector3.UP)
	var floor_y := vr_origin.global_position.y
	var panel_pos := eye + fwd * VR_PANEL_DISTANCE + right_dir * VR_PANEL_SIDE + Vector3.DOWN * VR_PANEL_DROP
	vr_panel.face(panel_pos, eye)
	var model_pos := eye + fwd * VR_MODEL_DISTANCE + right_dir * VR_MODEL_SIDE
	_diorama.global_position = Vector3(model_pos.x, floor_y, model_pos.z)


## Shrink the hole under `root` to a tabletop model centred on the pedestal,
## and switch off its collision (it is only to look at).
func _make_model(root: Node3D, lo: Vector3, hi: Vector3) -> void:
	var extent := maxf(hi.x - lo.x, hi.z - lo.z) + TileCatalog.CELL
	var s := DIORAMA_SIZE / extent
	var centre := Vector3((lo.x + hi.x) * 0.5, lo.y - HoleBuilder.BASE_THICKNESS, (lo.z + hi.z) * 0.5)
	root.scale = Vector3.ONE * s
	root.position = -centre * s
	for n in root.find_children("*", "CollisionObject3D", true, false):
		(n as CollisionObject3D).collision_layer = 0
		(n as CollisionObject3D).collision_mask = 0
	for n in root.find_children("*", "CSGCombiner3D", true, false):
		(n as CSGCombiner3D).use_collision = false
	# Torch lights blow out at this scale (and cost Quest lights); the room's
	# key light is enough to read the model.
	for n in root.find_children("*", "OmniLight3D", true, false):
		n.queue_free()


func _process_vr(delta: float) -> void:
	_diorama_spin.rotate_y(delta / Engine.time_scale * 0.25)
	if not _placed:
		# Wait for the headset to report a real pose before placing the menu.
		_place_wait += delta
		if vr_camera.position.y > 0.5 or _place_wait > 1.0:
			_placed = true
			place_vr_menu()


## The player pulled the trigger on the hand that was not pointing: switch.
func _use_pointer(p: VRPointer) -> void:
	for other in pointers:
		other.active = other == p


func _on_vr_button(button: String) -> void:
	if button == "ax_button":
		place_vr_menu()
