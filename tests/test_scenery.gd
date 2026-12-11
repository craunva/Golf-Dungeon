extends SceneTree
## Backdrop rooms: godot --headless --fixed-fps 90 --path . -s res://tests/test_scenery.gd
## A hole names a backdrop by id (saved only when set, bad ids dropped), the
## builder cycles and undoes it, and main.tscn stands the room round the hole:
## merged into a few draws with no shadows and at most two lights, walkable
## floor on the walkway layer only, walls that stop walking, and a kill height
## at the room floor so a falling ball never sinks through the stone.
## Uses the sample kit room (crypt_hall); kit pieces have no tests of their own.
## The barrow (built from generated shapes, not kit pieces) checks the marked
## collision boxes and the room's mood settings.

const DP := preload("res://scripts/desktop_player.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_data()
	await _test_room()
	await _test_shape_room()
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

	# Art style test themes (2026-12-11): looks only, the dungeon underneath.
	var pal := HoleTheme.get_theme("dungeon_palette")
	var painted := HoleTheme.get_theme("dungeon_painted")
	_check(pal.id == "dungeon_palette" and painted.id == "dungeon_painted" and HoleTheme.get_theme("dungeon").id == "dungeon", "style test themes resolve by id")
	_check(pal.palette.keys().size() == HoleTheme.get_theme("dungeon").palette.keys().size(), "and keep every dungeon palette role")
	_check(HoleTheme.get_theme("dungeon").palette.felt == pal.palette.felt, "the dungeon wears the chosen palette style's colours")
	var pm := painted.material("stone_light")
	_check(painted.textures.is_empty() or (pm.albedo_texture != null and pm.uv1_world_triplanar), "painted stone tiles a texture in world space")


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


func _test_shape_room() -> void:
	var packed := load(Scenery.path_for("barrow")) as PackedScene
	_check(packed != null, "the barrow room loads")
	if packed == null:
		return
	var holder := Node3D.new()
	root.add_child(holder)
	var we := WorldEnvironment.new()
	we.name = "Environment"
	we.environment = Environment.new()
	holder.add_child(we)
	var moon := DirectionalLight3D.new()
	moon.name = "Moonlight"
	holder.add_child(moon)
	var room := packed.instantiate() as Node3D
	var marks := room.find_children("*", "", true, false).filter(func(n): return n.has_meta("placeholder"))
	_check(marks.size() >= 4, "showpiece placeholders are marked (%d)" % marks.size())
	Scenery.prepare(room)
	holder.add_child(room)
	Scenery.apply_mood(room, holder)
	_check(room.find_children("*", "", true, false).all(func(n): return not n.has_meta("collide_only")), "collision-only boxes are dropped")
	var meshes := room.find_children("*", "MeshInstance3D", true, false)
	_check(meshes.size() <= 3, "merged into %d meshes (ground, wood, glow)" % meshes.size())
	var rm := room.get_node_or_null("Room") as MeshInstance3D
	_check(rm != null and rm.mesh.get_surface_count() > 0 and (rm.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2) != 0,
			"the barrow keeps painted-atlas UV2 for a later texture swap")
	_check(room.find_children("*", "Light3D", true, false).size() <= Scenery.MAX_LIGHTS, "light budget kept")
	_check(we.environment.fog_light_color == room.get_meta("fog_color") and is_equal_approx(moon.light_energy, room.get_meta("moon_energy")), "the room's mood reaches the environment")
	for i in 3:
		await physics_frame
	var space := room.get_world_3d().direct_space_state
	var spot := Vector3(-7, 0, 4)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(spot + Vector3(0, 2, 0), spot - Vector3(0, 1, 0), ChapterStage.WALK_LAYER))
	_check(not hit.is_empty() and absf(hit.position.y) < 0.02, "walkable earth floor")
	_check(Scenery.blocked(space, Vector3(10.7, 0, 0), Vector3(10.9, 0, 0)), "the wall stops walking")
	_check(Scenery.blocked(space, Vector3(-8.6, 0, -9.8), Vector3(-8.6, 0, -10.1)), "a standing stone stops walking")
	_check(not Scenery.blocked(space, Vector3(-5, 0, 3), Vector3(-5.1, 0, 3)), "open floor does not")
	holder.queue_free()
	await process_frame
