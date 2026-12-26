extends Control
## Multiplayer lobby. Online first: one 6-character room name, to host (blank
## = random) or to join. Hosting and joining by IP on the same network (LAN)
## is folded away under it (`show_lan`; Casey, 2026-12-26). In a room: its
## name, who is in, and (host) what to play, then start.
##
## VR (2026-12-02, so a headset player can play with a desktop player): the
## same panel floats in a VRMenuRoom and is used with the laser pointer. A
## keypad (digits, letters, dot) types into the room or address field, whichever
## was pointed at last (no keyboard in the headset),
## and what to play is two < > steppers instead of drop-downs. The name comes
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
const PANEL_SIZE := Vector2(520, 700)   # the VR board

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
## What can be played, by kind: hole_choices() has them all, `_holes` those of
## the kind picked (same order as _hole_pick).
const KINDS := {"run": "9-hole run", "chapter": "Campaign chapter, 18 holes", "random": "One random hole", "hole": "One hole from the list"}
var _all_holes: Array[Dictionary] = []
var _holes: Array[Dictionary] = []   # {label, run[, chapter]}, {label, difficulty} or {label, path}
var _kind_pick: OptionButton
var _kind_label: Label   # VR stepper's readout
var _lan_button: Button
var _lan_box: Control
var _online_box: Control
var _back_button: Button
var _actions: Array[Button] = []     # host and join, off while busy
var _code_row: Control
var _players_title: Label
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
		room = VRMenuRoom.create(PANEL_SIZE, 0.85)
		add_child(room)
		room.panel.set_ui(panel)
	else:
		add_child(MenuBackdrop.new())
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.custom_minimum_size = Vector2(560, 0)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(UIStyle.heading("Multiplayer", 34))
	_build_connect(col)
	_build_room(col)
	_status = UIStyle.label("", 15, UIStyle.TEXT, true)
	_status.visible = false
	col.add_child(_status)
	_back_button = UIStyle.button("Back to the main menu", 18, 40)
	_back_button.pressed.connect(back_to_menu)
	col.add_child(_back_button)
	if is_vr:
		col.add_child(UIStyle.label("Point and pull the trigger.  A brings this panel in front of you.", 13, UIStyle.MUTED, true))


## Not connected: your name, one room name to host or join online, and the
## same network (LAN) folded away under it (Casey, 2026-12-26).
func _build_connect(col: VBoxContainer) -> void:
	var cfg := ConfigFile.new()
	cfg.load(NetSession.settings_path)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 8)
	_connect_box = cbox
	col.add_child(cbox)
	cbox.add_child(UIStyle.label("2 to %d players. Everyone putts at once, then the enemies act." % NetTransport.MAX_PLAYERS, 15, UIStyle.MUTED, true))
	_name_edit = _line(cfg.get_value("net", "name", "VR player" if is_vr else "Player"), "Your name")
	_name_edit.editable = not is_vr   # no keyboard in the headset
	cbox.add_child(_row("Your name", _name_edit))

	# Rooms joined by name used to be typed in the address field.
	var room_name: String = cfg.get_value("net", "room", "")
	var address: String = cfg.get_value("net", "address", "127.0.0.1")
	if is_join_code(address):
		if room_name == "":
			room_name = OnlineRooms.clean_code(address)
		address = "127.0.0.1"
	var online := VBoxContainer.new()
	online.add_theme_constant_override("separation", 8)
	_online_box = online
	cbox.add_child(online)
	online.add_child(UIStyle.title("Play online", 22))
	_room_edit = _line(room_name, "%d letters or numbers" % OnlineRooms.CODE_LENGTH)
	_room_edit.name = "RoomEdit"
	_room_edit.max_length = OnlineRooms.CODE_LENGTH
	_room_edit.text_changed.connect(func(t):
		var c := _room_edit.caret_column
		_room_edit.text = t.to_upper()
		_room_edit.caret_column = c)
	_room_edit.text_submitted.connect(func(_t): join_online())
	online.add_child(_row("Room name", _room_edit))
	online.add_child(_pair(_action("HostOnlineButton", "Host this room", host_online, true), _action("JoinOnlineButton", "Join this room", join_online)))
	online.add_child(UIStyle.label("The host picks the name and friends type the same one. Leave it empty to host with a random name.", 13, UIStyle.MUTED, true))

	_lan_button = UIStyle.button("", 15, 32)
	_lan_button.name = "LanButton"
	_lan_button.add_theme_color_override("font_color", UIStyle.MUTED)
	_lan_button.pressed.connect(func(): show_lan(not _lan_box.visible))
	cbox.add_child(_lan_button)
	var lan := VBoxContainer.new()
	lan.add_theme_constant_override("separation", 8)
	_lan_box = lan
	cbox.add_child(lan)
	_address_edit = _line(address, "Such as 192.168.1.20")
	_address_edit.name = "AddressEdit"
	_address_edit.text_submitted.connect(func(_t): join_game())
	lan.add_child(_row("Host's IP", _address_edit))
	lan.add_child(_pair(_action("HostButton", "Host on this network", host_game), _action("JoinButton", "Join this IP", join_game)))
	_key_target = _room_edit
	if is_vr:
		for e in [_room_edit, _address_edit]:
			e.focus_entered.connect(func(): _key_target = e)
			e.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed:
					_key_target = e)
		cbox.add_child(_build_keypad())
	show_lan(false)


## Fold the same-network part out or away. The VR keypad follows, and the
## board has room for only one of the two.
func show_lan(on: bool) -> void:
	_lan_box.visible = on
	_online_box.visible = not (on and is_vr)
	_lan_button.text = "%s  Same network (LAN), without the internet" % ["▼" if on else "▶"]
	_key_target = _address_edit if on else _room_edit


## Connected: the room's name, who is here, and (host) what to play.
func _build_room(col: VBoxContainer) -> void:
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 10)
	_room_box = rbox
	col.add_child(rbox)
	var code_row := HBoxContainer.new()
	_code_row = code_row
	rbox.add_child(code_row)
	_code_label = UIStyle.label("", 26, UIStyle.GOLD)   # plain letters: O and 0 must not mix
	_code_label.name = "JoinCode"
	_code_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(_code_label)
	if not is_vr:
		var copy := UIStyle.button("Copy", 15, 34)
		copy.name = "CopyButton"
		copy.pressed.connect(func(): DisplayServer.clipboard_set(join_text()); _set_status("Copied %s." % join_text()))
		code_row.add_child(copy)
	var card := UIStyle.paper()
	rbox.add_child(card)
	var names := VBoxContainer.new()
	card.add_child(names)
	_players_title = UIStyle.title("", 18, UIStyle.INK_MUTED)
	names.add_child(_players_title)
	_players_label = UIStyle.label("", 18, UIStyle.INK)
	names.add_child(_players_label)

	var hbox := VBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	_host_box = hbox
	rbox.add_child(hbox)
	_all_holes = hole_choices()
	_kind_pick = OptionButton.new()
	_hole_pick = OptionButton.new()
	for pick: OptionButton in [_kind_pick, _hole_pick]:
		pick.add_theme_font_size_override("font_size", 17)
		pick.fit_to_longest_item = false
		pick.clip_text = true
	for k in KINDS:
		_kind_pick.add_item(KINDS[k])
	_kind_pick.item_selected.connect(func(i): show_kind(KINDS.keys()[i]))
	if is_vr:
		# A drop-down's popup is awkward with a laser: step through instead.
		for pick: OptionButton in [_kind_pick, _hole_pick]:
			pick.visible = false
			hbox.add_child(pick)
		_kind_label = UIStyle.label("", 16, UIStyle.TEXT, true)
		_hole_label = UIStyle.label("", 16, UIStyle.TEXT, true)
		hbox.add_child(_stepper("Kind", _kind_label, step_kind))
		hbox.add_child(_stepper("Hole", _hole_label, step_hole))
	else:
		hbox.add_child(_row("Play", _kind_pick))
		hbox.add_child(_row("Which", _hole_pick))
	show_kind("run")

	_start_button = UIStyle.button("Start", 22, 50, true)
	_start_button.name = "StartButton"
	_start_button.pressed.connect(start_game)
	hbox.add_child(_start_button)
	var leave := UIStyle.button("Leave the room", 18, 40)
	leave.name = "LeaveButton"
	leave.pressed.connect(func(): session.leave(); _set_status("You left the room."); _refresh())
	rbox.add_child(leave)


func _action(node_name: String, text: String, cb: Callable, primary := false) -> Button:
	var b := UIStyle.button(text, 19, 46, primary)
	b.name = node_name
	b.pressed.connect(cb)
	_actions.append(b)
	return b


func _pair(a: Control, b: Control) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	for c in [a, b]:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(c)
	return r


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
	var e := _key_target
	if k == "Del":
		e.text = e.text.left(-1)
	elif e.text.length() < (OnlineRooms.CODE_LENGTH if e == _room_edit else 15):
		e.text += k


## VR: "<  readout  >" in place of a drop-down. Its buttons are named
## `what`Prev and `what`Next.
func _stepper(what: String, readout: Label, step: Callable) -> Control:
	var r := HBoxContainer.new()
	r.name = what + "Stepper"
	r.add_theme_constant_override("separation", 6)
	for d: int in [-1, 1]:
		var b := UIStyle.button("<" if d < 0 else ">", 20, 44)
		b.name = what + ("Prev" if d < 0 else "Next")
		b.custom_minimum_size.x = 44
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(step.bind(d))
		r.add_child(b)
		if d < 0:
			readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			r.add_child(readout)
	return r


## VR stepper: move the hole choice by `d` (wraps round).
func step_hole(d: int) -> void:
	var n := _hole_pick.item_count
	if n == 0:
		return
	_hole_pick.select(posmod(maxi(_hole_pick.selected, 0) + d, n))
	if _hole_label:
		_hole_label.text = _hole_pick.get_item_text(_hole_pick.selected)


func step_kind(d: int) -> void:
	show_kind(KINDS.keys()[posmod(_kind_pick.selected + d, KINDS.size())])


## List only one kind of thing to play (a key of KINDS).
func show_kind(kind: String) -> void:
	_kind_pick.select(KINDS.keys().find(kind))
	if _kind_label:
		_kind_label.text = KINDS[kind]
	_holes.assign(_all_holes.filter(func(e): return kind_of(e) == kind))
	_hole_pick.clear()
	for e in _holes:
		_hole_pick.add_item(e.label)
	step_hole(0)


static func kind_of(e: Dictionary) -> String:
	if e.has("chapter"):
		return "chapter"
	if e.has("run"):
		return "run"
	return "random" if e.has("difficulty") else "hole"


## What the host can pick: a 9-hole run on each heart setting, random holes
## at each difficulty, then every hole file.
static func hole_choices() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mode in RunState.MODES:
		out.append({"label": "%s (%d hearts each)" % [RunState.MODE_NAMES[mode], RunState.MODES[mode]], "run": mode})
	# Campaign chapters (18 holes: 9 random, 9 handcrafted). The host's own
	# progress decides which are open.
	var chapters := ChapterDef.all()
	for i in chapters.size():
		if ChapterDef.is_unlocked(chapters, i):
			for mode in RunState.MODES:
				out.append({"label": "%s, %s" % [chapters[i].label(i + 1), RunState.MODE_NAMES[mode]],
						"run": mode, "chapter": chapters[i].path})
	for d in range(HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY + 1):
		out.append({"label": "Difficulty %d" % d, "difficulty": d})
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
	l.custom_minimum_size = Vector2(108, 0)
	r.add_child(l)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(field)
	return r


func _set_status(t: String) -> void:
	if _status:
		_status.text = t
		_status.visible = t != ""


## What others type to get in: the room's name, or this PC's address on the
## network ("" for a guest on the network, who can't pass it on).
func join_text() -> String:
	if not session.active or session.transport == null:
		return ""
	var code := session.transport.join_code()
	if code != "" or not session.is_host():
		return code
	return lan_address(IP.get_local_addresses())


## This PC's address on the home network, picked from all it has: 192.168
## ones first (10. and 172. are more often a VPN's or a virtual machine's).
static func lan_address(all: PackedStringArray) -> String:
	for start in ["192.168.", "10.", "172."]:
		for a in all:
			if a.begins_with(start) and (start != "172." or int(a.get_slice(".", 1)) in range(16, 32)):
				return a
	return ""


func _refresh() -> void:
	var connected := session.active
	_connect_box.visible = not connected
	_back_button.visible = not connected   # in a room, Leave comes first
	for b in _actions:
		b.disabled = _busy
	var online := connected and session.transport and session.transport.join_code() != ""
	var code := join_text()
	_code_label.text = ("Room %s" if online else "IP %s") % code
	_code_row.visible = code != ""
	_room_box.visible = connected
	_host_box.visible = session.is_host()
	var lines: Array[String] = []
	for id in session.join_order:
		var tags: Array[String] = []
		if id == 1:
			tags.append("host")
		if id == session.my_id():
			tags.append("you")
		lines.append(session.player_name(id) + ("" if tags.is_empty() else "  (%s)" % ", ".join(tags)))
	if connected and lines.is_empty():
		lines.append("Connecting...")
	_players_label.text = "\n".join(lines)
	_players_title.text = "Players  %d of %d" % [session.join_order.size(), NetTransport.MAX_PLAYERS]
	_start_button.disabled = _starting
	_start_button.text = "Building the hole..." if _starting else "Start"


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
	_set_status(err if err != "" else "Friends on your network open Same network and type the IP above. Windows may ask to let the game through.")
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
	_set_status(err if err != "" else "You are online. Friends join by typing the room name above.")
	_refresh()
	return err


## Whether `text` is an online room name rather than an IP address (--join=).
static func is_join_code(text: String) -> bool:
	return not text.contains(".") and not text.contains(":") and OnlineRooms.clean_code(text) != ""


## Join the online room typed in the room field.
func join_online() -> String:
	if _busy:
		return ""
	var code := OnlineRooms.clean_code(_room_edit.text)
	if code == "":
		var why := "Type the room's name first: %d letters or numbers, from the host." % OnlineRooms.CODE_LENGTH
		_set_status(why)
		return why
	_save_settings()
	_busy = true
	_set_status("Looking for room %s..." % code)
	_refresh()
	var err: String = await session.join_async(code, _name_edit.text)
	_busy = false
	_set_status(err if err != "" else "Connecting to the host...")
	_refresh()
	return err


## Join by IP address (same network).
func join_game() -> String:
	if _busy:
		return ""
	_save_settings()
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
			var to := arg.trim_prefix("--join=")
			if is_join_code(to):
				_room_edit.text = OnlineRooms.clean_code(to)
				join_online()
			else:
				_address_edit.text = to
				join_game()
