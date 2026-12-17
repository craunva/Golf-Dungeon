extends SceneTree
## Capture kit (scripts/capture/capture_kit.gd): godot --headless --fixed-fps 90 --path . -s res://tests/test_capture.gd
## Clean mode fades the help and hides the HUD then puts it all back, the
## brightness boost lifts the exposure and restores it (VR: never the
## headset's), the photo camera flies and gives the view, the player and the
## pause back as they were, stills are saved, the VR spectator keeps the
## horizon level and smooths the head, and the scripted flythrough frames the hole.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await physics_frame
	var kit := CaptureKit.new()
	kit.scene_override = main
	root.add_child(kit)
	await process_frame
	_test_clean(kit, main)
	_test_boost(kit, main)
	await _test_photo(kit, main)
	await _test_stills(kit)
	await _test_spectator(kit, main)
	_test_fly_pose()
	kit.set_clean(CaptureKit.Clean.OFF)
	kit.queue_free()
	main.queue_free()
	await process_frame
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_clean(kit: CaptureKit, main: Node) -> void:
	var help: Button = main.help_button
	var hud: Label = main._hud_label
	var label3d: Label3D = main._hud_3d
	kit.set_clean(CaptureKit.Clean.CLEAN)
	_check(help.modulate.a == 0.0 and hud.is_visible_in_tree() and label3d.visible,
			"clean mode fades the help button out and keeps the HUD")
	main.is_holed = true
	main._refresh_hud()
	_check(not "M: hole menu" in hud.text, "clean mode leaves the play-again prompt off the HUD")
	main.is_holed = false
	kit.set_clean(CaptureKit.Clean.BARE)
	_check(not hud.is_visible_in_tree() and not label3d.visible, "bare mode hides the 2D HUD and the text over the cup")
	kit.set_clean(CaptureKit.Clean.OFF)
	_check(help.modulate.a == 1.0 and hud.is_visible_in_tree() and label3d.visible and help.visible,
			"clean mode off puts everything back as it was")


func _test_boost(kit: CaptureKit, main: Node) -> void:
	var env := kit.world_environment()
	_check(env != null, "the kit finds the hole's environment")
	if env == null:
		return
	var base := env.tonemap_exposure
	kit.set_boost(2)
	_check(is_equal_approx(env.tonemap_exposure, base * CaptureKit.BOOSTS[2]), "brightness boost lifts the exposure (x%.1f)" % CaptureKit.BOOSTS[2])
	kit.set_boost(0)
	_check(is_equal_approx(env.tonemap_exposure, base) and not env.has_meta("capture_base_exposure"), "boost off restores the exposure")


func _test_photo(kit: CaptureKit, main: Node) -> void:
	var vp := root
	var player_cam: Camera3D = main.player.camera
	var before := player_cam.global_transform
	_check(vp.get_camera_3d() == player_cam, "the player's camera shows before the photo camera")
	kit.set_flying(true)
	_check(kit.flying and vp.get_camera_3d() == kit.photo_cam, "F10: the photo camera takes over the view")
	_check(kit.photo_cam.global_transform.origin.is_equal_approx(before.origin), "the photo camera starts where the view was")
	_check(main.player.process_mode == Node.PROCESS_MODE_DISABLED, "the desktop player is switched off while flying")
	var start := kit.photo_cam.global_position
	var fwd := -kit.photo_cam.global_basis.z
	kit.fly_step(Vector3(0, 0, -1), 0.0, 4.0, 0.5)
	_check(kit.photo_cam.global_position.distance_to(start + fwd * 2.0) < 0.01, "W flies 2 m forward in half a second at 4 m/s")
	kit.fly_step(Vector3.ZERO, 1.0, 4.0, 0.25)
	_check(is_equal_approx(kit.photo_cam.global_position.y, start.y + fwd.y * 2.0 + 1.0), "E rises along the world's up")
	kit.dof_blur = 0.1
	kit.dof_focus = 3.0
	kit._apply_fly_settings()
	var a := kit.photo_cam.attributes as CameraAttributesPractical
	_check(a.dof_blur_far_enabled and a.dof_blur_far_distance > 3.0 and a.dof_blur_near_distance < 3.0, "depth of field blurs in front of and behind the focus")
	kit.set_paused(true)
	_check(paused, "P pauses the game")
	kit.set_flying(false)
	_check(not paused, "leaving the photo camera unpauses the game")
	_check(vp.get_camera_3d() == player_cam and player_cam.global_transform.is_equal_approx(before), "leaving gives the view back to the player's camera, unmoved")
	_check(main.player.process_mode == Node.PROCESS_MODE_INHERIT, "and the desktop player runs again")
	_check(main.ball.process_mode == Node.PROCESS_MODE_INHERIT, "the ball was never touched")


func _test_stills(kit: CaptureKit) -> void:
	var img := Image.create(32, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.5, 0.3, 0.1))
	var path := kit._save(img, "test")
	_check(path != "" and FileAccess.file_exists(path) and path.contains("captures"), "a still is saved under user://captures")
	var again := kit._save(img, "test")
	_check(again != path and FileAccess.file_exists(again), "a second still in the same second gets its own name")
	var back := Image.load_from_file(path)
	_check(back != null and back.get_width() == 32, "the saved still reads back")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(again)
	# Headless draws nothing: take_still must give up quietly, not hang.
	var got: String = await kit.take_still(64)
	_check(got == "" or FileAccess.file_exists(got), "F12 with no renderer gives up without a crash")
	if got != "":
		DirAccess.remove_absolute(got)
	await process_frame
	_check(kit.get_node_or_null("StillViewport") == null, "the still's viewport is freed")


func _test_spectator(kit: CaptureKit, main: Node) -> void:
	kit.set_spectator(CaptureKit.Spectator.FIRST_PERSON)
	_check(kit.spectator_mode == CaptureKit.Spectator.OFF and kit.spectator_cam == null, "desktop: no spectator window (it is for VR)")
	kit.force_vr = true
	var head := Node3D.new()
	root.add_child(head)
	# A head looking along -Z, tilted 20 degrees (roll) and a little down.
	head.global_transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-10), 0, deg_to_rad(20))), Vector3(0, 1.6, 0))
	kit.head_override = head
	var player_cam: Camera3D = main.player.camera
	kit.set_spectator(CaptureKit.Spectator.FIRST_PERSON)
	_check(kit.spectator_cam != null and kit.spectator_cam.cull_mask & CaptureKit.HEADSET_LAYER == 0, "VR: the spectator camera leaves out the headset-only layer")
	_check(root.get_camera_3d() == player_cam, "the spectator does not take the main view (the headset's)")
	kit.step_spectator(1.0 / 90.0)
	var cam := kit.spectator_cam
	_check(absf(cam.global_basis.x.y) < 0.001, "the spectator's horizon is level although the head rolls")
	_check(cam.global_position.is_equal_approx(head.global_position), "it starts at the head")
	head.global_position += Vector3(1, 0, 0)
	kit.step_spectator(1.0 / 90.0)
	var moved := cam.global_position.x
	_check(moved > 0.0 and moved < 0.2, "a sudden 1 m head move is eased (%.3f m after one frame)" % moved)
	for i in 180:
		kit.step_spectator(1.0 / 90.0)
	_check(cam.global_position.distance_to(head.global_position) < 0.01, "and caught up within 2 s")
	kit.set_spectator(CaptureKit.Spectator.SHOULDER)
	kit.step_spectator(1.0 / 90.0)
	var behind := (cam.global_position - head.global_position).dot(Vector3.FORWARD)
	_check(behind < -1.0 and cam.global_position.y > head.global_position.y and absf(cam.global_basis.x.y) < 0.001,
			"over the shoulder: behind and above the head, horizon level")
	# Boost in VR: the spectator only, the world (headset) untouched.
	var env := kit.world_environment()
	var base := env.tonemap_exposure if env else 1.0
	kit.set_boost(1)
	var a := cam.attributes as CameraAttributesPractical
	_check(env != null and is_equal_approx(env.tonemap_exposure, base) and is_equal_approx(a.exposure_multiplier, CaptureKit.BOOSTS[1]),
			"VR boost brightens the spectator view and leaves the headset's exposure alone")
	kit.set_boost(0)
	# Flying in VR moves the spectator camera, never the main view.
	kit.set_flying(true)
	_check(kit.flying and root.get_camera_3d() == player_cam and kit.view_camera() == cam, "VR F10 flies the spectator camera")
	kit.set_flying(false)
	kit.set_spectator(CaptureKit.Spectator.OFF)
	await process_frame
	_check(kit.spectator_cam == null and kit.get_node_or_null("Spectator") == null, "spectator off closes it")
	kit.force_vr = false
	kit.head_override = null
	head.queue_free()


func _test_fly_pose() -> void:
	var tee := Vector3(0, 0, 0)
	var cup := Vector3(0, 0.5, -10)
	var p0 := CaptureKit.fly_pose(0.0, tee, cup)
	var p1 := CaptureKit.fly_pose(1.0, tee, cup)
	_check(p0.origin.z > tee.z and p0.origin.y > tee.y, "the flythrough starts behind and above the tee")
	var to_cup := (cup - p1.origin).normalized()
	_check((-p1.basis.z).dot(to_cup) > 0.99 and p1.origin.y > cup.y + 2.0, "and ends high, looking at the cup")
	var smooth := true
	var last := p0.origin
	for i in range(1, 61):
		var p := CaptureKit.fly_pose(i / 60.0, tee, cup).origin
		smooth = smooth and p.distance_to(last) < 1.0
		last = p
	_check(smooth, "the pass moves smoothly (no jumps between frames)")
