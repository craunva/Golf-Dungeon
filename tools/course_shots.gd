extends SceneTree
## Renders a chapter's course backdrop (Course) with its handcrafted holes
## where the arrangement puts them, for checking by eye: the arrival, a high
## view, the stream crossing, the boss chamber and pier, the loop mound, a top
## view, and down into each cup.
##   godot --path . -s res://tools/course_shots.gd -- [--chapter=chapter_1] [--out=<prefix>] [--no-spots]
## Needs a window (not --headless).

var cam: Camera3D
var world: Node3D
var course: Course


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://course_"
	var id := "chapter_1"
	var spots := true
	var inspect := false
	for a in OS.get_cmdline_user_args():
		if a == "--inspect":
			inspect = true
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
	# The handcrafted half's own look, when the chapter gives it one (Chapter 2).
	var theme := HoleTheme.get_theme(def.course_theme if def.course_theme != "" else def.theme)
	var placed: Array = []
	for k in holes.size():
		var e: Dictionary = def.arrangement.entries[k] if def.arrangement else {"offset": Vector3i.ZERO, "rot": 0}
		var w := ChapterLayout.placed(holes[k], e.offset, int(e.rot))
		placed.append(w)
		var holder := Node3D.new()
		world.add_child(holder)
		HoleBuilder.build(w, holder, theme)
	var ref := HoleData.new()
	ref.enclosure = "open_sky"
	theme.build_environment(world, ref)
	course = Course.instance(def.course)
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
	if inspect:
		await _inspect(out, plan)
		quit(0)
		return
	if "--tour" in OS.get_cmdline_user_args():
		await _tour(out, plan)
		quit(0)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ships="):
			await _ships(out, plan, a.trim_prefix("--ships=").split(","))
			quit(0)
			return
	# Down into each hole's cup (the ground must not cap it).
	for k in placed.size():
		var cup: Vector3 = (placed[k] as HoleData).cup
		await _shot(out + "cup%d.png" % (10 + k), cup + Vector3(0.22, 0.32, 0.22), cup + Vector3(0, -0.06, 0), 60)
	await _shot(out + "arrival.png", ap - af * 2.0 + Vector3(0, 2.4, 0), ap + af * 30.0 + Vector3(0, -8, 0), 70)
	await _shot(out + "high.png", Vector3(70, 45, -75), Vector3(10, 0, 5), 60)
	await _shot(out + "stream.png", Vector3(40, 15, -8), Vector3(22, 6, 8), 62)
	await _shot(out + "chamber.png", Vector3(10, 12, 14), Vector3(36, 2, 40), 64)
	await _shot(out + "pier.png", Vector3(30, 6.5, 37), Vector3(62, 24, 120), 66)
	await _shot(out + "loop.png", Vector3(4, 10, -6), Vector3(-20, 6.5, 4), 60)
	await _shot(out + "loop_close.png", Vector3(-6, 7.6, 4), Vector3(-20, 7, 4), 70)
	await _shot(out + "loop_side.png", Vector3(-16, 11, 24), Vector3(-20, 7, 4), 60)
	await _shot(out + "loop_inside.png", Vector3(-17.5, 7.3, 4), Vector3(-26, 6.4, 4), 80)
	await _shot(out + "loop_inside_back.png", Vector3(-23.5, 7.3, 5), Vector3(-15, 6.6, 4), 80)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 150
	await _shot(out + "top.png", Vector3(8, 120, -6), Vector3(8, 0, -6.01), 60)
	quit(0)



## Any course (`--tour`, 2026-12-20, made for the bonus chapter's sea
## floor): each terrace from behind its start, the arrival, a high view and
## a top view of the whole area.
func _tour(out: String, plan: Dictionary) -> void:
	var a: Rect2 = plan.area
	for s in Course.shapes_of(plan, "terrace"):
		var p: Vector3 = s.pos
		var f := Vector3(-sin(float(s.yaw)), 0, -cos(float(s.yaw)))
		var half := (s.size as Vector2).y / 2.0
		await _shot(out + "t%d.png" % int(s.hole), p - f * (half + 7.0) + f.cross(Vector3.UP) * 3.0 + Vector3(0, 6.0, 0), p + f * 2.0, 62)
	for s in Course.shapes_of(plan, "arrival"):
		var p: Vector3 = s.pos
		var f := Vector3(-sin(float(s.yaw)), 0, -cos(float(s.yaw)))
		await _shot(out + "arrival.png", p - f * 2.0 + Vector3(0, 2.4, 0), p + f * 30.0 + Vector3(0, -6, 0), 70)
	var c := a.get_center()
	await _shot(out + "high.png", Vector3(a.end.x + 10, 40, a.position.y - 10), Vector3(c.x, 0, c.y), 60)
	await _shot(out + "low.png", Vector3(c.x - 30, 14, a.end.y - 6), Vector3(c.x + 10, 4, c.y - 10), 65)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(a.size.x, a.size.y) + 10
	await _shot(out + "top.png", Vector3(c.x, 120, c.y), Vector3(c.x, 0, c.y - 0.01), 60)


## Close looks at a fleet course's ships (`--ships=10,12`, the holes whose
## decks to look at): the prow from off the bow, the bow from the deck, the
## stern quarter, along the rail at eye height, the hull from below, and
## each gangplank of the course where it comes aboard.
func _ships(out: String, plan: Dictionary, holes: PackedStringArray) -> void:
	for s in Course.shapes_of(plan, "terrace"):
		if not holes.has(str(int(s.hole))) or not String(s.get("dressing", "")).contains("ship"):
			continue
		var p: Vector3 = s.pos
		var f := Vector3(-sin(float(s.yaw)), 0, -cos(float(s.yaw))) * (-1.0 if String(s.dressing).contains("ship_aft") else 1.0)
		var side := f.cross(Vector3.UP)
		var half := (s.size as Vector2).y / 2.0
		var wide := (s.size as Vector2).x / 2.0
		var up := Vector3.UP
		var n := "s%d_" % int(s.hole)
		await _shot(out + n + "prow.png", p + f * (half + 11.0) + side * 6.0 + up * 4.5, p + f * (half + 5.0) + up * 2.6, 55)
		await _shot(out + n + "head.png", p + f * (half + 8.6) + side * 2.6 + up * 5.4, p + f * (half + 6.6) + up * 5.0, 50)
		await _shot(out + n + "bow_deck.png", p + f * (half - 4.0) + side * 1.0 + up * 1.7, p + f * (half + 6.0) + up * 2.6, 70)
		await _shot(out + n + "stern.png", p - f * (half + 9.0) - side * 7.0 + up * 3.0, p - f * (half + 2.0) + up * 1.2, 55)
		await _shot(out + n + "stern_deck.png", p - f * (half - 5.0) + side * 1.0 + up * 1.7, p - f * (half + 4.0) + up * 1.6, 70)
		await _shot(out + n + "rail.png", p + side * (wide - 1.5) - f * 4.0 + up * 1.7, p + side * (wide + 1.5) + f * 6.0 + up * 0.4, 70)
		await _shot(out + n + "side.png", p + side * (wide + 16.0) + up * 2.0 + f * 3.0, p + up * 1.0, 60)
		await _shot(out + n + "below.png", p + side * (wide + 9.0) - up * 7.0 + f * 9.0, p - up * 1.0, 62)
		await _shot(out + n + "mast.png", p - f * 9.0 + side * 2.0 + up * 1.7, p + up * 9.0, 75)
	var k := 0
	for pl: Array in course.last_built.get("planks", []):
		for e in 2:
			var here: Vector3 = pl[e]
			var there: Vector3 = pl[1 - e]
			var along := (Vector3(here.x, 0, here.z) - Vector3(there.x, 0, there.z)).normalized()
			await _shot(out + "plank%d_%s.png" % [k, "ab"[e]], here + along * 4.5 + along.cross(Vector3.UP) * 2.5 + Vector3(0, 1.7, 0), here - along * 1.5 + Vector3(0, 0.3, 0), 70)
		k += 1


## Close looks for a cleanup pass: every mound's door, the stream from its
## spring to the sea, each dressed terrace, the jetty.
func _inspect(out: String, plan: Dictionary) -> void:
	for s in Course.shapes_of(plan, "mound"):
		var p: Vector3 = s.pos
		var f := Vector3(-sin(float(s.yaw)), 0, -cos(float(s.yaw)))
		var r := (s.size as Vector2).x / 2.0
		await _shot(out + "mound_%s.png" % s.name, p + f * (r + 12.0) + Vector3(0, 4.0, 0) + f.cross(Vector3.UP) * 3.0, p + Vector3(0, 1.5, 0), 60)
	var st: PackedVector2Array = plan.stream
	for i in range(0, st.size(), maxi(1, st.size() / 6)):
		var q := st[i]
		var nxt := st[mini(i + 4, st.size() - 1)]
		var d := (nxt - q).normalized()
		var side := Vector2(-d.y, d.x)
		var eye := q + side * 9.0 - d * 4.0
		await _shot(out + "stream_%02d.png" % i, Vector3(eye.x, 0, eye.y) + Vector3(0, 0, 0), Vector3(q.x, 0, q.y), 60, true)
	for s in Course.shapes_of(plan, "terrace") + Course.shapes_of(plan, "jetty") + Course.shapes_of(plan, "chamber"):
		if String(s.get("dressing", "")) == "" and String(s.kind) == "terrace":
			continue
		var p: Vector3 = s.pos
		await _shot(out + "shape_%s.png" % s.name, p + Vector3(14, 9, 14), p, 60)


func _shot(path: String, from: Vector3, at: Vector3, fov: float, on_ground := false) -> void:
	if on_ground:
		from.y = Course.ground_at(course.last_built, from.x, from.z) + 2.2
		at.y = Course.ground_at(course.last_built, at.x, at.z)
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
