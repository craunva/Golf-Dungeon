extends SceneTree
## Renders what the VR menus look like from a standing eye, without a headset.
##   godot --path . -s res://tools/vr_screenshot.gd -- --what=menu --out=res://docs/vr_menu.png
##   godot --path . -s res://tools/vr_screenshot.gd -- --what=pause --out=res://docs/vr_pause.png
## menu: the VR start menu (hole list panel and tabletop model).
## pause: the in-hole menu opened on the test hole, pointer aimed at a button.
## lobby / lobby_host: the multiplayer lobby in VR, not connected / hosting.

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
	if args.what == "workshop":
		# The hole workshop: a hole on the bench, the wrist palette raised, the
		# right hand carrying a tile (ghost on the grid).
		var ws_script: GDScript = load("res://scripts/editor/workshop_base.gd")   # static settings live here
		ws_script.force_vr = true
		ws_script.AUTOSAVE = "user://screenshot_workshop_autosave.json"
		ws_script.AUTOSAVE_PATH = "user://screenshot_workshop_autosave_path.txt"
		ws_script.session = HoleEdit.new(HoleData.load_json(args.get("hole", "res://holes/v_room.json")))
		var ws: Node = load("res://workshop.tscn").instantiate()
		root.add_child(ws)
		current_scene = ws
		for i in 3:
			await process_frame
		if args.has("page"):
			ws._show_page(args.page)
			if args.page == "Name":
				ws.start_rename()
			elif args.page == "Objects":
				# Show the moving-part settings for the hole's first moving part.
				for i in ws.edit.hole.objects.size():
					if ws.edit.hole.objects[i].type in MovingPart.TYPES:
						ws.part_index = i
						break
				ws._refresh_ui()
		ws.camera.position = EYE
		ws.camera.rotation_degrees = Vector3(-38, 0, 0)
		ws.left.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(20), deg_to_rad(15), 0)), EYE + Vector3(-0.32, -0.5, -0.3))
		ws.pointer.global_transform = Transform3D(Basis.looking_at(Vector3.UP, Vector3.BACK), Vector3(0, 1.2, 0))
		var edit: HoleEdit = ws.edit
		var r: XRController3D = ws.right
		var tile_cell := Vector3i(edit.hole.tiles[1].x, edit.hole.tiles[1].y, edit.hole.tiles[1].z)
		var at: Vector3 = ws.content.to_global(HoleData.cell_center(tile_cell.x, tile_cell.y, tile_cell.z)) + Vector3(0, 0.01, 0)
		r.global_transform = Transform3D(Basis.IDENTITY, at - ws_script.TIP_OFFSET)
		ws.fake_input = {"RightHand": {"grip": 1.0}}
		for i in 3:
			await physics_frame
		var away: Vector3 = ws.content.to_global(HoleData.cell_center(tile_cell.x + 3, 0, tile_cell.z + 1)) + Vector3(0, 0.04, 0)
		r.global_transform = Transform3D(Basis.IDENTITY, away - ws_script.TIP_OFFSET)
		cam = ws.camera
	elif args.what == "lobby" or args.what == "lobby_host":
		# The multiplayer lobby in VR: lobby = not connected (IP keypad),
		# lobby_host = hosting, with the hole stepper and Start.
		var lobby_script: GDScript = load("res://scripts/net/lobby.gd")
		lobby_script.force_vr = true
		var lobby: Node = load("res://lobby.tscn").instantiate()
		root.add_child(lobby)
		current_scene = lobby
		for i in 3:
			await process_frame
		if args.what == "lobby_host":
			lobby.host_game(40000 + randi() % 4000)
			lobby.step_hole(1)
		lobby.room.camera.position = EYE
		lobby.room.place()
		var p: Node3D = lobby.room.pointers[0]
		p.set_physics_process(false)
		p.position = EYE + Vector3(0.2, -0.45, -0.25)
		var target: Vector3 = lobby.room.panel.to_global(Vector3(0, -0.1, 0))
		p.global_transform = Transform3D(Basis.looking_at(target - p.global_position), p.global_position)
		cam = lobby.room.camera
		for i in 3:
			p.step(0.0, Vector2.ZERO, 1.0 / 60)
	elif args.what == "wrist":
		# The hole card on the left wrist, raised and looked at (a sealed hole
		# with a slime, a stroke taken).
		var h := HoleData.load_json("res://holes/crypt_sampler.json")
		for e in CombatRules.place_enemies(h, 3, [CombatRules.SLIME]):
			h.objects.append(CombatRules.enemy_object(e))
		h.clear = "sealed"
		var main: Node = load("res://main.tscn").instantiate()
		main.hole_data = h
		root.add_child(main)
		current_scene = main
		for i in 10:
			await physics_frame
		var vr: Node = load("res://scripts/vr_player.gd").new()
		vr.game = main
		main.add_child(vr)
		for i in 5:
			await physics_frame
		main.get_node("Player").queue_free()
		main.player = vr
		vr.move_to_ball()
		main.strokes = 1
		main._refresh_hud()
		vr.camera.position = EYE + Vector3(0, -vr.global_position.y, 0)
		# Forearm across the body, back of the hand up toward the eyes.
		vr.left.transform = Transform3D(Basis(Vector3.UP, -PI / 2.0).rotated(Vector3.RIGHT, -0.5), vr.camera.position + Vector3(-0.1, -0.3, -0.3))
		main.hud_card.visible = false   # the desktop card (no headset here)
		await process_frame
		vr.camera.look_at(WristCard.wrist_transform(vr.left.global_transform, true).origin, Vector3.UP)
		for i in 20:
			await process_frame
		cam = vr.camera
	elif args.what == "pause":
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
	cam.fov = 40 if args.what == "wrist" else 90   # wrist: zoomed in to read the card
	cam.make_current()
	for i in int(args.frames):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(ProjectSettings.globalize_path(args.out))
	print("saved %s (%s)" % [args.out, error_string(err)])
	quit(0 if err == OK else 1)
