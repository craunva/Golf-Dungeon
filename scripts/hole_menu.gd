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
const HUB_SCENE := "res://hub.tscn"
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

var entries: Array[Dictionary] = []   # {path, hole, report, folder}
## One button per entry, in the same order (the list also holds section headers).
var hole_buttons: Array[Button] = []
## Section header buttons by section title.
var section_headers := {}
## Folded sections (title -> true). Static so it holds while you play and come back.
static var collapsed := {}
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
	GameMusic.ensure(get_tree())
	if not _skipped_once or force_skip:
		_skipped_once = true
		var practice := ChapterDef.practice_from_args(OS.get_cmdline_user_args())
		if practice and not force_skip:
			_start_practice_from_boot.call_deferred(practice)   # --back9 / --hole18
			return
		if "--hub" in OS.get_cmdline_user_args() and not force_skip:
			open_hub.call_deferred()   # straight into the mead hall
			return
		if force_skip or _cmdline_hole() != "":
			# Deferred: at boot the root is still busy adding this scene, so
			# adding the game right now fails and leaves a black screen in VR.
			start_game.call_deferred(_cmdline_hole())
			return
		if boots_to_hub(OS.get_cmdline_user_args(), DisplayServer.get_name()):
			open_hub.call_deferred()   # the mead hall is the main menu
			return
	entries = []
	for sec in group_holes(list_holes()):
		entries.append_array(sec.entries)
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


## Hole folders shown in the menu that are not theme folders (no saving
## there): the art style test rooms (tools/make_style_tests.gd, 2026-12-11).
const EXTRA_FOLDERS := ["style_test"]


## Every readable hole file, shipped ones first, sorted by name within each folder.
static func list_holes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Each holes folder and its theme subfolders (Casey's polished holes:
	# holes/dungeon, holes/neutral).
	for base in HOLE_DIRS:
		for folder in [""] + SetPiece.FOLDERS + EXTRA_FOLDERS:
			var dir: String = base if folder == "" else base + "/" + folder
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
				out.append({"path": path, "hole": hole, "report": HoleValidator.check(hole, false), "folder": folder})
	return out


## Section a hole entry goes under: each theme folder gets its own (ready
## for more themes), loose files in res://holes are the built-in and test
## holes, loose files in user://holes are the player's.
static func section_of(e: Dictionary) -> String:
	var folder: String = e.get("folder", "")
	if folder != "":
		return folder.capitalize() + " holes"
	return "Your holes" if (e.path as String).begins_with("user://") else "Built-in and test holes"


## Entries grouped for the list: [{title, entries}], built-in first, then each
## theme folder in SetPiece.FOLDERS order, then the player's loose files.
## Empty sections are left out.
static func group_holes(list: Array) -> Array[Dictionary]:
	var order: Array[String] = ["Built-in and test holes"]
	for f in SetPiece.FOLDERS:
		order.append((f as String).capitalize() + " holes")
	order.append("Your holes")
	var by := {}
	for e in list:
		var t := section_of(e)
		if not t in order:
			order.append(t)
		if not by.has(t):
			by[t] = []
		by[t].append(e)
	var out: Array[Dictionary] = []
	for t in order:
		if by.has(t):
			out.append({"title": t, "entries": by[t]})
	return out


## Hosting a multiplayer room: what is picked here starts for everyone in it
## (Casey, 2026-12-26). Null otherwise (guests stay in the hall).
func room() -> NetSession:
	var s := NetSession.current(get_tree()) if is_inside_tree() else null
	return s if s and s.in_room() and s.is_host() else null


## Start a run for the whole room. The menu stays up until it is built.
func _play_run_for_room(mode: String, c: ChapterDef, mound := false) -> void:
	if not await room().play_run(mode, c, mound) and is_inside_tree():
		_generating = false
		_status.text = "That could not be built, try another."


## Replace the menu with the game scene playing `path` ("" = default hole),
## or `data` when given (a generated hole). In VR the view fades to black
## first (VRFade) and this returns null; on desktop it returns the game.
func start_game(path: String, data: HoleData = null) -> Node:
	var tree := get_tree()
	if room():
		room().play_hole(data if data else HoleData.load_json(path))
		return null
	if VRFade.active(tree):
		VRFade.change(tree, func(): _swap_to_game(tree, path, data))
		return null
	return _swap_to_game(tree, path, data)


func _swap_to_game(tree: SceneTree, path: String, data: HoleData) -> Node:
	var game: Node = load(GAME_SCENE).instantiate()
	game.hole_path = path
	game.hole_data = data
	tree.root.add_child(game)
	tree.current_scene = game
	queue_free()
	return game


## Replace the menu with the hole workshop.
func open_workshop() -> Node:
	if room() and room().preparing:
		return null   # the room is about to leave for its hole
	var ws: Node = load(WORKSHOP_SCENE).instantiate()
	var tree := get_tree()
	tree.root.add_child(ws)
	tree.current_scene = ws
	queue_free()
	return ws


## Does the game start in the mead hall (scripts/hub/hub.gd)? Yes, unless
## `--menu` asks for this flat menu, or there is no screen (headless tests).
static func boots_to_hub(args: PackedStringArray, display: String) -> bool:
	return display != "headless" and not "--menu" in args


## Replace the menu with the hub mead hall (scripts/hub/hub.gd).
func open_hub() -> void:
	var tree := get_tree()
	VRFade.change(tree, func(): tree.change_scene_to_file(HUB_SCENE))


## Replace the menu with the multiplayer lobby (hosting already: the hall).
func open_lobby() -> void:
	if room():
		open_hub()
		return
	load("res://scripts/net/lobby.gd").back_scene = ""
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
	col.add_child(UIStyle.heading("Golf Dungeon", 34))
	col.add_child(UIStyle.label("Pick a hole", 18, UIStyle.MUTED))
	col.add_child(_build_generator_row())
	col.add_child(_build_run_row())
	var ws := UIStyle.button("Hole workshop (build and edit holes)")
	ws.name = "WorkshopButton"
	ws.pressed.connect(open_workshop, CONNECT_DEFERRED)
	col.add_child(ws)
	# VR too (2026-12-02): the lobby builds its own floating panel in VR, so a
	# headset player can host or join a desktop player.
	# The hub grey-box shares the row, so the hole list keeps its room.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	var mp := UIStyle.button("Multiplayer")
	mp.name = "MultiplayerButton"
	mp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp.pressed.connect(open_lobby, CONNECT_DEFERRED)
	row.add_child(mp)
	var hb := UIStyle.button("Mead hall")
	hb.name = "HubButton"
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.pressed.connect(open_hub, CONNECT_DEFERRED)
	row.add_child(hb)
	_status = UIStyle.label("%s: what you pick starts for everyone." % room().room_label() if room() else "", 14, UIStyle.MUTED, true)
	col.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

	_fill_list()

	_details = UIStyle.label("", 15, UIStyle.TEXT, true)
	col.add_child(_details)
	var hint := "Point with the controller and pull the trigger to play.  Stick up/down scrolls, A brings this menu in front of you." if is_vr \
		else "Arrows + Enter, mouse or gamepad.  In a hole, press M to come back here."
	col.add_child(UIStyle.label(hint, 13, UIStyle.MUTED, true))
	return panel


## Hole buttons under a foldable header per section. A generated hole sits
## on top with no header.
func _fill_list() -> void:
	hole_buttons.clear()
	section_headers.clear()
	var current := ""
	var body: VBoxContainer = null
	for e in entries:
		var b := _entry_button(e)
		hole_buttons.append(b)
		if e.get("generated", false):
			_list.add_child(b)
			continue
		var title := section_of(e)
		if title != current:
			current = title
			body = VBoxContainer.new()
			body.name = "Section_" + title.replace(" ", "_")
			body.add_theme_constant_override("separation", 6)
			var count := entries.filter(func(x): return not x.get("generated", false) and section_of(x) == title).size()
			var header := UIStyle.button("", 17, 34)
			header.add_theme_color_override("font_color", UIStyle.GOLD)
			header.set_meta("title", title)
			header.set_meta("count", count)
			header.pressed.connect(toggle_section.bind(title))
			section_headers[title] = header
			_list.add_child(header)
			var indent := MarginContainer.new()
			indent.add_theme_constant_override("margin_left", 14)
			indent.add_child(body)
			_list.add_child(indent)
			header.set_meta("body", indent)
			_show_section(title)
		body.add_child(b)


## Fold or unfold a section of the list.
func toggle_section(title: String) -> void:
	if collapsed.get(title, false):
		collapsed.erase(title)
	else:
		collapsed[title] = true
	_show_section(title)


func _show_section(title: String) -> void:
	var header: Button = section_headers.get(title)
	if header == null:
		return
	var folded: bool = collapsed.get(title, false)
	header.text = "%s  %s   (%d)" % ["▶" if folded else "▼", title, header.get_meta("count")]
	(header.get_meta("body") as Control).visible = not folded


func _entry_button(e: Dictionary) -> Button:
	var hole: HoleData = e.hole
	var b := UIStyle.button("%s   ·   par %d" % [hole.hole_name, hole.par])
	b.disabled = not e.report.ok
	b.clip_text = true   # a long name would push the VR board's side off its edge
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
	_generate_button = UIStyle.button("Generate hole", 20, 44, true)
	_generate_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_generate_button.pressed.connect(generate_hole, CONNECT_DEFERRED)
	row.add_child(_generate_button)
	set_difficulty(difficulty)
	return row


## Run row: "< 9-hole run >" or "< Chapter 1: The Barrow >" (the arrows step
## through them; 2026-12-10, one row so the hole list keeps its room), then
## Easy (5 hearts), Normal (3) or Hard (1) to go. Locked chapters (the one
## before not cleared yet) are skipped; cleared ones say so. Plain buttons, so
## the VR pointer works.
func _build_run_row() -> Control:
	var row := HBoxContainer.new()
	row.name = "RunRow"
	row.add_theme_constant_override("separation", 3 if is_vr else 6)
	var prev := UIStyle.button("<", 17)
	prev.name = "RunPrev"
	prev.pressed.connect(step_run_kind.bind(-1), CONNECT_DEFERRED)
	row.add_child(prev)
	_run_label = UIStyle.label("", 16, UIStyle.TEXT)
	_run_label.name = "RunKind"
	_run_label.custom_minimum_size = Vector2(84 if is_vr else 120, 0)
	_run_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_run_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_run_label)
	var next := UIStyle.button(">", 17)
	next.name = "RunNext"
	next.pressed.connect(step_run_kind.bind(1), CONNECT_DEFERRED)
	row.add_child(next)
	for mode in RunState.MODES:
		var b := UIStyle.button("%s %d%s" % [RunState.MODE_NAMES[mode], RunState.MODES[mode], CombatPlay.HEART], 14 if is_vr else 17)
		b.name = "Run_" + mode
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(_start_picked_run.bind(mode), CONNECT_DEFERRED)
		row.add_child(b)
	run_kinds = [null]
	var chapters := ChapterDef.all()
	for i in chapters.size():
		if ChapterDef.is_unlocked(chapters, i):
			run_kinds.append(chapters[i])
			for kind in ChapterDef.PRACTICE:
				run_kinds.append({"chapter": chapters[i], "number": i + 1, "kind": kind})
	run_kinds.append(MOUND_KIND)
	step_run_kind(0)
	return row


## What the run row starts: null = a plain 9-hole run, a ChapterDef, or
## MOUND_KIND (the generated scenery prototype).
var run_kinds: Array = [null]
const MOUND_KIND := "mound"
var run_kind := 0
var _run_label: Label


func step_run_kind(d: int) -> void:
	run_kind = posmod(run_kind + d, run_kinds.size())
	if _run_label == null:
		return
	if run_kinds[run_kind] is String:
		_run_label.text = "Barrow mound (prototype)"
		_run_label.tooltip_text = "Generated scenery test: 3 random holes in a burial mound, then one outside."
		return
	if run_kinds[run_kind] is Dictionary:
		var pk: Dictionary = run_kinds[run_kind]
		_run_label.text = (pk.chapter as ChapterDef).practice_label(int(pk.number), String(pk.kind))
		_run_label.tooltip_text = "Practice in the chapter's scenery; hearts carry over. Clearing it does not cleanse the chapter."
		return
	var c: ChapterDef = run_kinds[run_kind]
	if c == null:
		_run_label.text = "9-hole run"
		_run_label.tooltip_text = "9 random holes, hearts carry over."
	else:
		var number := ChapterDef.all().map(func(x): return x.id).find(c.id) + 1
		_run_label.text = c.label(number) + ("  ✓" if ChapterDef.is_cleared(c.id) else "")
		_run_label.tooltip_text = "18 holes: 9 random, then 9 handcrafted. Hearts carry over.%s" % (
				"  Cleansed: quick play gives fresh random holes each time." if ChapterDef.is_cleared(c.id) else "")


func _start_picked_run(mode: String) -> void:
	if run_kinds[run_kind] is String:
		start_mound(mode)
		return
	if run_kinds[run_kind] is Dictionary:
		var pk: Dictionary = run_kinds[run_kind]
		start_chapter((pk.chapter as ChapterDef).practice(String(pk.kind)), mode)
		return
	var c: ChapterDef = run_kinds[run_kind]
	if c:
		start_chapter(c, mode)
	else:
		start_run(mode)



## Start a chapter: 9 random connected holes, then its 9 handcrafted ones.
func start_chapter(c: ChapterDef, mode: String) -> RunDirector:
	if _generating:
		return null
	_generating = true
	_status.text = "Building hole 1 of %s..." % c.title
	if room():
		_play_run_for_room(mode, c)
		return null
	var director := RunDirector.begin(get_tree(), mode, [{"id": 1, "name": "You"}], null, -1, RunState.LENGTH, c)
	director.start()
	return director


## `--back9` / `--hole18`: a practice run straight from boot (it comes back
## to the mead hall when left or over).
func _start_practice_from_boot(c: ChapterDef) -> void:
	var d := RunDirector.begin(get_tree(), "normal", [{"id": 1, "name": "You"}], null, -1, RunState.LENGTH, c)
	d.return_scene = "res://hub.tscn"
	d.start()


## Scenery prototype (2026-12-11): 3 random holes in a generated burial
## mound, then one outside (RunDirector.begin's `mound`).
func start_mound(mode: String) -> RunDirector:
	if _generating:
		return null
	_generating = true
	_status.text = "Digging the barrow..."
	if room():
		_play_run_for_room(mode, null, true)
		return null
	var director := RunDirector.begin(get_tree(), mode, [{"id": 1, "name": "You"}], null, -1, RunState.LENGTH, null, true)
	director.start()
	return director


## Start a 9-hole run (hearts carry from hole to hole, holes get harder).
## The run lives in a RunDirector beside the scenes; it makes hole 1 and
## loads it.
func start_run(mode: String) -> RunDirector:
	if _generating:
		return null
	_generating = true
	_status.text = "Building hole 1 of the run..."
	if room():
		_play_run_for_room(mode, null)
		return null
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
		var opts := {"players": room().players.size()} if room() else {}   # co-op holes are made for the party
		th.start(func(): return HoleGenerator.generate(d, seed, HoleGenerator.DEFAULT_ATTEMPTS, -1.0, null, false, opts))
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
		var old_button := hole_buttons.pop_front() as Button
		_list.remove_child(old_button)
		old_button.queue_free()
	last_generated = found
	var e := _generated_entry(found)
	entries.push_front(e)
	var b := _entry_button(e)
	hole_buttons.push_front(b)
	_list.add_child(b)
	_list.move_child(b, 0)
	b.grab_focus()
	_preview(e)
	return found


func _focus_first() -> void:
	if _list == null:
		return
	for b in hole_buttons:
		if not b.disabled and b.is_visible_in_tree():
			b.grab_focus.call_deferred()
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
	VRMenuRoom.build_room(self)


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
