extends SceneTree
## Ghost player bodies (scripts/player/ghost_avatar.gd, ghost_look.gd):
## godot --headless --fixed-fps 90 --path . -s res://tests/test_ghost.gd
## The body choice is saved with the options and cleaned of unknown ids; our
## own ghost hides in first person (desktop walking, VR always) and from the
## aim view; a ghost has nothing that collides; the hem trails a move and
## swings back past the middle when it stops; a camera close by hides it.
## Syncing the look to another player is checked in test_net (real peers).

const TEST_SETTINGS := "user://test_ghost_settings.cfg"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var real := FileAccess.get_file_as_string("user://settings.cfg")
	GhostLook.settings_path = TEST_SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	GhostLook.reload()
	_check(GhostLook.settings_path == TEST_SETTINGS, "the scratch settings path holds after the first static call")
	_test_look()
	await _test_own_ghost()
	await _test_no_collision()
	await _test_sway()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	_check(FileAccess.get_file_as_string("user://settings.cfg") == real, "the player's real settings file is untouched")
	print("PASS (0 failures)" if failures == 0 else "FAIL (%d failures)" % failures)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("  ok   ", what)
	else:
		failures += 1
		print("  FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _test_look() -> void:
	_check(GhostLook.current() == GhostLook.DEFAULT and GhostLook.DEFAULT.body == "shroud", "the default ghost is the plain shroud with no hat")
	GhostLook.next_body()
	GhostLook.reload()
	_check(GhostLook.current().body == "wanderer", "the next body is saved and read back (%s)" % GhostLook.current().body)
	GhostLook.set_current({"body": "drifter", "cloth": "argyle", "hat": "test_helm"})
	GhostLook.reload()
	var d := GhostLook.current()
	_check(d.body == "drifter" and d.cloth == "argyle" and d.hat == "test_helm", "cloth and hat ids are saved with the body")
	var c := GhostLook.clean({"body": "dragon", "cloth": 7, "hat": "crown"})
	_check(c == GhostLook.DEFAULT, "unknown ids from another version fall back to the default")
	GhostLook.set_current(GhostLook.DEFAULT)


func _test_own_ghost() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	var g: GhostAvatar = main.own_ghost
	_check(g != null and g.follow == main.player, "the desktop player has its own ghost, following it")
	if g == null:
		main.queue_free()
		return
	var pose: Dictionary = main.player.avatar_pose()
	var ball: Vector3 = main.ball.global_position
	_check(not pose.first_person and Vector2(pose.pos.x - ball.x, pose.pos.z - ball.z).length() > 0.6,
			"at the ball the ghost stands beside the ball line, clear of the club")
	_check(not g.model.visible, "our own ghost hides from the aim camera so it never blocks the ball")
	var far := Camera3D.new()
	main.add_child(far)
	far.global_position = g.global_position + Vector3(3.0, 2.5, 0)
	far.current = true
	await _frames(3)
	_check(g.model.visible and g.ring.visible, "a far third-person camera sees our own ghost")
	# Casey (2026-12-18): from the hit through the ball cam our own ghost is
	# hidden from us, even to a far camera; the pose others get still puts it
	# where we putted.
	main.player.cam_mode = main.player.CamMode.FOLLOW
	var stand: Vector3 = main.player.avatar_pose().pos
	main.take_putt(main.player.aim_direction(), 2.0)
	await _frames(20)
	_check(main.player._following and not g.model.visible and not g.ring.visible, "during the ball cam our own ghost and its ring are hidden from us")
	_check(main.player.avatar_pose().pos.distance_to(stand) < 0.05, "while the pose sent to others still stands where we putted")
	for i in 900:
		await physics_frame
		if main.ball.at_rest:
			break
	await _frames(3)
	main.player.end_walk()
	await _frames(3)
	_check(g.model.visible, "back at the ball the far camera sees it again")
	far.current = false
	far.queue_free()
	main.player.start_walk()
	await _frames(3)
	_check(not g.model.visible and main.player.avatar_pose().first_person, "walking in first person hides our own ghost")
	main.player.end_walk()
	GhostLook.next_body()
	await _frames(2)
	_check(g.look.body == "wanderer" and g.model.get_node("body") != null, "a new pick repaints our own ghost at once")
	GhostLook.set_current(GhostLook.DEFAULT)
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.set("game", main)
	main.add_child(vr)
	await _frames(2)
	var vp: Dictionary = vr.avatar_pose()
	_check(vp.first_person and vp.has("pos") and vp.has("yaw"), "the VR player's pose is always first person (its own ghost is never shown)")
	vr.queue_free()
	main.queue_free()
	await _frames(2)


func _test_no_collision() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var bodies := 0
	var layered := 0
	for b in GhostLook.BODIES:
		var g := GhostAvatar.make({"body": b, "hat": "test_helm"}, Color.RED)
		holder.add_child(g)
		for n in g.find_children("*", "", true, false):
			if n is CollisionObject3D or n is CollisionShape3D or n is CSGShape3D:
				bodies += 1
	_check(bodies == 0, "no ghost body or hat has a collider, area or CSG shape")
	# A ray across the space where a ghost stands hits nothing.
	var g0 := holder.get_child(0) as GhostAvatar
	g0.global_position = Vector3(50, 0, 50)
	await physics_frame
	await physics_frame
	var space := holder.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(48, 0.5, 50), Vector3(52, 0.5, 50), 0xFFFFFFFF)
	q.collide_with_areas = true
	_check(space.intersect_ray(q).is_empty(), "a ray through a ghost (every layer, areas too) hits nothing, so balls and clubs pass")
	holder.queue_free()
	await _frames(2)


func _test_sway() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.global_position = Vector3(0, 1.5, 10)
	cam.current = true
	var g := GhostAvatar.make({"body": "shroud"}, Color.RED)
	holder.add_child(g)
	g.set_target(Vector3.ZERO, 0.0, true)   # facing -Z
	await _frames(10)
	_check(g.sway_state().sway.length() < 0.01, "standing still the hem hangs straight")
	var p := Vector3.ZERO
	for i in 60:
		p += Vector3(0, 0, -2.0 / 90.0)   # 2 m/s forward
		g.set_target(p, 0.0)
		await process_frame
	var moving: Vector2 = g.sway_state().sway
	# Local +Z is the way the body faces; trailing = toward local -Z.
	_check(moving.y < -0.08 and absf(moving.x) < 0.02, "moving forward the hem trails behind (%s)" % moving)
	var min_y := 0.0
	var max_y := moving.y
	for i in 120:
		g.set_target(p, 0.0)
		await process_frame
		var s: Vector2 = g.sway_state().sway
		max_y = maxf(max_y, s.y)
		if i > 90:
			min_y = minf(min_y, absf(s.y))
	_check(max_y > 0.01, "stopping, the hem swings past the middle (overshoot to %.3f m)" % max_y)
	_check(g.sway_state().sway.length() < 0.01, "and settles again")
	for i in 30:
		g.set_target(p, deg_to_rad(4.0 * (i + 1)))   # a quick turn
		await process_frame
	_check(g.sway_state().twist < -0.05, "turning, the hem twists behind the turn (%.2f rad)" % g.sway_state().twist)
	# A camera right at the sheet hides it; stepping back shows it again.
	cam.global_position = g.global_position + Vector3(0.3, 1.0, 0)
	await _frames(2)
	_check(g.near_hidden and not g.model.visible, "a camera inside 0.6 m hides the ghost (no sheet filling the view)")
	cam.global_position = g.global_position + Vector3(2.0, 1.0, 0)
	await _frames(2)
	_check(not g.near_hidden and g.model.visible, "and it shows again from further away")
	var mat := g.body.material_override as ShaderMaterial
	_check(mat != null and mat.shader == GhostAvatar.SHADER and g.body.get_node("eyes") is MeshInstance3D and g.body.get_node("hat_anchor") is Node3D,
			"the cloth sways in the shader; eyes and hat anchor stay on the rigid head")
	holder.queue_free()
	await _frames(2)
