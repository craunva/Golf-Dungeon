extends SceneTree
## Who may putt, at a glance (Casey, 2026-12-20):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_see_through.gd
## Our own club is solid while we may putt and see-through while the round
## holds us back (our ball rolling, the enemy phase); on desktop it then
## stands at the resting ball see-through instead of hiding. Other golfers'
## ghosts and clubs go very see-through (no shadow) while we may putt and
## solid again while we wait.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_putter_model()
	await _test_ghost_fade()
	await _test_in_play()
	await _test_vr()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _meshes(n: Node) -> Array:
	return n.find_children("*", "MeshInstance3D", true, false)


## Every material on every mesh under `n` is at see-through `t`: blending
## on with albedo alpha 1 - t (off when solid), or a shader's `alpha`.
func _all_at(n: Node, t: float) -> bool:
	for m in _meshes(n):
		var mi := m as MeshInstance3D
		var mats := [mi.material_override] if mi.material_override else []
		if mats.is_empty():
			for i in mi.mesh.get_surface_count():
				mats.append(mi.get_active_material(i))
		for mat in mats:
			if mat is ShaderMaterial:
				var sm := mat as ShaderMaterial
				if absf(float(sm.get_shader_parameter("alpha")) - (1.0 - t)) > 0.001 or (sm.shader.code.contains("#define SEE_THROUGH") != (t > 0.0)):
					return false
			elif mat is BaseMaterial3D:
				var bm := mat as BaseMaterial3D
				if absf(bm.albedo_color.a - (1.0 - t)) > 0.001 or ((bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA) != (t > 0.0)):
					return false
	return true


func _test_putter_model() -> void:
	var p := PutterModel.build()
	var label := Label3D.new()
	p.add_child(label)
	_check(_all_at(p, 0.0) and PutterModel.transparency_of(p) == 0.0, "a new club is solid")
	for i in 20:
		PutterModel.fade_toward(p, PutterModel.WAIT_TRANSPARENCY, 0.02)
	_check(_all_at(p, PutterModel.WAIT_TRANSPARENCY) and _meshes(p).size() == 3,
			"it fades to see-through, every mesh (shaft, grip, head)")
	_check(label.modulate.a == 1.0 and label.transparency == 0.0, "a label on the club (VR hearts) stays solid")
	var other := PutterModel.build()
	_check(_all_at(other, 0.0), "another club is untouched (each club fades its own materials)")
	other.free()
	PutterModel.fade_toward(p, 0.0, 0.02)
	var mid := PutterModel.transparency_of(p)
	_check(mid > 0.0 and mid < PutterModel.WAIT_TRANSPARENCY, "the change is a short fade, not a pop (%.2f)" % mid)
	for i in 20:
		PutterModel.fade_toward(p, 0.0, 0.02)
	_check(_all_at(p, 0.0), "and back to solid")
	p.free()


func _test_ghost_fade() -> void:
	var g := GhostAvatar.make({"body": "shroud", "cloth": "plain", "hat": "test_helm"}, Color.RED)
	root.add_child(g)
	g.set_target(Vector3(50, 0, 50), 0.0, true)
	await process_frame
	g.see_through = true
	for i in 40:
		await process_frame
	_check(absf(g.transparency - GhostAvatar.SEE_THROUGH) < 0.001 and _all_at(g, GhostAvatar.SEE_THROUGH),
			"a ghost fades very see-through: sheet, eyes, ring and hat")
	_check(g.body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "and casts no shadow then")
	var twin := GhostAvatar.make({"body": "shroud", "cloth": "plain", "hat": "test_helm"}, Color.RED)
	root.add_child(twin)
	_check(_all_at(twin, 0.0), "another ghost of the same body stays solid (the glb's materials are not shared)")
	twin.queue_free()
	g.set_color(Color.GREEN)
	_check(_all_at(g, GhostAvatar.SEE_THROUGH), "a new colour keeps the ring see-through")
	g.set_look({"body": "wanderer", "cloth": "plain", "hat": "test_helm"})
	_check(_all_at(g, GhostAvatar.SEE_THROUGH), "a new look keeps it see-through")
	g.see_through = false
	for i in 40:
		await process_frame
	_check(_all_at(g, 0.0) and g.body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
			"solid again, with its shadow")
	g.queue_free()
	await process_frame


func _test_in_play() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 2.0
	CombatReferee.settle_time = 0.05
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.SLIME, "pos": Vector3(-0.7, 0, -4.5), "r": 0}))
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	var cp: CombatPlay = game.combat
	var club: Node3D = game.player.club_node()
	var st := _stand_ins(game, cp, false)
	var g: GhostAvatar = st[0]
	var other: Node3D = st[1]
	await _frames(40)
	_check(game.can_putt() and PutterModel.transparency_of(club) == 0.0 and club.visible, "our turn: our club is solid")
	_check(g.transparency > GhostAvatar.SEE_THROUGH - 0.01 and PutterModel.transparency_of(other) > GhostAvatar.SEE_THROUGH - 0.01,
			"and the other golfer's ghost and club are see-through")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(1.0))
	var t0 := Time.get_ticks_msec()
	while not (game.ball.at_rest and cp.rules.phase != CombatRules.PHASE_PLAYER) and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	st = _stand_ins(game, cp, true)   # made see-through: the referee's state drops unknown golfers
	g = st[0]
	other = st[1]
	await _frames(40)
	_check(not game.can_putt() and game.waiting_to_putt(), "the ball rests in the enemy phase: we wait")
	_check(club.visible and absf(PutterModel.transparency_of(club) - PutterModel.WAIT_TRANSPARENCY) < 0.001,
			"desktop: the club stands at the ball, see-through (%.2f)" % PutterModel.transparency_of(club))
	_check(g.transparency == 0.0 and PutterModel.transparency_of(other) == 0.0, "while we wait the other golfer is solid")
	t0 = Time.get_ticks_msec()
	while not game.can_putt() and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	st = _stand_ins(game, cp, false)
	g = st[0]
	await _frames(40)
	_check(game.can_putt() and PutterModel.transparency_of(club) == 0.0, "our go again: solid club")
	_check(g.transparency > GhostAvatar.SEE_THROUGH - 0.01, "and the other golfer see-through again")
	game.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


## VR: the club in the hand is see-through while the ball rolls and solid
## once it may be putted again (no enemies: right when it stops).
func _test_vr() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = HoleData.load_json("res://holes/test_hole.json")
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = game
	game.add_child(vr)
	await physics_frame
	game.player = vr
	await _frames(20)
	_check(PutterModel.transparency_of(vr.putter) == 0.0, "VR: solid club when we may putt")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(1.5))
	await _frames(40)
	_check(not game.ball.at_rest and absf(PutterModel.transparency_of(vr.putter) - PutterModel.WAIT_TRANSPARENCY) < 0.001,
			"VR: see-through while the ball rolls")
	_check((vr.shaft_hearts as Label3D).modulate.a == 1.0, "VR: the hearts on the shaft stay solid")
	var t0 := Time.get_ticks_msec()
	while not game.can_putt() and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	await _frames(20)
	_check(PutterModel.transparency_of(vr.putter) == 0.0, "VR: solid again when it stops")
	game.queue_free()
	await process_frame


## Stand-ins for another golfer's ghost and club, as the session makes them,
## starting see-through or solid.
func _stand_ins(game: Node, cp: CombatPlay, see: bool) -> Array:
	var g := GhostAvatar.make(GhostLook.DEFAULT, Color.BLUE)
	game.add_child(g)
	g.set_target(game.ball.global_position + Vector3(1.5, -GolfBall.RADIUS, 0), 0.0, true)
	g.see_through = see
	g._apply_transparency(GhostAvatar.SEE_THROUGH if see else 0.0)
	cp._avatars[77] = g
	var other := PutterModel.build()
	game.add_child(other)
	PutterModel.set_transparency(other, GhostAvatar.SEE_THROUGH if see else 0.0)
	cp._clubs[77] = {"node": other, "target": other.global_transform}
	return [g, other]


func _frames(n: int) -> void:
	for i in n:
		await process_frame
