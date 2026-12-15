extends SceneTree
## Renders a chapter's course backdrop (Course) with its handcrafted holes
## where the arrangement puts them, for checking by eye: the arrival, a high
## view, the stream crossing, the boss chamber and pier, the loop mound, and a top view.
##   godot --path . -s res://tools/course_shots.gd -- [--chapter=chapter_1] [--out=<prefix>] [--no-spots]
## Needs a window (not --headless).

var cam: Camera3D
var world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://course_"
	var id := "chapter_1"
	var spots := true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--chapter="):
			id = a.trim_prefix("--chapter=")
		elif a == "--no-spots":
			spots = false
	var def := ChapterDef.load_file("res://chapters/%s.json" % id)
	world = Node3D.new()
	root.add_child(world)
	var holes := def.load_holes()
	var placed: Array = []
	for k in holes.size():
		var e: Dictionary = def.arrangement.entries[k] if def.arrangement else {"offset": Vector3i.ZERO, "rot": 0}
		var w := ChapterLayout.placed(holes[k], e.offset, int(e.rot))
		placed.append(w)
		var holder := Node3D.new()
		world.add_child(holder)
		HoleBuilder.build(w, holder, HoleTheme.get_theme(def.theme))
	var ref := HoleData.new()
	ref.enclosure = "open_sky"
	HoleTheme.get_theme(def.theme).build_environment(world, ref)
	var course := Course.instance(def.course)
	course.pads = Course.pads_from(placed)
	course.show_spots = spots
	world.add_child(course)
	print("course build: ", course.stats)
	cam = Camera3D.new()
	cam.far = 1500
	world.add_child(cam)
	cam.make_current()
	var plan := course.read_plan()
	var arrival: Dictionary = Course.shapes_of(plan, "arrival")[0]
	var ap: Vector3 = arrival.pos
	var af := Vector3(-sin(float(arrival.yaw)), 0, -cos(float(arrival.yaw)))
	await _shot(out + "arrival.png", ap - af * 2.0 + Vector3(0, 2.4, 0), ap + af * 30.0 + Vector3(0, -8, 0), 70)
	await _shot(out + "high.png", Vector3(70, 45, -75), Vector3(10, 0, 5), 60)
	await _shot(out + "stream.png", Vector3(40, 15, -8), Vector3(22, 6, 8), 62)
	await _shot(out + "chamber.png", Vector3(10, 12, 14), Vector3(36, 2, 40), 64)
	await _shot(out + "pier.png", Vector3(30, 6.5, 37), Vector3(62, 24, 120), 66)
	await _shot(out + "loop.png", Vector3(4, 10, -6), Vector3(-20, 6.5, 4), 60)
	await _shot(out + "loop_close.png", Vector3(-6, 7.6, 4), Vector3(-20, 7, 4), 70)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 150
	await _shot(out + "top.png", Vector3(8, 120, -6), Vector3(8, 0, -6.01), 60)
	quit(0)



func _shot(path: String, from: Vector3, at: Vector3, fov: float) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP if absf((at - from).normalized().y) < 0.99 else Vector3.FORWARD)
	cam.fov = fov
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("saved ", path, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			" prims ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
