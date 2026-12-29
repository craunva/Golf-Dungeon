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
## The backdrop room (`Scenery`), when the hole names one.
var scenery: Node3D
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
## Replays the last putt from another angle (PuttReplay; V on desktop).
var replay: PuttReplay
## The local player's own ghost body (desktop; null in VR).
var own_ghost: GhostAvatar
## Our own ghost only shows to cameras at least this far away (overhead,
## replays, the photo camera), so it never crowds the aim view. GUESS.
const OWN_GHOST_MIN_VIEW := 2.5
## Seconds from the cup rattle to the hole-finished stinger.
const HOLED_STINGER_DELAY := 0.55
## What the last hit sounded like (PuttSound.params), for tests.
var last_putt_sound := {}
## The hole's rules: hearts, rounds and its enemies (CombatPlay). Every hole
## has one (Casey, 2026-12-01: combat is part of the hole); in a match it is
## also the multiplayer glue (combat.session).
var combat: CombatPlay = null
## Solo setup passed to CombatPlay (tests): {enemies (overrides the hole's), hearts}.
var combat_options := {}
## A connected run (a chapter: every hole in one space, walked between) when
## this is one, else null. The scene then stays up for the whole run and
## move_to_hole() switches holes in place.
var chapter: ChapterLayout = null
## The chapter's built part (the hole being played, the next, walkways).
var stage: ChapterStage = null
## Which of the chapter's holes is being played.
var hole_index := 0
## No rules: no hearts, rounds or stroke limit, the ball is just putted (the
## hub's practice green, scripts/hub/hub.gd). Set before adding to the tree.
var practice := false
## One hole played with its chapter's course round it (the hole builder's
## Play with Course on): {course: id, xf: course space to this hole's space,
## pads: Course pads, others: the chapter's other holes placed in course space}.
var course_setup := {}
## Where the player starts on foot instead of at the ball (a floor point), and
## the way they face: the hub's spawn. INF = at the ball as on any hole.
var spawn_point := Vector3.INF
var spawn_dir := Vector3.FORWARD

## The hole at a glance, top left (desktop). VR shows the same card on the
## off-hand wrist (VRPlayer.wrist).
var hud_card: HoleCard
var help_button: Button
var help_panel: PanelContainer
var _help_label: KeyList
var _help_details: Label
var _help_scroll: ScrollContainer
const HELP_ROOM := 580.0   # px the open help may take under its button
## The end-of-run scoreboard (desktop), shown once a run is over.
var run_panel: Control


func _ready() -> void:
	GameMusic.ensure(get_tree())
	_find_chapter()
	hole = _load_hole()
	theme = HoleTheme.get_theme(chapter.theme_of(hole_index) if chapter else hole.theme)
	theme.build_environment(self, hole)
	MovingPart.restart_clock()   # moving parts start their cycles with the hole
	var built: Dictionary
	if chapter:
		stage = ChapterStage.new()
		stage.name = "Chapter"
		stage.layout = chapter
		stage.theme = theme
		stage.quiet = _between_holes
		var net := NetSession.current(get_tree())
		stage.guest = net != null and net.in_play() and not net.is_host()
		add_child(stage)
		built = stage.show_hole(hole_index)
	else:
		built = HoleBuilder.build(hole, self, theme)
		if not _add_course():
			scenery = Scenery.add(hole.scenery, hole, self)   # backdrop room, single holes only
	_hook_cup(built, hole_index)

	ball = GolfBall.new()
	ball.name = "Ball"
	add_child(ball)
	# Kill zone: anything that falls 2 m below the lowest floor is out. With a
	# backdrop the room floor is closer: out as the ball reaches it, so it never
	# sinks through the stone (the ball does not collide with scenery).
	ball.out_of_bounds_y = hole.min_floor_y() - 2.0
	if scenery:
		ball.out_of_bounds_y = Scenery.floor_y(hole) + HoleBuilder.BALL_RADIUS
	_scenery_kill_height()
	ball.cups = built.cups
	ball.pipes = built.pipes
	ball.traps = built.traps
	ball.snow = built.get("snow")
	ball.wind = built.get("wind")
	ball.place(start_point())
	ball.fell_out.connect(_on_ball_fell_out)
	ball.got_stuck.connect(_on_ball_stuck)
	ball.add_child(BallTrail.new())
	GameSound.attach(ball, self)

	is_vr = _try_start_xr()
	if is_vr:
		player = preload("res://scripts/vr_player.gd").new()
	else:
		player = preload("res://scripts/desktop_player.gd").new()
	player.name = "Player"
	player.set("game", self)
	add_child(player)

	# Our own ghost body (GhostAvatar): desktop only, seen from the third-person
	# cameras (aim, follow cam, replays), hidden while walking in first
	# person. VR never shows its own; others see ours through CombatPlay.
	if not is_vr:
		own_ghost = GhostAvatar.make(GhostLook.current(), GhostBall.COLORS[0])
		own_ghost.name = "OwnGhost"
		own_ghost.follow = player
		own_ghost.min_camera_distance = OWN_GHOST_MIN_VIEW
		own_ghost.add_to_group(GhostLook.GROUP)
		add_child(own_ghost)

	replay = PuttReplay.new()
	replay.game = self
	replay.ball = ball
	add_child(replay)

	var session := NetSession.current(get_tree())
	if practice:
		combat = null
	elif session and session.in_play() and hole_data == null:
		combat = CombatPlay.new()
		combat.session = session
	else:
		combat = CombatPlay.new()
		combat.solo_enemies = combat_options.get("enemies", null)
		combat.solo_hearts = int(combat_options.get("hearts", CombatRules.DEFAULT_HEARTS))
	_add_combat(built)
	if session and chapter:
		session.hole_moved.connect(move_to_hole)

	_build_hud()
	_refresh_hud()


## The course round a single hole (course_setup), with the other holes as
## models to look at. False when there is none.
func _add_course() -> bool:
	if course_setup.is_empty():
		return false
	var c := Course.instance(String(course_setup.course))
	if c == null:
		return false
	c.name = "Course"
	c.show_spots = false
	c.pads = course_setup.pads
	c.transform = course_setup.xf
	add_child(c)
	for h: HoleData in course_setup.others:
		var holder := Node3D.new()
		c.add_child(holder)
		HoleBuilder.build(h, holder, theme, {"preview": true})
		HoleBuilder.look_only(holder)
	return true


func _add_combat(built: Dictionary) -> void:
	if combat:
		combat.name = "Combat"
		combat.game = self
		combat.cutouts = built.enemies
		combat.pickups = built.get("pickups", {})
		combat.presents = built.get("presents", {})
		combat.doors = built.get("doors", {})
		combat.prank = built.get("prank", {})
		combat.seals = built.get("seals", [])
		combat.boss_flags = built.get("flags", [])
		combat.boss_board = built.get("boss")
		combat.eagle_board = built.get("eagle")
		combat.forge_board = built.get("forge")
		combat.boss_gates = built.get("held_gates", [])
		combat.beacons = built.get("beacons", [])
		add_child(combat)


func _hook_cup(built: Dictionary, index: int) -> void:
	# Every cup counts (a boss hole has one per phase; the ball's cup list
	# decides which it can drop into).
	var list: Array = built.get("cup_sensors", [])
	if list.is_empty() and built.cup_sensor:
		list = [built.cup_sensor]
	for sn in list:
		var sensor := sn as Area3D
		if not sensor.has_meta("hooked"):
			sensor.set_meta("hooked", true)
			sensor.body_entered.connect(_on_cup_body_entered.bind(index))


## A connected run: the chapter and which of its holes is on (solo: the
## director; co-op: the copy the host sent).
func _find_chapter() -> void:
	if hole_data:
		return
	var session := NetSession.current(get_tree())
	if session and session.in_play():
		if session.chapter and session.chapter.hole(session.chapter_index):
			chapter = session.chapter
			hole_index = session.chapter_index
		return
	var director := RunDirector.current(get_tree())
	if director and director.return_scene != "":
		return_scene = director.return_scene   # the chapter map's test play
	if director and director.session == null and director.chapter and director.chapter.hole(director.state.index):
		chapter = director.chapter
		hole_index = director.state.index


## Connected run: hole `i` is on now. Its ball waits on its tee, the hole
## and the next are built, and the player walks there (VR: on foot or A to
## jump; desktop: the camera walks the path). Nothing reloads.
func move_to_hole(i: int) -> void:
	if chapter == null or chapter.hole(i) == null or i == stage.active:
		return
	hole_index = i
	hole = chapter.hole(i)
	if replay:
		replay.clear()   # the last putt was on the hole behind
	# A chapter in two places (chapter 2: up from the reef onto the fleet):
	# the other place's sky and light, and the party is set down on the tee.
	var cut := chapter.theme_of(i) != theme.id
	if cut:
		_change_theme(chapter.theme_of(i))
	var built := stage.show_hole(i)
	_hook_cup(built, i)
	strokes = 0
	is_holed = false
	ball.set_puppet(false)
	ball.visible = true
	ball.out_of_bounds_y = hole.min_floor_y() - 2.0
	_scenery_kill_height()
	ball.cups = built.cups
	ball.pipes = built.pipes
	ball.traps = built.traps
	ball.snow = built.get("snow")
	ball.wind = built.get("wind")
	ball.place(hole.tee)
	MovingPart.restart_clock()
	var env := get_node_or_null("Environment") as WorldEnvironment
	if env and env.environment.fog_enabled:
		env.environment.fog_height = hole.min_floor_y() - 0.6
	if combat:
		var old := combat
		var session := old.session
		remove_child(old)
		old.queue_free()
		combat = CombatPlay.new()
		combat.session = session
		_add_combat(built)
	var no_walk := cut or chapter.connector_to(i).is_empty()   # (or no room was found for a walk to it)
	if no_walk and player and player.has_method("move_to_ball"):
		player.move_to_ball()   # VR: there is no way to walk it
	elif no_walk and player and player.has_method("end_walk"):
		player.end_walk()       # desktop: back to the ball's view
	elif player and player.has_method("walk_to_hole"):
		player.walk_to_hole(chapter.walk_points(i))
	_refresh_hud()


## The sky, fog and key light of another theme, mid-run.
func _change_theme(id: String) -> void:
	for n in ["Environment", "Moonlight", "Snowfall"]:
		var old := get_node_or_null(n)
		if old:
			remove_child(old)
			old.queue_free()
	theme = HoleTheme.get_theme(id)
	theme.build_environment(self, hole)
	if stage:
		stage.theme = theme


## Generated scenery (a mound or the surface) round a chapter hole: the ball
## is out as it reaches that floor, so it never sinks through it.
func _scenery_kill_height() -> void:
	if has_node("Course"):
		ball.out_of_bounds_y = hole.min_floor_y() - HoleBuilder.BASE_THICKNESS + HoleBuilder.BALL_RADIUS
	if stage == null:
		return
	var fy := stage.scenery_floor_y(hole_index)
	if not is_nan(fy):
		ball.out_of_bounds_y = maxf(ball.out_of_bounds_y, fy + HoleBuilder.BALL_RADIUS)


func _load_hole() -> HoleData:
	if hole_data:
		return hole_data
	if chapter:
		return chapter.hole(hole_index)
	var session := NetSession.current(get_tree())
	if session and session.in_play() and session.hole:
		return session.hole   # the host's hole, sent over the network
	var director := RunDirector.current(get_tree())
	if director and director.session == null and director.state.current_hole():
		return director.state.current_hole()   # a solo run's current hole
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
	if stage:
		stage.drop_behind()   # the party is on the new hole: the one behind goes
	ball.putt(direction, speed, max_speed)
	last_putt_sound = PuttSound.play(self, ball.global_position, minf(speed, max_speed))
	if combat:
		combat.on_local_putt(minf(speed, max_speed))
	stroke_taken.emit(strokes)
	_refresh_hud()
	return true


## The player (desktop camera or walker, VR headset) is within this of the
## ball: they have reached it (connected runs' walk-over timer).
const ARRIVE_RADIUS := 3.0


## Holed out, or still walking over to the tee: the stage may build a hole
## further on now (a few tens of ms), never while the player lines up a putt.
func _between_holes() -> bool:
	return is_holed or (strokes == 0 and hole_index > 0 and not player_near_ball())


func player_near_ball() -> bool:
	var cam := player.get("camera") as Node3D if player else null
	if cam == null or not cam.is_inside_tree():
		return false
	var d := cam.global_position - ball.global_position
	return Vector2(d.x, d.z).length() < ARRIVE_RADIUS and absf(d.y) < 2.5


func can_putt() -> bool:
	return not is_holed and ball.at_rest and not ball.puppet and not (replay and replay.playing) \
			and (combat == null or combat.can_putt())


## Our ball rests on the hole and only the round keeps us from putting
## (another golfer still putting, the enemy phase, or we already putted):
## the desktop club stands at the ball see-through instead of hiding.
func waiting_to_putt() -> bool:
	return not is_holed and ball.at_rest and not ball.puppet and not (replay and replay.playing) \
			and combat != null and not combat.can_putt()


## The ball's start: the tee, or the workshop's chosen spot.
func start_point() -> Vector3:
	return hole.tee if start_at == Vector3.INF else start_at


## The 9-hole run this hole belongs to (RunState), or null.
func run_state() -> RunState:
	return combat.run_state() if combat else null


func reset_hole() -> void:
	if (combat and combat.session) or run_state():
		return   # no resets in a match (the host keeps the score) or a run (a wipe ends it)
	strokes = 0
	is_holed = false
	ball.place(start_point())
	if combat:
		combat.restart()   # hearts full, enemies back up
	_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if is_vr or not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_M:
			back_to_menu()
		KEY_H, KEY_F1:
			show_help(help_panel != null and not help_panel.visible)


func back_to_menu() -> void:
	var s: NetSession = combat.session if combat else null
	var tree := get_tree()
	if s:
		s.leave()
		NetSession.last_message = "You left the game."
		VRFade.change(tree, func(): tree.change_scene_to_file(NetSession.LOBBY_SCENE))   # black in VR
		return
	RunDirector.stop(tree)   # leaving a solo run ends it
	var to := return_scene if return_scene != "" else MENU_SCENE
	VRFade.change(tree, func(): tree.change_scene_to_file(to))


func _on_cup_body_entered(body: Node, index := 0) -> void:
	if body != ball or is_holed or ball.puppet or index != hole_index:
		return
	# In a match only our own putt can hole the ball. Without this, taking the
	# ball back from another player's stream while it sat in the cup (they
	# holed out) counted as us holing, and we could never putt again.
	if combat and combat.session and not combat.is_shooting():
		return
	if combat:
		combat.on_holed()
	is_holed = true
	_holed_sounds()
	holed.emit(strokes)
	_refresh_hud()


## The ball rattles into the cup, then a short stinger by the score
## (none under par, nor on practice holes in the hub).
func _holed_sounds() -> void:
	GameSound.play(self, ball.global_position, "cup", -3.0)
	if hole == null or practice or hole.clear == "boss":
		return   # no par on a boss hole: no score stinger
	var which := GameSound.stinger_for(strokes, hole.par)
	if which == "":
		return
	get_tree().create_timer(HOLED_STINGER_DELAY).timeout.connect(func():
		if is_inside_tree():
			GameSound.play_flat(self, which, -4.0))


func _on_ball_fell_out() -> void:
	# Out of bounds: one-stroke penalty, ball goes back to where it was hit from.
	strokes += 1
	_refresh_hud()


## The ball got wedged and could not settle: it is back where it was hit
## from and the stroke does not count (Casey, 2026-12-13). CombatPlay takes
## it off the referee's count too.
func _on_ball_stuck() -> void:
	strokes = maxi(0, strokes - 1)
	_refresh_hud()


## Everything about the hole's state: the full scoreboard, enemies and news.
## The VR pause menu and the desktop help panel show this.
func score_text() -> String:
	var text := combat.status_text() if combat else glance_text()
	var run := run_state()
	if run:
		text += "\n\n" + run.scoreboard_text()
	return text


## Only what matters mid-putt (Casey, 2026-12-01: the HUD was overwhelming):
## hole, par and strokes, whose turn, hearts in combat, and the result.
## The tests and the help panel read it; the HUD itself shows hud_info().
func glance_text() -> String:
	if combat and combat.session:
		return combat.status_text(false)
	var text := _plain_glance()
	if combat:
		# Hearts on the same line; anything else (enemy phase, fell) below.
		var extra := combat.solo_glance().split("\n")
		text += "   " + extra[0]
		for i in range(1, extra.size()):
			text += "\n" + extra[i]
	return text


func _plain_glance() -> String:
	if is_holed and hole.clear == "boss":
		return "In the cup  %d %s" % [strokes, "stroke" if strokes == 1 else "strokes"]
	if is_holed:
		var diff := strokes - hole.par
		var names := {-2: "Eagle", -1: "Birdie", 0: "Par", 1: "Bogey", 2: "Double bogey"}
		var name: String = "Hole in one!" if strokes == 1 else names.get(diff, "+%d" % diff)
		return "%s  %d %s (par %d)" % [name, strokes, "stroke" if strokes == 1 else "strokes", hole.par]
	var run := run_state()
	# A boss hole has no par (Casey): strokes only, as on the scorecard.
	var par := "" if hole.clear == "boss" else "  Par %d" % hole.par
	if run:
		return "%s%s  Strokes: %d" % [run.header(), par, strokes]
	# No hole names in the game (Casey, 2026-12-20).
	return "%s  Strokes: %d" % [par.strip_edges(), strokes]


## What the hole card shows (desktop top left, VR wrist): hole number, par,
## strokes, hearts, what clears the hole and the few lines that matter now.
## Same facts as glance_text(), laid out for HoleCard.
func hud_info() -> Dictionary:
	var info := {"hole": "", "hole_sub": "", "par": -1 if hole.clear == "boss" else hole.par,
			"strokes": strokes, "hearts": "", "clear": "", "clear_kind": "", "lines": []}
	var run := run_state()
	if run:
		var i := mini(run.index, run.length - 1)
		info.hole = str(run.hole_number(i))
		if run.is_practice():
			info.hole_sub = "" if run.length == 1 else "(%d of %d)" % [i + 1, run.length]
		else:
			info.hole_sub = "of %d" % run.length
	var lines: Array = []
	var rules: CombatRules = combat.rules if combat else null
	if rules:
		var me: Dictionary = rules.player(combat.my_id()) if combat.session else (rules.players[0] if not rules.players.is_empty() else {})
		if not me.is_empty():
			info.hearts = CombatPlay.hearts_text(me.hearts, me.max_hearts)
			if combat.session:
				info.strokes = int(me.strokes)
		var left := rules.alive_enemies()
		var many := "%d left" % left
		match rules.clear:
			CombatRules.Clear.SEALED:
				if left > 0:
					info.clear = "Cup sealed: defeat all enemies (%s)" % many
					info.clear_kind = "sealed"
				elif not rules.is_finished():
					info.clear = "Cup open: hole out"
					info.clear_kind = "open"
			CombatRules.Clear.EITHER:
				if left > 0 and not rules.is_finished():
					info.clear = "Defeat all enemies or hole out (%s)" % many
					info.clear_kind = "either"
			CombatRules.Clear.BOSS:
				info.clear = combat.boss_line()
				info.clear_kind = "boss"
			_:
				if not rules.enemies.is_empty() and not rules.is_finished():
					info.clear = "Hole out to clear (defeating enemies won't)"
					info.clear_kind = "hole_out"
		var text := combat.status_text(false) if combat.session else combat.solo_glance()
		var skip := [info.hearts, info.clear, combat.boss_line()]
		if run and combat.session:
			skip.append(text.split("\n")[0])   # the run header: the card has the number
		for line in text.split("\n"):
			if line.is_empty() or line in skip or line.begins_with("Cup sealed"):
				continue
			lines.append(line)
	if is_holed and (combat == null or combat.session == null):
		lines.push_front(_plain_glance())
	info.lines = lines
	return info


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
	if combat and combat.session:
		help = NetSession.adapt_help(help)
	elif combat:
		help = help.replace("R  reset the ball", "R  restart the hole")
	return help


func _build_hud() -> void:
	# No text over the flag (Casey, 2026-12-20): desktop has the card top
	# left, VR the same card on the wrist.
	if is_vr:
		return
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_card = HoleCard.new()
	hud_card.position = Vector2(16, 12)
	layer.add_child(hud_card)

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
	help_button.add_to_group(CaptureKit.GROUP_DEV)   # clean capture mode fades it out
	layer.add_child(help_button)

	help_panel = UIStyle.frame(0.9)
	help_panel.anchor_left = 1.0
	help_panel.anchor_right = 1.0
	help_panel.offset_left = -580
	help_panel.offset_right = -12
	help_panel.offset_top = 58
	help_panel.custom_minimum_size = Vector2(568, 0)
	help_panel.visible = false
	help_panel.add_to_group(CaptureKit.GROUP_DEV)
	layer.add_child(help_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	help_panel.add_child(box)
	_help_details = UIStyle.label("", 16, UIStyle.TEXT, true)
	box.add_child(_help_details)
	box.add_child(UIStyle.heading("Controls", 22))
	_help_label = KeyList.new()
	_help_scroll = ScrollContainer.new()   # the hall has more controls than fit
	_help_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_help_scroll.add_child(_help_label)
	box.add_child(_help_scroll)
	if player and player.has_method("show_options"):
		var opts := UIStyle.button("Putting options (O)", 17, 36)
		opts.focus_mode = Control.FOCUS_NONE
		opts.pressed.connect(func():
			show_help(false)
			player.show_options(true))
		box.add_child(opts)


## The end-of-run scoreboard in the middle of the screen (desktop).
func show_run_scoreboard() -> void:
	var run := run_state()
	if run == null or hud_card == null:
		return
	if run_panel:
		run_panel.queue_free()
	run_panel = RunScoreboard.build(run, combat.run_next_line().split("  ", false, 1)[-1])
	run_panel.set_anchors_preset(Control.PRESET_CENTER)
	run_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	run_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	hud_card.get_parent().add_child(run_panel)


func show_help(on: bool) -> void:
	if help_panel == null:
		return
	help_panel.visible = on
	help_button.text = "x  Close help (H)" if on else "?  Help (H)"
	_refresh_hud()


func _refresh_hud() -> void:
	var run := run_state()
	var run_over := run != null and run.over and combat.run_hole_done()
	var info := hud_info()
	if hud_card:
		if is_holed and (combat == null or combat.session == null) and run == null and CaptureKit.clean_level == CaptureKit.Clean.OFF:
			(info.lines as Array).append("R: play again   M: hole menu")
		hud_card.show_info(info)
	if player and player.has_method("show_hud_info") and not practice:
		player.show_hud_info(info)
		if run_over:
			player.show_run_over(run, combat.run_next_line())
	if run_over and run_panel == null and hud_card:
		show_run_scoreboard()
	if _help_label and help_panel.visible:
		_help_details.text = help_details()
		_help_details.visible = not _help_details.text.is_empty()
		_help_label.text = controls_text()
		_fit_help()


## Give the list of controls the height it needs, up to HELP_ROOM for the
## whole panel. Twice: wrapped text only knows its height once it has a width.
func _fit_help() -> void:
	for i in 2:
		await get_tree().process_frame
		if not is_inside_tree() or not help_panel.visible:
			return
		var other := help_panel.get_combined_minimum_size().y - _help_scroll.get_combined_minimum_size().y
		_help_scroll.custom_minimum_size.y = minf(_help_label.get_combined_minimum_size().y, HELP_ROOM - other)
		help_panel.reset_size()
