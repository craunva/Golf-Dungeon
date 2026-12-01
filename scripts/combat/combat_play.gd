class_name CombatPlay
extends Node
## The rules of every hole inside main.tscn, solo or in a LAN match (combat
## design doc): hearts, rounds, and the hole's enemies if it has any. Casey
## (2026-12-01): combat is built into holes, not switched on; hearts are
## always there (stroking out costs one), and a hole without enemies plays
## like plain minigolf (the next round starts the moment the ball stops).
## main.gd adds one to every hole; it ties the game (ball, player, HUD) to
## the rules.
##
## Who decides what:
##   - The referee (CombatReferee holding CombatRules) keeps hearts, strokes,
##     enemies and the phases. In a match it runs on the host (NetSession) and
##     everyone gets its state; in solo this node owns one.
##   - Every golfer putts their own real ball at the same time in the player
##     phase. Each machine simulates only its own ball (physics is not the same
##     on two machines), streams it to the others, and reports where it
##     stopped, whether it holed, how often it fell and which cutouts it
##     knocked over. Other golfers' balls are coloured puppets replaying their
##     streams a tenth of a second behind.
##   - Enemies never move a rolling ball: they only check resting balls, in
##     the enemy phase, so nothing about the hit itself needs syncing.

const SEND_RATE := 30.0
const CLUB_RATE := 15.0
const INTERP_DELAY := 0.1
const HOLED_LINGER := 0.8
const SHOT_TIMEOUT := 40.0
const HEART := "♥"
const NO_HEART := "♡"

signal state_applied

var game: Node            # main.gd
## The match connection, or null in solo.
var session: NetSession
## Latest copy of the referee's state.
var rules: CombatRules
## Solo: our own referee.
var referee: CombatReferee
## Solo setup (tests may change them before adding the node).
var solo_hearts := CombatRules.DEFAULT_HEARTS
## Tests: an enemy list instead of the hole's own ([{id, kind, pos}]).
var solo_enemies: Variant = null

## enemy id -> Cutout. main.gd passes the ones HoleBuilder built.
var cutouts := {}
var samples_received := 0
var timer_left := -1.0
var timer_id := 0

var _shooting := false
var _awaiting := false
var _round_no := 0
var _falls := 0
var _knocked: Array = []
var _holed_t := -1.0
var _shot_t := 0.0
var _send_acc := 0.0
var _club_acc := 0.0
var _clock := 0.0
var _version := -1
var _phase := ""
var _my_fallen := false
var _remote := {}      # id -> {node, samples: [[t, pos, rot]], offset, streaming}
var _clubs := {}       # id -> {node, target}
var _marks_root: Node3D
var _cairns := {}      # player id -> Node3D


func _ready() -> void:
	_marks_root = Node3D.new()
	_marks_root.name = "Marks"
	game.add_child(_marks_root)
	game.ball.came_to_rest.connect(_on_rest)
	game.ball.fell_out.connect(func():
		if _shooting:
			_falls += 1)
	if "slowmo_allowed" in game.player and session:
		game.player.slowmo_allowed = false
	if session:
		session.state_changed.connect(_on_session_state)
		session.ball_sample.connect(_on_sample)
		session.shot_started.connect(_on_shot_started)
		session.club_pose.connect(_on_club)
		session.knock_seen.connect(_on_knock_seen)
	for c in cutouts.values():
		(c as Cutout).hit.connect(_on_cutout_hit)
	# The ball's own contacts as well as each cutout's touch area: a fast
	# square-on bounce can be over inside one physics step, before the area
	# sees the ball overlap it.
	game.ball.contact_monitor = true
	game.ball.max_contacts_reported = 4
	game.ball.body_entered.connect(func(body):
		if body is Cutout and not (body as Cutout).knocked:
			_on_cutout_hit(body, game.ball))
	if session:
		if not session.state.is_empty():
			_on_session_state(session.state)
		session.report_loaded()
	else:
		referee = CombatReferee.new()
		referee.name = "Referee"
		add_child(referee)
		referee.changed.connect(apply_state)
		_start_solo()


func _start_solo() -> void:
	referee.setup([{"id": my_id(), "name": "You"}], game.hole, solo_hearts, solo_enemies, game.start_point())
	referee.start()


## Solo: the hole starts over (R): hearts full, enemies back on their stands.
func restart() -> void:
	if session:
		return
	_shooting = false
	_awaiting = false
	_my_fallen = false
	_version = -1
	_phase = ""
	game.ball.set_puppet(false)
	game.ball.visible = true
	for c in cutouts.values():
		(c as Cutout).stand_up()
	_start_solo()


func my_id() -> int:
	return session.my_id() if session else 1


func _on_session_state(d: Dictionary) -> void:
	if String(d.get("mode", "")) == "combat":
		apply_state(d)


# ---------------------------------------------------------------- our stroke

func can_putt() -> bool:
	return rules != null and rules.can_shoot(my_id()) and not _shooting and not _awaiting


func is_shooting() -> bool:
	return _shooting


## main.take_putt calls this right after hitting our ball.
func on_local_putt(speed: float) -> void:
	_shooting = true
	_round_no = rules.round
	_falls = 0
	_knocked.clear()
	_holed_t = -1.0
	_shot_t = 0.0
	_send_acc = 0.0
	if session:
		session.send_shot_start(_round_no, speed)
	else:
		referee.shot_started(my_id())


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
	var pos: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	if session:
		session.send_ball(_clock, ball.global_position, ball.quaternion)
		session.report_combat_shot(_round_no, pos, holed, _falls, _knocked.duplicate())
	else:
		referee.shot_done(my_id(), _round_no, pos, holed, _falls, _knocked.duplicate())


func _on_cutout_hit(c: Cutout, ball: GolfBall) -> void:
	if ball != game.ball or not _shooting:
		return
	_knocked.append(c.enemy_id)
	c.knock_down(ball.global_position)
	if session:
		session.send_knock(c.enemy_id)


func _on_knock_seen(from_id: int, enemy_id: int) -> void:
	if from_id == my_id() or not cutouts.has(enemy_id):
		return
	var from := Vector3.INF
	if _remote.has(from_id):
		from = (_remote[from_id].node as Node3D).global_position
	(cutouts[enemy_id] as Cutout).knock_down(from)


# ---------------------------------------------------------------- frames

func _physics_process(delta: float) -> void:
	_clock += delta
	var ball: GolfBall = game.ball
	if _shooting:
		_shot_t += delta
		if session:
			_send_acc += delta
			if _send_acc >= 1.0 / SEND_RATE:
				_send_acc = 0.0
				session.send_ball(_clock, ball.global_position, ball.quaternion)
		if _holed_t >= 0.0:
			_holed_t += delta
			if _holed_t >= HOLED_LINGER:
				_finish(true)
		elif _shot_t > SHOT_TIMEOUT:
			_finish(false)
	if session and session.active:
		_club_acc += delta
		if _club_acc >= 1.0 / CLUB_RATE:
			_club_acc = 0.0
			var club: Node3D = game.player.club_node() if game.player and game.player.has_method("club_node") else null
			if club and club.is_inside_tree():
				session.send_club(club.global_transform, club.visible)


func _process(delta: float) -> void:
	if timer_left > 0.0:
		timer_left = maxf(0.0, timer_left - delta)
	for id in _remote:
		var r: Dictionary = _remote[id]
		if r.streaming and (r.samples as Array).size() > 0:
			_replay(r)
	for id in _clubs:
		var c: Dictionary = _clubs[id]
		var n: Node3D = c.node
		n.global_transform = n.global_transform.interpolate_with(c.target, 1.0 - exp(-20.0 * delta))


func _replay(r: Dictionary) -> void:
	var s: Array = r.samples
	var node: Node3D = r.node
	var t: float = _clock - r.offset - INTERP_DELAY
	var last: Array = s[-1]
	if t >= last[0] or s.size() == 1:
		node.global_position = last[1]
		return
	var i := s.size() - 2
	while i > 0 and s[i][0] > t:
		i -= 1
	var a: Array = s[i]
	var b: Array = s[i + 1]
	var k := clampf((t - a[0]) / maxf(b[0] - a[0], 1e-4), 0.0, 1.0)
	node.global_position = (a[1] as Vector3).lerp(b[1], k)


func _on_sample(id: int, t: float, pos: Vector3, _rot: Quaternion) -> void:
	if id == my_id() or not _remote.has(id):
		return
	var r: Dictionary = _remote[id]
	var s: Array = r.samples
	if not r.streaming:
		return
	if s.is_empty():
		r.offset = _clock - t
	elif t <= s[-1][0]:
		return
	s.append([t, pos, Quaternion.IDENTITY])
	samples_received += 1
	if s.size() > 90:
		s.remove_at(0)


func _on_shot_started(id: int, _round: int, speed: float) -> void:
	if id == my_id() or not _remote.has(id):
		return
	var r: Dictionary = _remote[id]
	r.streaming = true
	(r.samples as Array).clear()
	PuttSound.play(game, (r.node as Node3D).global_position, speed)


func _on_club(id: int, xf: Transform3D, shown: bool) -> void:
	if id == my_id() or rules == null or rules.player(id).is_empty():
		return
	if not _clubs.has(id):
		var n := PutterModel.build()
		n.name = "Club_%d" % id
		game.add_child(n)
		n.global_transform = xf
		_clubs[id] = {"node": n, "target": xf}
	_clubs[id].target = xf
	(_clubs[id].node as Node3D).visible = shown


# ---------------------------------------------------------------- state

## New state from the referee.
func apply_state(d: Dictionary) -> void:
	var r := CombatRules.from_dict(d)
	var prev := rules
	rules = r
	timer_id = int(d.get("timer_id", 0))
	var t := float(d.get("timer", -1.0))
	if timer_id != 0 and t >= 0.0:
		timer_left = t
	else:
		timer_left = -1.0
	if r.version == _version:
		return
	_version = r.version
	_sync_enemies()
	var new_phase := r.phase != _phase
	var fired := r.phase == CombatRules.PHASE_ENEMY or (r.phase == CombatRules.PHASE_FINISHED \
			and prev != null and prev.phase == CombatRules.PHASE_PLAYER and not r.hits.is_empty())
	if new_phase and fired:
		_play_enemy_phase(prev)
	else:
		_show_marks()
	# A new player phase (also straight after the last one when there was no
	# enemy phase to wait for).
	var round_start := r.phase == CombatRules.PHASE_PLAYER and (new_phase or prev == null or prev.round != r.round)
	if round_start or r.phase == CombatRules.PHASE_FINISHED:
		_awaiting = false
	_phase = r.phase
	_sync_me(round_start)
	_sync_remote()
	_sync_cairns()
	game._refresh_hud()
	state_applied.emit()


func _sync_enemies() -> void:
	for e in rules.enemies:
		var c: Cutout = cutouts.get(e.id)
		if c == null:
			# Not built with the hole (a test's own enemy list).
			c = Cutout.make(e.id, e.kind)
			game.add_child(c)
			c.global_position = e.pos
			c.hit.connect(_on_cutout_hit)
			cutouts[e.id] = c
			if not e.alive:
				c.remove_now()
		elif not e.alive and not c.knocked:
			c.knock_down()


## `round_start`: a new player phase, the moment to line our ball up with
## the referee's spot (never in between: our report may still be on its way).
func _sync_me(round_start: bool) -> void:
	var me := rules.player(my_id())
	if me.is_empty():
		return
	var ball: GolfBall = game.ball
	if me.fallen and not _my_fallen:
		_my_fallen = true
		_shooting = false
		ball.set_puppet(true)
		ball.visible = false
	elif _my_fallen and not me.fallen:
		_my_fallen = false
		ball.place(me.pos)   # revived: back at the cairn
		ball.set_puppet(false)
		ball.visible = true
	if round_start and not _shooting and not me.fallen and not me.holed and ball.at_rest \
			and ball.global_position.distance_to(me.pos + Vector3(0, GolfBall.RADIUS, 0)) > 0.25:
		ball.place(me.pos)   # the referee moved us (e.g. a revive spot)


func _sync_remote() -> void:
	for p in rules.players:
		if p.id == my_id():
			continue
		if not _remote.has(p.id):
			var node := NetPlay.make_ghost(p.name, _color(p.id), 0.95)
			game.add_child(node)
			node.global_position = p.pos + Vector3(0, GolfBall.RADIUS, 0)
			_remote[p.id] = {"node": node, "samples": [], "offset": 0.0, "streaming": false}
		var r: Dictionary = _remote[p.id]
		var node: Node3D = r.node
		node.visible = not (p.fallen or p.gone or p.picked_up or (p.holed and not r.streaming))
		if p.shot or rules.phase != CombatRules.PHASE_PLAYER:
			# Their stroke is reported: rest where the referee says.
			if r.streaming:
				r.streaming = false
				if p.holed:
					get_tree().create_timer(0.5).timeout.connect(func():
						if is_instance_valid(node):
							node.visible = false)
			if not p.holed:
				node.global_position = p.pos + Vector3(0, GolfBall.RADIUS, 0)
		elif not r.streaming:
			node.global_position = p.pos + Vector3(0, GolfBall.RADIUS, 0)
	for id in _clubs.keys():
		var p := rules.player(id)
		if p.is_empty() or p.gone:
			_clubs[id].node.queue_free()
			_clubs.erase(id)


func remote_ball(id: int) -> Node3D:
	return _remote[id].node if _remote.has(id) else null


func _color(id: int) -> Color:
	for i in rules.players.size():
		if rules.players[i].id == id:
			return NetPlay.COLORS[i % NetPlay.COLORS.size()]
	return Color.WHITE


# ---------------------------------------------------------------- visuals

## Marked attacks: a see-through red disc with a bright rim on the floor.
func _show_marks() -> void:
	for c in _marks_root.get_children():
		c.queue_free()
	for m in rules.marks:
		_marks_root.add_child(make_zone(m.center, m.radius, Color(0.95, 0.2, 0.15), m.target != 0))


func mark_count() -> int:
	var n := 0
	for c in _marks_root.get_children():
		if not c.is_queued_for_deletion():
			n += 1
	return n


static func make_zone(center: Vector3, radius: float, color: Color, rune := false) -> Node3D:
	var root := Node3D.new()
	root.name = "Zone"
	root.position = center + Vector3(0, 0.012, 0)
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.004
	disc.radial_segments = 48
	disc.rings = 1
	fill.mesh = disc
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_color = Color(color, 0.15)
	fm.no_depth_test = false
	fill.material_override = fm
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.035
	torus.outer_radius = radius
	torus.rings = 64
	rim.mesh = torus
	rim.scale = Vector3(1, 0.3, 1)
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = color.lightened(0.2)
	rim.material_override = rm
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rim)
	if rune:
		var l := Label3D.new()
		l.text = "!"
		l.font_size = 64
		l.pixel_size = 0.004
		l.outline_size = 10
		l.modulate = color.lightened(0.3)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.position = Vector3(0, 0.3, 0)
		root.add_child(l)
	return root


## The zones that were marked flash, the cutouts hop, hit balls show -1.
func _play_enemy_phase(prev: CombatRules) -> void:
	for c in cutouts.values():
		(c as Cutout).attack()
	for z in _marks_root.get_children():
		var tw := z.create_tween()
		tw.tween_property(z, "scale", Vector3(1.08, 1, 1.08), 0.12)
		tw.tween_property(z, "scale", Vector3(1, 1, 1), 0.25)
		for part in z.get_children():
			if part is MeshInstance3D:
				var mat: StandardMaterial3D = part.material_override
				var t2 := z.create_tween()
				t2.tween_property(mat, "albedo_color:a", 0.75, 0.15)
				t2.tween_property(mat, "albedo_color:a", 0.0, 0.9)
		tw.tween_interval(0.8)
		tw.tween_callback(z.queue_free)
	for h in rules.hits:
		var where: Vector3
		if h.player == my_id():
			where = game.ball.global_position
		elif _remote.has(h.player):
			where = (_remote[h.player].node as Node3D).global_position
		else:
			continue
		if h.get("safe", false):
			_float_text(where + Vector3(0, 0.15, 0), "Safe", Color(0.85, 0.95, 1.0))
		else:
			_float_text(where + Vector3(0, 0.15, 0), "-1 " + HEART, Color(1, 0.3, 0.25))
	if not rules.hits.is_empty():
		PuttSound.play(game, game.ball.global_position, 0.8)


func _float_text(at: Vector3, text: String, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.pixel_size = 0.003
	l.outline_size = 10
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	game.add_child(l)
	l.global_position = at
	var tw := l.create_tween()
	tw.tween_property(l, "global_position", at + Vector3(0, 0.35, 0), 1.2)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 1.2).set_delay(0.5)
	tw.tween_callback(l.queue_free)


## A fallen golfer's cairn: stacked stones, a little white flame, and the
## white revive ring (Casey: revive ring white).
func _sync_cairns() -> void:
	var want := {}
	for p in rules.players:
		if p.fallen and not p.gone and rules.phase != CombatRules.PHASE_FINISHED:
			want[p.id] = p
	for id in _cairns.keys():
		if not want.has(id):
			_cairns[id].queue_free()
			_cairns.erase(id)
	for id in want:
		if not _cairns.has(id):
			var p: Dictionary = want[id]
			var c := make_cairn(p.name if id != my_id() else "you")
			game.add_child(c)
			c.global_position = p.cairn
			_cairns[id] = c


func cairn_count() -> int:
	return _cairns.size()


static func make_cairn(who: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Cairn"
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.48, 0.46)
	stone.roughness = 0.95
	for i in 3:
		var s := MeshInstance3D.new()
		var m := SphereMesh.new()
		var r := 0.05 - i * 0.012
		m.radius = r
		m.height = r * 1.2
		s.mesh = m
		s.material_override = stone
		s.position = Vector3(0.006 * i, 0.03 + i * 0.045, -0.004 * i)
		root.add_child(s)
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.02
	fm.height = 0.06
	flame.mesh = fm
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color(0.9, 0.95, 1.0)
	flame.material_override = fmat
	flame.position = Vector3(0, 0.19, 0)
	root.add_child(flame)
	var ring := make_zone(Vector3.ZERO, CombatRules.REVIVE_RADIUS, Color(0.95, 0.95, 1.0))
	ring.name = "ReviveRing"
	root.add_child(ring)
	var l := Label3D.new()
	l.text = "Revive %s" % who if who != "you" else "Fallen: a friend can revive you"
	l.font_size = 26
	l.fixed_size = true
	l.pixel_size = 0.0012
	l.outline_size = 8
	l.no_depth_test = true
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = Vector3(0, 0.32, 0)
	root.add_child(l)
	return root


# ---------------------------------------------------------------- HUD

static func hearts_text(n: int, most: int) -> String:
	return HEART.repeat(maxi(0, n)) + NO_HEART.repeat(maxi(0, most - n))


## The HUD text. With `full` false (the at-a-glance HUD): the phase line,
## the timer, each golfer's hearts and strokes and the end result, without
## the enemy count, the news lines or how-to hints.
func status_text(full := true) -> String:
	if rules == null or rules.phase == CombatRules.PHASE_WAITING:
		return "Waiting for everyone to load the hole..."
	var me := rules.player(my_id())
	var lines: Array[String] = []
	match rules.phase:
		CombatRules.PHASE_FINISHED:
			lines.append("Party wiped! The hole restarts." if rules.wiped and session else
					("You fell. Try the hole again." if rules.wiped else "Hole cleared!  Par %d" % rules.par))
		CombatRules.PHASE_ENEMY:
			lines.append("Enemy phase!")
		_:
			if me.get("fallen", false):
				lines.append("You have fallen. A friend can revive you" +
						(": stop a ball in the white ring." if full else "."))
			elif rules.can_shoot(my_id()):
				if rules.enemies.is_empty():
					lines.append("Your stroke  (stroke %d, par %d)" % [int(me.strokes) + 1, rules.par])
				else:
					lines.append("Your stroke  (round %d, stroke %d, par %d)" % [rules.round, int(me.strokes) + 1, rules.par])
			elif rules.is_playing(me) or me.get("holed", false):
				var names: Array[String] = []
				for id in rules.waiting_on():
					names.append(String(rules.player(id).name))
				lines.append("Waiting for %s..." % ", ".join(names) if not names.is_empty() else "Balls rolling...")
			else:
				lines.append("Round %d" % rules.round)
			if timer_left >= 0.0 and timer_id != 0:
				var who := "Hurry" if timer_id == my_id() else String(rules.player(timer_id).get("name", "?"))
				lines.append("%s: %d s left" % [who, ceili(timer_left)])
	var board := rules.scoreboard()
	for i in rules.players.size():
		var p: Dictionary = rules.players[i]
		var note := ""
		if p.holed:
			note = "  holed"
		elif p.cleared:
			note = "  cleared"
		elif p.picked_up:
			note = "  picked up"
		elif p.fallen:
			note = "  fallen"
		elif p.gone:
			note = "  left"
		var you := " (you)" if p.id == my_id() and session else ""
		var line := "%s%s  %s  %d stroke%s%s" % [p.name, you, hearts_text(p.hearts, p.max_hearts),
				p.strokes, "" if p.strokes == 1 else "s", note]
		if rules.is_finished():
			var b: Dictionary = board[i]
			var got: Array[String] = []
			if b.survived:
				got.append("Survived")
			if b.par:
				got.append("Par")
			if b.glory:
				got.append("Glory +1 " + HEART)
			if b.all_alive:
				got.append("All alive")
			if b.untouched:
				got.append("Untouched")
			if not got.is_empty():
				line += "   [" + ", ".join(got) + "]"
		lines.append(line)
	if full and rules.alive_enemies() > 0 and not rules.is_finished():
		lines.append("Enemies standing: %d   (knock them over with your ball)" % rules.alive_enemies())
	if full:
		for n in rules.news.slice(-2):
			lines.append("· " + n)
	if rules.is_finished():
		if session:
			lines.append(("Enter: play it again" if rules.wiped else "Enter: back to the lobby") if session.is_host() else "Waiting for the host.")
		else:
			lines.append("R: play again   M: hole menu")
	return "\n".join(lines)


## Solo, at a glance (main.gd puts it under the hole, par and strokes):
## hearts, and the combat news that matters right now.
func solo_glance() -> String:
	if rules == null or rules.players.is_empty():
		return ""
	var me: Dictionary = rules.players[0]
	var lines: Array[String] = [hearts_text(me.hearts, me.max_hearts)]
	if rules.phase == CombatRules.PHASE_ENEMY:
		lines.append("Enemy phase!")
	elif rules.phase == CombatRules.PHASE_PLAYER and me.get("safe", false) and not rules.marks.is_empty():
		lines.append("Safe from enemies this round (you fell)")
	if rules.is_finished():
		if rules.wiped:
			lines.append("You fell. R: try the hole again")
		elif me.picked_up:
			lines.append("Picked up at the stroke limit (par + 3).  R: play again")
		elif me.cleared:
			lines.append("Every enemy is down: hole cleared!  R: play again")
		elif me.holed and me.strokes < rules.par:
			lines.append("Under par: +1 " + HEART)
	return "\n".join(lines)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if rules == null or not rules.is_finished():
		return
	var k: int = event.keycode
	if session and session.is_host() and (k == KEY_ENTER or k == KEY_KP_ENTER):
		if rules.wiped:
			session.start_match(session.hole, true)
		else:
			session.back_to_lobby()
		get_viewport().set_input_as_handled()
