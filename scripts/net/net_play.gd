class_name NetPlay
extends Node
## Multiplayer inside a hole. main.gd adds one when a match is on; it ties the
## game (ball, player, HUD) to the NetSession.
##
## There is one real GolfBall on every machine: the ball of whoever's turn it
## is. On the shooter's machine it runs normal physics, the shooter's stream
## goes out about 30 times a second, and when it stops the shooter reports
## the spot to the host. Everywhere else it is a puppet that replays the
## stream a tenth of a second behind (so there are always two samples to
## blend between). Everyone else's resting ball is a see-through ghost with
## their name; balls pass through each other (design doc).

## Ball samples per second from the shooter.
const SEND_RATE := 30.0
## Club poses per second (the club is each player's avatar).
const CLUB_RATE := 30.0   # 30 since VR cross-play: a VR swing is over in a few tenths of a second
## Watchers show the ball this far behind the newest sample.
const INTERP_DELAY := 0.1
## A holed ball keeps streaming this long so others see it drop.
const HOLED_LINGER := 0.8
## A shot that never settles is reported where it is after this long.
const SHOT_TIMEOUT := 40.0
## Player colours in join order (ghost balls and names).
const COLORS := [Color(0.95, 0.75, 0.25), Color(0.35, 0.75, 1.0), Color(0.95, 0.4, 0.45), Color(0.5, 0.9, 0.45)]

var game: Node          # main.gd
var session: NetSession
## Latest copy of the host's turn state.
var turns: TurnManager
## Tests: how many ball samples this machine has replayed.
var samples_received := 0

var _shooting := false
var _awaiting := false     # our report is sent, waiting for the host's next state
var _shot_no := 0
var _penalties := 0
var _holed_t := -1.0
var _shot_t := 0.0
var _send_acc := 0.0
var _club_acc := 0.0
var _clock := 0.0
var _watching := false
var _last_shot := -1
var _samples: Array = []   # [shooter time, pos, rot]
var _sample_offset := 0.0  # local clock - shooter clock, set by a shot's first sample
var _ghosts := {}          # id -> Node3D
var _clubs := {}           # id -> {node, target}


func _ready() -> void:
	session.state_changed.connect(apply_state)
	session.ball_sample.connect(_on_sample)
	session.shot_started.connect(_on_shot_started)
	session.club_pose.connect(_on_club)
	game.ball.came_to_rest.connect(_on_rest)
	game.ball.fell_out.connect(func():
		if _shooting:
			_penalties += 1)
	# A stuck ball went back where it was hit from: the stroke is refunded
	# (penalties -1 cancels the stroke itself; the turn moves on).
	game.ball.got_stuck.connect(func():
		if _shooting and _holed_t < 0.0:
			_penalties -= 1
			_finish(false))
	# Near-miss slow motion would desync what everyone sees.
	if "slowmo_allowed" in game.player:
		game.player.slowmo_allowed = false
	game.ball.set_puppet(true)   # nobody's turn until the host says so
	if not session.state.is_empty():
		apply_state(session.state)
	session.report_loaded()


func my_id() -> int:
	return session.my_id()


## True when this machine may putt now.
func is_my_turn() -> bool:
	return turns != null and turns.is_turn(my_id()) and not _shooting and not _awaiting


func is_shooting() -> bool:
	return _shooting


## main.take_putt calls this right after hitting our ball.
func on_local_putt(speed: float) -> void:
	_shooting = true
	_shot_no = turns.shot
	_penalties = 0
	_holed_t = -1.0
	_shot_t = 0.0
	_send_acc = 0.0
	session.send_shot_start(_shot_no, speed)


## main.gd: our ball dropped into the cup.
func on_holed() -> void:
	if _shooting and _holed_t < 0.0:
		_holed_t = 0.0


func _on_rest() -> void:
	if _shooting and _holed_t < 0.0:
		_finish(false)


func _finish(holed: bool) -> void:
	_shooting = false
	_awaiting = true
	var ball: GolfBall = game.ball
	session.send_ball(_clock, ball.global_position, ball.quaternion, ball.in_pipe())
	var pos: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	session.report_shot(_shot_no, pos, holed, _penalties)


func _physics_process(delta: float) -> void:
	_clock += delta
	if not session.active:
		return
	var ball: GolfBall = game.ball
	if _shooting:
		_shot_t += delta
		_send_acc += delta
		if _send_acc >= 1.0 / SEND_RATE:
			_send_acc = 0.0
			session.send_ball(_clock, ball.global_position, ball.quaternion, ball.in_pipe())
		if _holed_t >= 0.0:
			_holed_t += delta
			if _holed_t >= HOLED_LINGER:
				_finish(true)
		elif _shot_t > SHOT_TIMEOUT:
			_finish(false)
	_club_acc += delta
	if _club_acc >= 1.0 / CLUB_RATE:
		_club_acc = 0.0
		var club: Node3D = game.player.club_node() if game.player and game.player.has_method("club_node") else null
		if club and club.is_inside_tree():
			session.send_club(club)


func _process(delta: float) -> void:
	var ball: GolfBall = game.ball
	if ball.puppet and _samples.size() > 0:
		_replay(ball)
	for id in _clubs:
		var c: Dictionary = _clubs[id]
		var n: Node3D = c.node
		n.global_transform = n.global_transform.interpolate_with(c.target, 1.0 - exp(-20.0 * delta))


## Put the puppet ball where the stream had it INTERP_DELAY ago.
func _replay(ball: GolfBall) -> void:
	var t: float = _clock - _sample_offset - INTERP_DELAY
	var last: Array = _samples[-1]
	if t >= last[0] or _samples.size() == 1:
		ball.show_at(last[1], last[2], Vector3.ZERO)
		ball.visible = not last[3]
		return
	var i := _samples.size() - 2
	while i > 0 and _samples[i][0] > t:
		i -= 1
	var a: Array = _samples[i]
	var b: Array = _samples[i + 1]
	var span: float = maxf(b[0] - a[0], 1e-4)
	var k := clampf((t - a[0]) / span, 0.0, 1.0)
	var pa: Vector3 = a[1]
	var pb: Vector3 = b[1]
	var ra: Quaternion = a[2]
	var rb: Quaternion = b[2]
	if a[3] or b[3]:
		# In or out of a hidden pipe: no sliding between the mouth and the
		# exit; hidden until the ball is out.
		var at: Array = b if k >= 1.0 else a
		ball.show_at(at[1], at[2], Vector3.ZERO)
		ball.visible = not at[3]
		return
	ball.visible = true
	ball.show_at(pa.lerp(pb, k), ra.slerp(rb, k), (pb - pa) / span)


func _on_sample(id: int, t: float, pos: Vector3, rot: Quaternion, hidden := false) -> void:
	if id == my_id() or turns == null or turns.current != id:
		return
	if _samples.is_empty():
		_sample_offset = _clock - t
	elif t <= _samples[-1][0]:
		return
	_samples.append([t, pos, rot, hidden])
	samples_received += 1
	if _samples.size() > 90:
		_samples.remove_at(0)


func _on_shot_started(id: int, _shot: int, speed: float) -> void:
	if id == my_id():
		return
	_watching = true
	_samples.clear()
	var ball: GolfBall = game.ball
	game.last_putt_sound = PuttSound.play(game, ball.global_position, speed)
	var p := turns.player(id)
	game.stroke_taken.emit(int(p.get("strokes", 0)) + 1)


## New state from the host.
func apply_state(d: Dictionary) -> void:
	turns = TurnManager.from_dict(d)
	if turns.shot != _last_shot:
		_new_turn()
	_update_ghosts()
	_update_clubs()
	game._refresh_hud()


func _new_turn() -> void:
	_last_shot = turns.shot
	_awaiting = false
	var ball: GolfBall = game.ball
	if _watching:
		_watching = false
		ball.came_to_rest.emit()   # ends the watcher's follow camera
	_samples.clear()
	game.is_holed = false
	if turns.phase != TurnManager.PHASE_PLAY:
		ball.set_puppet(true)
		ball.place(turns.cup)   # the camera settles on the cup for the scoreboard
		ball.visible = false
		return
	ball.visible = true
	var p := turns.player(turns.current)
	# Move it first, then hand it to physics, so it never wakes up in the cup
	# the last player holed into.
	ball.place(p.pos)
	ball.set_puppet(turns.current != my_id())


func _color(id: int) -> Color:
	for i in turns.players.size():
		if turns.players[i].id == id:
			return COLORS[i % COLORS.size()]
	return Color.WHITE


func _update_ghosts() -> void:
	var want := {}
	for p in turns.players:
		if turns.phase == TurnManager.PHASE_PLAY and p.id != turns.current and turns.is_playing(p):
			want[p.id] = p
	for id in _ghosts.keys():
		if not want.has(id):
			_ghosts[id].queue_free()
			_ghosts.erase(id)
	for id in want:
		if not _ghosts.has(id):
			_ghosts[id] = make_ghost(want[id].name, _color(id))
			game.add_child(_ghosts[id])
		(_ghosts[id] as Node3D).global_position = (want[id].pos as Vector3) + Vector3(0, GolfBall.RADIUS, 0)


func ghost_count() -> int:
	return _ghosts.size()


## A see-through ball in a player's colour with their name over it.
static func make_ghost(player_name: String, color: Color, alpha := 0.45) -> Node3D:
	var root := Node3D.new()
	root.name = "Ghost_" + player_name.validate_node_name()
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = GolfBall.RADIUS
	mesh.height = GolfBall.RADIUS * 2
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color, alpha)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.4
	mi.material_override = mat
	root.add_child(mi)
	var label := Label3D.new()
	label.text = player_name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 28
	label.fixed_size = true        # readable from across the hole
	label.pixel_size = 0.0012
	label.outline_size = 8
	label.no_depth_test = true
	label.modulate = color
	label.position = Vector3(0, 0.18, 0)
	root.add_child(label)
	return root


func _on_club(id: int, xf: Transform3D, shown: bool, length: float = PutterModel.LENGTH) -> void:
	if id == my_id() or turns == null or turns.player(id).is_empty():
		return
	if not _clubs.has(id):
		var n := PutterModel.build()
		n.name = "Club_%d" % id
		game.add_child(n)
		n.global_transform = xf
		_clubs[id] = {"node": n, "target": xf}
	_clubs[id].target = xf
	(_clubs[id].node as Node3D).visible = shown
	PutterModel.set_length(_clubs[id].node, clampf(length, 0.3, 2.0))


func _update_clubs() -> void:
	for id in _clubs.keys():
		if turns.player(id).is_empty() or turns.player(id).gone:
			_clubs[id].node.queue_free()
			_clubs.erase(id)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER) \
			and session.is_host() and turns and turns.is_finished():
		session.back_to_lobby()


## The HUD text in a match: whose turn, then everyone's strokes. With `full`
## false (the at-a-glance HUD) only whose turn it is, until the hole is
## finished, when the whole scoreboard shows.
func status_text(full := true) -> String:
	if turns == null or turns.phase == TurnManager.PHASE_WAITING:
		return "Waiting for everyone to load the hole..."
	var lines: Array[String] = []
	if turns.is_finished():
		lines.append("Hole finished!  Par %d" % turns.par)
	elif turns.current == my_id():
		lines.append("Your turn  (stroke %d, par %d)" % [int(turns.player(my_id()).strokes) + 1, turns.par])
	else:
		lines.append("%s's turn  (par %d)" % [turns.player(turns.current).get("name", "?"), turns.par])
	if not full and not turns.is_finished():
		return lines[0]
	for p in turns.players:
		var note := ""
		if p.holed:
			note = "  holed"
		elif p.picked_up:
			note = "  picked up"
		elif p.gone:
			note = "  left"
		var mark := "> " if p.id == turns.current else "   "
		var you := " (you)" if p.id == my_id() else ""
		lines.append("%s%s%s: %d%s" % [mark, p.name, you, p.strokes, note])
	if turns.is_finished():
		lines.append("Enter: back to the lobby" if session.is_host() else "Waiting for the host.")
	return "\n".join(lines)


## The player's control help with the single-player-only keys swapped out.
static func adapt_help(help: String) -> String:
	return help.replace("R  reset the ball\n", "").replace("M  hole menu", "M  leave the game")
