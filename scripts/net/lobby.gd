extends Control
## Multiplayer lobby. Online first: one 6-character room name, to host (blank
## = random) or to join. Hosting and joining by IP on the same network (LAN)
## is folded away under it (`show_lan`; Casey, 2026-12-26). Once in, everyone
## stands in the mead hall, and what the host picks there starts for the room
## (Casey, 2026-12-26; hub.gd, NetSession.play_run).
##
## VR (2026-12-02, so a headset player can play with a desktop player): the
## same panel floats in a VRMenuRoom and is used with the laser pointer. A
## keypad (digits, letters, dot) types into the room or address field, whichever
## was pointed at last (no keyboard in the headset). The name comes
## from the settings file (type it once on the desktop lobby; "VR player" if
## none was saved).
##
## Same-PC testing: run the game twice, host in one, join 127.0.0.1 in the
## other. Command line shortcuts for that: `-- --name=Casey --host` or
## `-- --name=Bob --join=127.0.0.1` (add `--desktop` with a headset plugged in).
## Online: `--host-online [--room=GOLF42]`, `--join=GOLF42 --eos-new-user`.
##
## The connection lives in NetSession, beside the scenes.

const MENU_SCENE := "res://menu.tscn"
const PANEL_SIZE := Vector2(520, 700)   # the VR board

var session: NetSession
var _name_edit: LineEdit
var _address_edit: LineEdit
## Online room name the host wants ("" = random).
var _room_edit: LineEdit
## VR keypad types into this field (the one last pointed at).
var _key_target: LineEdit
var _status: Label
var _lan_button: Button
var _lan_box: Control
var _online_box: Control
var _back_button: Button
var _actions: Array[Button] = []     # host and join, off while busy
var _busy := false   # an online host or join is signing in
var _tries := 0      # goes up when one is cancelled
## Tests set this to build the VR lobby without a headset.
static var force_vr := false
var is_vr := false
## VR only: the room, pointers and floating panel the lobby lives on.
var room: VRMenuRoom


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if NetSession.current(get_tree()) == null and Engine.get_process_frames() == 0:
		# Started as the first scene (godot res://lobby.tscn): the root is busy
		# adding us and refuses new children until the first frame.
		await get_tree().process_frame
	session = NetSession.instance(get_tree())
	session.joined.connect(_on_joined)
	session.failed.connect(func(reason): _set_status(reason); _refresh())
	session.ended.connect(func(reason): _set_status(reason); _refresh())
	is_vr = force_vr or _xr_available()
	_build()
	if NetSession.last_message != "":
		_set_status(NetSession.last_message)
		NetSession.last_message = ""
	_refresh()
	if session.in_room():
		session.go_to_hall.call_deferred()   # in a room already: it is in the hall
		return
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
	_status = UIStyle.label("", 15, UIStyle.TEXT, true)
	_status.visible = false
	col.add_child(_status)
	_back_button = UIStyle.button("Back to the main menu", 18, 40)
	_back_button.name = "BackButton"
	_back_button.pressed.connect(func():
		if _busy or session.active:
			cancel()
		else:
			back_to_menu())
	col.add_child(_back_button)
	if is_vr:
		col.add_child(UIStyle.label("Point and pull the trigger.  A brings this panel in front of you.", 13, UIStyle.MUTED, true))


## Your name, one room name to host or join online, and the
## same network (LAN) folded away under it (Casey, 2026-12-26).
func _build_connect(col: VBoxContainer) -> void:
	var cfg := ConfigFile.new()
	cfg.load(NetSession.settings_path)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 8)
	col.add_child(cbox)
	cbox.add_child(UIStyle.label("2 to %d players. You meet in the mead hall and the host picks what to play." % NetTransport.MAX_PLAYERS, 15, UIStyle.MUTED, true))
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


func _refresh() -> void:
	var waiting := _busy or session.active   # signing in, or waiting for the host's answer
	for b in _actions:
		b.disabled = waiting
	_back_button.text = "Cancel" if waiting else "Back to the main menu"


## The host let us in: to the hall with the others (or straight to the hole
## they are on, which the host sends next).
func _on_joined() -> void:
	if session.joined_match:
		_set_status("They are playing already. Joining them...")
	else:
		session.go_to_hall()


## Give up an attempt to host or join that is still under way.
func cancel() -> void:
	_tries += 1
	_busy = false
	session.leave()
	_set_status("Cancelled.")
	_refresh()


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
	_set_status(err)
	_refresh()
	if err == "":
		session.go_to_hall()
	return err


## Host online (EOS). Signs in and makes a room (the typed name or a random
## one), then goes to the hall, which shows its name.
func host_online() -> String:
	if _busy:
		return ""
	_save_settings()
	_busy = true
	_set_status("Going online...")
	_refresh()
	var tried := _tries
	var err: String = await session.host_async(_room_edit.text, _name_edit.text)
	if tried != _tries:
		return err   # cancelled meanwhile
	_busy = false
	_set_status(err)
	_refresh()
	if err == "":
		session.go_to_hall()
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
	var tried := _tries
	var err: String = await session.join_async(code, _name_edit.text)
	if tried != _tries:
		return err   # cancelled meanwhile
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
