extends SceneTree
## Renders the generated mound prototype (MoundPlan, MoundBuilder) to PNGs for
## checking by eye, with draw calls per view: hole 1 as the desktop player
## sees it, eye-height views inside the mound, the exit passage, the surface
## and the mound from outside, and a high view outside.
##   godot --path . -s res://tools/mound_shots.gd -- --desktop --seed=21 --out=<path prefix>
## Needs a window (not --headless).

var report: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://mound_"
	var run_seed := 21
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			run_seed = int(a.trim_prefix("--seed="))
	var t0 := Time.get_ticks_msec()
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, RunState.LENGTH, null, true)
	await d.start()
	var game: Node = await _game()
	report.append("first hole ready after %d ms" % (Time.get_ticks_msec() - t0))
	var layout: ChapterLayout = game.chapter
	var m: Dictionary = layout.scenery[0]
	report.append("mound theme %s, room %d cells, floor %.2f, ceiling %.2f" % [m.theme, m.room.size(), m.floor_y, m.ceil_y])
	await _wait(1.0)
	await _shot(out + "tee1.png", "hole 1, desktop view")
	var cam := Camera3D.new()
	cam.far = 300
	game.add_child(cam)
	cam.make_current()
	var room: Array = m.room
	var fy := float(m.floor_y)
	# Inside: from a corner of the room towards the middle, and from the far end.
	var mid := Vector3.ZERO
	for c in room:
		mid += Vector3(c.x * 2.0, 0, c.y * 2.0)
	mid /= room.size()
	mid.y = fy + 1.0
	var far_c: Vector2i = room[0]
	for c in room:
		if Vector2(c.x * 2.0 - mid.x, c.y * 2.0 - mid.z).length() > Vector2(far_c.x * 2.0 - mid.x, far_c.y * 2.0 - mid.z).length():
			far_c = c
	cam.global_position = Vector3(far_c.x * 2.0, fy + 1.7, far_c.y * 2.0)
	cam.look_at(mid)
	await _wait(1.5)
	await _shot(out + "inside_a.png", "inside, from the far end")
	var first: Vector2i = room[0]
	cam.global_position = Vector3(first.x * 2.0, fy + 1.7, first.y * 2.0)
	cam.look_at(mid)
	await _wait(0.5)
	await _shot(out + "inside_b.png", "inside, from the other end")
	# Crypt wall niches (CryptProps), from a couple of metres in front.
	var built: Dictionary = layout.scenery_built.get(String(m.id), {})
	report.append("niches: %d" % int(built.get("niches", 0)))
	var ni := 0
	for spot in built.get("niche_spots", []):
		var e: Vector3 = spot[0]
		var o: Vector3 = spot[1]
		cam.global_position = e - o * 2.2 + Vector3(0, 1.5, 0) + Vector3(o.z, 0, -o.x) * 0.5
		cam.look_at(e + Vector3(0, 0.95, 0))
		await _wait(0.5)
		await _shot(out + "niche%d.png" % ni, "crypt niche %d" % ni)
		ni += 1
	# Runestones (Blender-made, tools/blender/runestone.py), from the room.
	var ri := 0
	for spot in built.get("piece_spots", []):
		if spot[0] != "runestone":
			continue
		var p: Vector3 = spot[1]
		var into: Vector3 = spot[2]
		cam.global_position = p + into * 2.6 + Vector3(0, 1.4, 0) + Vector3(into.z, 0, -into.x) * 0.8
		cam.look_at(p + Vector3(0, 0.85, 0))
		await _wait(0.5)
		await _shot(out + "runestone%d.png" % ri, "runestone %d" % ri)
		ri += 1
	# Down into each cup in the mound (the floor must not cap it).
	for k in m.holes:
		var cup: Vector3 = layout.hole(int(k)).cup
		cam.global_position = cup + Vector3(0.22, 0.32, 0.22)
		cam.look_at(cup + Vector3(0, -0.06, 0))
		await _wait(0.3)
		await _shot(out + "cup%d.png" % (int(k) + 1), "down into hole %d's cup" % (int(k) + 1))
	# High inside (as the overhead camera might be).
	cam.global_position = mid + Vector3(0, float(m.ceil_y) - fy - 1.6, 6.0)
	cam.look_at(mid)
	await _wait(0.5)
	await _shot(out + "inside_high.png", "inside, just under the ceiling")
	# Wait for hole 4 and the surface, then go to hole 3 (the surface is built).
	while layout.hole(3) == null or not layout.scenery_built.has("surface3"):
		await process_frame
	game.move_to_hole(2)
	await _wait(0.5)
	cam.make_current()
	if not (m.door as Dictionary).is_empty():
		var dc: Vector2i = m.door.cell
		var dd: Vector2i = m.door.dir
		cam.global_position = Vector3(dc.x * 2.0 - dd.x * 1.5, fy + 1.7, dc.y * 2.0 - dd.y * 1.5)
		cam.look_at(cam.global_position + Vector3(dd.x, 0.05, dd.y))
		await _wait(1.0)
		await _shot(out + "door_in.png", "the exit passage from inside")
		var outside := Vector3(dc.x * 2.0 + dd.x * 9.0, float(m.ground_y) + 1.7, dc.y * 2.0 + dd.y * 9.0)
		cam.global_position = outside
		cam.look_at(Vector3(dc.x * 2.0, float(m.ground_y) + 1.2, dc.y * 2.0))
		await _wait(2.0)
		await _shot(out + "door_out.png", "the mound door from outside")
	game.move_to_hole(3)
	await _wait(0.5)
	cam.make_current()
	var h4: HoleData = layout.hole(3)
	cam.global_position = h4.tee + Vector3(0, 1.7, 0) - h4.tee_direction() * 3.0
	cam.look_at(h4.cup + Vector3(0, 0.5, 0))
	await _wait(2.0)
	await _shot(out + "hole4.png", "hole 4 on the surface")
	# High outside view over the mound and hole 4.
	var hi_mid := (mid + h4.cup) * 0.5
	cam.global_position = hi_mid + Vector3(18, 22, 26)
	cam.look_at(hi_mid)
	await _wait(1.0)
	await _shot(out + "high.png", "high, outside")
	for r in report:
		print(r)
	RunDirector.stop(self)
	quit(0)


func _game() -> Node:
	while true:
		await process_frame
		var g := current_scene
		if g and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			return g
	return null


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame


func _shot(path: String, what: String) -> void:
	await RenderingServer.frame_post_draw
	var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	report.append("%s: %d draws, %dk primitives -> %s (%s)" % [what, draws, prims / 1000, path, error_string(err)])
