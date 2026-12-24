extends SceneTree
## Performance probe: plays scenarios in a real window and writes frame time,
## render CPU/GPU time, draw calls, primitives, physics and script cost per
## scenario, so optimisation passes can compare against a baseline (see
## HANDOVER.md "Performance").
##
##   godot --path . -s res://tools/perf_probe.gd -- --desktop [--only=busy,moving,vr,run,coop,chapter,barrow] [--out=<file.json>] [--size=1832x1920] [--quest]
##
## --quest applies the Quest (Android) quality overrides from project.godot
## (2 shadow splits), so their cost shows on the PC.
##
## Needs a window (not --headless): rendering is half of what it measures.
## Vsync is turned off so frame times show the real cost, not the monitor.
##
## Scenarios:
##  busy   a generated difficulty 5 combat-focused hole at full campaign progress
##         (3-5 enemies, zones, maybe a heal spot), putted with planner shots
##         through several rounds and enemy phases, plus an overview camera
##         that sees the whole hole (worst case for draw calls)
##  moving the Moving Parts sampler (gate, sliding wall, piston) with a slime,
##         a patroller and a troll bowler added
##  vr     the busy hole with the VR player swapped in (no headset, so the
##         hands stay still; measures its per-frame script cost)
##  run    a solo 9-hole Normal run, every hole finished by reports: hole
##         load hitches, per-hole draw calls, memory and node counts (leaks)
##  coop   a 1-hole LAN co-op run (the busy hole) against a headless guest
##         (tests/net_peer.gd) on 127.0.0.1: the host's frame while both putt
##  chapter chapter 1 as a solo Normal run (9 random + 9 handcrafted holes,
##         18 in all), finished by reports like `run`; `--from=N` plays only
##         handcrafted holes N..9
##  barrow chapter 1's finale (Gates of Golfhalla) played alone in its barrow
##         room: the heaviest single hole with scenery
##  style_a, style_b  the art style test rooms (palette / hand-painted) round
##         the Barrow Mound hole; only run when named in --only

var out_path := "user://perf_probe.json"
var only: Array = []
var results := {}

# Per-frame samples for the scenario being measured.
var _rec := false
var _frames: Array[Dictionary] = []
var _phys_script_us: Array[int] = []
var _proc_script_us: Array[int] = []
var _last_frame_us := 0
var _marks: Node


## Timestamps the start and end of every physics and idle frame's script
## callbacks (lowest and highest priority run first and last).
class Marker extends Node:
	var probe
	var is_end := false
	var _t0 := 0

	func _init(p, end: bool) -> void:
		probe = p
		is_end = end
		process_priority = 1000000 if end else -1000000
		process_physics_priority = 1000000 if end else -1000000
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _physics_process(_d: float) -> void:
		probe._phys_mark(is_end)

	func _process(_d: float) -> void:
		probe._proc_mark(is_end)


var _phys_t0 := 0
var _proc_t0 := 0
var _phys_end := 0
var _phys_end_frame := -1
## Engine side of a physics tick (the step, sync and query flush): the gap
## from one tick's last script to the next tick's first, counted only when
## both ticks ran in the same frame (run headless with --maxfps=10 so most do).
var _step_us: Array[int] = []


func _phys_mark(end: bool) -> void:
	var now := Time.get_ticks_usec()
	var frame := Engine.get_process_frames()
	if not end:
		if _rec and frame == _phys_end_frame:
			_step_us.append(now - _phys_end)
		_phys_t0 = now
	else:
		if _rec:
			_phys_script_us.append(now - _phys_t0)
		_phys_end = now
		_phys_end_frame = frame


func _proc_mark(end: bool) -> void:
	var now := Time.get_ticks_usec()
	if not end:
		_proc_t0 = now
		return
	_proc_script_us.append(now - _proc_t0)
	if _rec:
		_sample(now)


func _sample(now: int) -> void:
	var vp := root.get_viewport_rid()
	_frames.append({
		"frame": (now - _last_frame_us) / 1000.0 if _last_frame_us > 0 else 0.0,
		"cpu": RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
		"gpu": RenderingServer.viewport_get_measured_render_time_gpu(vp),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"prims": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"physics": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"process": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"proc_script": (_proc_script_us[-1] if not _proc_script_us.is_empty() else 0) / 1000.0,
	})
	_last_frame_us = now


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			only = Array(a.trim_prefix("--only=").split(","))
		elif a == "--grey-box":   # the tiles without their stonework, to compare
			HoleTheme.grey_box = true
		elif a == "--window":   # only the holes near the party, to compare
			ChapterStage.keep_all = false
		elif a == "--quest":
			ProjectSettings.set_setting(StageView.FAR_SETTING, 20.0)
			# Quest (Android) quality settings on this PC: what project.godot's
			# `.android` overrides give a Quest build.
			ProjectSettings.set_setting(HoleTheme.SHADOW_SPLITS_SETTING, 2)
			results["quest_settings"] = true
		elif a.begins_with("--maxfps="):
			Engine.max_fps = int(a.trim_prefix("--maxfps="))
		elif a.begins_with("--size="):
			var wh := a.trim_prefix("--size=").split("x")
			DisplayServer.window_set_size(Vector2i(int(wh[0]), int(wh[1])))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_marks = Node.new()
	_marks.name = "PerfMarks"
	root.add_child(_marks)
	_marks.add_child(Marker.new(self, false))
	_marks.add_child(Marker.new(self, true))
	results["machine"] = {"cpu": OS.get_processor_name(), "gpu": RenderingServer.get_video_adapter_name(),
			"window": DisplayServer.window_get_size(), "renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method"),
			"physics_tps": Engine.physics_ticks_per_second, "date": Time.get_datetime_string_from_system()}
	CombatReferee.enemy_phase_time = 1.1
	if _want("busy") or _want("vr"):
		var h := busy_hole()
		if _want("busy"):
			await _hole_scenario("busy", h, false)
		if _want("vr"):
			await _hole_scenario("vr", h, true)
	if _want("moving"):
		await _hole_scenario("moving", moving_hole(), false)
	if _want("barrow"):
		var bh := HoleData.load_json("res://holes/dungeon/c1_18_golfhalla.json")
		await _hole_scenario("barrow", bh, false)
	# Art style test rooms (tools/make_style_tests.gd); only when asked for.
	for st in ["style_a", "style_b"]:
		if only.has(st):
			var sh := HoleData.load_json("res://holes/style_test/%s.json" % ("style_a_palette" if st == "style_a" else "style_b_painted"))
			await _hole_scenario(st, sh, false)
	if _want("run"):
		await _run_scenario("run", null)
	if _want("chapter"):
		var old_progress := ChapterDef.progress_path
		ChapterDef.progress_path = "user://perf_progress.cfg"   # never mark Casey's chapter cleared
		var def: ChapterDef = ChapterDef.all()[0]
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--chapter="):   # another chapter by id; give it before --from
				for c: ChapterDef in ChapterDef.all():
					if c.id == a.trim_prefix("--chapter="):
						def = c
			if a.begins_with("--from="):   # only the handcrafted holes from this one (1-9)
				def = def.subset(int(a.trim_prefix("--from=")) - 1)
		await _run_scenario("chapter", def)
		ChapterDef.progress_path = old_progress
	if _want("coop"):
		await _coop_scenario()
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(results, "  "))
	f.close()
	print("\n" + report_text(results))
	print("wrote ", ProjectSettings.globalize_path(out_path))
	quit(0)


func _want(s: String) -> bool:
	return only.is_empty() or only.has(s)


# ------------------------------------------------------------------ holes

## A generated difficulty 5 combat-focused hole at the end of the campaign
## (the busiest the generator makes). Fixed seeds, so the baseline repeats.
static func busy_hole() -> HoleData:
	var best: HoleData = null
	# 102 was the first match on 2026-12-02; the loop finds another if the generator changes.
	for seed in [102] + range(100, 160):
		var h := HoleGenerator.generate(5, seed, HoleGenerator.DEFAULT_ATTEMPTS, 1.0)
		if h == null:
			continue
		var m: Dictionary = h.get_meta("generator", {})
		if m.get("combat_focus", false) and int(m.get("enemies", 0)) >= 4:
			h.hole_name = "Busy combat hole (seed %d)" % seed
			return h
		if best == null:
			best = h
	return best


static func moving_hole() -> HoleData:
	var h := HoleData.load_json("res://holes/moving_sampler.json")
	for e in CombatRules.place_enemies(h, 7, [CombatRules.SLIME, CombatRules.PATROLLER, CombatRules.BOWLER]):
		h.objects.append(CombatRules.enemy_object(e))
	h.hole_name = "Moving sampler + 3 enemies"
	return h


func _start_hole(h: HoleData, vr: bool) -> Node:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	var t := Time.get_ticks_usec()
	root.add_child(main)
	current_scene = main
	var build_ms := (Time.get_ticks_usec() - t) / 1000.0
	main.set_meta("build_ms", build_ms)
	_experiments(main)
	if vr:
		var old: Node = main.player
		var p: Node = load("res://scripts/vr_player.gd").new()
		p.name = "VRPlayer"
		p.game = main
		main.player = p
		main.add_child(p)
		old.queue_free()
	return main


func _hole_scenario(name: String, h: HoleData, vr: bool) -> void:
	print("scenario ", name, ": ", h.hole_name)
	var main := _start_hole(h, vr)
	await _wait(1.5)
	var r := {"hole": h.hole_name, "objects": h.objects.size(), "build_ms": main.get_meta("build_ms"),
			"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			"lights": root.find_children("*", "Light3D", true, false).size(),
			"meshes": root.find_children("*", "MeshInstance3D", true, false).size(),
			"bodies": root.find_children("*", "CollisionObject3D", true, false).size()}
	# Standing at the tee, the player's own camera.
	await _measure(2.0)
	r["idle"] = _stats()
	# Play: planner putts through rounds and enemy phases.
	var cp: CombatPlay = main.combat
	var planner := HolePlanner.new(h)
	var t0 := Time.get_ticks_msec()
	var phases := 0
	var last := ""
	_begin()
	while Time.get_ticks_msec() - t0 < 12000 and not cp.rules.is_finished():
		await process_frame
		if cp.rules.phase != last:
			last = cp.rules.phase
			if last == CombatRules.PHASE_ENEMY:
				phases += 1
		if main.can_putt():
			var at: Vector3 = main.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			main.take_putt(shot.dir if not shot.is_empty() else h.cup - at, shot.speed if not shot.is_empty() else 2.0)
	_rec = false
	r["play"] = _stats()
	r["play"]["enemy_phases"] = phases
	r["play"]["zones_max"] = r["play"].get("zones_max", 0)
	# Overview: a camera over the whole hole (VR players can look across it).
	var cam := Camera3D.new()
	main.add_child(cam)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for t in h.tiles:
		var p := Vector3(t.x, t.y * TileCatalog.STEP, t.z) * Vector3(TileCatalog.CELL, 1, TileCatalog.CELL)
		lo = lo.min(p)
		hi = hi.max(p)
	var mid := (lo + hi) / 2.0
	var span := maxf(hi.x - lo.x, hi.z - lo.z) + 4.0
	cam.look_at_from_position(mid + Vector3(span * 0.35, span * 0.7, span * 0.6), mid)
	cam.current = true
	await _wait(0.3)
	await _measure(2.0)
	r["overview"] = _stats()
	results[name] = r
	main.queue_free()
	current_scene = null
	await _wait(0.3)


## --exp=a,b: switch a feature off to see what it costs (not for baselines).
func _experiments(main: Node) -> void:
	var exp := []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--exp="):
			exp = Array(a.trim_prefix("--exp=").split(","))
	if exp.is_empty():
		return
	results["experiments"] = exp
	for l in main.find_children("*", "DirectionalLight3D", true, false):
		if exp.has("noshadow"):
			l.shadow_enabled = false
		if exp.has("pssm2"):
			(l as DirectionalLight3D).directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		if exp.has("ortho"):
			(l as DirectionalLight3D).directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	for l in main.find_children("*", "OmniLight3D", true, false):
		if exp.has("nolights"):
			l.visible = false
	var env: WorldEnvironment = main.find_children("*", "WorldEnvironment", true, false)[0]
	if exp.has("nofog"):
		env.environment.fog_enabled = false
	if exp.has("nomsaa"):
		root.msaa_3d = Viewport.MSAA_DISABLED
	if exp.has("nograin"):
		for m in main.find_children("*", "MeshInstance3D", true, false):
			var mat = (m as MeshInstance3D).material_override
			if mat is ShaderMaterial:
				(m as MeshInstance3D).visible = false
	if exp.has("hidecsg"):
		for c in main.find_children("*", "CSGShape3D", true, false):
			(c as CSGShape3D).visible = false


# ------------------------------------------------------------------ run

func _run_scenario(key: String, def: ChapterDef) -> void:
	print("scenario ", key)
	var old_delay := RunDirector.next_delay
	RunDirector.next_delay = 60.0
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 42, 9, def)
	var count: int = d.state.length
	var holes := []
	var t_start := Time.get_ticks_usec()
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC)
	# From asking for the hole to its first player phase: the load hitch.
	var t := Time.get_ticks_usec()
	_begin()
	d.start()
	for i in count:
		var game: Node = await _game()
		if game == null:
			break
		var ready_ms := (Time.get_ticks_usec() - t) / 1000.0
		await _wait(0.6)
		_rec = false
		var load_s := _stats()
		var hr := {"hole": i + 1, "difficulty": d.state.difficulty_for(i), "enemies": game.hole.objects.filter(
				func(o): return HoleBuilder.ENEMY_TYPES.has(o.type)).size(),
				"ready_ms": ready_ms, "worst_frame_ms": load_s.frame_max,
				"built": game.stage.built_indices().size() if game.get("stage") else 1,   # connected run: holes in the tree
				"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
				"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
				"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				"mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1)}
		await _measure(1.0)
		var s := _stats()
		hr["frame_ms"] = s.frame_mean
		hr["draws"] = s.draws_mean
		hr["prims"] = s.prims_mean
		holes.append(hr)
		print("  hole %d ready in %.0f ms, worst frame %.1f ms, %d draws, %d holes built" % [i + 1, hr.ready_ms, hr.worst_frame_ms, hr.draws, hr.built])
		# Finish the hole by reports (par each), then go on at once.
		var cp: CombatPlay = game.combat
		var n := 0
		var t_fin := Time.get_ticks_msec()
		while not cp.rules.is_finished():
			await process_frame
			if Time.get_ticks_msec() - t_fin > 20000:
				print("  hole %d did not finish by reports: %s" % [i + 1, cp.rules.to_dict()])
				break
			for who in cp.referee.rules.players:   # a wipe would end the run
				if key == "chapter" and who.hearts > 0:
					who.hearts = maxi(who.hearts, who.max_hearts)
			if cp.referee.rules.can_shoot(1):
				n += 1
				# Chapter holes are holed at once: 18 holes of enemy phases at par can wipe the golfer.
				var done: bool = n >= game.hole.par or key == "chapter"
				cp.referee.shot_done(1, cp.referee.rules.round, game.hole.cup if done else game.ball.global_position, done)
		await _wait(0.3)
		if i < count - 1:
			t = Time.get_ticks_usec()
			_begin()
			d.next_hole()
	results[key] = {"holes": holes, "total_s": (Time.get_ticks_usec() - t_start) / 1e6,
			"mem_growth_mb": snappedf((Performance.get_monitor(Performance.MEMORY_STATIC) - mem0) / 1048576.0, 0.1)}
	RunDirector.stop(self)
	RunDirector.next_delay = old_delay
	if current_scene:
		current_scene.queue_free()
		current_scene = null
	await _wait(0.5)


func _game() -> Node:
	var t := Time.get_ticks_msec()
	while true:
		await process_frame
		var g := current_scene
		if Time.get_ticks_msec() - t > 20000:
			var rules = g.combat.rules if g and g.get("combat") != null else null
			print("  no hole to play after 20 s: scene ", g, ", phase ", rules.phase if rules else "none")
			return null
		if g and not g.is_queued_for_deletion() and g.is_inside_tree() and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			return g
	return null


# ------------------------------------------------------------------ co-op

func _coop_scenario() -> void:
	print("scenario coop")
	var session := NetSession.instance(self)
	var port := 38000 + randi() % 4000
	if session.host(port, "Host") != "":
		results["coop"] = {"error": "could not host"}
		return
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--fixed-fps", "90",
			"--path", ProjectSettings.globalize_path("res://"), "-s", "res://tests/net_peer.gd", "--",
			"--port=%d" % port, "--name=Guest", "--result=user://perf_peer.json"])
	var t0 := Time.get_ticks_msec()
	while session.join_order.size() < 2 and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	if session.join_order.size() < 2:
		results["coop"] = {"error": "guest did not join"}
		OS.kill(pid)
		return
	var h := busy_hole()
	var entries := []
	for id in session.join_order:
		entries.append({"id": id, "name": session.player_name(id)})
	RunDirector.next_delay = 0.5
	var director := RunDirector.begin(self, "normal", entries, session, 5, 1)
	director.hole_source = func(_i): return h
	director.start()
	var planner: HolePlanner = null
	var started := false
	t0 = Time.get_ticks_msec()
	var t_play := 0
	while Time.get_ticks_msec() - t0 < 40000 and not director.state.over:
		await process_frame
		var game: Node = current_scene
		if game == null or game.get("combat") == null or game.is_queued_for_deletion():
			continue
		var rules := session.combat
		if rules == null or rules.phase == CombatRules.PHASE_WAITING:
			continue
		if not started:
			started = true
			await _wait(1.0)
			_begin()
			t_play = Time.get_ticks_msec()
		if rules.is_finished() or Time.get_ticks_msec() - t_play > 15000:
			break
		if game.can_putt():
			if planner == null:
				planner = HolePlanner.new(game.hole)
			var at: Vector3 = game.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
			var shot := planner.next_shot(at)
			game.take_putt(shot.dir if not shot.is_empty() else game.hole.cup - at, shot.speed if not shot.is_empty() else 2.0)
	_rec = false
	var r := {"hole": h.hole_name, "play": _stats() if started else {}}
	# Bandwidth is not measured: ENetConnection.pop_statistic reads 0 here.
	if t_play > 0:
		r["seconds"] = snappedf((Time.get_ticks_msec() - t_play) / 1000.0, 0.1)
	results["coop"] = r
	RunDirector.stop(self)
	if current_scene:
		current_scene.queue_free()
		current_scene = null
	await _wait(0.2)
	session.leave()
	await _wait(1.0)
	OS.kill(pid)


# ------------------------------------------------------------------ stats

func _begin() -> void:
	_frames.clear()
	_phys_script_us.clear()
	_step_us.clear()
	_last_frame_us = 0
	_rec = true


func _measure(seconds: float) -> void:
	_begin()
	await _wait(seconds)
	_rec = false


func _stats() -> Dictionary:
	var f := _frames.slice(1)   # the first frame's interval is from before recording
	if f.is_empty():
		return {}
	var out := {"frames": f.size()}
	for k in ["frame", "cpu", "gpu", "draws", "objects", "prims", "physics", "process", "proc_script"]:
		var v: Array = f.map(func(s): return float(s[k]))
		v.sort()
		var sum := 0.0
		for x in v:
			sum += x
		out[k + "_mean"] = snappedf(sum / v.size(), 0.01)
		out[k + "_p95"] = snappedf(v[mini(v.size() - 1, int(v.size() * 0.95))], 0.01)
		out[k + "_max"] = snappedf(v[-1], 0.01)
	if not _phys_script_us.is_empty():
		var ps: Array = _phys_script_us.map(func(u): return u / 1000.0)
		ps.sort()
		var sum := 0.0
		for x in ps:
			sum += x
		out["phys_script_mean"] = snappedf(sum / ps.size(), 0.001)
		out["phys_script_p95"] = snappedf(ps[mini(ps.size() - 1, int(ps.size() * 0.95))], 0.001)
		out["phys_script_max"] = snappedf(ps[-1], 0.001)
		out["phys_ticks"] = ps.size()
	if not _step_us.is_empty():
		var st: Array = _step_us.map(func(u): return u / 1000.0)
		st.sort()
		var sum := 0.0
		for x in st:
			sum += x
		out["step_mean"] = snappedf(sum / st.size(), 0.001)
		out["step_p95"] = snappedf(st[mini(st.size() - 1, int(st.size() * 0.95))], 0.001)
		out["step_n"] = st.size()
	return out


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame


## A plain-text table of the main numbers.
static func report_text(r: Dictionary) -> String:
	var lines := ["machine: %s" % [r.get("machine", {})]]
	lines.append("%-18s %7s %7s %7s %6s %8s %7s %7s %7s" % ["scenario", "frame", "p95", "gpu", "draws", "prims", "step", "pscript", "script"])
	for name in ["busy", "moving", "barrow", "style_a", "style_b", "vr", "coop"]:
		if not r.has(name):
			continue
		for part in ["idle", "play", "overview"]:
			var s: Dictionary = r[name].get(part, {})
			if s.is_empty():
				continue
			lines.append("%-18s %7.2f %7.2f %7.2f %6d %8d %7.3f %7.3f %7.3f" % ["%s/%s" % [name, part], s.frame_mean, s.frame_p95,
					s.gpu_mean, s.draws_mean, s.prims_mean, s.get("step_mean", -1.0), s.get("phys_script_mean", 0.0), s.proc_script_mean])
	for key in ["run", "chapter"]:
		if not r.has(key):
			continue
		for hr in r[key].holes:
			lines.append("%s hole %d (d%d, %d enemies): ready %.0f ms, worst %.1f ms, frame %.2f ms, %d draws, %d prims, %d nodes, %d orphans, %.1f MB" % [
					key, hr.hole, hr.difficulty, hr.enemies, hr.ready_ms, hr.worst_frame_ms, hr.frame_ms, hr.draws, hr.prims, hr.nodes, hr.orphans, hr.mem_mb])
		lines.append("%s memory growth over %d holes: %.1f MB" % [key, r[key].holes.size(), r[key].mem_growth_mb])
	return "\n".join(lines)
