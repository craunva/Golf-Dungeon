extends SceneTree
## Pictures of the Forge-Master's fight (ForgeFight, chapter 5 hole 18) for
## checking by eye: his floor in the great hall from the tee and from above
## with each phase's attack marked, and his boards in every pose.
##   godot --path . -s res://tools/forge_boss_shots.gd -- --desktop --out=<path prefix>
## Needs a window.

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://forge_boss_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var def := ChapterDef.load_file("res://chapters/chapter_5.json")
	var holes := def.load_holes()
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = holes[8]
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var placed: Array = []
	for k in 9:
		placed.append(ChapterLayout.placed(holes[k], def.arrangement.entries[k].offset, int(def.arrangement.entries[k].rot)))
	var course := Course.instance(def.course)
	course.pads = Course.pads_from(placed)
	var at: Vector3i = def.arrangement.entries[8].offset
	course.position = -Vector3(at.x * 2.0, at.y * 0.5, at.z * 2.0)
	main.add_child(course)
	var cp: CombatPlay = main.combat
	cp._marks_root.visible = false
	var b := cp.rules as ForgeFight
	print("rules are the Forge-Master's: ", b != null, "  board: ", cp.forge_board != null)
	var field: WindField = main.ball.wind
	cam = Camera3D.new()
	cam.fov = 60
	cam.far = 400
	main.add_child(cam)
	cam.make_current()
	for c in cp.cutouts.values():
		(c as Cutout).set_dormant(false)
	cp.set_process(false)
	cp.set_physics_process(false)
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var master := cp.forge_board
	# {name: [stage, round, pose, plates]}
	var views := {"1_left": [1, 1, ForgeMaster.RAISED, 3], "1_right": [1, 2, ForgeMaster.STRUCK, 3], "1_middle": [1, 3, ForgeMaster.RAISED, 3],
			"2_calm": [2, 1, ForgeMaster.REST, 2], "2_bellows": [2, 2, ForgeMaster.RAISED, 2],
			"3_middle": [3, 2, ForgeMaster.RAISED, 1], "3_rim": [3, 4, ForgeMaster.STRUCK, 1], "4_free": [4, 1, ForgeMaster.REST, 0]}
	for key: String in views:
		var v: Array = views[key]
		b.stage = v[0]
		b.stage_round = v[1]
		b.defeated = b.stage > BossFight.STAGES
		b.slams = b.stage_round / 2 - 1
		b.apply_belts(field)
		master.show_state(v[2], b.stage == 3, v[3], b.defeated)
		var m := b.boss_mark()
		var zone: Node3D = null
		if not m.is_empty():
			zone = ZonePatch.make_zone(m.center, m.radius, CombatPlay.zone_color(m.color), false, [], space) if m.kind == "circle" \
					else ZonePatch.make_area(m, CombatPlay.zone_color(m.color), space)
			main.add_child(zone)
		cam.look_at_from_position(Vector3(0, 1.65, 1.4), Vector3(0, 0.9, -14.0))
		await _wait(1.0)
		await _shot("%s%s_tee.png" % [out, key])
		cam.look_at_from_position(Vector3(0, 19, 3.5), Vector3(0, 0, -11.5))
		await _wait(0.2)
		await _shot("%s%s_top.png" % [out, key])
		cam.look_at_from_position(Vector3(1.5, 1.7, -13.0), Vector3(0, 3.0, -23.4))
		await _wait(0.2)
		await _shot("%s%s_him.png" % [out, key])
		if zone:
			zone.free()
	quit(0)


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
