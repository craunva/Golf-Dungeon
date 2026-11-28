extends SceneTree
## Renders what the VR menus look like from a standing eye, without a headset.
##   godot --path . -s res://tools/vr_screenshot.gd -- --what=menu --out=res://docs/vr_menu.png
##   godot --path . -s res://tools/vr_screenshot.gd -- --what=pause --out=res://docs/vr_pause.png
## menu: the VR start menu (hole list panel and tabletop model).
## pause: the in-hole menu opened on the test hole, pointer aimed at a button.

const EYE := Vector3(0, 1.6, 0)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"what": "menu", "out": "user://vr_screenshot.png", "frames": "60"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var cam: Camera3D
	if args.what == "pause":
		var main: Node = load("res://main.tscn").instantiate()
		main.hole_path = "res://holes/test_hole.json"
		root.add_child(main)
		current_scene = main
		for i in 10:
			await physics_frame
		var vr: Node = load("res://scripts/vr_player.gd").new()
		vr.game = main
		main.add_child(vr)
		for i in 5:
			await physics_frame
		main.get_node("Player").queue_free()   # the desktop player's camera
		vr.camera.position = EYE + Vector3(0, -vr.global_position.y, 0)
		vr.open_menu()
		var p: Node3D = vr.pointer
		p.set_physics_process(false)
		p.position = vr.camera.position + Vector3(0.2, -0.45, -0.25)
		var target: Vector3 = vr.menu_panel.to_global(Vector3(0, 0.05, 0))
		p.global_transform = Transform3D(Basis.looking_at(target - p.global_position), p.global_position)
		p.step(0.0, Vector2.ZERO, 1.0 / 60)
		cam = vr.camera
	else:
		var menu_script: GDScript = load("res://scripts/hole_menu.gd")
		menu_script.force_vr = true
		var menu: Node = load("res://menu.tscn").instantiate()
		root.add_child(menu)
		current_scene = menu
		for i in 3:
			await process_frame
		menu.vr_camera.position = EYE
		menu.place_vr_menu()
		var p: Node3D = menu.pointers[0]
		p.set_physics_process(false)
		p.position = EYE + Vector3(0.2, -0.45, -0.25)
		var b: Control = menu.vr_panel.find_children("*", "Button", true, false)[0]
		var px: Vector2 = b.get_global_rect().get_center() / Vector2(menu.vr_panel.viewport.size)
		var target: Vector3 = menu.vr_panel.to_global(Vector3((px.x - 0.5) * menu.vr_panel.width_m, (0.5 - px.y) * menu.vr_panel.height_m(), 0))
		p.global_transform = Transform3D(Basis.looking_at(target - p.global_position), p.global_position)
		cam = menu.vr_camera
		for i in 3:
			p.step(0.0, Vector2.ZERO, 1.0 / 60)
	cam.fov = 90
	cam.make_current()
	for i in int(args.frames):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(args.out))
	print("saved %s (%s)" % [args.out, error_string(err)])
	quit(0 if err == OK else 1)
