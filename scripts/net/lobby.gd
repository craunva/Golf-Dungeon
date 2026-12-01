extends Control
## Multiplayer lobby (desktop). Host a game or join one by IP, see who is in,
## and (host) pick the hole and how to play it (turns, or a combat hole), then start.
##
## Same-PC testing: run the game twice, host in one, join 127.0.0.1 in the
## other. Command line shortcuts for that: `-- --name=Casey --host` or
## `-- --name=Bob --join=127.0.0.1` (add `--desktop` with a headset plugged in).
##
## The connection lives in NetSession, so coming back here after a hole keeps
## everyone connected.

const MENU_SCENE := "res://menu.tscn"
const SETTINGS := "user://settings.cfg"
## The host's "Play" choices: turn-based golf, or a co-op combat hole.
const MODES := [
	{"label": "Turns: farthest from the cup plays next", "order": TurnManager.Order.FARTHEST},
	{"label": "Turns: one each, in order", "order": TurnManager.Order.ROTATION},
	{"label": "Combat co-op: all putt, then enemies act (hole out)", "combat": true, "clear": CombatRules.Clear.HOLE_OUT},
	{"label": "Combat co-op: hole out or knock every enemy over", "combat": true, "clear": CombatRules.Clear.EITHER},
]

var session: NetSession
var _name_edit: LineEdit
var _address_edit: LineEdit
var _connect_box: Control
var _room_box: Control
var _host_box: Control
var _players_label: Label
var _status: Label
var _hole_pick: OptionButton
var _order_pick: OptionButton
var _start_button: Button
var _holes: Array[Dictionary] = []   # {label, path} or {label, difficulty}
var _starting := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	session = NetSession.instance(get_tree())
	session.players_changed.connect(_refresh)
	session.joined.connect(func(): _set_status("Joined. Waiting for the host to start."); _refresh())
	session.failed.connect(func(reason): _set_status(reason); _refresh())
	session.ended.connect(func(reason): _set_status(reason); _refresh())
	_build()
	if NetSession.last_message != "":
		_set_status(NetSession.last_message)
		NetSession.last_message = ""
	_refresh()
	_cmdline_shortcuts.call_deferred()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UIStyle.BG.darkened(0.4)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var panel := UIStyle.frame(0.95)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(560, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(UIStyle.label("Multiplayer", 34, UIStyle.GOLD))
	col.add_child(UIStyle.label("Play one hole together: take turns, or fight through a combat hole. Local network for now (Steam later).", 15, UIStyle.MUTED, true))

	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	_name_edit = _line(cfg.get_value("net", "name", "Player"), "Your name")
	col.add_child(_row("Name", _name_edit))

	# Not connected: host or join.
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 8)
	_connect_box = cbox
	col.add_child(cbox)
	var host_b := UIStyle.button("Host a game")
	host_b.name = "HostButton"
	host_b.pressed.connect(host_game)
	cbox.add_child(host_b)
	_address_edit = _line(cfg.get_value("net", "address", "127.0.0.1"), "Host's IP address")
	var join_b := UIStyle.button("Join")
	join_b.name = "JoinButton"
	join_b.custom_minimum_size = Vector2(110, 44)
	join_b.pressed.connect(join_game)
	var jrow := _row("Host IP", _address_edit)
	jrow.add_child(join_b)
	cbox.add_child(jrow)
	cbox.add_child(UIStyle.label("Same PC: join 127.0.0.1. Another PC: the host's local IP (ipconfig, IPv4 address).", 13, UIStyle.MUTED, true))

	# Connected: who is here.
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 8)
	_room_box = rbox
	col.add_child(rbox)
	rbox.add_child(UIStyle.label("Players", 20, UIStyle.GOLD))
	_players_label = UIStyle.label("", 18)
	rbox.add_child(_players_label)

	var hbox := VBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	_host_box = hbox
	rbox.add_child(hbox)
	_hole_pick = OptionButton.new()
	_hole_pick.add_theme_font_size_override("font_size", 17)
	for e in hole_choices():
		_holes.append(e)
		_hole_pick.add_item(e.label)
	hbox.add_child(_row("Hole", _hole_pick))
	_order_pick = OptionButton.new()
	_order_pick.add_theme_font_size_override("font_size", 17)
	for m in MODES:
		_order_pick.add_item(m.label)
	hbox.add_child(_row("Play", _order_pick))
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


## What the host can pick: random holes at each difficulty, then every hole file.
static func hole_choices() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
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
	_name_edit.editable = not connected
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
	cfg.load(SETTINGS)
	cfg.set_value("net", "name", _name_edit.text.strip_edges())
	cfg.set_value("net", "address", _address_edit.text.strip_edges())
	cfg.save(SETTINGS)


func host_game(port: Variant = null) -> String:
	_save_settings()
	var err := session.host(port, _name_edit.text)
	_set_status(err if err != "" else "Hosting. Others can join this PC's IP address.")
	_refresh()
	return err


func join_game() -> String:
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
	var mode: Dictionary = MODES[maxi(_order_pick.selected, 0)]
	session.combat_mode = mode.get("combat", false)
	session.order_mode = mode.get("order", TurnManager.Order.FARTHEST)
	session.combat_clear = mode.get("clear", CombatRules.Clear.HOLE_OUT)
	session.combat_difficulty = e.get("difficulty", 2)
	var h: HoleData = null
	if e.has("difficulty"):
		_starting = true
		_refresh()
		_set_status("Building a difficulty %d hole..." % e.difficulty)
		var d: int = e.difficulty
		var seed := randi()
		var th := Thread.new()
		th.start(func(): return HoleGenerator.generate(d, seed))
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


func back_to_menu() -> void:
	session.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


func _cmdline_shortcuts() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--name="):
			_name_edit.text = arg.trim_prefix("--name=")
	if session.active:
		return
	for arg in OS.get_cmdline_user_args():
		if arg == "--host" or arg.begins_with("--host="):
			host_game(int(arg.trim_prefix("--host=")) if arg.begins_with("--host=") else null)
		elif arg.begins_with("--join="):
			_address_edit.text = arg.trim_prefix("--join=")
			join_game()
