extends Node3D
## Entry point. Builds the hole, spawns the ball, picks desktop or VR controls
## and keeps score.
##
## Run with `-- --desktop` to force desktop mode even with a headset connected,
## and `-- --hole=res://holes/crypt_sampler.json` (or a user:// path) to play
## another hole file.

const DEFAULT_HOLE := "res://holes/test_hole.json"
const MENU_SCENE := "res://menu.tscn"

signal stroke_taken(strokes: int)
signal holed(strokes: int)

var hole: HoleData
var theme: HoleTheme
## Set before adding to the tree to play a specific hole (tests, designer playtest).
var hole_path := ""
## Or a hole already in memory (a generated one). Wins over hole_path.
var hole_data: HoleData = null
## Scene to go back to instead of the hole menu (the workshop sets this when
## it plays a hole at life size).
var return_scene := ""
## Where the ball starts (and resets to) instead of the tee: the workshop's
## "play from here". INF = the tee.
var start_at := Vector3.INF
var ball: GolfBall
var strokes := 0
var is_holed := false
var is_vr := false
var player: Node
## What the last hit sounded like (PuttSound.params), for tests.
var last_putt_sound := {}
## Multiplayer glue when a match is on (NetSession.in_play), else null.
var net: NetPlay = null
## Combat glue (solo or in a match), else null. A combat match has this
## instead of `net`.
var combat: CombatPlay = null
## Solo: play this hole as a combat hole (hole menu's Combat toggle, or the
## `--combat` run argument). Matches take it from the lobby instead.
var combat_solo := false
## Solo combat setup passed to CombatPlay (tests): {seed, difficulty, enemies, hearts}.
var combat_options := {}

var _hud_label: Label
var _hud_3d: Label3D
var help_button: Button
var help_panel: PanelContainer
var _help_label: Label
var _help_details: Label


func _ready() -> void:
	hole = _load_hole()
	theme = HoleTheme.get_theme(hole.theme)
	theme.build_environment(self, hole)
	MovingPart.restart_clock()   # moving parts start their cycles with the hole
	var built := HoleBuilder.build(hole, self, theme)
	(built.cup_sensor as Area3D).body_entered.connect(_on_cup_body_entered)

	ball = GolfBall.new()
	ball.name = "Ball"
	add_child(ball)
	# Kill zone: anything that falls 2 m below the lowest floor is out.
	ball.out_of_bounds_y = hole.min_floor_y() - 2.0
	ball.cups = built.cups
	ball.place(start_point())
	ball.fell_out.connect(_on_ball_fell_out)

	is_vr = _try_start_xr()
	if is_vr:
		player = preload("res://scripts/vr_player.gd").new()
	else:
		player = preload("res://scripts/desktop_player.gd").new()
	player.name = "Player"
	player.set("game", self)
	add_child(player)

	var session := NetSession.current(get_tree())
	if session and session.in_play() and hole_data == null and session.combat_mode:
		combat = CombatPlay.new()
		combat.session = session
	elif session and session.in_play() and hole_data == null:
		net = NetPlay.new()
		net.name = "NetPlay"
		net.game = self
		net.session = session
		add_child(net)
	elif combat_solo or "--combat" in OS.get_cmdline_user_args():
		combat = CombatPlay.new()
		combat.solo_seed = int(combat_options.get("seed", -1))
		combat.solo_difficulty = int(combat_options.get("difficulty",
				hole.get_meta("generator").get("difficulty", 2) if hole.has_meta("generator") else 2))
		combat.solo_enemies = combat_options.get("enemies", [])
		combat.solo_hearts = int(combat_options.get("hearts", CombatRules.DEFAULT_HEARTS))
		combat.solo_clear = int(combat_options.get("clear", CombatRules.Clear.HOLE_OUT)) as CombatRules.Clear
	if combat:
		combat.name = "Combat"
		combat.game = self
		add_child(combat)

	_build_hud()
	_refresh_hud()


func _load_hole() -> HoleData:
	if hole_data:
		return hole_data
	var session := NetSession.current(get_tree())
	if session and session.in_play() and session.hole:
		return session.hole   # the host's hole, sent over the network
	var path := hole_path
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hole=") and path.is_empty():
			path = arg.trim_prefix("--hole=")
	if path.is_empty():
		path = DEFAULT_HOLE
	var h := HoleData.load_json(path)
	if h == null:
		push_error("Could not load %s, using the built-in test hole" % path)
		h = HoleData.test_hole()
	var report := HoleValidator.check(h, false)
	for e in report.errors:
		push_error("%s: %s" % [h.hole_name, e])
	return h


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
func take_putt(direction: Vector3, speed: float, max_speed := BallPhysics.MAX_PUTT_SPEED) -> bool:
	if not can_putt():
		return false
	strokes += 1
	ball.putt(direction, speed, max_speed)
	last_putt_sound = PuttSound.play(self, ball.global_position, minf(speed, max_speed))
	if net:
		net.on_local_putt(minf(speed, max_speed))
	if combat:
		combat.on_local_putt(minf(speed, max_speed))
	stroke_taken.emit(strokes)
	_refresh_hud()
	return true


func can_putt() -> bool:
	return not is_holed and ball.at_rest and not ball.puppet and (net == null or net.is_my_turn()) \
			and (combat == null or combat.can_putt())


## The ball's start: the tee, or the workshop's chosen spot.
func start_point() -> Vector3:
	return hole.tee if start_at == Vector3.INF else start_at


func reset_hole() -> void:
	if net or (combat and combat.session):
		return   # no resets in a match: the host keeps the score
	if combat:
		replay_combat()
		return
	strokes = 0
	is_holed = false
	ball.place(start_point())
	_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if is_vr or not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_M:
			back_to_menu()
		KEY_H, KEY_F1:
			show_help(help_panel != null and not help_panel.visible)


## Solo combat: play the hole again from the start (hearts full, new enemies'
## marks), the way a wipe restarts it.
func replay_combat() -> void:
	var again: Node = load("res://main.tscn").instantiate()
	again.hole_data = hole
	again.return_scene = return_scene
	again.start_at = start_at
	again.combat_solo = true
	again.combat_options = combat_options
	var tree := get_tree()
	tree.root.add_child(again)
	tree.current_scene = again
	queue_free()


func back_to_menu() -> void:
	var s: NetSession = net.session if net else (combat.session if combat else null)
	if s:
		s.leave()
		NetSession.last_message = "You left the game."
		get_tree().change_scene_to_file(NetSession.LOBBY_SCENE)
		return
	get_tree().change_scene_to_file(return_scene if return_scene != "" else MENU_SCENE)


func _on_cup_body_entered(body: Node) -> void:
	if body != ball or is_holed or ball.puppet:
		return
	# In a match only our own putt can hole the ball. Without this, taking the
	# ball back from another player's stream while it sat in the cup (they
	# holed out) counted as us holing, and we could never putt again.
	if net and not net.is_shooting():
		return
	if combat and not combat.is_shooting():
		return
	if net:
		net.on_holed()
	if combat:
		combat.on_holed()
	is_holed = true
	holed.emit(strokes)
	_refresh_hud()


func _on_ball_fell_out() -> void:
	# Out of bounds: one-stroke penalty, ball goes back to where it was hit from.
	strokes += 1
	_refresh_hud()


## Everything about the hole's state: the full scoreboard, enemies and news.
## The VR pause menu and the desktop help panel show this.
func score_text() -> String:
	if net:
		return net.status_text()
	if combat:
		return combat.status_text()
	return glance_text()


## Only what matters mid-putt (Casey, 2026-12-01: the HUD was overwhelming):
## hole, par and strokes, whose turn, hearts in combat, and the result.
## Shown on the desktop HUD and on the label over the cup (desktop and VR).
func glance_text() -> String:
	if net:
		return net.status_text(false)
	if combat:
		return combat.status_text(false)
	if is_holed:
		var diff := strokes - hole.par
		var names := {-2: "Eagle", -1: "Birdie", 0: "Par", 1: "Bogey", 2: "Double bogey"}
		var name: String = "Hole in one!" if strokes == 1 else names.get(diff, "+%d" % diff)
		return "%s  %d strokes (par %d)" % [name, strokes, hole.par]
	return "%s  Par %d  Strokes: %d" % [hole.hole_name, hole.par, strokes]


## The desktop help panel's text: the details left off the HUD, then the controls.
func help_panel_text() -> String:
	var details := help_details()
	return controls_text() if details.is_empty() else details + "\n\n" + controls_text()


## The lines of `score_text()` the HUD leaves out (scoreboard, enemies, news).
func help_details() -> String:
	var shown := glance_text().split("\n")
	var extra: Array[String] = []
	for line in score_text().split("\n"):
		if not line in shown:
			extra.append(line)
	return "\n".join(extra)


## The player's control help, adapted to a match or a combat hole.
func controls_text() -> String:
	var help: String = player.help_text() if player and player.has_method("help_text") else ""
	if net or (combat and combat.session):
		help = NetPlay.adapt_help(help)
	elif combat:
		help = help.replace("R  reset the ball", "R  restart the hole")
	return help


func _build_hud() -> void:
	# Floating text above the cup works in both modes; the 2D HUD is desktop only.
	_hud_3d = Label3D.new()
	_hud_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hud_3d.font_size = 48
	_hud_3d.pixel_size = 0.002
	_hud_3d.outline_size = 12
	_hud_3d.position = hole.cup + Vector3(0, 1.35, 0)
	add_child(_hud_3d)
	if is_vr:
		return
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud_label = Label.new()
	_hud_label.position = Vector2(16, 12)
	_hud_label.add_theme_font_size_override("font_size", 22)
	_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hud_label)

	# Help: a "?" button top right (and the H key) opens a panel with the
	# controls and the details the HUD leaves out.
	help_button = UIStyle.button("?  Help (H)", 18, 38)
	help_button.anchor_left = 1.0
	help_button.anchor_right = 1.0
	help_button.offset_left = -170
	help_button.offset_right = -12
	help_button.offset_top = 12
	help_button.offset_bottom = 50
	help_button.focus_mode = Control.FOCUS_NONE   # keys keep their game meaning
	help_button.pressed.connect(func(): show_help(not help_panel.visible))
	layer.add_child(help_button)

	help_panel = UIStyle.frame(0.9)
	help_panel.anchor_left = 1.0
	help_panel.anchor_right = 1.0
	help_panel.offset_left = -520
	help_panel.offset_right = -12
	help_panel.offset_top = 58
	help_panel.visible = false
	layer.add_child(help_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	help_panel.add_child(box)
	_help_details = UIStyle.label("", 17, UIStyle.TEXT, true)
	box.add_child(_help_details)
	box.add_child(UIStyle.label("Controls", 20, UIStyle.GOLD))
	_help_label = UIStyle.label("", 17, UIStyle.TEXT, true)
	box.add_child(_help_label)
	if player and player.has_method("show_options"):
		var opts := UIStyle.button("Putting options (O)", 17, 36)
		opts.focus_mode = Control.FOCUS_NONE
		opts.pressed.connect(func():
			show_help(false)
			player.show_options(true))
		box.add_child(opts)


func show_help(on: bool) -> void:
	if help_panel == null:
		return
	help_panel.visible = on
	help_button.text = "x  Close help (H)" if on else "?  Help (H)"
	_refresh_hud()


func _refresh_hud() -> void:
	if _hud_3d:
		_hud_3d.text = glance_text()
	if _hud_label:
		var text := glance_text()
		if is_holed and net == null and combat == null:
			text += "\nR: play again   M: hole menu"
		_hud_label.text = text
	if _help_label and help_panel.visible:
		_help_details.text = help_details()
		_help_details.visible = not _help_details.text.is_empty()
		_help_label.text = controls_text()
