extends SceneTree
## Every kind of attack warning on one green, for checking by eye: a slime's
## circle, the caster's aimed one, the nutcracker's cone, a zone cut by a
## rail, a patrol, a shield push, a boulder lane, heal and revive rings.
## Then the moment the blow lands and the patches burning away.
##   godot --path . -s res://tools/zone_shots.gd -- --desktop --out=<prefix> [--theme=dungeon]
## Needs a window (not --headless).

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://zones_"
	var theme := "dungeon"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--theme="):
			theme = a.trim_prefix("--theme=")
	var h := HoleData.new()
	h.theme = theme
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -4, -1):
		for x in range(-1, 2):
			h.add_tile("cup" if x == 0 and z == -3 else "plaza", x, 0, z)
	h.refresh()
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	current_scene = main
	await create_timer(1.0).timeout
	for n in main.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).hide()
	var cp: CombatPlay = main.combat
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var red := CombatPlay.zone_color("red")
	var zones: Array[Node3D] = []
	var circle := func(at: Vector3, r: float, col: Color, aimed := false, friendly := false) -> void:
		zones.append(ZonePatch.make_zone(at, r, col, aimed, cp.zone_reach(at, r), space, friendly))
	circle.call(Vector3(-1.9, 0, -2.0), CombatRules.SLIME_RADIUS, red)
	circle.call(Vector3(-0.6, 0, -1.7), CombatRules.CASTER_RADIUS, red, true)
	circle.call(Vector3(2.6, 0, -1.8), CombatRules.SLIME_RADIUS, red)
	var nut := Vector3(-2.3, 0, -4.4)
	zones.append(ZonePatch.make_zone(nut, CombatRules.NUT_RADIUS, red, false,
			CombatRules.cone_reach(cp.zone_reach(nut, CombatRules.NUT_RADIUS), CombatRules.NUT_RADIUS, Vector3.BACK, CombatRules.NUT_HALF), space))
	var strip := func(a: Vector3, b: Vector3, w: float, col: String, arrow: Vector3) -> void:
		zones.append(ZonePatch.make_strip(a, b, w, CombatPlay.zone_color(col), arrow, space))
	strip.call(Vector3(0.3, 0, -2.8), Vector3(1.9, 0, -2.8), CombatRules.PATROL_WIDTH, "purple", Vector3.RIGHT)
	strip.call(Vector3(-0.7, 0, -4.2), Vector3(-0.7, 0, -3.2), CombatRules.SHIELD_WIDTH, "yellow", Vector3.BACK)
	strip.call(Vector3(2.4, 0, -6.4), Vector3(2.4, 0, -3.2), CombatRules.LANE_WIDTH, "red", Vector3.ZERO)
	circle.call(Vector3(0.9, 0, -4.1), CombatRules.HEAL_RADIUS, CombatPlay.zone_color("green"), false, true)
	circle.call(Vector3(1.0, 0, -1.5), CombatRules.REVIVE_RADIUS, Color(0.95, 0.95, 1.0), false, true)
	for z in zones:
		main.add_child(z)
	cam = Camera3D.new()
	cam.fov = 55
	main.add_child(cam)
	cam.make_current()
	cam.look_at_from_position(Vector3(0, 5.4, 1.4), Vector3(0, 0, -3.1))
	await create_timer(0.5).timeout
	await _shot(out + "all.png")
	cam.look_at_from_position(Vector3(-0.6, 1.65, 0.1), Vector3(-1.1, 0, -2.3))
	await _shot(out + "eye.png")
	cam.look_at_from_position(Vector3(0.9, 1.65, -0.6), Vector3(0.7, 0, -3.3))
	await _shot(out + "push.png")
	for step in [["strike", 1.0, 1.0], ["burning", 0.3, 0.5]]:
		for z in zones:
			for part: MeshInstance3D in ZonePatch.parts(z):
				part.material_override.set_shader_parameter("strike", step[1])
				part.material_override.set_shader_parameter("shown", step[2])
		await _shot(out + step[0] + ".png")
	quit(0)


func _shot(path: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	print("saved ", path, " ", error_string(root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path) if path.begins_with("user://") else path)))
