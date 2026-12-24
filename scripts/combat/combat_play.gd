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
const CLUB_RATE := 30.0   # 30 since VR cross-play: a VR swing is over in a few tenths of a second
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
## object index -> Pickup (recovery items, heal spots), from HoleBuilder.
var pickups := {}
## The hole's presents (object index -> Present) and Door-Slammer doors
## (object index -> Door), from HoleBuilder.
var presents := {}
var doors := {}
## The Longest Night's boss (PrankFight): {pile: PrankPile, lids: {present id: the floor over its pit}}.
var prank := {}
## Sealed holes: the rune seals over the cups (HoleBuilder._build_seal).
## While enemies stand the ball's cup list is empty, so it never drops in.
var seals: Array = []
## Boss holes: the Mound-King's cutout (HoleBuilder), or null.
var boss_board: MoundKing
## The Wind-Eagle's boards on his hole (HoleBuilder), or null.
var eagle_board: WindEagle
## Boss holes: the gates that open when he falls (MovingPart, held), and the
## beacons lit when the final cup is sunk.
var boss_gates: Array = []
## Boss holes: each cup's flag, in the order of the cups (`_cups`); only
## the current phase's shows.
var boss_flags: Array = []
var beacons: Array = []
## Seconds the seal takes to break open.
const SEAL_OPEN_TIME := 0.7
var _sealed := false
var _cups: Array[Vector3] = []
var samples_received := 0
var timer_left := -1.0
var timer_id := 0
## The timer running is the walk-over allowance (the golfer is still walking).
var timer_walk := false
## We told the referee we reached our ball on this hole.
var arrived_sent := false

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
var _avatars := {}     # id -> GhostAvatar (other golfers' ghost bodies)
var _marks_root: Node3D
var _cairns := {}      # player id -> Node3D
var _marked_round := -1
## Zone patches on show, by what they draw (_mark_key): unchanged marks keep
## their node instead of being traced again on every state change.
var _mark_nodes := {}
## zone_reach results by centre and radius, kept while nothing on the hole
## moves (no moving parts): rails and floor are fixed, cutouts and balls are
## left out of the trace anyway. -1 = not decided yet.
var _reach_cache := {}
var _static_world := -1
## Off-tree copies of patches already traced, by _mark_key: a slime marks
## the same circle every round, and its new patch is copied from here (fresh
## materials, since the enemy phase fades them) instead of traced again.
## Patches only follow the floor, which never moves.
var _mark_protos := {}
var _countdown_shown := -1
## The HUD's "s left" second last shown, so the countdown ticks.
var _timer_shown := -1
## Casey (2026-12-18): a desktop golfer who is the last to putt may be off
## walking, so their timer is announced as it starts (a cue and a banner that
## says how to get back) and again, stronger, at HURRY_AT seconds left.
## 0 none yet, 1 the start cue, 2 the hurry cue; reset when the timer goes.
const HURRY_AT := 10.0
const TURN_BANNER_TIME := 4.0
var _cue_stage := 0
var _cue_key := ""
## Boss holes (BossFight): the phase and restart count last shown.
var _boss_stage := -1
var _boss_restarts := -1
var _prank_restarts := -1


func _ready() -> void:
	_marks_root = Node3D.new()
	_marks_root.name = "Marks"
	game.add_child(_marks_root)
	game.ball.came_to_rest.connect(_on_rest)
	game.ball.fell_out.connect(_on_fell)
	game.ball.got_stuck.connect(_on_stuck)
	if "slowmo_allowed" in game.player and session:
		game.player.slowmo_allowed = false
	if session:
		session.state_changed.connect(_on_session_state)
		session.ball_sample.connect(_on_sample)
		session.shot_started.connect(_on_shot_started)
		session.club_pose.connect(_on_club)
		session.avatar_pose.connect(_on_avatar)
		session.players_changed.connect(_on_players_changed)
		session.knock_seen.connect(_on_knock_seen)
	for c in cutouts.values():
		(c as Cutout).hit.connect(_on_cutout_hit)
	for pr in presents.values():
		(pr as Present).hit.connect(_on_present_hit)
	if not seals.is_empty():
		_cups = game.ball.cups.duplicate()
		_set_sealed(true, false)
	# The ball's own contacts as well as each cutout's touch area: a fast
	# square-on bounce can be over inside one physics step, before the area
	# sees the ball overlap it.
	game.ball.contact_monitor = true
	game.ball.max_contacts_reported = 4
	game.ball.body_entered.connect(_on_ball_body)
	if session:
		if session.referee:
			_hook(session.referee.rules)   # the host marks zones in our world
		if not session.state.is_empty():
			_on_session_state(session.state)
		await _physics_ready()
		session.report_loaded()
	else:
		referee = CombatReferee.new()
		referee.name = "Referee"
		add_child(referee)
		referee.changed.connect(apply_state)
		await _physics_ready()
		_start_solo()


## Zones are shaped by raycasting the hole, and the merged floor's collision
## is only built a frame after the hole, so a hole with enemies waits two
## physics frames before its first marks. A hole without enemies starts at once.
func _physics_ready() -> void:
	var has_enemies := not cutouts.is_empty() or not pickups.is_empty() \
			or (solo_enemies is Array and not (solo_enemies as Array).is_empty())
	if has_enemies:
		for i in 2:
			await get_tree().physics_frame


func _start_solo() -> void:
	var me := {"id": my_id(), "name": "You"}
	var run := run_state()
	if run:
		me = run.entry(my_id(), "You")   # hearts carried from the last hole
	referee.setup([me], game.hole, solo_hearts, solo_enemies, game.start_point())
	_hook(referee.rules)
	referee.start()


## The rules shape zones and slides with this hole's physics.
func _hook(r: CombatRules) -> void:
	r.reach_fn = zone_reach
	r.slide_fn = slide


## Solo: the hole starts over (R): hearts full, enemies back on their stands.
func restart() -> void:
	if session or run_state():
		return   # a run never restarts a hole: a wipe ends it
	_shooting = false
	_awaiting = false
	_my_fallen = false
	_version = -1
	_phase = ""
	game.ball.set_puppet(false)
	game.ball.visible = true
	for c in cutouts.values():
		(c as Cutout).stand_up()
	for e in CombatRules.enemies_from_hole(game.hole):
		if cutouts.has(e.id):
			(cutouts[e.id] as Cutout).global_position = e.pos   # a patroller back to its start
	for pk in pickups.values():
		(pk as Pickup).restore()
	for pr in presents.values():
		(pr as Present).restore()
	if game.ball.snow:
		game.ball.snow.reset()   # tracks and thrown snow go: the snow as it was laid
	_prank_restarts = -1   # a prank fight's pieces go back as the new rules say
	_start_solo()


func my_id() -> int:
	return session.my_id() if session else 1


## The 9-hole run this hole is part of (a copy on co-op clients), or null.
func run_state() -> RunState:
	if session:
		return session.run
	var d := director()
	return d.state if d else null


## The run's director where this machine drives the run (solo, co-op host).
func director() -> RunDirector:
	if session and not session.is_host():
		return null
	var d := RunDirector.current(get_tree()) if is_inside_tree() else null
	return d if d and d.session == session else null


## The run has this hole's result (the countdown or the scoreboard is next).
func run_hole_done() -> bool:
	var run := run_state()
	return run != null and rules != null and rules.is_finished() and (run.over or run.results.size() > run.index)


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


func _on_fell() -> void:
	if _shooting:
		_falls += 1


## The ball got wedged and went back where it was hit from: the stroke is
## void, so this golfer putts again this round. Enemies it knocked over stay
## down and falls on the way still cost their heart and stroke.
func _on_stuck() -> void:
	if not _shooting or _holed_t >= 0.0:
		return
	_shooting = false
	var ball: GolfBall = game.ball
	if session:
		session.send_ball(_clock, ball.global_position, ball.quaternion, false)
		session.report_combat_void(_round_no, _falls, _knocked.duplicate())
	else:
		referee.shot_void(my_id(), _round_no, _falls, _knocked.duplicate())
	_float_text(ball.global_position + Vector3(0, 0.25, 0), "Stuck! Stroke back", Color(0.95, 0.9, 0.6))


func _on_ball_body(body: Node) -> void:
	if body is Cutout and not (body as Cutout).knocked:
		_on_cutout_hit(body, game.ball)
	elif body is Present and not (body as Present).popped:
		_on_present_hit(body, game.ball)


func _on_rest() -> void:
	if _shooting and _holed_t < 0.0:
		_finish(false)


func _finish(holed: bool) -> void:
	_shooting = false
	_awaiting = true
	var ball: GolfBall = game.ball
	var pos: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	if session:
		session.send_ball(_clock, ball.global_position, ball.quaternion, ball.in_pipe())
		session.report_combat_shot(_round_no, pos, holed, _falls, _knocked.duplicate())
	else:
		referee.shot_done(my_id(), _round_no, pos, holed, _falls, _knocked.duplicate())


func _on_cutout_hit(c: Cutout, ball: GolfBall) -> void:
	if ball != game.ball or not _shooting or c.knocked:
		return
	if c.kind == CombatRules.NUTCRACKER and not hit_from_behind(c, ball.global_position):
		c.flinch()   # his front: the ball bounces off and he stays up
		return
	_knocked.append(c.enemy_id)
	_fell(c, ball.global_position)
	if session:
		session.send_knock(c.enemy_id)


## Did a ball at `ball_pos` meet cutout `c` from behind its picture?
static func hit_from_behind(c: Cutout, ball_pos: Vector3) -> bool:
	return (ball_pos - c.global_position).dot(c.facing()) < 0.0


## Cutout `c` goes over. A snowman bursts into a small patch of fresh snow.
func _fell(c: Cutout, from := Vector3.INF) -> void:
	if c.knocked:
		return
	c.knock_down(from)
	if c.kind == CombatRules.SNOWMAN and game.ball.snow:
		var p := c.global_position
		game.ball.snow.cover(Vector2(p.x, p.z), CombatRules.SNOWMAN_PATCH)


func _on_present_hit(pr: Present, ball: GolfBall) -> void:
	if ball != game.ball or not _shooting or pr.popped:
		return
	_knocked.append(pr.item_id)
	_pop(pr, ball.global_position)
	if session:
		session.send_knock(pr.item_id)


## Present `pr` pops. The Lad's own takes the rest of his group with it.
func _pop(pr: Present, from := Vector3.INF) -> void:
	if pr is PrankPresent:
		_prank_pop(pr, from)
		return
	if pr.popped:
		return
	pr.pop(pr.has_lad, from)
	if pr.has_lad:
		for other in presents.values():
			if not (other as Present).popped and _present_group(other.item_id) == _present_group(pr.item_id):
				(other as Present).pop(false)


func _present_group(id: int) -> int:
	if game.hole == null or id < 0 or id >= game.hole.objects.size():
		return 0
	return int((game.hole.objects[id].get("params", {}) as Dictionary).get("group", 0))


## Our rolling ball lights the dark lanterns it passes.
func _light_lanterns(ball: GolfBall) -> void:
	for id in pickups:
		var pk: Pickup = pickups[id]
		if pk.kind != CombatRules.LANTERN or pk.lit or not pk.visible:
			continue   # lit already, or still in its present (PrankFight)
		var d := ball.global_position - pk.global_position
		if absf(d.y - GolfBall.RADIUS) < 0.4 and Vector2(d.x, d.z).length() <= CombatRules.LANTERN_LIGHT_RADIUS:
			pk.light()
			_knocked.append(int(id))
			if session:
				session.send_knock(int(id))


## Another golfer's ball knocked an enemy over, popped a present or lit a
## lantern: show it now (the referee's state confirms it when their stroke ends).
func _on_knock_seen(from_id: int, enemy_id: int) -> void:
	if from_id == my_id():
		return
	var from := Vector3.INF
	if _remote.has(from_id):
		from = (_remote[from_id].node as Node3D).global_position
	if cutouts.has(enemy_id):
		_fell(cutouts[enemy_id], from)
	elif presents.has(enemy_id):
		_pop(presents[enemy_id], from)
	elif pickups.has(enemy_id):
		(pickups[enemy_id] as Pickup).light()


## Enemies still standing here: cutouts, and a Lad still hidden in his present.
func _standing() -> int:
	var n := 0
	for c in cutouts.values():
		if not (c as Cutout).knocked and not (c as Cutout).is_dormant():
			n += 1
	for pr in presents.values():
		if (pr as Present).has_lad and not (pr as Present).popped:
			n += 1
	return n


# ---------------------------------------------------------------- sealed cup

## The seal stays until the rules say every enemy is down, or every cutout
## here has been knocked over (that shows a moment before the referee's
## state comes back, so the last knock's ball can still roll in).
func should_seal() -> bool:
	if seals.is_empty():
		return false
	if rules == null:
		return true
	if rules is PrankFight:
		return not _prank_cup_open()   # the cup is under its present
	if not rules.cup_sealed():
		return false
	if cutouts.is_empty() and presents.is_empty():
		return true
	return _standing() > 0


func is_sealed() -> bool:
	return _sealed


func _set_sealed(on: bool, animate: bool) -> void:
	_sealed = on
	# A boss hole opens only the cup of the phase under way; the others stay sealed.
	var current := _boss_cup_index()
	var cup_list: Array[Vector3] = []
	if not on:
		if rules is BossFight:
			if current >= 0:
				cup_list.append(_cups[current])
		else:
			cup_list = _cups.duplicate()
	game.ball.cups = cup_list   # a fresh list: the built dictionary keeps its own
	for i in seals.size():
		var seal := seals[i] as Node3D
		if not is_instance_valid(seal):
			continue
		var shut := on or (rules is BossFight and i != current)
		var cs := seal.get_node_or_null("Shape") as CollisionShape3D
		if cs:
			cs.set_deferred("disabled", not shut)
		if shut:
			seal.visible = true
			seal.scale = Vector3.ONE
			continue
		if not animate or not seal.is_inside_tree():
			seal.visible = false
			continue
		# Breaks open: the rune flares, the lid shrinks into the cup.
		var tw := seal.create_tween()
		tw.tween_property(seal, "scale", Vector3(1.25, 1.0, 1.25), SEAL_OPEN_TIME * 0.3)
		tw.tween_property(seal, "scale", Vector3(0.01, 1.0, 0.01), SEAL_OPEN_TIME * 0.7)
		tw.tween_callback(func(): seal.visible = false)
		if not rules is PrankFight:
			_float_text(seal.global_position + Vector3(0, 0.4, 0), "The seal breaks!", HoleBuilder.SEAL_COLOR)


## The Mound-King's boards follow the fight: seated in phases 1-2, standing
## in 3; staff raised while his attack is marked, pointed forward while it
## fires; a crown crack and a jolt per hit; he topples when defeated.
func _sync_king(b: BossFight, prev: CombatRules) -> void:
	# The gate behind the throne opens when he falls (and drops again if the
	# fight starts over); the beacon catches when the last cup is sunk.
	for g in boss_gates:
		if is_instance_valid(g):
			var gate := g as MovingPart
			if b.defeated:
				if not gate.is_open():
					CombatSound.play(game, gate.global_position + Vector3(0, 1.0, 0), "grind", -2.0)
				gate.release()
			else:
				gate.shut()
	for bc in beacons:
		if is_instance_valid(bc) and b.defeated and b.phase == CombatRules.PHASE_FINISHED and not b.wiped and not (bc as Beacon).lit:
			CombatSound.play(game, (bc as Beacon).global_position + Vector3(0, 3.0, 0), "catch", 0.0)
			(bc as Beacon).light()
	if not is_instance_valid(boss_board):
		return
	var marked := func(r: CombatRules) -> bool:
		return r != null and r.marks.any(func(m): return int(m.get("enemy", 0)) == BossFight.BOSS_ID)
	var pose := MoundKing.IDLE
	if b.phase == CombatRules.PHASE_PLAYER and marked.call(b):
		pose = MoundKing.RAISED
	elif b.phase == CombatRules.PHASE_ENEMY and (marked.call(prev) or boss_board.pose == MoundKing.FORWARD):
		pose = MoundKing.FORWARD
	if pose == MoundKing.FORWARD and boss_board.pose != MoundKing.FORWARD and prev != null:
		# His attack fires: a sound for each kind.
		for m in prev.marks:
			if int(m.get("enemy", 0)) == BossFight.BOSS_ID:
				var cue: String = {"wedge": "sweep", "field": "gale"}.get(String(m.get("kind", "")), "slam")
				CombatSound.play(game, boss_board.global_position + Vector3(0, 1.5, 0), cue, -1.0)
				break
	if b.defeated and not boss_board.fallen:
		CombatSound.play_flat(game, "lift", -6.0)   # the corruption lifts (he crumbles: MoundKing)
	if not b.defeated and boss_board.fallen:
		boss_board.stand_up()   # the fight started over
	boss_board.show_state(pose, b.stage >= BossFight.STAGES, b.hits_landed)
	if b.defeated:
		boss_board.topple()


## The Wind-Eagle's boards follow the fight: a wing held out the way the
## wind blows (phases 1 and 2, on his gate), both spread in the storm (phase
## 3, down in the gateway); wings raised while his attack is marked, swept
## forward while it fires; a tail feather lost with each hit; freed at the
## end, gold, back on the gate.
func _sync_eagle(b: EagleFight, prev: CombatRules) -> void:
	if not is_instance_valid(eagle_board):
		return
	var marked := func(r: CombatRules) -> bool:
		return r != null and r.marks.any(func(m): return int(m.get("enemy", 0)) == BossFight.BOSS_ID)
	var pose := eagle_board.pose_for(b.shown_wind())
	if not b.defeated:
		if b.phase == CombatRules.PHASE_PLAYER and marked.call(b):
			pose = WindEagle.RAISED
		elif b.phase == CombatRules.PHASE_ENEMY and (marked.call(prev) or eagle_board.pose == WindEagle.FORWARD):
			pose = WindEagle.FORWARD
	var at := eagle_board.global_position + Vector3(0, 3.0, 0)
	if pose == WindEagle.FORWARD and eagle_board.pose != WindEagle.FORWARD and prev != null:
		var cue := "gale"
		for m in prev.marks:
			if int(m.get("enemy", 0)) == BossFight.BOSS_ID:
				cue = EagleFight.attack_cue(m)
		CombatSound.play(game, at, cue, -1.0)
	var was := prev as EagleFight
	var hit := not b.defeated and WindEagle.FEATHERS - b.hits_landed < eagle_board.feathers
	if hit:
		CombatSound.play(game, at, "screech", -2.0)   # he reels
	elif was != null and not b.defeated and not was.defeated:
		# The wind turns: a soft swish from the eye. A great horn falls
		# silent: its note sinks away over its lane.
		var eye := b.eye_pos()
		if not b.shown_wind().is_equal_approx(was.shown_wind()):
			CombatSound.play(game, Vector3(eye.x, at.y - 2.0, eye.z), "veer", -9.0)
		var lanes: Array = (b.plan.get("eagle", {}) as Dictionary).get("lanes", [])
		for i in b.stilled:
			if not was.stilled.has(i) and int(i) < lanes.size():
				var c: Vector2 = lanes[int(i)].c
				CombatSound.play(game, Vector3(c.x, at.y - 2.0, c.y), "horn", -3.0)
	if b.defeated and not eagle_board.freed:
		CombatSound.play_flat(game, "lift", -6.0)   # the dark lifts off him
	if not b.defeated and eagle_board.freed:
		eagle_board.reset()   # the fight started over
	eagle_board.show_state(pose, b.stage == BossFight.STAGES and not b.defeated, WindEagle.FEATHERS - b.hits_landed, b.defeated)


## Boss holes: which of the hole's cups is this phase's (-1: none).
func _boss_cup_index() -> int:
	var b := rules as BossFight
	if b == null:
		return -1
	for i in _cups.size():
		if CombatRules._flat(_cups[i], b.cup) < 0.3:
			return i
	return -1


## Boss holes: guards of other phases put away, the cup of this phase
## opened, and our ball out of the cup onto the rune step when a hit lands
## (or back on the tee when the fight starts over).
func _sync_boss(prev: CombatRules = null) -> void:
	var b := rules as BossFight
	if b == null:
		return
	_sync_king(b, prev)
	var pf := b as PrankFight
	if pf:
		_sync_prank(pf, prev)
	var ef := b as EagleFight
	if ef:
		ef.apply_wind(game.ball.wind)   # the Wind-Eagle turns the lanes each round
		_sync_eagle(ef, prev)
	var current := _boss_cup_index()
	for i in boss_flags.size():
		if is_instance_valid(boss_flags[i]):
			(boss_flags[i] as Node3D).visible = i == current and (pf == null or _prank_cup_open())
	var restarted := _boss_restarts >= 0 and b.restarts != _boss_restarts
	var staged := _boss_stage >= 0 and b.stage != _boss_stage
	if restarted:
		for e in b.enemies:
			if e.alive and cutouts.has(e.id):
				var c := cutouts[e.id] as Cutout
				c.stand_up()
				c.global_position = e.pos
		game.strokes = 0
	for e in b.enemies:
		var c: Cutout = cutouts.get(e.id)
		if c and pf == null:
			c.set_dormant(not b.is_live(e))   # a prank fight's are out when their present has popped
	for it in b.items:
		var pk: Pickup = pickups.get(int(it.id))
		if pk:
			pk.visible = b.item_ready(it)
	var me := b.player(my_id())
	if (staged or restarted) and not me.is_empty() and not me.fallen and not me.holed:
		_shooting = false
		_awaiting = false
		_holed_t = -1.0
		game.is_holed = false
		game.ball.set_puppet(false)
		game.ball.place(me.pos)   # out on the rune step (or the tee)
	if staged or restarted or _boss_stage < 0:
		_set_sealed(should_seal(), staged)
	_boss_stage = b.stage
	_boss_restarts = b.restarts


# ---------------------------------------------------------------- the pile of prank presents

## The cup's present has popped here.
func _prank_cup_open() -> bool:
	for pr in presents.values():
		var pp := pr as PrankPresent
		if pp and pp.holds == PrankFight.CUP:
			return pp.state == PrankPresent.State.POPPED
	return false


## Present `pr` pops here and now, and what it held is on the square. `show`
## false: it was popped before we got here, so only the result.
func _prank_pop(pr: PrankPresent, from := Vector3.INF, show := true) -> void:
	if pr.state == PrankPresent.State.POPPED:
		return
	if show and pr.state == PrankPresent.State.LANDED:
		pr.pop(false, from)
	else:
		pr.remove_now()
	var oi := pr.item_id - PrankFight.PRESENT_BASE
	var at := pr.global_position
	match pr.holds:
		PrankFight.PIT:
			PrankPresent.set_lid_open((prank.get("lids", {}) as Dictionary).get(pr.item_id), true)
			if show:
				_float_text(at + Vector3(0, 0.5, 0), "A pit!", Color(0.85, 0.9, 1.0))
		PrankFight.SNOW:
			if show:
				_snow_lands(at, PrankFight.BURST_RADIUS)
			elif game.ball.snow:
				game.ball.snow.cover(Vector2(at.x, at.z), PrankFight.BURST_RADIUS)
		PrankFight.CUP:
			_set_sealed(false, show)
			for fl in boss_flags:
				if is_instance_valid(fl):
					(fl as Node3D).visible = true
			if show:
				_float_text(at + Vector3(0, 0.6, 0), "The cup!", Color(1.0, 0.85, 0.4))
				CombatSound.play(game, at, "bell", -3.0)
		CombatRules.LANTERN:
			var pk: Pickup = pickups.get(oi)
			if pk:
				pk.visible = true
				pk.light(show)
		PrankFight.EMPTY:
			pass
		_:
			var door: Door = doors.get(oi)
			if door:
				door.set_dormant(false)
			var c: Cutout = cutouts.get(oi)
			if c:
				c.stand_up()
				c.set_dormant(false)
				if show:
					# Out of the box with a spring.
					c.scale = Vector3(1, 0.05, 1)
					var tw := c.create_tween()
					tw.tween_property(c, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var pile: PrankPile = prank.get("pile")
	if show and is_instance_valid(pile) and pr.holds != PrankFight.CUP:
		pile.set_mood(PrankPile.PEEK)


## What a present held goes back in (the fight starts over).
func _prank_wrap(pr: PrankPresent) -> void:
	var oi := pr.item_id - PrankFight.PRESENT_BASE
	PrankPresent.set_lid_open((prank.get("lids", {}) as Dictionary).get(pr.item_id), false)
	var pk: Pickup = pickups.get(oi)
	if pk and pr.holds == CombatRules.LANTERN:
		pk.restore()
		pk.visible = false
	var door: Door = doors.get(oi)
	if door:
		door.set_dormant(true)
	var c: Cutout = cutouts.get(oi)
	if c and pr.is_enemy():
		c.stand_up()
		c.scale = Vector3.ONE
		c.set_dormant(true)


## The square follows the fight: presents wait, are marked, land and pop, and
## what they held is out once they have. Between restarts a present only ever
## moves on (our own ball's pop shows before the referee's state has it).
func _sync_prank(pf: PrankFight, prev: CombatRules) -> void:
	var fresh := _prank_restarts != pf.restarts   # first state, or the fight started over
	_prank_restarts = pf.restarts
	var pile: PrankPile = prank.get("pile")
	if fresh:
		if game.ball.snow:
			game.ball.snow.reset()
		if is_instance_valid(pile):
			pile.reset()
		_set_sealed(true, false)
		for fl in boss_flags:
			if is_instance_valid(fl):
				(fl as Node3D).visible = false
	var order := {PrankFight.ABSENT: 0, PrankFight.WAIT: 0, PrankFight.MARKED: 1, PrankFight.LANDED: 2, PrankFight.POPPED: 3}
	for pr in pf.presents:
		var node := presents.get(int(pr.id)) as PrankPresent
		if node == null:
			continue
		var want: int = order.get(String(pr.state), 0)
		if fresh:
			_prank_wrap(node)
			node.set_state(mini(want, PrankPresent.State.LANDED) as PrankPresent.State)
			if want == PrankPresent.State.POPPED:
				_prank_pop(node, Vector3.INF, false)
		elif want > int(node.state):
			if want == PrankPresent.State.POPPED:
				_prank_pop(node, Vector3.INF, prev != null)
			else:
				node.set_state(want as PrankPresent.State, prev != null)
	if not is_instance_valid(pile):
		return
	if pf.defeated:
		if not pile.won:
			# The pranks are over: what is left on the square pops, empty.
			for pr in presents.values():
				var pp := pr as PrankPresent
				if pp and pp.state == PrankPresent.State.LANDED:
					pp.pop()
			pile.celebrate(prev == null)
			if prev != null:
				CombatSound.play_flat(game, "lift", -6.0)
	elif pf.cup_open:
		pile.set_mood(PrankPile.DISMAY)
	elif pf.wave_coming() or pf.marks.any(func(m): return int(m.get("enemy", 0)) == BossFight.BOSS_ID):
		pile.set_mood(PrankPile.THROW)
	else:
		pile.set_mood(PrankPile.PEEK)


# ---------------------------------------------------------------- frames

func _physics_process(delta: float) -> void:
	_clock += delta
	var ball: GolfBall = game.ball
	if not seals.is_empty():
		var want := should_seal()
		if want != _sealed:
			_set_sealed(want, true)
	if _shooting:
		_shot_t += delta
		_light_lanterns(ball)
		if session:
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
	if session and session.active:
		_club_acc += delta
		if _club_acc >= 1.0 / CLUB_RATE:
			_club_acc = 0.0
			var club: Node3D = game.player.club_node() if game.player and game.player.has_method("club_node") else null
			if club and club.is_inside_tree():
				session.send_club(club)
			if game.player and game.player.has_method("avatar_pose"):
				var pose: Dictionary = game.player.avatar_pose()
				session.send_avatar(pose.pos, pose.yaw)


func _process(delta: float) -> void:
	var d := director()
	var shown := ceili(d.next_in) if d and d.next_in >= 0.0 else -1
	if shown != _countdown_shown:
		_countdown_shown = shown
		game._refresh_hud()   # the next-hole countdown
	if timer_left > 0.0:
		timer_left = maxf(0.0, timer_left - delta)
	var secs := ceili(timer_left) if timer_left >= 0.0 and timer_id != 0 else -1
	if secs != _timer_shown:
		_timer_shown = secs
		game._refresh_hud()   # the last golfer's countdown
	_turn_cues()
	if not arrived_sent and rules != null and game.player_near_ball():
		arrived_sent = true
		if session:
			session.report_arrived()
		elif referee:
			referee.arrived(my_id())
	for id in _remote:
		var r: Dictionary = _remote[id]
		if r.streaming and (r.samples as Array).size() > 0:
			_replay(r)
			_plough(r)
			_doors_see(r)
	# While we may putt, other golfers (ghost and club) are see-through, so
	# they never hide the line (Casey, 2026-12-20).
	var see: bool = game.can_putt()
	for id in _clubs:
		var c: Dictionary = _clubs[id]
		var n: Node3D = c.node
		n.global_transform = n.global_transform.interpolate_with(c.target, 1.0 - exp(-20.0 * delta))
		PutterModel.fade_toward(n, GhostAvatar.SEE_THROUGH if see else 0.0, delta * GhostAvatar.FADE_RATE / PutterModel.FADE_RATE)
	for id in _avatars:
		var g: GhostAvatar = _avatars[id]
		if is_instance_valid(g):
			g.see_through = see


func _replay(r: Dictionary) -> void:
	var s: Array = r.samples
	var node: Node3D = r.node
	var t: float = _clock - r.offset - INTERP_DELAY
	var last: Array = s[-1]
	if t >= last[0] or s.size() == 1:
		node.global_position = last[1]
		node.visible = not last[3]
		return
	var i := s.size() - 2
	while i > 0 and s[i][0] > t:
		i -= 1
	var a: Array = s[i]
	var b: Array = s[i + 1]
	var k := clampf((t - a[0]) / maxf(b[0] - a[0], 1e-4), 0.0, 1.0)
	if a[3] or b[3]:
		var at: Array = b if k >= 1.0 else a   # a hidden pipe: no sliding, hidden inside
		node.global_position = at[1]
		node.visible = not at[3]
		return
	node.visible = true
	node.global_position = (a[1] as Vector3).lerp(b[1], k)


## Another golfer's ball ploughs the snow here too, along the path it is
## shown rolling, so everyone putts over the same tracks (each machine keeps
## its own SnowField; someone who joins mid-hole misses the earlier tracks).
func _plough(r: Dictionary) -> void:
	var snow: SnowField = game.ball.snow if game and game.ball else null
	var node: Node3D = r.node
	if snow == null or not node.visible:
		r.erase("snow_at")
		return
	var p := node.global_position
	var at := Vector2(p.x, p.z)
	if not snow.bounds().grow(0.2).has_point(at):
		r.erase("snow_at")
		return
	# Only while it rolls: a ball in the air leaves the snow alone.
	var floor_y := HoleBuilder.floor_below(node.get_world_3d().direct_space_state, p.x, p.z, p.y + 0.02, p.y)
	if is_nan(floor_y) or p.y - floor_y > GolfBall.RADIUS + 0.03:
		r.erase("snow_at")
		return
	var from: Vector2 = r.get("snow_at", at)
	if from.distance_to(at) > 1.0:
		from = at   # set down somewhere else, not rolled there
	snow.pack_line(from, at)
	r.snow_at = at


## Another golfer's ball rolls up to a Door-Slammer's door: it slams for show
## here (on their machine it is the real thing).
func _doors_see(r: Dictionary) -> void:
	var node: Node3D = r.node
	if doors.is_empty() or not node.visible:
		r.erase("door_at")
		return
	var at := node.global_position
	var was: Vector3 = r.get("door_at", at)
	r.door_at = at
	var vel := (at - was) * Engine.physics_ticks_per_second
	if vel.length() > 12.0:
		return   # set down somewhere else, not rolled there
	for d in doors.values():
		(d as Door).see_other(at - Vector3(0, GolfBall.RADIUS, 0), vel)


func _on_sample(id: int, t: float, pos: Vector3, _rot: Quaternion, hidden := false) -> void:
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
	s.append([t, pos, Quaternion.IDENTITY, hidden])
	samples_received += 1
	if s.size() > 90:
		s.remove_at(0)


func _on_shot_started(id: int, _round: int, speed: float) -> void:
	if id == my_id() or not _remote.has(id):
		return
	var r: Dictionary = _remote[id]
	r.streaming = true
	(r.samples as Array).clear()
	r.erase("snow_at")
	PuttSound.play(game, (r.node as Node3D).global_position, speed)


func _on_club(id: int, xf: Transform3D, shown: bool, length: float = PutterModel.LENGTH) -> void:
	if id == my_id() or rules == null or rules.player(id).is_empty():
		return
	if not _clubs.has(id):
		var n := PutterModel.build()
		n.name = "Club_%d" % id
		game.add_child(n)
		n.global_transform = xf
		_clubs[id] = {"node": n, "target": xf}
	_clubs[id].target = xf
	_clubs[id].length = length
	(_clubs[id].node as Node3D).visible = shown
	PutterModel.set_length(_clubs[id].node, clampf(length, 0.3, 2.0))


## Another golfer's ghost body (GhostAvatar), made on their first pose.
func _on_avatar(id: int, pos: Vector3, yaw: float) -> void:
	if id == my_id() or rules == null or rules.player(id).is_empty():
		return
	var g: GhostAvatar = _avatars.get(id)
	if g == null or not is_instance_valid(g):
		g = GhostAvatar.make(session.player_look(id), _color(id))
		g.name = "Avatar_%d" % id
		game.add_child(g)
		_avatars[id] = g
		g.set_target(pos, yaw, true)
		return
	g.set_target(pos, yaw)


func remote_avatar(id: int) -> GhostAvatar:
	return _avatars.get(id)


## A golfer picked another look: repaint their ghost.
func _on_players_changed() -> void:
	for id in _avatars:
		var g: GhostAvatar = _avatars[id]
		if is_instance_valid(g):
			g.set_look(session.player_look(id))


# ---------------------------------------------------------------- state

## The last-golfer timer is ours: cue it at the start and at HURRY_AT left,
## with a banner that says how to get back to the ball while walking.
## VR gets the cues and a toast (its countdown is on the wrist card).
func _turn_cues() -> void:
	var mine := timer_id != 0 and timer_id == my_id() and timer_left >= 0.0 and rules != null
	if not mine:
		_cue_stage = 0
		_cue_key = ""
		return
	var key := "%d:%s" % [timer_id, timer_walk]
	if key != _cue_key:
		_cue_key = key
		_cue_stage = 0
	if not game.player:
		return
	if game.is_vr or not game.player.has_method("show_alert"):
		# VR: the same two cues (Casey, 2026-12-18) and a short line in front
		# of the eyes; the countdown is on the wrist card.
		var toast: bool = game.player.has_method("toast")
		if _cue_stage < 2 and timer_left <= HURRY_AT and timer_left > 0.0:
			_cue_stage = 2
			CombatSound.play_flat(game, "hurry")
			if toast:
				game.player.toast("%d s left to putt" % ceili(timer_left), 2.5)
		elif _cue_stage == 0:
			_cue_stage = 1
			CombatSound.play_flat(game, "turn")
			if toast:
				game.player.toast(("Walk to your ball: %d s" if timer_walk else "Your stroke: %d s") % ceili(timer_left), 3.0)
		return
	var walking: bool = game.player.has_method("is_walking") and game.player.is_walking()
	var back := "   Tab: back to your ball" if walking else ""
	var what := "Walk to your ball" if timer_walk else "Your stroke"
	if _cue_stage < 2 and timer_left <= HURRY_AT and timer_left > 0.0:
		_cue_stage = 2
		CombatSound.play_flat(game, "hurry")
	elif _cue_stage == 0:
		_cue_stage = 1
		CombatSound.play_flat(game, "turn")
		game.player.show_alert("%s: %d s%s" % [what, ceili(timer_left), back], TURN_BANNER_TIME, false)
	if _cue_stage == 2:
		# Stays up, ticking, to the end.
		game.player.show_alert("%s: %d s left!%s" % [what, ceili(timer_left), back], 0.2, true)


## New state from the referee.
func apply_state(d: Dictionary) -> void:
	var r := CombatRules.from_dict(d)
	var prev := rules
	rules = r
	timer_id = int(d.get("timer_id", 0))
	timer_walk = bool(d.get("timer_walk", false))
	var t := float(d.get("timer", -1.0))
	if timer_id != 0 and t >= 0.0:
		timer_left = t
	else:
		timer_left = -1.0
	if r.version == _version:
		game._refresh_hud()   # e.g. the run's scoreboard came in with a repeat state
		return
	_version = r.version
	_sync_enemies()
	_sync_boss(prev)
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
	_sync_pickups(prev)
	var me := rules.player(my_id())
	if not me.is_empty() and game.player and game.player.has_method("set_hearts_text"):
		game.player.set_hearts_text(hearts_text(me.hearts, me.max_hearts))   # VR: on the club shaft
	if r.is_finished() and director():
		director().hole_finished(r)   # carries hearts, keeps the score, counts down
	game._refresh_hud()
	state_applied.emit()


func _sync_enemies() -> void:
	for e in rules.enemies:
		if e.get("wrapped", false):
			continue   # still in its present (PrankFight): nothing to show or knock over
		if e.kind == CombatRules.PRESENT_LAD:
			# He is a present, not a cutout, until he is found.
			var pr: Present = presents.get(e.id)
			if pr and not e.alive and not pr.popped:
				_pop(pr)
			continue
		var c: Cutout = cutouts.get(e.id)
		if c == null:
			# Not built with the hole (a test's own enemy list).
			c = Cutout.make(e.id, e.kind)
			game.add_child(c)
			c.global_position = e.pos
			c.rotation.y = deg_to_rad(int(e.get("r", 0)))
			c.hit.connect(_on_cutout_hit)
			cutouts[e.id] = c
			if not e.alive:
				c.remove_now()
		elif not e.alive and not c.knocked:
			_fell(c)
		elif e.alive and CombatRules._flat(c.global_position, e.pos) > 0.02:
			c.move_to(e.pos)   # a patroller's step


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
	var own: GhostAvatar = game.get("own_ghost")
	if own and is_instance_valid(own):
		own.set_color(_color(my_id()))
	for id in _remote.keys():
		if rules.player(id).is_empty():
			# A golfer who came back under a new id (rejoin): the new id gets a fresh ghost.
			(_remote[id].node as Node3D).queue_free()
			_remote.erase(id)
	for p in rules.players:
		if p.id == my_id():
			continue
		if not _remote.has(p.id):
			var node := GhostBall.make(p.name, _color(p.id), 0.95)
			var trail := BallTrail.new()
			trail.style = TrailStyle.default_style().tinted(_color(p.id).lerp(Color.WHITE, 0.3))
			node.add_child(trail)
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
					var nid := node.get_instance_id()   # the node may be gone by then (next hole, scene change)
					get_tree().create_timer(0.5).timeout.connect(func():
						var n := instance_from_id(nid) as Node3D
						if n:
							n.visible = false)
			if not p.holed:
				node.global_position = p.pos + Vector3(0, GolfBall.RADIUS, 0)
		elif not r.streaming:
			node.global_position = p.pos + Vector3(0, GolfBall.RADIUS, 0)
	for id in _clubs.keys():
		var p := rules.player(id)
		if p.is_empty() or p.gone:
			_clubs[id].node.queue_free()
			_clubs.erase(id)
	for id in _avatars.keys():
		var p := rules.player(id)
		if p.is_empty() or p.gone:
			if is_instance_valid(_avatars[id]):
				_avatars[id].queue_free()
			_avatars.erase(id)
		elif is_instance_valid(_avatars[id]):
			_avatars[id].set_color(_color(id))


func remote_ball(id: int) -> Node3D:
	return _remote[id].node if _remote.has(id) else null


func _color(id: int) -> Color:
	for i in rules.players.size():
		if rules.players[i].id == id:
			return GhostBall.COLORS[i % GhostBall.COLORS.size()]
	return Color.WHITE


# ---------------------------------------------------------------- visuals

## Marked attacks: a see-through red patch with a bright rim, lying on the
## floor and stopping where the zone does (rails, walls, drops).
func _show_marks() -> void:
	# Each patch traces the floor with a few hundred raycasts, and this runs
	# on every state change (each shot report): keep patches whose mark is
	# unchanged (2026-12-02 optimisation pass: 10-17 ms spikes mid-round).
	var space := _space()
	var keep := {}
	for m in rules.marks:
		var key := _mark_key(m)
		if _mark_nodes.has(key) and is_instance_valid(_mark_nodes[key]) and not keep.has(key):
			keep[key] = _mark_nodes[key]
			continue
		var node: Node3D
		if _mark_protos.has(key):
			node = _copy_patch(_mark_protos[key])
			_marks_root.add_child(node)
			keep[key] = node
			continue
		var col := zone_color(String(m.get("color", "red")))
		var kind := String(m.get("kind", "circle"))
		if kind == "wedge" or kind == "field":
			node = make_area(m, col, space)
		elif kind == "strip":
			var arrow := Vector3.ZERO
			if m.has("push_dir"):
				arrow = m.push_dir
			elif m.has("to"):
				arrow = (m.b as Vector3) - (m.a as Vector3)   # the way the patroller slides
			node = make_strip(m.a, m.b, float(m.width), col, arrow, space)
		else:
			node = make_zone(m.center, m.radius, col, m.target != 0, m.get("reach", []), space)
		if _mark_protos.size() >= 32:
			for k in _mark_protos:
				(_mark_protos[k] as Node).free()
			_mark_protos.clear()
		_mark_protos[key] = _copy_patch(node)
		_marks_root.add_child(node)
		keep[key] = node
	for key in _mark_nodes:
		if not keep.has(key) or keep[key] != _mark_nodes[key]:
			if is_instance_valid(_mark_nodes[key]):
				(_mark_nodes[key] as Node).queue_free()
	_mark_nodes = keep
	if not rules.marks.is_empty() and rules.round != _marked_round:
		_marked_round = rules.round
		CombatSound.play(game, rules.marks[0].center, "mark", -8.0)


## A patch with the same meshes and its own materials.
static func _copy_patch(src: Node3D) -> Node3D:
	var n := src.duplicate() as Node3D
	for part in n.get_children():
		if part is MeshInstance3D and (part as MeshInstance3D).material_override:
			(part as MeshInstance3D).material_override = (part as MeshInstance3D).material_override.duplicate()
	return n


func _exit_tree() -> void:
	for k in _mark_protos:
		(_mark_protos[k] as Node).free()
	_mark_protos.clear()
	# A connected run swaps this node for a new one at every hole while the
	# scene stays: take our signals and the nodes we added to the game along.
	var ball: GolfBall = game.ball if game else null
	if is_instance_valid(ball):
		for pair in [[ball.came_to_rest, _on_rest], [ball.fell_out, _on_fell], [ball.got_stuck, _on_stuck], [ball.body_entered, _on_ball_body]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])
	if session:
		for pair in [[session.state_changed, _on_session_state], [session.ball_sample, _on_sample],
				[session.shot_started, _on_shot_started], [session.club_pose, _on_club], [session.knock_seen, _on_knock_seen],
				[session.avatar_pose, _on_avatar], [session.players_changed, _on_players_changed]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])
	var mine: Array = [_marks_root]
	for r in _remote.values():
		mine.append(r.node)
	for c in _clubs.values():
		mine.append(c.node)
	mine.append_array(_avatars.values())
	mine.append_array(_cairns.values())
	for n in mine:
		if is_instance_valid(n) and not (n as Node).is_queued_for_deletion():
			(n as Node).queue_free()


## Everything a mark patch is drawn from: same key, same patch.
static func _mark_key(m: Dictionary) -> String:
	var arrow: Variant = m.get("push_dir", null)
	if arrow == null and m.has("to"):
		arrow = (m.b as Vector3) - (m.a as Vector3)
	return var_to_str([m.get("kind", "circle"), m.get("color", "red"), m.get("center"), m.get("radius"),
			int(m.get("target", 0)) != 0, m.get("reach", []), m.get("a"), m.get("b"), m.get("width"), arrow,
			m.get("dir"), m.get("half"), m.get("cut")])


func mark_count() -> int:
	var n := 0
	for c in _marks_root.get_children():
		if not c.is_queued_for_deletion():
			n += 1
	return n


func _space() -> PhysicsDirectSpaceState3D:
	return game.get_world_3d().direct_space_state if game and game.is_inside_tree() else null


## Casey's zone colours: red damages, yellow pushes, purple pushes and
## damages, green heals.
static func zone_color(name: String) -> Color:
	match name:
		"yellow":
			return Color(1.0, 0.82, 0.2)
		"purple":
			return Color(0.72, 0.32, 0.95)
		"green":
			return Color(0.3, 0.95, 0.42)
		"gold":
			return Color(1.0, 0.78, 0.25)
	return Color(0.95, 0.2, 0.15)


## Where something sliding `dist` along the floor from `from` towards `dir`
## ends up (CombatRules.slide_fn): {pos (floor point), dist, fell}. Walks in
## 5 cm steps; it stops a ball's width short of a rail, wall or other solid
## (cutouts and the ball left out), stops at a step up or down of more than
## 6 cm (a ledge), and `fell` when the floor runs out under it.
func slide(from: Vector3, dir: Vector3, dist: float) -> Dictionary:
	var space := _space()
	dir.y = 0
	dir = dir.normalized()
	if space == null or dir == Vector3.ZERO:
		return {"pos": from + dir * dist, "dist": dist, "fell": false}
	var exclude: Array[RID] = []
	for c in cutouts.values():
		exclude.append((c as Cutout).get_rid())
	exclude.append(game.ball.get_rid())
	const STEP := 0.05
	var keep := GolfBall.RADIUS + 0.01
	var prev := from
	var d := 0.0
	while d < dist - 0.0001:
		var step := minf(STEP, dist - d)
		var p := prev + dir * step
		var y := floor_at(space, p.x, p.z, prev.y)
		if is_nan(y):
			return {"pos": prev, "dist": d, "fell": true}
		if absf(y - prev.y) > 0.06:
			break
		p.y = y
		var q := PhysicsRayQueryParameters3D.create(prev + Vector3(0, 0.03, 0), p + Vector3(0, 0.03, 0) + dir * keep, 1)
		q.exclude = exclude
		if not space.intersect_ray(q).is_empty():
			break
		prev = p
		d += step
	return {"pos": prev, "dist": d, "fell": false}


## How far a zone at `center` reaches along each of CombatRules.ZONE_SPOKES
## directions (Casey, 2026-12-01: zones should hug the ground and stop at
## rails). Walks out in 5 cm steps; a spoke ends at a rail, wall or other
## solid (cutouts are left out, a slime stands in its own zone), where the
## floor runs out, or where it steps up or down more than a slope would
## (a ledge). The rules keep the result with the mark (CombatRules.reach_fn).
func zone_reach(center: Vector3, radius: float) -> Array:
	if _static_world < 0 and game:
		_static_world = 1 if game.find_children("*", "MovingPart", true, false).is_empty() else 0
	var cache_key := [center, radius]
	if _static_world == 1 and _reach_cache.has(cache_key):
		return (_reach_cache[cache_key] as Array).duplicate()
	var out := _trace_reach(center, radius)
	if _static_world == 1 and _space() != null:
		_reach_cache[cache_key] = out.duplicate()
	return out


func _trace_reach(center: Vector3, radius: float) -> Array:
	var space := _space()
	var out := []
	if space == null:
		for i in CombatRules.ZONE_SPOKES:
			out.append(radius)
		return out
	var exclude: Array[RID] = []
	for c in cutouts.values():
		exclude.append((c as Cutout).get_rid())
	exclude.append(game.ball.get_rid())
	const STEP := 0.05
	for i in CombatRules.ZONE_SPOKES:
		var a := TAU * i / CombatRules.ZONE_SPOKES
		var dir := Vector3(cos(a), 0, sin(a))
		var prev := Vector3(center.x, center.y, center.z)
		var reach := radius
		var d := STEP
		while d <= radius + 0.001:
			var p := center + dir * minf(d, radius)
			var y := floor_at(space, p.x, p.z, prev.y)
			if is_nan(y) or absf(y - prev.y) > 0.06:
				reach = d - STEP
				break
			p.y = y
			var q := PhysicsRayQueryParameters3D.create(prev + Vector3(0, 0.03, 0), p + Vector3(0, 0.03, 0), 1)
			q.exclude = exclude
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				reach = Vector2(hit.position.x - center.x, hit.position.z - center.z).length()
				break
			prev = p
			d += STEP
		out.append(maxf(0.0, reach))
	return out


static var _floor_q: PhysicsRayQueryParameters3D


## The floor height under (x, z) near height `near_y` (NAN: no floor).
static func floor_at(space: PhysicsDirectSpaceState3D, x: float, z: float, near_y: float) -> float:
	# One query object reused (a zone patch asks a few hundred times; making
	# a new one each time was a good part of the cost). Main thread only.
	if _floor_q == null:
		_floor_q = PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, HoleBuilder.FLOOR_LAYER)
	_floor_q.from = Vector3(x, near_y + 0.3, z)
	_floor_q.to = Vector3(x, near_y - 0.6, z)
	var hit := space.intersect_ray(_floor_q)
	if hit.is_empty():
		# A ray straight down a seam of the baked floor's triangles can slip
		# through (seen 2026-12-09: a troll's lane on Troll Hall stopped
		# 0.7 m out at a cell edge as if the floor ended). Try once more a
		# hair off before calling it a hole.
		_floor_q.from += Vector3(0.003, 0, 0.002)
		_floor_q.to += Vector3(0.003, 0, 0.002)
		hit = space.intersect_ray(_floor_q)
	return NAN if hit.is_empty() else float(hit.position.y)


## A zone patch: a fan of rings and spokes out to the zone's reach, each point
## set on the floor (a few mm up) when `space` is given, plus a bright rim
## along its edge. The node sits at `center`. `reach` empty = full circle.
static func make_zone(center: Vector3, radius: float, color: Color, rune := false, reach: Array = [],
		space: PhysicsDirectSpaceState3D = null) -> Node3D:
	var n := CombatRules.ZONE_SPOKES
	var rings := 6
	var lift := 0.012
	var root := Node3D.new()
	root.name = "Zone"
	root.position = center
	var spoke := func(i: int) -> float:
		return float(reach[i % n]) if reach.size() == n else radius
	var at := func(i: int, dist: float) -> Vector3:
		var a := TAU * (i % n) / n
		var p := Vector3(cos(a) * dist, 0, sin(a) * dist)
		var y := center.y
		if space:
			var f := floor_at(space, center.x + p.x, center.z + p.z, center.y)
			if not is_nan(f):
				y = f
		return Vector3(p.x, y - center.y + lift, p.z)
	# Fill: a centre point, then rings out to each spoke's reach.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)   # the runes are mapped from above (_carve)
	var grid := []
	for i in n:
		var col := []
		for k in range(1, rings + 1):
			col.append(at.call(i, spoke.call(i) * k / rings))
		grid.append(col)
	var mid: Vector3 = at.call(0, 0.0)
	for i in n:
		var j := (i + 1) % n
		st.add_vertex(mid)
		st.add_vertex(grid[j][0])
		st.add_vertex(grid[i][0])
		for k in range(rings - 1):
			st.add_vertex(grid[i][k])
			st.add_vertex(grid[j][k])
			st.add_vertex(grid[j][k + 1])
			st.add_vertex(grid[i][k])
			st.add_vertex(grid[j][k + 1])
			st.add_vertex(grid[i][k + 1])
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	fill.mesh = st.commit()
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	fm.albedo_color = Color(color, ZONE_FILL)
	_carve(fm)
	fill.material_override = fm
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	# Rim: a 3.5 cm ribbon just inside the edge.
	var rs := SurfaceTool.new()
	rs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := []
	var inner := []
	for i in n:
		var r: float = spoke.call(i)
		outer.append((grid[i][rings - 1] as Vector3) + Vector3(0, 0.002, 0))   # the fill's outer ring: at(i, r)
		inner.append((at.call(i, maxf(0.0, r - 0.035)) as Vector3) + Vector3(0, 0.002, 0))
	for i in n:
		var j := (i + 1) % n
		rs.add_vertex(outer[i])
		rs.add_vertex(outer[j])
		rs.add_vertex(inner[j])
		rs.add_vertex(outer[i])
		rs.add_vertex(inner[j])
		rs.add_vertex(inner[i])
	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	rim.mesh = rs.commit()
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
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


## A strip zone (patroller path, shield push, bowler lane) from floor point
## `a` to `b`, `width` across, lying on the floor with a bright rim, and
## chevrons pointing along `arrow` when it pushes or slides.
static func make_strip(a: Vector3, b: Vector3, width: float, color: Color, arrow := Vector3.ZERO,
		space: PhysicsDirectSpaceState3D = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Zone"
	root.position = a
	var u := Vector3(b.x - a.x, 0, b.z - a.z)
	var length := u.length()
	u = u.normalized() if length > 1e-4 else Vector3.FORWARD
	var n := Vector3(-u.z, 0, u.x)
	var lift := 0.012
	var at := func(along: float, across: float) -> Vector3:
		var p := u * along + n * across
		var y := a.y
		if space:
			var f := floor_at(space, a.x + p.x, a.z + p.z, a.y)
			if not is_nan(f):
				y = f
		return Vector3(p.x, y - a.y + lift, p.z)
	var segs := maxi(1, ceili(length / 0.1))
	var cols := 4
	var grid := []
	for i in segs + 1:
		var row := []
		for k in cols + 1:
			row.append(at.call(length * i / segs, -width / 2 + width * k / cols))
		grid.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)   # the runes are mapped from above (_carve)
	for i in segs:
		for k in cols:
			st.add_vertex(grid[i][k])
			st.add_vertex(grid[i + 1][k])
			st.add_vertex(grid[i + 1][k + 1])
			st.add_vertex(grid[i][k])
			st.add_vertex(grid[i + 1][k + 1])
			st.add_vertex(grid[i][k + 1])
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	fill.mesh = st.commit()
	fill.material_override = _carve(_zone_mat(Color(color, ZONE_FILL)))
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	# Rim: a 3.5 cm ribbon round the edge, plus chevrons along `arrow`.
	var rs := SurfaceTool.new()
	rs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad := func(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
		for v in [p0, p1, p2, p0, p2, p3]:
			rs.add_vertex(v + Vector3(0, 0.002, 0))
	var r := 0.035
	for i in segs:
		var a0 := length * i / segs
		var a1 := length * (i + 1) / segs
		for side in [-1.0, 1.0]:
			quad.call(at.call(a0, side * width / 2), at.call(a1, side * width / 2),
					at.call(a1, side * (width / 2 - r)), at.call(a0, side * (width / 2 - r)))
	for end in [0.0, length]:
		var inward := r if end == 0.0 else -r
		quad.call(at.call(end, -width / 2), at.call(end, width / 2), at.call(end + inward, width / 2), at.call(end + inward, -width / 2))
	arrow.y = 0
	if arrow.length() > 1e-4:
		var ad := arrow.normalized()
		var along_u := ad.dot(u)
		var along_n := ad.dot(n)
		var count := maxi(1, floori(length / 0.4))
		for c in count:
			var mid := length * (c + 0.5) / count
			var tip := Vector2(along_u, along_n) * 0.09
			var back := Vector2(-tip.y, tip.x) * 0.9
			var base := Vector2(mid, 0) - Vector2(along_u, along_n) * 0.05
			for sgn: float in [-1.0, 1.0]:
				var p0: Vector2 = base + back * sgn
				var p1 := Vector2(mid, 0) + tip
				var off := Vector2(along_u, along_n) * -0.035
				quad.call(at.call(p0.x, p0.y), at.call(p1.x, p1.y), at.call(p1.x + off.x, p1.y + off.y), at.call(p0.x + off.x, p0.y + off.y))
	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	rim.mesh = rs.commit()
	rim.material_override = _zone_mat(color.lightened(0.2))
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rim)
	return root


## The boss's big zones ("wedge", "field", CombatRules.in_mark): a grid of
## floor-hugging cells over the arena, kept where the mark covers them and
## there is floor (cells across a ledge are left out), with a bright rim
## round the wedge and round each cut-out (cover shadows); a gold gather
## ring is drawn as its own gold patch.
const AREA_CELL := 0.35


static func make_area(m: Dictionary, color: Color, space: PhysicsDirectSpaceState3D = null) -> Node3D:
	var center: Vector3 = m.center
	var radius := float(m.radius)
	var root := Node3D.new()
	root.name = "Zone"
	root.position = center
	var lift := 0.012
	var height := func(x: float, z: float) -> float:
		if space == null:
			return center.y
		return _floor_wide(space, x, z, center.y)
	var n := ceili(radius / AREA_CELL)
	var ys := {}
	for i in range(-n, n + 2):
		for k in range(-n, n + 2):
			var x := center.x + (i - 0.5) * AREA_CELL
			var z := center.z + (k - 0.5) * AREA_CELL
			if Vector2(x - center.x, z - center.z).length() <= radius + AREA_CELL * 1.5:
				ys[Vector2i(i, k)] = height.call(x, z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)   # the runes are mapped from above (_carve)
	var cells := 0
	for i in range(-n, n + 1):
		for k in range(-n, n + 1):
			var mid := Vector3(center.x + i * AREA_CELL, center.y, center.z + k * AREA_CELL)
			# Corners and middle: all in = the whole cell, none = skip, else
			# split it 4 x 4 so cut-out edges don't show big steps.
			var ins := 0
			for o: Vector2 in [Vector2.ZERO, Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
				if CombatRules.in_mark(m, mid + Vector3(o.x, 0, o.y) * AREA_CELL):
					ins += 1
			if ins == 0:
				continue
			var q: Array[Vector3] = []
			var lo := INF
			var hi := -INF
			for c in [Vector2i(i, k), Vector2i(i + 1, k), Vector2i(i + 1, k + 1), Vector2i(i, k + 1)]:
				var y: float = ys.get(c, NAN)
				if is_nan(y):
					break
				lo = minf(lo, y)
				hi = maxf(hi, y)
				q.append(Vector3((c.x - 0.5) * AREA_CELL, y - center.y + lift, (c.y - 0.5) * AREA_CELL))
			if q.size() < 4 or hi - lo > 0.2:
				continue
			if ins == 5:
				for v in [q[0], q[2], q[1], q[0], q[3], q[2]]:
					st.add_vertex(v)
				cells += 1
				continue
			const SUB := 4
			for si in SUB:
				for sk in SUB:
					var u0 := float(si) / SUB
					var v0 := float(sk) / SUB
					var u1 := u0 + 1.0 / SUB
					var v1 := v0 + 1.0 / SUB
					var sm := mid + Vector3(u0 + 0.5 / SUB - 0.5, 0, v0 + 0.5 / SUB - 0.5) * AREA_CELL
					if not CombatRules.in_mark(m, sm):
						continue
					var bl := func(u: float, v: float) -> Vector3:   # q: (0,0) (1,0) (1,1) (0,1)
						return q[0].lerp(q[1], u).lerp(q[3].lerp(q[2], u), v)
					var s00: Vector3 = bl.call(u0, v0)
					var s10: Vector3 = bl.call(u1, v0)
					var s11: Vector3 = bl.call(u1, v1)
					var s01: Vector3 = bl.call(u0, v1)
					for v in [s00, s11, s10, s00, s01, s11]:
						st.add_vertex(v)
			cells += 1
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	if cells > 0:
		fill.mesh = st.commit()
	fill.material_override = _carve(_zone_mat(Color(color, ZONE_FILL)))
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	# Rims: outlines on the floor.
	var lines: Array = []
	if String(m.kind) == "wedge":
		var dir: Vector3 = m.dir
		var half := deg_to_rad(float(m.half))
		var arc: Array[Vector2] = [Vector2.ZERO]
		var steps := 24
		for s in steps + 1:
			var a := -half + 2 * half * s / steps
			arc.append(Vector2(dir.x, dir.z).rotated(a) * radius)
		arc.append(Vector2.ZERO)
		lines.append(arc)
	for c in m.get("cut", []):
		if String(c.get("kind", "")) == "strip":
			var a: Vector3 = c.a
			var b: Vector3 = c.b
			var u := Vector2(b.x - a.x, b.z - a.z).normalized()
			var w := Vector2(-u.y, u.x) * float(c.width) / 2
			var a2 := Vector2(a.x - center.x, a.z - center.z)
			var b2 := Vector2(b.x - center.x, b.z - center.z)
			lines.append([a2 + w, b2 + w, b2 - w, a2 - w, a2 + w])
	var rs := SurfaceTool.new()
	rs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ribbon := 0
	for line in lines:
		for j in (line as Array).size() - 1:
			var p0: Vector2 = line[j]
			var p1: Vector2 = line[j + 1]
			var seg := maxi(1, ceili(p0.distance_to(p1) / 0.3))
			var side := (p1 - p0).normalized().orthogonal() * 0.025
			for t in seg:
				var s0 := p0.lerp(p1, float(t) / seg)
				var s1 := p0.lerp(p1, float(t + 1) / seg)
				var pts: Array[Vector3] = []
				for pp: Vector2 in [s0 + side, s1 + side, s1 - side, s0 - side]:
					var y: float = height.call(center.x + pp.x, center.z + pp.y)
					if is_nan(y):
						break
					pts.append(Vector3(pp.x, y - center.y + lift + 0.002, pp.y))
				if pts.size() < 4:
					continue
				for v in [pts[0], pts[1], pts[2], pts[0], pts[2], pts[3]]:
					rs.add_vertex(v)
				ribbon += 1
	if ribbon > 0:
		var rim := MeshInstance3D.new()
		rim.name = "Rim"
		rim.mesh = rs.commit()
		rim.material_override = _zone_mat(color.lightened(0.2))
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(rim)
	for c in m.get("cut", []):
		if String(c.get("color", "")) == "gold":
			var ring := make_zone(c.center, float(c.radius), zone_color("gold"), false, [], space)
			ring.name = "GatherRing"
			ring.position = (c.center as Vector3) - center
			var gf := ring.get_node("Fill") as MeshInstance3D
			(gf.material_override as StandardMaterial3D).albedo_color.a = 0.3
			root.add_child(ring)
	root.set_meta("cells", cells)
	return root


## The floor under (x, z) within 1.5 m of `near_y` (boss arenas have steps
## and slopes), NAN when there is none.
static func _floor_wide(space: PhysicsDirectSpaceState3D, x: float, z: float, near_y: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, near_y + 1.5, z), Vector3(x, near_y - 1.5, z), HoleBuilder.FLOOR_LAYER)
	var hit := space.intersect_ray(q)
	return NAN if hit.is_empty() else float(hit.position.y)


## A danger zone's fill is a thin wash with rows of worn runes chalked in
## it, not a flat sheet of colour. The runes carry the fill's full strength.
const ZONE_FILL := 0.42
const ZONE_WASH := 0.2      # of ZONE_FILL, between the runes
const RUNE_TILE := 1.6       # metres one picture of 4 x 4 runes covers
static var _rune_tex: ImageTexture


## World-mapped, so runes run on from zone to zone and never stretch.
static func _carve(m: StandardMaterial3D) -> StandardMaterial3D:
	m.albedo_texture = rune_texture()
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 8.0
	m.uv1_scale = Vector3.ONE / RUNE_TILE
	return m


## Runes as strokes on a 4 wide, 6 tall grid.
const RUNES := [
	[[1, 0, 1, 6], [1, 0, 3, 2], [1, 2, 3, 4]],
	[[1, 0, 1, 6], [1, 1, 3, 3], [3, 3, 1, 5]],
	[[1, 0, 1, 6], [3, 0, 3, 6], [1, 2, 3, 4]],
	[[2, 0, 2, 6], [2, 0, 0, 2], [2, 0, 4, 2]],
	[[1, 0, 1, 6], [1, 0, 3, 1], [3, 1, 1, 3], [1, 3, 3, 6]],
	[[0, 1, 4, 5], [4, 1, 0, 5]],
	[[3, 0, 1, 2], [1, 2, 3, 4], [3, 4, 1, 6]],
	[[2, 0, 2, 6], [0, 2, 2, 4], [4, 2, 2, 4]],
]


static func rune_texture() -> ImageTexture:
	if _rune_tex:
		return _rune_tex
	const N := 256
	const CELL := 64
	var wear := FastNoiseLite.new()
	wear.seed = 7
	wear.frequency = 0.09
	var img := Image.create(N, N, true, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, ZONE_WASH))
	for cy in 4:
		for cx in 4:
			var strokes: Array = RUNES[(cx * 3 + cy * 5) % RUNES.size()]
			for y in CELL:
				for x in CELL:
					var p := Vector2(x - 20, y - 14) / 6.0
					var d := INF
					for s: Array in strokes:
						d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2(s[0], s[1]), Vector2(s[2], s[3]))))
					var ink := smoothstep(0.55, 0.3, d)
					if ink <= 0.0:
						continue
					ink *= smoothstep(-0.45, 0.05, wear.get_noise_2d(cx * CELL + x, cy * CELL + y))
					img.set_pixel(cx * CELL + x, cy * CELL + y, Color(1, 1, 1, lerpf(ZONE_WASH, 1.0, ink)))
	img.generate_mipmaps()
	_rune_tex = ImageTexture.create_from_image(img)
	return _rune_tex


static func _zone_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = c
	return m


## Recovery items taken and heal spots used up since the last state.
func _sync_pickups(prev: CombatRules) -> void:
	for it in rules.items:
		var pk: Pickup = pickups.get(int(it.id))
		if pk and it.taken and not pk.used:
			pk.collect()
			_float_text(pk.global_position + Vector3(0, 0.3, 0), "+" + HEART, Color(1, 0.75, 0.3))
			if prev != null:
				CombatSound.play(game, pk.global_position, "heal")
		elif pk and not it.taken and pk.used:
			pk.restore()
		var pr: Present = presents.get(int(it.id))
		if pr and it.taken and not pr.popped:
			if prev == null:
				pr.remove_now()
			else:
				_pop(pr)
		elif pr and not it.taken and pr.popped:
			pr.restore()
	for sp in rules.spots:
		var pk: Pickup = pickups.get(int(sp.id))
		if pk and sp.get("lantern", false) and sp.lit and not pk.lit:
			pk.light(prev != null)
		if pk and int(sp.charges) == 0 and not pk.used:
			pk.spend()


## The zones that were marked flash, the cutouts hop, hit balls show -1.
func _play_enemy_phase(prev: CombatRules) -> void:
	for c in cutouts.values():
		(c as Cutout).attack()
	_mark_nodes = {}   # these patches flash and go; the next marks get new ones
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
		elif int(h.get("heal", 0)) > 0:
			_float_text(where + Vector3(0, 0.15, 0), "+1 " + HEART, Color(0.45, 1.0, 0.5))
		elif int(h.damage) > 0:
			_float_text(where + Vector3(0, 0.15, 0), "-1 " + HEART, Color(1, 0.3, 0.25))
		if h.has("to") and h.player == my_id():
			game.ball.place(h.to)   # shoved by a shield wall or a patroller
	if prev != null:
		for m in prev.marks:
			if m.get("boulder", false):
				_roll_boulder(m.a, m.b)
			elif m.get("snow", false):
				_throw_snowball(m.from, m.center, float(m.radius))
	if rules.hits.any(func(h): return int(h.get("heal", 0)) > 0):
		CombatSound.play(game, game.ball.global_position, "heal", -6.0)
	for h in rules.hits:
		if int(h.damage) > 0:
			var at: Vector3 = game.ball.global_position if h.player == my_id() or not _remote.has(h.player) \
					else (_remote[h.player].node as Node3D).global_position
			CombatSound.play(game, at, "hit")
			break


## The snowman's snowball: a white ball lobbed in a high arc that bursts
## where it lands and leaves fresh snow there, over felt and tracks alike.
## Every machine lays the same snow at the same moment of the enemy phase.
const SNOWBALL_FLIGHT := 0.55

func _throw_snowball(from: Vector3, to: Vector3, radius: float) -> void:
	var ball := MeshInstance3D.new()
	ball.name = "Snowball"
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	sm.radial_segments = 12
	sm.rings = 6
	ball.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.96, 0.97, 1.0)
	mat.roughness = 1.0
	ball.material_override = mat
	game.add_child(ball)
	var a := from + Vector3(0, 0.5, 0)
	var b := to + Vector3(0, 0.05, 0)
	var top := 1.2 + CombatRules._flat(a, b) * 0.2
	ball.global_position = a
	var fly := func(u: float) -> void:
		var p := a.lerp(b, u)
		p.y += top * 4.0 * u * (1.0 - u)
		ball.global_position = p
	var tw := ball.create_tween()
	tw.tween_method(fly, 0.0, 1.0, SNOWBALL_FLIGHT)
	tw.tween_callback(func():
		_snow_lands(to, radius)
		ball.queue_free())


func _snow_lands(at: Vector3, radius: float) -> void:
	if game.ball.snow:
		game.ball.snow.cover(Vector2(at.x, at.z), radius)
	CombatSound.play(game, at, "snowball", -5.0)
	var p := CPUParticles3D.new()
	p.name = "SnowBurst"
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 30
	p.lifetime = 0.6
	var m := SphereMesh.new()
	m.radius = 0.018
	m.height = 0.036
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.96, 0.97, 1.0)
	m.material = mat
	p.mesh = m
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius * 0.5
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.6
	p.gravity = Vector3(0, -5, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	game.add_child(p)
	p.global_position = at + Vector3(0, 0.05, 0)
	p.emitting = true
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)


## The troll bowler's boulder rolls down its lane and crumbles at the end.
## Where the theme dresses him as the barrel-roller (chapter 2's reef) it is
## a barrel on its side: the same size, speed and lane.
func _roll_boulder(a: Vector3, b: Vector3) -> void:
	var rock := MeshInstance3D.new()
	var theme := game.get("theme") as HoleTheme
	var barrel := theme != null and String(theme.enemy_looks.get(CombatRules.BOWLER, "")) == "barrel_roller"
	rock.name = "Barrel" if barrel else "Boulder"
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	if barrel:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.13
		cm.bottom_radius = 0.13
		cm.height = 0.3
		cm.radial_segments = 10
		cm.rings = 1
		rock.mesh = cm
		mat.albedo_color = Color(0.58, 0.4, 0.22)
	else:
		var sm := SphereMesh.new()
		sm.radius = 0.16
		sm.height = 0.3
		rock.mesh = sm
		mat.albedo_color = Color(0.5, 0.48, 0.46)
	rock.material_override = mat
	game.add_child(rock)
	var lift := Vector3(0, 0.15, 0)
	rock.global_position = a + lift
	var dist := CombatRules._flat(a, b)
	var axis := Vector3.UP.cross((b - a).normalized()).normalized()
	# A barrel lies with its length across the lane.
	var lie := Basis(Quaternion(Vector3.UP, axis)) if barrel and axis != Vector3.ZERO else Basis()
	rock.global_basis = lie
	var t := clampf(dist / 8.0, 0.25, 0.75)
	var tw := rock.create_tween()
	tw.tween_property(rock, "global_position", b + lift, t)
	if axis != Vector3.ZERO:
		tw.parallel().tween_method(func(ang: float): rock.global_basis = Basis(axis, ang) * lie, 0.0, dist / 0.16, t)
	tw.tween_property(rock, "scale", Vector3.ONE * 0.01, 0.2)
	tw.tween_callback(rock.queue_free)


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
			var c := make_cairn(p.name if id != my_id() else "you", p.cairn, p.get("cairn_reach", []), _space())
			game.add_child(c)
			c.global_position = p.cairn
			_cairns[id] = c


static func make_cairn(who: String, at := Vector3.ZERO, reach: Array = [], space: PhysicsDirectSpaceState3D = null) -> Node3D:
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
	var ring := make_zone(at, CombatRules.REVIVE_RADIUS, Color(0.95, 0.95, 1.0), false, reach, space)
	ring.name = "ReviveRing"
	ring.position = Vector3.ZERO   # the cairn node sits at `at`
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
	var run := run_state()
	var par_text := "" if rules is BossFight else "  Par %d" % rules.par   # a boss hole has no par
	if run and session:
		lines.append(run.header() + ("" if rules is BossFight else "  ·  par %d" % rules.par))
	match rules.phase:
		CombatRules.PHASE_FINISHED:
			if run:
				lines.append("Party wiped!" if rules.wiped and session else
						("You fell." if rules.wiped else "Hole cleared!" + par_text))
			else:
				lines.append("Party wiped! The hole restarts." if rules.wiped and session else
						("You fell. Try the hole again." if rules.wiped else "Hole cleared!" + par_text))
		CombatRules.PHASE_ENEMY:
			lines.append("Enemy phase!")
		_:
			if me.get("fallen", false):
				lines.append("You have fallen. A friend can revive you" +
						(": stop a ball in the white ring." if full else "."))
			elif rules.can_shoot(my_id()):
				if rules is BossFight:
					lines.append("Your stroke  (round %d, stroke %d)" % [rules.round, int(me.strokes) + 1])
				elif rules.enemies.is_empty():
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
				if timer_walk:
					who = "Walk to your ball" if timer_id == my_id() else "Waiting for %s to walk over" % rules.player(timer_id).get("name", "?")
				lines.append("%s: %d s left" % [who, ceili(timer_left)])
	if rules is BossFight:
		lines.append(boss_line())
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
		if rules.clear == CombatRules.Clear.SEALED or rules.clear == CombatRules.Clear.BOSS:
			lines.append("The cup is sealed: knock over every enemy (%d left) to open it" % rules.alive_enemies())
		else:
			lines.append("Enemies standing: %d   (knock them over with your ball)" % rules.alive_enemies())
	if full:
		for n in rules.news.slice(-2):
			lines.append("· " + n)
	if rules.is_finished():
		if run:
			lines.append(run_next_line())
		elif session:
			lines.append(("%s: play it again" if rules.wiped else "%s: back to the lobby") % go_key() if session.is_host() else "Waiting for the host.")
		else:
			lines.append("R: play again   M: hole menu")
	return "\n".join(lines)


## In a run, after a hole: what happens next (countdown, or the run is over).
func run_next_line() -> String:
	var run := run_state()
	if run == null:
		return ""
	var host := session == null or session.is_host()
	if run.over and run_hole_done():
		var head := "The run is over." if run.wiped else run.result_title()
		if session == null:
			return head + ("  A: back to the hole menu" if _vr() else "  Enter or M: back to the hole menu")
		return head + ("  %s: back to the lobby" % go_key() if host else "  Waiting for the host.")
	var d := director()
	if d and d.busy:
		return "Making the next hole..."
	if d and d.next_in >= 0.0:
		return "Next hole in %d s  (%s: go now)" % [ceili(d.next_in), go_key()]
	return "Next hole coming up..."



## Boss holes: the boss's three rune pips (one cracks with each hit) and
## the phase, or that he has fallen.
func boss_line() -> String:
	var b := rules as BossFight
	if b == null:
		return ""
	var pf := b as PrankFight
	if pf:
		if pf.defeated:
			return "The pile is empty: Holly Haven is free"
		if pf.cup_open:
			return "The cup is found: hole out!"
		var left := pf.presents_left()
		var text := "Presents  wave %d of %d  %d left" % [pf.wave, pf.waves, left]
		if pf.wave_coming():
			text = "Wave %d of %d is on its way" % [pf.wave + 1, pf.waves]
		elif pf.wave == pf.waves:
			text += "  (the cup is in one)"
		return text
	var pips := ""
	for i in BossFight.STAGES:
		pips += "◇" if i < b.hits_landed else "◆"
	if b.defeated:
		return ("The Wind-Eagle is free  " if b is EagleFight else "The Mound-King has fallen  ") + pips
	return "%s  %s  phase %d of %d" % [b.boss_title(), pips, b.stage, BossFight.STAGES]


## Solo, at a glance (main.gd puts it under the hole, par and strokes):
## hearts, and the combat news that matters right now.
func solo_glance() -> String:
	if rules == null or rules.players.is_empty():
		return ""
	var me: Dictionary = rules.players[0]
	var lines: Array[String] = [hearts_text(me.hearts, me.max_hearts)]
	if rules is BossFight:
		lines.append(boss_line())
	if rules.phase == CombatRules.PHASE_ENEMY:
		lines.append("Enemy phase!")
	elif rules.phase == CombatRules.PHASE_PLAYER and me.get("safe", false) and not rules.marks.is_empty():
		lines.append("Safe from enemies this round (you fell)")
	if rules.cup_sealed() and not rules.is_finished() and not rules is PrankFight:
		lines.append("Cup sealed: knock over %d more %s" % [rules.alive_enemies(), "enemy" if rules.alive_enemies() == 1 else "enemies"])
	if rules.is_finished():
		var run := run_state()
		var again := "" if run else "  R: play again"
		if rules.wiped:
			lines.append("You fell." + ("" if run else " R: try the hole again"))
		elif me.picked_up:
			lines.append("Picked up at the stroke limit (par + 3)." + again)
		elif me.cleared:
			lines.append("Every enemy is down: hole cleared!" + again)
		elif me.holed and me.strokes < rules.par:
			lines.append("Under par: +1 " + HEART)
		if run:
			lines.append(run_next_line())
	return "\n".join(lines)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if rules == null or not rules.is_finished():
		return
	var k: int = event.keycode
	# Mark the key handled first: leaving to the menu takes this hole out of
	# the tree at once, and get_viewport() is null after that (the script
	# error froze the game on a grey screen when run from the editor, Casey
	# 2026-12-01, Enter on the scoreboard after falling on hole 9).
	if k == KEY_ENTER or k == KEY_KP_ENTER:
		if run_state() or (session and session.is_host()):
			get_viewport().set_input_as_handled()
		continue_action()


## The key that moves on after a hole: Enter on desktop, A in VR (the VR
## player's A/X does this instead of jumping to the ball once the hole is over).
func go_key() -> String:
	return "A" if _vr() else "Enter"


func _vr() -> bool:
	return game != null and game.get("is_vr") == true


## What Enter (desktop) or A / the pause menu's button (VR) would do now, as a
## button label; "" when there is nothing to do (hole still on, or a client
## waiting for the host).
func continue_label() -> String:
	if rules == null or not rules.is_finished():
		return ""
	var run := run_state()
	if run:
		if session and not session.is_host():
			return ""
		if run.over:
			return "Back to the lobby" if session else "Back to the hole menu"
		return "Next hole now" if director() else ""
	if session and session.is_host():
		return "Play it again" if rules.wiped else "Back to the lobby"
	return ""


## Do what continue_label() says. Returns false when there was nothing to do.
func continue_action() -> bool:
	if continue_label() == "":
		return false
	if run_state():
		run_continue()
	elif rules.wiped:
		session.start_match(session.hole)
	else:
		session.back_to_lobby()
	return true


## Run, after a hole (Enter): the next hole now, or once the run is over,
## back to the hole menu (solo) or the lobby (host). Clients wait.
func run_continue() -> void:
	var run := run_state()
	if run == null or rules == null or not rules.is_finished():
		return
	if session and not session.is_host():
		return
	if run.over:
		if session:
			session.back_to_lobby()
		else:
			game.back_to_menu()
	elif director():
		director().next_hole()
