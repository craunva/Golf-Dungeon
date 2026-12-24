extends SceneTree
## Plays whole runs without a person, to find what breaks between the first
## tee and the scoreboard: script errors, runs that stop, walks with no floor,
## growing memory, a guest who sees something else than the host. Not a test
## (it takes minutes); run it after big changes to runs, chapters or scenery.
##
##   godot --headless --fixed-fps 90 --path . -s res://tools/play_through.gd -- --chapter=chapter_1 --seed=7 --runs=2
##
## --chapter=ID     a file in res://chapters, or "run" for a 9-hole run
## --seed=N         the first run's seed (the next ones count up)
## --runs=N         runs one after the other in the same process
## --mode=M         easy | normal | hard
## --from=N         start at hole N (1..): the ones before are made, not played
## --to=N           stop once on the tee of hole N
## --mortal         hearts run out (else they are filled up, so a run gets to its end)
## --wild=P         share of putts hit anywhere (default 0.1)
## --fuzz=P         chance before a putt of a replay, a walk or the help panel (0.15)
## Co-op, one process each on this PC:
## --role=host --port=N --players=2     waits for that many, then plays
## --role=guest --port=N --name=B       joins; --leave=N drops out on hole N and comes back
##
## Every putt is the planner's (HolePlanner), at the cup or at the next enemy
## or present. When it can't do something in HELP_AFTER putts (a nutcracker
## has to be hit from behind, say) the tool does it for it and counts a
## "help". Prints one line for each hole and "PROBLEM ..." for what is wrong;
## script errors are in the output as Godot prints them.

const Walks := preload("res://tools/walk_ground_probe.gd")
const HELP_AFTER := 6
const PLENTY := 9
## Real seconds without any change before a run counts as stopped.
const STALL_MS := 60000
const MAKE_MS := 180000

var _rng := RandomNumberGenerator.new()
var _role := "solo"
var _problems := 0
var _hole: HoleData          # the hole the bot is on
var _index := -1
var _planners := {}
var _tries := {}             # goal -> putts at it
var _helps := 0
var _putts := 0
var _falls := 0
var _placed := false
var _checked := false
var _rested := 0
var _done := false
var _t0 := 0
var _key := ""
var _key_at := 0
var _left := false


func _initialize() -> void:
	_run.call_deferred()
	_watch_frames()


## Report every frame that took over --slow= ms (a second): a co-op peer that stands still
## for a few seconds is dropped.
func _watch_frames() -> void:
	var last := Time.get_ticks_msec()
	while true:
		await process_frame
		var now := Time.get_ticks_msec()
		if now - last > int(_arg("slow", "1000")):
			print("SLOW frame: %.1f s, hole %d" % [(now - last) / 1000.0, _index + 1])
		last = now


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.trim_prefix("--%s=" % key)
	return fallback


func _problem(text: String) -> void:
	_problems += 1
	print("PROBLEM hole %d: %s" % [_index + 1, text])


func _run() -> void:
	# Never Casey's own progress or settings.
	var pid := OS.get_process_id()
	ChapterDef.progress_path = "user://play_through_%d_progress.cfg" % pid
	GhostLook.settings_path = "user://play_through_%d.cfg" % pid
	NetSession.settings_path = GhostLook.settings_path
	GhostLook.reload()
	GameMusic.headless_too = true
	_role = _arg("role", "solo")
	var first := int(_arg("seed", "1"))
	_rng.seed = hash([first, _role, _arg("name", "")])
	if _role == "guest":
		await _guest()
	else:
		var net: NetSession = null
		if _role == "host":
			net = NetSession.instance(self)
			var err := net.host(int(_arg("port", "24700")), "Host")
			if err != "":
				_problem("hosting: " + err)
				quit(2)
				return
			var t := Time.get_ticks_msec()
			while net.players.size() < int(_arg("players", "2")) and Time.get_ticks_msec() - t < MAKE_MS:
				await process_frame
		for r in int(_arg("runs", "1")):
			if not await _play_run(first + r, net):
				break
		if net:
			net.leave()
			for i in 30:
				await process_frame
	for p in [ChapterDef.progress_path, GhostLook.settings_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("DONE %s: %d problems" % [_role, _problems])
	quit(1 if _problems > 0 else 0)


func _guest() -> void:
	var net := NetSession.instance(self)
	if not await _join(net):
		_problem("could not join: " + net.last_message)
		return
	_reset_watch()
	while net.active:
		await process_frame
		var game := current_scene
		if game == null or not game.has_method("take_putt") or game.get("combat") == null:
			_reset_watch()   # the lobby, between runs
			continue
		if not await _step(game):
			return
		if not _left and _index + 1 >= int(_arg("leave", "999")) and _putts >= 1:
			_left = true
			print("leaving on hole %d" % (_index + 1))
			net.leave()
			for i in 60:
				await process_frame
			if not await _join(net):
				_problem("could not come back: " + net.last_message)
				return
			_hole = null
			_reset_watch()
	print("the game ended: %s" % net.last_message)


func _join(net: NetSession) -> bool:
	for attempt in 40:
		if net.join("127.0.0.1:%s" % _arg("port", "24700"), _arg("name", "Guest")) == "":
			var t := Time.get_ticks_msec()
			while net.active and not net._accepted and Time.get_ticks_msec() - t < 10000:
				await process_frame
			if net.active and net._accepted:
				return true
			net.leave()
		OS.delay_msec(500)
	return false


## One run, first tee to scoreboard and back to the hall (or lobby).
func _play_run(run_seed: int, net: NetSession) -> bool:
	var which := _arg("chapter", "chapter_1")
	var def: ChapterDef = null if which == "run" else ChapterDef.load_file("res://chapters/%s.json" % which)
	var entries: Array = [{"id": 1, "name": "You"}]
	if net:
		entries = []
		for id in net.join_order:
			entries.append({"id": id, "name": net.player_name(id)})
	if net:
		net.players_changed.connect(func(): print("players now %s, hole %d, at %.0f s" % [net.players.keys(), _index + 1, Time.get_ticks_msec() / 1000.0]))
	print("RUN %s seed %d %s %s" % [which, run_seed, _arg("mode", "normal"), _role])
	_hole = null
	_index = -1
	var d := RunDirector.begin(self, _arg("mode", "normal"), entries, net, run_seed, RunState.LENGTH, def)
	var from := int(_arg("from", "1")) - 1
	if from > 0:
		for k in from:
			d.state.holes[k] = await d._make(k)
			d.state.results.append({"hole": "", "par": 0, "scores": {}})
		d.state.index = from
		await d._go_to(from)
	else:
		await d.start()
	_reset_watch()
	while true:
		await process_frame
		var game := current_scene
		if game == null or not game.has_method("take_putt") or game.get("combat") == null:
			if _stalled("no hole on screen"):
				return false
			continue
		if not await _step(game):
			return false
		if d.state.over and game.combat.run_hole_done():
			break
	var game := current_scene
	var st := d.state
	print("RESULT %s seed %d: %s, %d of %d holes, %s" % [which, run_seed, "wiped" if st.wiped else st.result_title(),
			st.results.size(), st.length, st.totals(1)])
	if game.score_text() == "" or st.scoreboard_text() == "":
		_problem("no scoreboard")
	for i in 120:
		await process_frame
	game.combat.continue_action()
	var t := Time.get_ticks_msec()
	while current_scene == null or current_scene == game or current_scene.get("combat") != null:
		await process_frame
		if Time.get_ticks_msec() - t > STALL_MS:
			_problem("the run did not go back to the menu (label '%s', scene %s, fade %s, %s)" % [game.combat.continue_label() if is_instance_valid(game) else "", current_scene, VRFade.active(self), RunDirector.current(self)])
			return false
	for i in 120:
		await process_frame
	d = null
	print("BACK in %s: nodes %d, orphans %d, memory %d MB, objects %d" % [current_scene.name, Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), OS.get_static_memory_usage() / 1048576, Performance.get_monitor(Performance.OBJECT_COUNT)])
	if not net and RunDirector.current(self) != null:
		_problem("the run is still there after leaving it")
	return true


func _frames_of(n: int) -> void:
	for i in n:
		await process_frame


func _reset_watch() -> void:
	_key = ""
	_key_at = Time.get_ticks_msec()


func _stalled(what: String, limit := STALL_MS) -> bool:
	if Time.get_ticks_msec() - _key_at < limit:
		return false
	_problem("STOPPED: " + what)
	return true


## One frame on a hole. False: the run has stopped.
func _step(game: Node) -> bool:
	var cp: CombatPlay = game.combat
	if game.hole != _hole:
		await _start_hole(game)
		_reset_watch()   # looking the hole over took its time
	if not is_instance_valid(game) or game.hole != _hole:
		return true
	if cp == null or cp.rules == null:
		var s: NetSession = cp.session if cp else null
		return not _stalled("the hole's rules never came (%s)" % ("alone" if s == null else "active %s, players %s, loaded %s, state %s" % [
				s.active, s.players.keys(), s._loaded.keys(), s.state.get("phase", "none")]))
	var rules := cp.rules
	var stage_no: int = rules.stage if rules is BossFight else 0
	var key := "%d %d %s %d %s %d" % [_index, rules.round, rules.phase, _putts, _done, stage_no]
	if key != _key:
		_key = key
		_key_at = Time.get_ticks_msec()
	var d := RunDirector.current(self)
	if _stalled("%s" % _describe(game), MAKE_MS if d and d.busy else STALL_MS):
		return false
	if rules.is_finished():
		if not _done:
			_done = true
			_end_hole(game)
		elif d and _rng.randf() < 0.004 and not d.state.over:
			cp.continue_action()   # Enter
		return true
	if not _checked and _arrive(game):
		_checked = true
	if not "--mortal" in OS.get_cmdline_user_args():
		_fill_hearts(cp)
	if not game.can_putt() or (_index > 0 and not _checked):
		return true
	if _index + 1 >= int(_arg("to", "999")):
		await _frames_of(20)
		return false
	if _placed:
		_placed = false
		return true
	if _rng.randf() < float(_arg("fuzz", "0.15")):
		await _fool_about(game)
		if not is_instance_valid(game) or game.hole != _hole or not game.can_putt():
			return true
	await _putt(game)
	return true


func _start_hole(game: Node) -> void:
	var was := _index
	_hole = game.hole
	_index = game.hole_index if game.chapter else (game.run_state().index if game.run_state() else 0)
	if _role != "guest" and was >= 0 and _index != was + 1:
		_problem("hole %d came after hole %d" % [_index + 1, was + 1])
	_planners.clear()
	_tries.clear()
	_helps = 0
	_putts = 0
	_falls = 0
	_done = false
	_placed = false
	_checked = false
	_rested = Time.get_ticks_msec()
	await _floor_check(game)
	if not is_instance_valid(game) or game.hole != _hole:
		return
	_t0 = Time.get_ticks_msec()
	var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	if at.distance_to(game.hole.tee) > 0.3:
		_problem("the ball is at %s, the tee at %s" % [at, game.hole.tee])


## Is there floor to putt on wherever the planner would stop a ball?
func _floor_check(game: Node) -> void:
	for i in 3:
		await physics_frame
	if not is_instance_valid(game) or game.hole != _hole:
		return
	_ground_check(game)
	if game.combat and game.combat.rules is PrankFight:
		return   # an open square: planning it takes half a minute, and it is flat
	var planner := await _planner(game, {"pos": game.hole.cup, "id": -1})
	if not is_instance_valid(game) or game.hole != _hole:
		return
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var bare: Array = []
	for j in planner.waypoints.size():
		var w: Vector3 = planner.waypoints[j]
		if planner.shots_to_cup[j] < 0:
			continue   # behind a rail, say: no ball is ever sent there
		if planner._is_target_hole(j):
			continue   # the mouth of a pipe
		if is_nan(HoleBuilder.floor_below(space, w.x + 0.03, w.z + 0.03, w.y + 0.3, w.y, HoleBuilder.FLOOR_LAYER)):
			if Vector2(w.x - game.hole.cup.x, w.z - game.hole.cup.z).length() > 0.2:
				bare.append(w.snapped(Vector3.ONE * 0.01))
	if not bare.is_empty():
		var on := []
		for w: Vector3 in bare.slice(0, 4):
			var ti := planner.tile_at(Vector2(w.x, w.z))
			on.append("%s %s" % [w, game.hole.tiles[ti] if ti >= 0 else "no tile"])
		_problem("%d of %d spots have no floor, e.g. %s" % [bare.size(), planner.waypoints.size(), on])


## Does the ground round a green lie over it anywhere?
func _ground_check(game: Node) -> void:
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var lay := HoleLayout.new(game.hole)
	var over: Array = []
	var spots: Array = [Vector2(game.hole.tee.x, game.hole.tee.z), Vector2(game.hole.cup.x, game.hole.cup.z)]
	for c: Vector2i in ChapterLayout.footprint(game.hole):
		spots.append(Vector2(c) * TileCatalog.CELL)
	for p: Vector2 in spots:
		var y := lay.floor_at(p)
		if is_nan(y):
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 1.5, p.y), Vector3(p.x, y + 0.01, p.y), ChapterStage.WALK_LAYER))
		if not hit.is_empty():
			over.append("%s by %.2f m (%s)" % [p, hit.position.y - y, "%s of %s" % [hit.collider.name, hit.collider.get_parent().name if not hit.collider.get_parent().has_meta("entry") else hit.collider.get_parent().get_meta("entry").id]])
	if not over.is_empty():
		_problem("the ground covers %d of %d spots of the green, e.g. %s" % [over.size(), spots.size(), over.slice(0, 3)])


## Over to the tee: the walk must have floor all the way. A guest builds the
## scenery itself, so it gets some seconds for it. True once there.
func _arrive(game: Node) -> bool:
	var ch: ChapterLayout = game.chapter
	if ch == null or _index == 0:
		return true
	var gaps: Array = []
	if not ch.connector_to(_index).is_empty() and game.stage.built.has(_index - 1):
		gaps = Walks.missing(game.get_world_3d().direct_space_state, ch, _index)
	if not gaps.is_empty():
		# Not straight along the planned walk (the fleet's gangplanks lie
		# elsewhere): is there any way over?
		var from: Vector3 = ch.hole(_index - 1).cup
		var near := _nearest_walk(game.get_world_3d().direct_space_state, from + Vector3(0.6, 0, 0.6), game.hole.tee)
		if near > 1.0:
			if Time.get_ticks_msec() - _rested < 15000:
				return false
			_problem("no way to walk to the tee (%.1f m short); on the planned walk %d gaps, e.g. %s" % [near, gaps.size(), gaps.slice(0, 3)])
			_map(game.get_world_3d().direct_space_state, from, game.hole.tee, ch.walk_points(_index))
	if game.player.has_method("end_walk"):
		game.player.end_walk()
	return true


## How close to `goal` the desktop walker can get from floor point `from`
## (its own step rules), searched on a half-metre grid, nearest first.
func _nearest_walk(space: PhysicsDirectSpaceState3D, from: Vector3, goal: Vector3) -> float:
	const GRID := 0.5
	var up: float = game_player_const("WALK_STEP_UP")
	var drop: float = game_player_const("WALK_MAX_DROP")
	var bridge: float = game_player_const("WALK_BRIDGE")
	var seen := {Vector3i.ZERO: true}
	var open: Array = [[from.distance_to(goal), from, Vector3i.ZERO]]
	var best := from.distance_to(goal)
	var steps := 0
	while not open.is_empty() and best > 0.8 and steps < 12000:
		steps += 1
		var at := 0
		for i in open.size():
			if open[i][0] < open[at][0]:
				at = i
		var cur: Array = open[at]
		open[at] = open[-1]
		open.pop_back()
		var p: Vector3 = cur[1]
		best = minf(best, p.distance_to(goal))
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var feet := p
			var ok := true
			for k in 4:   # in steps small enough for a ledge or a rail
				var to := feet + Vector3(d.x, 0, d.y) * GRID / 4.0
				var y := HoleBuilder.floor_below(space, to.x, to.z, feet.y + up, feet.y, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
				if is_nan(y):   # a small gap is stepped over
					var past := HoleBuilder.floor_below(space, to.x + d.x * bridge, to.z + d.y * bridge, feet.y + up, feet.y, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
					if not is_nan(past) and absf(past - feet.y) < 0.1:
						y = feet.y
				if is_nan(y) or y <= feet.y - drop or Scenery.blocked(space, feet, Vector3(to.x, y, to.z)):
					ok = false
					break
				feet = Vector3(to.x, y, to.z)
			var c := Vector3i(cur[2].x + d.x, roundi((feet.y - from.y) / 0.5), cur[2].z + d.y)
			if ok and not seen.has(c):
				seen[c] = true
				open.append([feet.distance_to(goal), feet, c])
	return best


## The floors round a walk that can't be walked, half a metre a character:
## H the hole's floor, w walk floor, # a wall, C cup, T tee, + the planned walk.
func _map(space: PhysicsDirectSpaceState3D, cup: Vector3, tee: Vector3, walk: Array) -> void:
	var lo := Vector2(minf(cup.x, tee.x), minf(cup.z, tee.z)) - Vector2(5, 5)
	var hi := Vector2(maxf(cup.x, tee.x), maxf(cup.z, tee.z)) + Vector2(5, 5)
	print("walk %s" % [walk])
	for i in walk.size() - 1:
		var hs := []
		for k in 9:
			var q: Vector3 = walk[i].lerp(walk[i + 1], k / 8.0)
			var r := space.intersect_ray(PhysicsRayQueryParameters3D.create(q + Vector3.UP * 1.5, q + Vector3.DOWN * 4.0, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER))
			hs.append("-" if r.is_empty() else "%.2f%s" % [r.position.y, "H" if r.collider.collision_layer & HoleBuilder.FLOOR_LAYER else ""])
		print("  %s: %s" % [walk[i], " ".join(hs)])
	var z := lo.y
	while z < hi.y:
		var line := ""
		var x := lo.x
		while x < hi.x:
			var p := Vector2(x, z)
			var top := maxf(cup.y, tee.y) + 1.5
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, top - 6.0, z), HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER))
			var ch := " "
			if not hit.is_empty():
				ch = "H" if hit.collider.collision_layer & HoleBuilder.FLOOR_LAYER else "w"
				if Scenery.blocked(space, hit.position - Vector3(0.1, 0, 0), hit.position):
					ch = "#"
			for i in walk.size() - 1:
				if Geometry2D.get_closest_point_to_segment(p, Vector2(walk[i].x, walk[i].z), Vector2(walk[i + 1].x, walk[i + 1].z)).distance_to(p) < 0.26:
					ch = "+" if ch != " " else "-"
			for q: Array in [[cup, "C"], [tee, "T"]]:
				if p.distance_to(Vector2(q[0].x, q[0].z)) < 0.36:
					ch = q[1]
			line += ch
			x += 0.5
		print("  " + line)
		z += 0.5


func game_player_const(which: String) -> float:
	return (load("res://scripts/desktop_player.gd") as Script).get_script_constant_map()[which]


func _fill_hearts(cp: CombatPlay) -> void:
	var ref: CombatReferee = cp.session.referee if cp.session else cp.referee
	if ref == null:
		return
	for p in ref.rules.players:
		if not p.fallen:
			p.max_hearts = PLENTY
			p.hearts = PLENTY


## What this putt is for: {pos, id (enemy or present, -1: the cup)}.
func _goal(game: Node, at: Vector3) -> Dictionary:
	var rules: CombatRules = game.combat.rules
	var list: Array = []
	if rules is PrankFight and not (rules as PrankFight).cup_open:
		for pr in (rules as PrankFight).presents:
			if pr.state == PrankFight.LANDED:
				list.append({"pos": pr.pos, "id": int(pr.id)})
	elif rules.cup_sealed():
		for e in rules.enemies:
			if e.alive and (not rules is BossFight or (rules as BossFight).is_live(e)):
				list.append({"pos": e.pos, "id": int(e.id)})
	if list.is_empty():
		return {"pos": rules.cup if rules is BossFight else game.hole.cup, "id": -1}
	list.sort_custom(func(a, b): return at.distance_to(a.pos) < at.distance_to(b.pos))
	return list[0]


func _planner(game: Node, goal: Dictionary) -> HolePlanner:
	var key := str((goal.pos as Vector3).snapped(Vector3.ONE * 0.05))
	if not _planners.has(key):
		var h: HoleData = game.hole.duplicate_hole()
		h.cup = goal.pos
		if goal.id >= 0:
			var oi: int = goal.id - PrankFight.PRESENT_BASE if goal.id >= PrankFight.PRESENT_BASE else goal.id
			if oi < h.objects.size():
				h.objects.remove_at(oi)
		# On a thread: planning a big green takes seconds, and a co-op peer
		# that stands still for so long is dropped.
		_planners[key] = await _aside(func(): return HolePlanner.new(h))
	return _planners[key]


## What `work` gives, worked out on a thread while the game goes on.
func _aside(work: Callable) -> Variant:
	var made: Array = []
	var task := WorkerThreadPool.add_task(func(): made.append(work.call()))
	while not WorkerThreadPool.is_task_completed(task):
		await process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return made[0]


func _putt(game: Node) -> void:
	var ball: GolfBall = game.ball
	var cp: CombatPlay = game.combat
	var at := ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	var goal := _goal(game, at)
	var key := str(goal.pos)
	_tries[key] = int(_tries.get(key, 0)) + 1
	# No planner there: straight at it. (On the Forge-Master's floor of belts
	# it would think for minutes.)
	var square: bool = cp.rules is PrankFight or cp.rules is ForgeFight
	var planner: HolePlanner = null
	if not square:
		planner = await _planner(game, goal)
		if not is_instance_valid(game) or game.hole != _hole or not game.can_putt():
			return
	var stuck: bool = _tries[key] > HELP_AFTER
	if stuck and goal.id < 0:
		# Set the ball down near the cup.
		for k in 32:
			var o := Vector2.from_angle(TAU * k / 16.0) * (0.6 if k < 16 else 0.35)
			var p: Vector3 = goal.pos + Vector3(o.x, 0, o.y)
			if square or planner.clear(Vector2(p.x, p.z)) and absf(planner.floor_y(Vector2(p.x, p.z)) - goal.pos.y) < 0.1:
				_helps += 1
				_tries[key] = HELP_AFTER - 3
				_placed = true
				ball.place(p)
				return
	var to: Vector3 = goal.pos - at
	var shot: Dictionary = {}
	if not square:
		shot = await _aside(func(): return planner.next_shot(at))
		if not is_instance_valid(game) or game.hole != _hole or not game.can_putt():
			return
	var dir: Vector3 = shot.dir if not shot.is_empty() else Vector3(to.x, 0, to.z).normalized()
	var speed: float = shot.speed if not shot.is_empty() else (clampf(1.1 * sqrt(to.length()) + 0.4, 1.0, 6.0) if square else 3.0)
	if _rng.randf() < float(_arg("wild", "0.1")):
		dir = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)
		speed = _rng.randf_range(0.3, BallPhysics.MAX_PUTT_SPEED)
	elif not dir.is_zero_approx():
		dir = dir.rotated(Vector3.UP, _rng.randfn(0.0, 0.006))
	if dir.is_zero_approx():
		dir = Vector3.FORWARD
	if not game.take_putt(dir, speed):
		_problem("the putt was refused though can_putt said yes")
		return
	_putts += 1
	if stuck and goal.id >= 0:
		_helps += 1
		if cp.cutouts.has(goal.id):
			cp._knocked.append(goal.id)
			cp._fell(cp.cutouts[goal.id])
		elif cp.presents.has(goal.id):
			cp._on_present_hit(cp.presents[goal.id], ball)


## What a player does between putts: a replay, a walk about, the help panel.
func _fool_about(game: Node) -> void:
	match _rng.randi() % 4:
		0:
			if game.replay and game.replay.can_play():
				game.replay.play()
				for i in _rng.randi_range(5, 120):
					await process_frame
				if is_instance_valid(game) and game.replay.playing:
					if _rng.randf() < 0.5:
						game.replay.next_view()
						await process_frame
					game.replay.stop()
		1:
			if game.player.has_method("start_walk"):
				game.player.start_walk()
				var way := Vector2.from_angle(_rng.randf() * TAU)
				for i in _rng.randi_range(20, 200):
					await process_frame
					if not is_instance_valid(game) or not game.player.walking:
						return
					game.player.step_walk(way, true, 1.0 / 90.0)
				game.player.end_walk()
		2:
			game.show_help(true)
			await process_frame
			if is_instance_valid(game):
				game.show_help(false)
		3:
			GhostLook.set_current({"body": GhostLook.BODIES.pick_random() if "BODIES" in GhostLook else "shroud"})
			await process_frame


func _describe(game: Node) -> String:
	var cp: CombatPlay = game.combat
	var r := cp.rules
	var d := RunDirector.current(self)
	return "can_putt game %s combat %s checked %s, phase %s round %d waiting on %s, finished %s, shooting %s awaiting %s, ball at rest %s puppet %s at %s, holed %s, director %s" % [
			game.can_putt(), cp.can_putt(), _checked, r.phase, r.round, r.waiting_on(), r.is_finished(), cp._shooting, cp._awaiting, game.ball.at_rest, game.ball.puppet,
			game.ball.global_position, game.is_holed, "none" if d == null else "busy %s next_in %.1f holes %d over %s" % [d.busy, d.next_in, d.chapter.size() if d.chapter else -1, d.state.over]]


func _end_hole(game: Node) -> void:
	var cp: CombatPlay = game.combat
	var me := cp.rules.player(cp.my_id())
	var m := GameMusic.current(self)
	var ch: ChapterLayout = game.chapter
	var how := "holed" if me.get("holed", false) else ("picked up" if me.get("picked_up", false) else ("fallen" if me.get("fallen", false) else ("cleared" if me.get("cleared", false) else "?")))
	print("HOLE %d %s: %s in %d (par %d), %d rounds, %d enemies, helps %d, %.1f s; stand %s, scenery %d, nodes %d, orphans %d, %d MB; music %s %s" % [
			_index + 1, game.hole.hole_name, how, me.get("strokes", -1), game.hole.par, cp.rules.round, cp.rules.enemies.size(), _helps,
			(Time.get_ticks_msec() - _t0) / 1000.0, game.stage.built.keys() if game.stage else [], game.stage.scenery_nodes.size() if game.stage else 0,
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), OS.get_static_memory_usage() / 1048576,
			m.track if m else "none", m.want_over if m else []])
	# For comparing the machines of a match.
	var score: Array = []
	for p in cp.rules.players:
		score.append([p.name, p.strokes, p.hearts, p.holed, p.fallen])
	if _arg("dump", "") != "":   # to compare a guest's hole with the host's
		var f := FileAccess.open("%s_%s_%d.json" % [_arg("dump", ""), _role, _index + 1], FileAccess.WRITE)
		f.store_string(game.hole.to_json())
		f.close()
	print("SAME %d hole %s place %s scores %s" % [_index + 1, hash(game.hole.to_json()), ch.connector_to(_index).get("cells", []).size() if ch else 0, score])
