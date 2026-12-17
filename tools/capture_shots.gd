extends SceneTree
## Visual check of the capture kit (needs a window):
##   godot --path . -s res://tools/capture_shots.gd [-- --hole=res://holes/x.json]
## Saves to user://captures: the window as played, clean mode, bare mode with
## the boost, and a photo-camera still with depth of field from mid flythrough.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_sampler.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hole="):
			main.hole_path = a.trim_prefix("--hole=")
	root.add_child(main)
	var kit := CaptureKit.new()
	kit.scene_override = main
	root.add_child(kit)
	await _frames(90)
	kit.save_window_shot()
	kit.set_clean(CaptureKit.Clean.CLEAN)
	await _frames(5)
	kit.save_window_shot()
	kit.set_clean(CaptureKit.Clean.BARE)
	kit.set_boost(1)
	await _frames(5)
	kit.save_window_shot()
	kit.set_flying(true)
	var h: HoleData = main.hole
	kit.photo_cam.global_transform = CaptureKit.fly_pose(0.55, h.tee, h.cup, CaptureKit.hole_middle(h))
	kit.dof_focus = kit.photo_cam.global_position.distance_to(h.cup)
	kit.dof_blur = 0.12
	kit.fov = 55.0
	kit._apply_fly_settings()
	await _frames(5)
	await kit.take_still(1080)
	kit.set_flying(false)
	kit.set_clean(CaptureKit.Clean.OFF)
	kit.set_boost(0)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame
