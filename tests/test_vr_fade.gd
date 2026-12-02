extends SceneTree
## VR fade over hole changes: godot --headless --fixed-fps 90 --path . -s res://tests/test_vr_fade.gd
## Desktop changes scenes at once; in VR (VRFade.force_vr here) the view goes
## black before the change, stays black on the new scene's camera until its
## frames are smooth again, then fades back in; a change that never happens
## still fades back in; the hole menu starts a hole behind the fade.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_desktop_at_once()
	await _test_fade_over_change()
	await _test_gives_up()
	await _test_menu_start()
	VRFade.force_vr = false
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _scene_with_camera(scene_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = scene_name
	var cam := Camera3D.new()
	cam.name = "Cam"
	n.add_child(cam)
	root.add_child(n)
	current_scene = n
	cam.make_current()
	return n


func _quad_on(n: Node) -> MeshInstance3D:
	return n.get_node_or_null("Cam/VRFadeQuad") as MeshInstance3D


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame


func _test_desktop_at_once() -> void:
	VRFade.force_vr = false
	var ran := [false]
	VRFade.change(self, func(): ran[0] = true)
	_check(ran[0] and root.get_node_or_null(VRFade.NODE_NAME) == null, "desktop: the change happens at once, no fade")


func _test_fade_over_change() -> void:
	VRFade.force_vr = true
	var a := _scene_with_camera("SceneA")
	var b_scene: Array = [null]
	var t0 := Time.get_ticks_msec()
	var ran_at := [-1]
	VRFade.change(self, func():
		ran_at[0] = Time.get_ticks_msec() - t0
		a.queue_free()
		b_scene[0] = _scene_with_camera("SceneB"))
	var fade := VRFade.instance(self)
	await _wait(0.08)
	_check(ran_at[0] < 0 and fade.alpha > 0.0 and fade.alpha < 1.0 and _quad_on(a) != null and _quad_on(a).visible,
			"VR: the view starts going dark on the current camera before anything changes (%.2f)" % fade.alpha)
	while ran_at[0] < 0 and Time.get_ticks_msec() - t0 < 2000:
		await process_frame
	_check(ran_at[0] >= VRFade.OUT_TIME * 1000.0 - 40, "the change runs once the view is black (after %d ms)" % ran_at[0])
	await process_frame
	var b: Node = b_scene[0]
	_check(b != null and _quad_on(b) != null and _quad_on(b).visible and fade.alpha == 1.0,
			"the new scene's camera is black too")
	while fade.state != VRFade.State.IDLE and Time.get_ticks_msec() - t0 < 4000:
		await process_frame
	var total := Time.get_ticks_msec() - t0
	_check(fade.state == VRFade.State.IDLE and fade.alpha == 0.0 and not _quad_on(b).visible,
			"then it fades back in (whole change %d ms)" % total)
	_check(total < (VRFade.OUT_TIME + VRFade.IN_TIME) * 1000.0 + 600, "and the black does not linger on a smooth scene")
	b.queue_free()
	await process_frame


func _test_gives_up() -> void:
	var a := _scene_with_camera("SceneC")
	var fade := VRFade.instance(self)
	var t0 := Time.get_ticks_msec()
	VRFade.change(self, func(): pass)   # a change that never swaps the scene
	while fade.state != VRFade.State.IDLE and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	var ms := Time.get_ticks_msec() - t0
	_check(fade.state == VRFade.State.IDLE and fade.alpha == 0.0 and ms >= VRFade.MAX_BLACK * 1000.0,
			"if nothing changes, the view comes back after %.0f s anyway (%d ms)" % [VRFade.MAX_BLACK, ms])
	a.queue_free()
	await process_frame


func _test_menu_start() -> void:
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	var cam := Camera3D.new()
	menu.add_child(cam)
	cam.make_current()
	var r = menu.start_game("res://holes/test_hole.json")
	_check(r == null and current_scene == menu, "VR: the hole menu fades out before starting the hole")
	var t0 := Time.get_ticks_msec()
	while (current_scene == menu or current_scene == null) and Time.get_ticks_msec() - t0 < 2000:
		await process_frame
	var game := current_scene
	_check(game != null and game.get("hole") != null and (game.hole as HoleData).hole_name != "", "then the hole loads behind the black")
	var fade := VRFade.instance(self)
	_check(fade.alpha > 0.5, "still black right after the load")
	while fade.state != VRFade.State.IDLE and Time.get_ticks_msec() - t0 < 4000:
		await process_frame
	_check(fade.alpha == 0.0, "and the hole fades in once it runs smoothly")
	game.queue_free()
	await process_frame
