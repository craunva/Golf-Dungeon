extends SceneTree
## Renders combat phase 2 variety to PNGs for checking by eye: the three new
## cutouts (patroller, shield wall, troll bowler) with their strips, the heal
## spot and Mead Horn, and the enemy phase with the boulder rolling.
##   godot --path . -s res://tools/variety_shots.gd -- --out=<path prefix>
## Needs a window (not --headless).

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://variety_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	CombatReferee.enemy_phase_time = 3.0
	CombatReferee.settle_time = 0.05
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	var planner := HolePlanner.new(h)
	var placed := CombatRules.place_enemies(h, 5, [CombatRules.PATROLLER, CombatRules.SHIELD, CombatRules.BOWLER], planner)
	for e in placed:
		h.objects.append(CombatRules.enemy_object(e))
	var extras := CombatRules.place_extras(h, 4, ["heal_spot", CombatRules.MEAD], placed, planner)
	for e in extras:
		h.objects.append(CombatRules.enemy_object(e))
	# The Mead Horn and the Brazier near the tee, to look at them.
	if not extras.any(func(e): return e.kind == CombatRules.MEAD):
		h.objects.append(CombatRules.enemy_object({"kind": CombatRules.MEAD, "pos": h.tee + Vector3(0.5, 0, -1.0)}))
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.BRAZIER, "pos": h.tee + Vector3(-0.5, 0, -1.4)}))
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	main.combat_options = {"hearts": 3}
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var cp: CombatPlay = main.combat
	# Hurt, so the heal spot lights up.
	cp.referee.rules.player(1).hearts = 2
	cp.referee.rules._mark()
	cp.referee.rules.version += 1
	cp.referee._emit()
	await _wait(0.3)
	cam = Camera3D.new()
	cam.fov = 55
	main.add_child(cam)
	var mid := (h.tee + h.cup) / 2
	_look(mid + Vector3(0, 9, 5), mid)
	await _wait(0.3)
	await _shot(out + "overview.png")
	for e in cp.rules.enemies:
		var c: Cutout = cp.cutouts[e.id]
		var f := c.facing()
		_look(e.pos + f * 1.6 + f.cross(Vector3.UP) * 0.5 + Vector3(0, 0.9, 0), e.pos + f * 0.4)
		await _wait(0.2)
		await _shot(out + "%s.png" % e.kind)
	for pk in cp.pickups.values():
		var p: Vector3 = (pk as Node3D).global_position
		_look(p + Vector3(0.6, 0.45, 0.6), p + Vector3(0, 0.1, 0))
		await _wait(0.2)
		await _shot(out + "%s.png" % pk.kind)
	# Enemy phase: the boulder rolls down the bowler's lane.
	var bowler: Dictionary = cp.rules.enemies.filter(func(e): return e.kind == CombatRules.BOWLER)[0]
	var lane: Array = cp.rules.marks.filter(func(m): return m.enemy == bowler.id)
	if not lane.is_empty():
		var lm: Dictionary = lane[0]
		var lmid: Vector3 = (lm.a + lm.b) / 2
		_look(lmid + (lm.b - lm.a).normalized().cross(Vector3.UP) * 2.5 + Vector3(0, 1.8, 0), lmid)
	cp.referee.shot_done(1, cp.rules.round, main.ball.global_position - Vector3(0, GolfBall.RADIUS, 0), false)
	await _wait(0.35)
	await _shot(out + "enemy_phase.png")
	quit(0)


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.global_position = from
	cam.look_at(at)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var p := ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path
	print("saved %s (%s)" % [path, error_string(img.save_png(p))])
