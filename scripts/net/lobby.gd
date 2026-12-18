extends Control
## Multiplayer lobby. Host a game on the network or online, join by IP or by
## online room name, see who is in, and (host) pick the hole, then start.
## Online rooms: the host may type a 6-character room name (blank = random);
## the join field takes an IP address or a room name (`is_join_code`).
##
## VR (2026-12-02, so a headset player can play with a desktop player): the
## same panel floats in a VRMenuRoom and is used with the laser pointer. A
## keypad (digits, letters, dot) types into the room or join field, whichever
## was pointed at last (no keyboard in the headset),
## and the hole choice is a < > stepper instead of a drop-down. The name comes
## from the settings file (type it once on the desktop lobby; "VR player" if
## none was saved).
##
## Same-PC testing: run the game twice, host in one, join 127.0.0.1 in the
## other. Command line shortcuts for that: `-- --name=Casey --host` or
## `-- --name=Bob --join=127.0.0.1` (add `--desktop` with a headset plugged in).
## Online: `--host-online [--room=GOLF42]`, `--join=GOLF42 --eos-new-user`.
##
## The connection lives in NetSession, so coming back here after a hole keeps
## everyone connected.

const MENU_SCENE := "res://menu.tscn"
const SETTINGS := "user://settings.cfg"

var session: NetSession
var _name_edit: LineEdit
var _address_edit: LineEdit
## Online room name the host wants ("" = random).
var _room_edit: LineEdit
## VR keypad types into this field (the one last pointed at).
var _key_target: LineEdit
var _connect_box: Control
var _room_box: Control
var _host_box: Control
var _players_label: Label
var _status: Label
var _hole_pick: OptionButton
var _start_button: Button
var _holes: Array[Dictionary] = []   # {label, path} or {label, difficulty}
var _starting := false
var _busy := false   # an online host or join is signing in
var _code_label: Label
## Tests set this to build the VR lobby without a headset.
static var force_vr := false
var is_vr := false
## VR only: the room, pointers and floating panel the lobby lives on.
var room: VRMenuRoom
var _hole_label: Label   # VR stepper's readout


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if NetSession.current(get_tree()) == null and Engine.get_process_frames() == 0:
		# Started as the first scene (godot res://lobby.tscn): the root is busy
		# adding us and refuses new children until the first frame.
		await get_tree().process_frame
	session = NetSession.instance(get_tree())
	session.players_changed.connect(_refresh)
	session.joined.connect(func(): _set_status("Joined. Waiting for the host to start."); _refresh())
	session.failed.connect(func(reason): _set_status(reason); _refresh())
	session.ended.connect(func(reason): _set_status(reason); _refresh())
	is_vr = force_vr or _xr_available()
	_build()
	if NetSession.last_message != "":
		_set_status(NetSession.last_message)
		NetSession.last_message = ""
	_refresh()
	_cmdline_shortcuts.call_deferred()


func _xr_available() -> bool:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return false
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized()


func _build() -> void:
	var panel := UIStyle.frame(0.95)
	if is_vr:
		# The 2D canvas is not drawn in the headset: the panel goes on a quad.
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		room = VRMenuRoom.create(Vector2(520, 700), 0.85)
		add_child(room)
		room.panel.set_ui(panel)
	else:
		var bg := ColorRect.new()
		bg.color = UIStyle.BG.darkened(0.4)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.custom_minimum_size = Vector2(560, 0)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(UIStyle.label("Multiplayer", 34, UIStyle.GOLD))
	col.add_child(UIStyle.label("Play together: everyone putts at once, then the hole's enemies act. A 9-hole run carries your hearts from hole to hole. Same network, or online in a named room.", 15, UIStyle.MUTED, true))

	var cfg := ConfigFile.new()
	cfg.load(NetSession.settings_path)
	_name_edit = _line(cfg.get_value("net", "name", "VR player" if is_vr else "Player"), "Your name")
	_name_edit.editable = not is_vr   # no keyboard in the headset
	col.add_child(_row("Name", _name_edit))

	# Not connected: host or join.
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 8)
	_connect_box = cbox
	col.add_child(cbox)
	var host_b := UIStyle.button("Host a game")
	host_b.name = "HostButton"
	host_b.pressed.connect(host_game)
	var online_b := UIStyle.button("Host online")
	online_b.name = "HostOnlineButton"
	online_b.pressed.connect(host_online)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 8)
	host_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	online_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(host_b)
	hrow.add_child(online_b)
	cbox.add_child(hrow)
	_room_edit = _line(cfg.get_value("net", "room", ""), "Online room name (blank: random)")
	_room_edit.name = "RoomEdit"
	_room_edit.max_length = OnlineRooms.CODE_LENGTH
	_room_edit.text_changed.connect(func(t):
		var c := _room_edit.caret_column
		_room_edit.text = t.to_upper()
		_room_edit.caret_column = c)
	cbox.add_child(_row("Room", _room_edit))
	_address_edit = _line(cfg.get_value("net", "address", "127.0.0.1"), "Host's IP address or room name")
	var join_b := UIStyle.button("Join")
	join_b.name = "JoinButton"
	join_b.custom_minimum_size = Vector2(110, 44)
	join_b.pressed.connect(join_game)
	var jrow := _row("Join", _address_edit)
	jrow.add_child(join_b)
	cbox.add_child(jrow)
	_key_target = _address_edit
	if is_vr:
		for e in [_room_edit, _address_edit]:
			e.focus_entered.connect(func(): _key_target = e)
			e.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed:
					_key_target = e)
		cbox.add_child(_build_keypad())
	cbox.add_child(UIStyle.label("Online: host with a room name (or a random one), others join by typing it. Same PC: 127.0.0.1. Same network: the host's local IP (ipconfig, IPv4 address).", 13, UIStyle.MUTED, true))

	# Connected: who is here.
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 8)
	_room_box = rbox
	col.add_child(rbox)
	rbox.add_child(UIStyle.label("Players", 20, UIStyle.GOLD))
	_players_label = UIStyle.label("", 18)
	rbox.add_child(_players_label)
	_code_label = UIStyle.label("", 20, UIStyle.GOLD)
	_code_label.name = "JoinCode"
	rbox.add_child(_code_label)

	var hbox := VBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	_host_box = hbox
	rbox.add_child(hbox)
	_hole_pick = OptionButton.new()
	_hole_pick.add_theme_font_size_override("font_size", 17)
	for e in hole_choices():
		_holes.append(e)
		_hole_pick.add_item(e.label)
	if is_vr:
		# A drop-down's popup is awkward with a laser: step through instead.
		_hole_pick.visible = false
		hbox.add_child(_hole_pick)
		hbox.add_child(_build_hole_stepper())
	else:
		hbox.add_child(_row("Hole", _hole_pick))

	_start_button = UIStyle.button("Start")
	_start_button.name = "StartButton"
	_start_button.pressed.connect(start_game)
	hbox.add_child(_start_button)

	var leave := UIStyle.button("Leave")
	leave.pressed.connect(func(): session.leave(); _set_status("Left the game."); _refresh())
	rbox.add_child(leave)

	_status = UIStyle.label("", 15, UIStyle.TEXT, true)
	col.add_child(_status)
	var back := UIStyle.button("Back to the main menu")
	back.pressed.connect(back_to_menu)
	col.add_child(back)
	if is_vr:
		col.add_child(UIStyle.label("Point and pull the trigger.  A brings this panel in front of you.", 13, UIStyle.MUTED, true))


## VR: digits, letters, dot and delete for an IP address or room name. It
## types into the field last pointed at (the join field to start with).
func _build_keypad() -> Control:
	var grid := GridContainer.new()
	grid.name = "Keypad"
	grid.columns = 10
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	var keys: Array[String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
	for ch in "QWERTYUIOPASDFGHJKLZXCVBNM":
		keys.append(ch)
	keys.append_array([".", "Del"])
	for k in keys:
		var b := UIStyle.button(k, 16, 34)
		b.name = "Key_" + ("dot" if k == "." else k)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(type_key.bind(k))
		grid.add_child(b)
	return grid


## VR keypad press: add a character to the target field, or delete the last one.
func type_key(k: String) -> void:
	var e := _key_target if _key_target else _address_edit
	if k == "Del":
		e.text = e.text.left(-1)
	elif e.text.length() < (OnlineRooms.CODE_LENGTH if e == _room_edit else 15):
		e.text += k


## VR: "<  hole name  >" in place of the drop-down.
func _build_hole_stepper() -> Control:
	var r := HBoxContainer.new()
	r.name = "HoleStepper"
	r.add_theme_constant_override("separation", 6)
	var prev := UIStyle.button("<", 20, 44)
	prev.name = "HolePrev"
	prev.custom_minimum_size.x = 44
	prev.pressed.connect(step_hole.bind(-1))
	r.add_child(prev)
	_hole_label = UIStyle.label("", 16, UIStyle.TEXT, true)
	_hole_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hole_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hole_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r.add_child(_hole_label)
	var next := UIStyle.button(">", 20, 44)
	next.name = "HoleNext"
	next.custom_minimum_size.x = 44
	next.pressed.connect(step_hole.bind(1))
	r.add_child(next)
	step_hole(0)
	return r


## VR stepper: move the hole choice by `d` (wraps round).
func step_hole(d: int) -> void:
	var n := _hole_pick.item_count
	if n == 0:
		return
	_hole_pick.select(posmod(maxi(_hole_pick.selected, 0) + d, n))
	if _hole_label:
		_hole_label.text = _hole_pick.get_item_text(_hole_pick.selected)


## What the host can pick: a 9-hole run on each heart setting, random holes
## at each difficulty, then every hole file.
static func hole_choices() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mode in RunState.MODES:
		out.append({"label": "9-hole run: %s (%d hearts each)" % [RunState.MODE_NAMES[mode], RunState.MODES[mode]], "run": mode})
	# Campaign chapters (18 holes: 9 random, 9 handcrafted). The host's own
	# progress decides which are open.
	var chapters := ChapterDef.all()
	for i in chapters.size():
		if ChapterDef.is_unlocked(chapters, i):
			for mode in RunState.MODES:
				out.append({"label": "%s, 18 holes: %s" % [chapters[i].label(i + 1), RunState.MODE_NAMES[mode]],
						"run": mode, "chapter": chapters[i].path})
	for d in range(HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY + 1):
		out.append({"label": "Random hole, difficulty %d" % d, "difficulty": d})
	for e in preload("res://scripts/hole_menu.gd").list_holes():
		out.append({"label": "%s  (par %d)" % [e.hole.hole_name, e.hole.par], "path": e.path})
	return out


func _line(text: String, hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", 18)
	return e


func _row(title: String, field: Control) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	var l := UIStyle.label(title, 17, UIStyle.MUTED)
	l.custom_minimum_size = Vector2(80, 0)
	r.add_child(l)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(field)
	return r


func _set_status(t: String) -> void:
	if _status:
		_status.text = t


func _refresh() -> void:
	var connected := session.active
	_connect_box.visible = not connected
	for b in [_connect_box.find_child("HostButton", true, false), _connect_box.find_child("HostOnlineButton", true, false), _connect_box.find_child("JoinButton", true, false)]:
		if b:
			b.disabled = _busy
	var code := session.transport.join_code() if connected and session.transport else ""
	_code_label.text = "Room: %s" % code if code != "" else ""
	_code_label.visible = code != ""
	_name_edit.editable = not connected and not is_vr
	_room_box.visible = connected
	_host_box.visible = session.is_host()
	var lines: Array[String] = []
	for id in session.join_order:
		var tags := ""
		if id == 1:
			tags += "  (host)"
		if id == session.my_id():
			tags += "  (you)"
		lines.append("%s%s" % [session.player_name(id), tags])
	if connected and lines.is_empty():
		lines.append("Connecting...")
	_players_label.text = "\n".join(lines)
	if _start_button:
		_start_button.disabled = _starting
		_start_button.text = "Start (%d player%s)" % [session.join_order.size(), "" if session.join_order.size() == 1 else "s"]


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(NetSession.settings_path)
	cfg.set_value("net", "name", _name_edit.text.strip_edges())
	cfg.set_value("net", "address", _address_edit.text.strip_edges())
	cfg.set_value("net", "room", _room_edit.text.strip_edges())
	cfg.save(NetSession.settings_path)


func host_game(port: Variant = null) -> String:
	_save_settings()
	var err := session.host(port, _name_edit.text)
	_set_status(err if err != "" else "Hosting. Others can join this PC's IP address.")
	_refresh()
	return err


## Host online (EOS). Signs in and makes a room (the typed name or a random one), then shows its name.
func host_online() -> String:
	if _busy:
		return ""
	_save_settings()
	_busy = true
	_set_status("Going online...")
	_refresh()
	var err: String = await session.host_async(_room_edit.text, _name_edit.text)
	_busy = false
	_set_status(err if err != "" else "Online in room %s. Others join by typing that name." % session.transport.join_code())
	_refresh()
	return err


## Whether the join field holds an online room name rather than an IP address.
static func is_join_code(text: String) -> bool:
	return not text.contains(".") and not text.contains(":") and OnlineRooms.clean_code(text) != ""


## Join by IP (LAN) or by a 6-character room name (online).
func join_game() -> String:
	_save_settings()
	if is_join_code(_address_edit.text):
		if _busy:
			return ""
		_busy = true
		_set_status("Looking for room %s..." % OnlineRooms.clean_code(_address_edit.text))
		_refresh()
		var e: String = await session.join_async(_address_edit.text, _name_edit.text)
		_busy = false
		_set_status(e if e != "" else "Connecting to the host...")
		_refresh()
		return e
	var err := session.join(_address_edit.text, _name_edit.text)
	_set_status(err if err != "" else "Connecting to %s..." % _address_edit.text)
	_refresh()
	return err


## Host: build the picked hole and send everyone into it.
func start_game() -> void:
	if not session.is_host() or _starting:
		return
	var e: Dictionary = _holes[maxi(_hole_pick.selected, 0)]
	# Every match plays in rounds: everyone putts at once, then the hole's
	# enemies act (Casey's player phase / enemy phase).
	if e.has("run"):
		# A run: hearts carry across 9 holes that get harder. The RunDirector
		# makes each hole and starts its match (NetSession.start_match).
		_starting = true
		_refresh()
		_set_status("Building hole 1 of the run...")
		var entries: Array = []
		for id in session.join_order:
			entries.append({"id": id, "name": session.player_name(id)})
		var c: ChapterDef = ChapterDef.load_file(e.chapter) if e.has("chapter") else null
		await RunDirector.begin(get_tree(), e.run, entries, session, -1, RunState.LENGTH, c).start()
		_starting = false
		return
	var h: HoleData = null
	if e.has("difficulty"):
		_starting = true
		_refresh()
		_set_status("Building a difficulty %d hole..." % e.difficulty)
		var d: int = e.difficulty
		var seed := randi()
		var th := Thread.new()
		var opts := {"players": session.players.size()}   # co-op holes are made for the party
		th.start(func(): return HoleGenerator.generate(d, seed, HoleGenerator.DEFAULT_ATTEMPTS, -1.0, null, false, opts))
		while th.is_alive():
			await get_tree().process_frame
		h = th.wait_to_finish()
		_starting = false
	else:
		h = HoleData.load_json(e.path)
	if h == null:
		_set_status("That hole could not be made, try another.")
		_refresh()
		return
	session.start_match(h)


## Where Back goes: the hub sets itself here when it opens the lobby.
static var back_scene := ""


func back_to_menu() -> void:
	session.leave()
	get_tree().change_scene_to_file(back_scene if back_scene != "" else MENU_SCENE)


func _cmdline_shortcuts() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--name="):
			_name_edit.text = arg.trim_prefix("--name=")
		elif arg.begins_with("--room="):
			_room_edit.text = arg.trim_prefix("--room=").to_upper()
	if session.active:
		return
	for arg in OS.get_cmdline_user_args():
		if arg == "--host-online":
			host_online()
		elif arg == "--host" or arg.begins_with("--host="):
			host_game(int(arg.trim_prefix("--host=")) if arg.begins_with("--host=") else null)
		elif arg.begins_with("--join="):
			_address_edit.text = arg.trim_prefix("--join=")
			join_game()
