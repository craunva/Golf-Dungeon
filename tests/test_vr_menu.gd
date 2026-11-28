extends SceneTree
## VR menus without a headset: the floating panel, the laser pointer, the VR
## hole picker and the in-hole menu.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_vr_menu.gd
## Pointers are driven by hand (their own input polling is switched off) and
## aimed by setting their transforms.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_panel_and_pointer()
	await _test_scroll()
	await _test_vr_hole_menu()
	await _test_in_hole_menu()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## World point on `panel` over the middle of `control`.
func _over(panel: VRPanel, control: Control) -> Vector3:
	var px := control.get_global_rect().get_center()
	var uv := px / Vector2(panel.viewport.size)
	return panel.to_global(Vector3((uv.x - 0.5) * panel.width_m, (0.5 - uv.y) * panel.height_m(), 0))


## Aim `pointer` from where it is at `target` (its -Z runs along the ray).
func _aim(pointer: VRPointer, target: Vector3) -> void:
	var from := pointer.global_position
	pointer.global_transform = Transform3D(Basis.looking_at(target - from), from)


func _click(pointer: VRPointer, target: Vector3) -> void:
	_aim(pointer, target)
	pointer.step(0.0, Vector2.ZERO, 1.0 / 90)
	pointer.step(1.0, Vector2.ZERO, 1.0 / 90)
	pointer.step(0.0, Vector2.ZERO, 1.0 / 90)
	await process_frame


func _make_pointer(parent: Node) -> VRPointer:
	var p := VRPointer.new()
	parent.add_child(p)
	p.set_physics_process(false)
	return p


func _test_panel_and_pointer() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var panel := VRPanel.create(Vector2(400, 300), 0.8)
	world.add_child(panel)
	panel.face(Vector3(0, 1.5, -1), Vector3(0, 1.5, 0))
	var col := VBoxContainer.new()
	var a := UIStyle.button("A")
	var b := UIStyle.button("B")
	col.add_child(a)
	col.add_child(b)
	panel.set_ui(col)
	var hits := {"a": 0, "b": 0}
	a.pressed.connect(func(): hits.a += 1)
	b.pressed.connect(func(): hits.b += 1)
	await _frames(3)

	var vs := Vector2(panel.viewport.size)
	_check(panel.world_to_pixel(panel.global_position).distance_to(vs / 2) < 0.5, "panel centre maps to the middle of its viewport")
	var tl := panel.to_global(Vector3(-panel.width_m / 2, panel.height_m() / 2, 0))
	_check(panel.world_to_pixel(tl).length() < 0.5, "panel top-left corner maps to pixel (0, 0)")
	_check(panel.to_local(Vector3(0, 1.5, 0)).z > 0, "panel front faces the viewer")

	var p := _make_pointer(world)
	p.global_position = Vector3(0.1, 1.4, 0)
	await _click(p, _over(panel, b))
	_check(hits.b == 1 and hits.a == 0, "pointing at button B and pulling the trigger presses B only (a=%d b=%d)" % [hits.a, hits.b])
	_check(p.hovered == panel, "pointer reports the panel it is over")
	await _click(p, Vector3(3, 1.5, -1))
	_check(hits.a + hits.b == 1 and p.hovered == null, "pointing past the panel presses nothing")

	p.active = false
	var got := []
	p.activated.connect(func(pp): got.append(pp))
	await _click(p, _over(panel, a))
	_check(hits.a == 0 and got.size() == 1, "an inactive pointer's trigger only asks to become active")
	p.active = true
	p.enabled = false
	_check(not p.visible and p.hovered == null, "disabled pointer is hidden and lets go of the panel")
	world.queue_free()
	await process_frame


func _test_scroll() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var panel := VRPanel.create(Vector2(300, 200), 0.6)
	world.add_child(panel)
	panel.face(Vector3(0, 1.5, -1), Vector3(0, 1.5, 0))
	var scroll := ScrollContainer.new()
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	for i in 20:
		col.add_child(UIStyle.button("Row %d" % i))
	panel.set_ui(scroll)
	await _frames(3)
	var p := _make_pointer(world)
	p.global_position = Vector3(0, 1.5, 0)
	_aim(p, panel.global_position)
	for i in 30:
		p.step(0.0, Vector2(0, -1), 1.0 / 90)
	await process_frame
	var down := scroll.scroll_vertical
	_check(down > 0, "stick down over the panel scrolls the list down (%d px)" % down)
	for i in 30:
		p.step(0.0, Vector2(0, 1), 1.0 / 90)
	await process_frame
	_check(scroll.scroll_vertical < down, "stick up scrolls back up")
	world.queue_free()
	await process_frame


func _test_vr_hole_menu() -> void:
	var menu_script: GDScript = load("res://scripts/hole_menu.gd")
	menu_script.force_vr = true
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _frames(5)
	menu_script.force_vr = false
	_check(menu.is_vr and menu.vr_panel != null and menu.pointers.size() == 2, "VR start menu builds a floating panel and two pointers")
	var buttons: Array = menu.vr_panel.find_children("*", "Button", true, false)
	_check(buttons.size() == menu.entries.size() and buttons.size() > 0, "VR panel lists every hole (%d)" % buttons.size())
	var cam: Vector3 = menu.vr_camera.global_position
	var to_panel: Vector3 = menu.vr_panel.global_position - Vector3(cam.x, 1.6, cam.z)
	_check(to_panel.length() < 1.5 and menu.vr_panel.to_local(Vector3(cam.x, 1.6, cam.z)).z > 0, "panel stands in front of the player, facing them")
	var model: Node = menu.find_child("Preview", true, false)
	_check(model != null and model.find_child("Hole", true, false) != null, "highlighted hole is shown as a tabletop model")
	var solid := 0
	if model:
		for n in model.find_children("*", "CollisionObject3D", true, false):
			solid += (n as CollisionObject3D).collision_layer
	_check(solid == 0, "the tabletop model has no collision")

	var right: VRPointer = menu.pointers[0]
	var left: VRPointer = menu.pointers[1]
	_check(right.tracker == "right_hand" and right.active and not left.active, "right hand points first")
	right.set_physics_process(false)
	left.set_physics_process(false)
	left.step(1.0, Vector2.ZERO, 1.0 / 90)
	left.step(0.0, Vector2.ZERO, 1.0 / 90)
	_check(left.active and not right.active, "pulling the left trigger hands the pointer to the left hand")
	left.step(0.0, Vector2.ZERO, 1.0 / 90)
	right.step(1.0, Vector2.ZERO, 1.0 / 90)
	right.step(0.0, Vector2.ZERO, 1.0 / 90)
	_check(right.active and not left.active, "and the right trigger takes it back")

	# Pick the second hole with the pointer.
	var pick: Button = buttons[1] if buttons.size() > 1 else buttons[0]
	var want: String = menu.entries[buttons.find(pick)].path
	right.global_position = Vector3(cam.x + 0.15, 1.3, cam.z)
	await _click(right, _over(menu.vr_panel, pick))
	await _frames(3)
	var game: Node = current_scene
	_check(game != menu and game.get("hole") != null and game.hole_path == want, "trigger on a hole button loads that hole (%s)" % want)
	if game != menu and game.has_method("back_to_menu"):
		game.queue_free()
		await process_frame


func _test_in_hole_menu() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/test_hole.json"
	root.add_child(main)
	current_scene = main
	await _frames(20)
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = main
	main.add_child(vr)
	await _frames(3)
	var p: VRPointer = vr.pointer
	p.set_physics_process(false)
	_check(not vr.menu_open and not p.visible and not vr.menu_panel.visible, "in-hole menu starts closed with the pointer hidden")
	vr._on_button("primary_click", vr.right)
	_check(vr.menu_open and vr.menu_panel.visible and p.enabled and not vr.putter.visible, "putter-hand stick click opens the menu, shows the pointer and puts the putter away")
	var cam: Vector3 = vr.camera.global_position
	_check(vr.menu_panel.global_position.distance_to(cam) < 1.2 and vr.menu_panel.to_local(cam).z > 0, "menu opens in front of the headset, facing it")

	# Swing the (hidden) putter through the ball: no stroke while the menu is open.
	var hand: Node3D = vr.right
	hand.global_transform = Transform3D.IDENTITY
	vr.snap_putter()
	var head_offset: Vector3 = vr.head.global_position - hand.global_position
	var ball_pos: Vector3 = main.ball.global_position
	for i in 40:
		hand.global_position = ball_pos + Vector3(0, 0, 0.25 - 1.5 * i / 90.0) - head_offset
		await physics_frame
	_check(main.strokes == 0, "swinging while the menu is open does not hit the ball")

	var buttons: Array = vr.menu_panel.find_children("*", "Button", true, false)
	var by_text := {}
	for b in buttons:
		by_text[(b as Button).text.get_slice(":", 0)] = b
	p.global_position = cam + Vector3(0.1, -0.3, 0)
	var was: bool = vr.vignette_enabled
	await _click(p, _over(vr.menu_panel, by_text["Comfort vignette"]))
	await process_frame
	_check(vr.vignette_enabled != was and vr.menu_open, "menu button toggles the comfort vignette and the menu stays open")
	_check((by_text["Comfort vignette"] as Button).text.ends_with("on" if vr.vignette_enabled else "off"), "vignette button shows the new state")
	await _click(p, _over(vr.menu_panel, by_text["Swap putter hand"]))
	await process_frame
	_check(vr.putter_hand == vr.left and p.tracker == "left_hand", "Swap putter hand moves the putter and the pointer to the left hand")
	vr.swap_putter_hand()
	await _click(p, _over(vr.menu_panel, by_text["Resume"]))
	await process_frame
	_check(not vr.menu_open and vr.putter.visible and not p.enabled and not vr.menu_panel.visible, "Resume closes the menu and brings the putter back")
	vr._on_button("primary_click", vr.left)
	_check(not vr.menu_open, "the other hand's stick click does not open the menu")
	vr._on_button("menu_button", vr.left)
	_check(vr.menu_open, "the left menu button opens it too")
	vr._on_button("primary_click", vr.right)
	_check(not vr.menu_open, "putter-hand stick click closes it again")

	vr.open_menu()
	main.strokes = 2
	await _click(p, _over(vr.menu_panel, by_text["Reset hole"]))
	await _frames(3)
	_check(not vr.menu_open and main.strokes == 0, "Reset hole closes the menu and resets the score")

	vr.open_menu()
	await _click(p, _over(vr.menu_panel, by_text["Choose another hole"]))
	await _frames(3)
	_check(current_scene != null and current_scene.scene_file_path == "res://menu.tscn", "Choose another hole goes back to the hole list")
	if current_scene:
		current_scene.queue_free()
	await process_frame
