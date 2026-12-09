extends SceneTree
## Backdrop rooms: godot --headless --fixed-fps 90 --path . -s res://tests/test_scenery.gd
## A hole names a backdrop by id (saved only when set, bad ids dropped), the
## builder cycles and undoes it, and main.tscn stands the room round the hole:
## merged into a few draws with no shadows and at most two lights, walkable
## floor on the walkway layer only, walls that stop walking, and a kill height
## at the room floor so a falling ball never sinks through the stone.
## Uses the one sample room (crypt_hall); kit pieces have no tests of their own.

const DP := preload("res://scripts/desktop_player.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_data()
	await _test_room()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_data() -> void:
	var h := HoleData.load_json("res://holes/test_hole.json")
	_check(h.scenery == "" and not h.to_json().contains("scenery"), "no backdrop: nothing saved")
	h.scenery = "crypt_hall"
	var back := HoleData.from_dict(JSON.parse_string(h.to_json()))
	_check(back.scenery == "crypt_hall", "the backdrop id survives save and load")
	var d := h.to_dict()
	d["scenery"] = "../holes/x"
	var bad := HoleData.from_dict(d)
	_check(bad.scenery == "" and bad.load_warnings.size() > 0, "a bad id is dropped with a warning")
	_check(Scenery.list().has("crypt_hall"), "crypt_hall is listed")
	_check(Scenery.next_id("") == Scenery.list()[0] and Scenery.next_id(Scenery.list()[-1]) == "", "the picker cycles none -> rooms -> none")
	_check(Scenery.display_name("crypt_hall") == "Crypt hall" and Scenery.display_name("") == "None", "display names")

	var edit := HoleEdit.new(HoleData.load_json("res://holes/test_hole.json"))
	edit.set_scenery("crypt_hall")
	_check(edit.hole.scenery == "crypt_hall", "the builder sets a backdrop")
	edit.undo()
	_check(edit.hole.scenery == "", "and undo takes it off")


func _test_room() -> void:
	DP.settings_path = "user://test_scenery_settings.cfg"
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/crypt_hall.json"
	root.add_child(main)
	current_scene = main
	for i in 10:
		await physics_frame
	var room: Node3D = main.scenery
	_check(room != null, "main builds the backdrop the hole names")
	if room == null:
		main.queue_free()
		return
	var hole: HoleData = main.hole
	var fy := Scenery.floor_y(hole)
	_check(is_equal_approx(fy, hole.min_floor_y() - HoleBuilder.BASE_THICKNESS), "room floor at the bottom of the hole's stone base")

	var meshes := room.find_children("*", "MeshInstance3D", true, false)
	var shadows := meshes.filter(func(m): return (m as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_check(meshes.size() <= 3 and shadows.is_empty(), "merged into %d meshes, none casting shadows" % meshes.size())
	var lights := room.find_children("*", "Light3D", true, false)
	_check(lights.size() <= Scenery.MAX_LIGHTS and lights.all(func(l): return not (l as Light3D).shadow_enabled), "%d lights, no shadows" % lights.size())

	var space: PhysicsDirectSpaceState3D = room.get_world_3d().direct_space_state
	var c := room.global_position
	var spot := c + Vector3(-8.5, 0, 6.5)   # open floor in a corner of the room, off the hole
	var walk := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 2, 0), spot - Vector3(0, 1, 0), ChapterStage.WALK_LAYER)
	var hit := space.intersect_ray(walk)
	_check(not hit.is_empty() and absf(hit.position.y - fy) < 0.02, "walkable floor at the room floor (%s)" % [hit.get("position", "none")])
	var solid := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 2, 0), spot - Vector3(0, 1, 0), GolfBall.SOLID_MASK)
	_check(space.intersect_ray(solid).is_empty(), "the ball never touches scenery")
	_check(is_equal_approx(main.ball.out_of_bounds_y, fy + HoleBuilder.BALL_RADIUS), "a fallen ball is out at the room floor")

	# Walls stop walking: head for the east wall from the middle of the room.
	var inner := c.x + 10.5   # inside face of the east wall (7 tiles x 3 m / 2)
	_check(Scenery.blocked(space, Vector3(inner - 0.2, fy, c.z + 1), Vector3(inner - 0.1, fy, c.z + 1)), "a step into the wall is blocked")
	_check(not Scenery.blocked(space, Vector3(c.x + 7, fy, c.z + 1), Vector3(c.x + 7.1, fy, c.z + 1)), "open floor is not")
	var player = main.player
	if player is DP:
		player._walker = Vector3(c.x + 8, fy, c.z + 1)
		player._walk_yaw = -PI / 2   # facing +x
		for i in 240:
			player.step_walk(Vector2(0, 1), false, 1.0 / 60.0)
		var x: float = player._walker.x
		_check(x > c.x + 9.0 and x < inner, "the desktop walker stops at the wall (x %.2f, wall face %.2f)" % [x, inner])
	main.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
