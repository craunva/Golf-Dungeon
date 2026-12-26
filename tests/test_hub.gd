extends SceneTree
## The hub mead hall grey-box: godot --headless --fixed-fps 90 --path . -s res://tests/test_hub.gd
## hub.tscn (tools/make_hub.gd) is the game scene in practice mode: a real
## practice green where its station stands, no rules, the walker loading in at
## the spawn. Checks the stations, the walk and sight line report from the
## spawn (the point of the grey-box; printed at the end), the collision that
## the report is measured against, the restoration steps, the light and mesh
## budget, the desktop glide, the VR spawn, and that a moved station is
## followed by the green and by the report.

const DP := preload("res://scripts/desktop_player.gd")
const VRP := preload("res://scripts/vr_player.gd")
const HUB := "res://hub.tscn"

## How long a VR walk to any station may take (s, stick speed). GUESS: the
## hall should feel like one room, not a trek.
const VR_WALK_BUDGET := 10.0
## The doc: Continue is "within two seconds" of loading in.
const CONTINUE_BUDGET := 2.0
## Mesh instances showing in the hall at once (each is one or two draws).
const MESH_BUDGET := 32   # 24 and a carved sign a station (they were labels, a draw each too)

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


## The ghost and ball picks go here, never into Casey's settings.
const LOOK_SETTINGS := "user://test_hub_look.cfg"


func _run() -> void:
	var real := FileAccess.get_file_as_string("user://settings.cfg")
	DP.settings_path = "user://test_hub_settings.cfg"
	GhostLook.settings_path = LOOK_SETTINGS
	GhostLook.reload()
	BallLook.settings_path = LOOK_SETTINGS
	BallTrail.settings_path = LOOK_SETTINGS
	GameSound.settings_path = LOOK_SETTINGS
	ChapterDef.progress_path = "user://test_hub_progress.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ChapterDef.progress_path))
	await _test_hall()
	await _test_stations()
	await _test_moved()
	await _test_vr_spawn()
	_test_menu()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LOOK_SETTINGS))
	_check(FileAccess.get_file_as_string("user://settings.cfg") == real, "the player's real settings file is untouched")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ChapterDef.progress_path))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _open(change := Callable()) -> Node:
	var hub: Node = (load(HUB) as PackedScene).instantiate()
	if change.is_valid():
		change.call(hub)
	root.add_child(hub)
	current_scene = hub
	for i in 8:
		await physics_frame
	# After a slow load several physics ticks run before the first drawn frame.
	for i in 2:
		await process_frame
	return hub


func _close(hub: Node) -> void:
	hub.queue_free()
	await process_frame
	await physics_frame


func _test_hall() -> void:
	print("The hall as built")
	var hub := await _open()
	var ids := []
	for s in hub.stations:
		ids.append(String(s.id))
	_check(ids == ["continue", "hearth", "map", "green", "challenges", "cosmetics", "guests", "options"], "eight stations: %s" % ", ".join(ids))
	_check(hub.station("workshop") == null, "no Workshop station")
	_check(hub.practice and hub.combat == null, "practice mode: no hearts, rounds or stroke limit")
	_check(hub.find_children("*", "", true, false).all(func(n): return not n.has_meta("editor_only")), "the editor's green preview is dropped in play")

	# The practice green stands where its station is.
	var g: Node3D = hub.station("green")
	var gp := g.global_position
	var tee: Vector3 = hub.hole.tee
	var cup: Vector3 = hub.hole.cup
	_check(Vector2(tee.x - gp.x, tee.z - gp.z).length() < 0.02, "the tee is at the green station (%.2f, %.2f)" % [tee.x, tee.z])
	var along := -g.global_basis.z
	_check((cup - tee).normalized().dot(along) > 0.99 and absf((cup - tee).length() - 6.0) < 0.2, "the cup is three tiles along it (%.1f m)" % (cup - tee).length())
	_check(hub.hole.tiles.size() == 4, "a four-tile strip")
	_check(hub.ball.global_position.distance_to(tee) < 0.3, "the ball waits on the tee")
	_check(absf(hub.world.position.x) <= 1.0 and absf(hub.world.position.z) <= 1.0 and is_equal_approx(hub.world.position.y, -hub.SINK),
			"the hall shifts under a metre to fit the hole grid, its floor just under the green")
	var fy: float = hub.world.global_position.y

	# Collision: the floor is walked on, the ball never touches the hall.
	var space: PhysicsDirectSpaceState3D = hub.get_world_3d().direct_space_state
	var sp: Vector3 = hub.spawn_point
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(sp + Vector3(0, 2, 0), sp - Vector3(0, 1, 0), ChapterStage.WALK_LAYER))
	_check(not hit.is_empty() and absf(hit.position.y - fy) < 0.02, "walkable floor at the spawn")
	_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(sp + Vector3(0, 2, 0), sp - Vector3(0, 1, 0), GolfBall.SOLID_MASK)).is_empty(), "the ball never touches the hall")
	_check(hub.find_children("*", "", true, false).all(func(n): return not n.has_meta("collide_only")), "collision-only boxes are dropped")

	# The desktop visitor loads in at the spawn, on foot, at standing height.
	var player = hub.player
	_check(player is DP and player.walking, "the desktop visitor starts on foot")
	_check(player.walker_position().distance_to(sp) < 0.05, "at the spawn")
	await process_frame
	var cam: Camera3D = player.camera
	_check(absf(cam.global_position.y - (fy + hub.EYE_DESKTOP)) < 0.05, "eye %.2f m over the floor" % (cam.global_position.y - fy))
	_check((-cam.global_basis.z).dot(hub.spawn_dir) > 0.99, "looking down the hall")
	_check(hub.title_label != null and hub.title_label.visible, "the title hangs over the hall at the spawn")

	# Walking: the long table is in the way straight ahead, and stops you at
	# the map end, where the map station is.
	var hearth: Node3D = hub.station("hearth")
	var table: Node3D = hub.station("map")
	for i in 400:
		player.step_walk(Vector2(0, 1), false, 1.0 / 60.0)
	var w: Vector3 = player.walker_position()
	var d_end: float = w.z - table.global_position.z
	_check(d_end > 0.1 and d_end < 0.8, "walking straight on stops at the end of the long table (%.2f m short)" % d_end)
	_check(table.at(w), "which is at the map")
	_check(hearth.global_position.z < table.global_position.z - 5.0, "the hearth is past the far end of the table")
	# Onto the practice green from the aisle beside it.
	var side := g.global_basis.x
	player.walk_place(Vector3(gp.x, fy, gp.z) - side * 1.8 - g.global_basis.z * 2.0, atan2(-side.x, -side.z), 0.0, true)
	for i in 31:
		player.step_walk(Vector2(0, 1), false, 1.0 / 60.0)
	w = player.walker_position()
	_check(absf((w - gp).dot(side)) < 0.9 and absf(w.y - tee.y) < 0.2, "you can walk onto the green (floor %.2f)" % w.y)
	# And a wall stops you.
	var size: Vector2 = hub.hall.get_meta("size")
	var hc: Vector3 = hub.hall.global_position
	player.walk_place(Vector3(hc.x - size.x / 2.0 + 1.5, fy, hc.z + 3.0), PI / 2.0, 0.0, true)   # facing -x
	for i in 240:
		player.step_walk(Vector2(0, 1), false, 1.0 / 60.0)
	var wx: float = player.walker_position().x
	_check(wx > hc.x - size.x / 2.0 and wx < hc.x - size.x / 2.0 + 0.6, "the wall stops walking (%.2f m from it)" % (wx - (hc.x - size.x / 2.0)))
	player.walk_place(sp, 0.0, 0.0, true)

	# The report: how far, how long, and what you can see from the spawn.
	var rep: Array = hub.report()
	var by := {}
	for r in rep:
		by[r.id] = r
	_check(rep.size() == 8 and rep.all(func(r): return r.walk < INF and r.walk >= r.straight - 0.05), "every station has a clear way from the spawn")
	_check(by["continue"].at_spawn and by["continue"].vr_s <= CONTINUE_BUDGET, "Continue is at the spawn (%.1f s on the stick)" % by["continue"].vr_s)
	var slowest: Dictionary = rep[0]
	for r in rep:
		if r.vr_s > slowest.vr_s:
			slowest = r
	_check(slowest.vr_s <= VR_WALK_BUDGET, "the furthest station (%s) is %.1f s away on the VR stick, under %.0f" % [slowest.title, slowest.vr_s, VR_WALK_BUDGET])
	# These follow the layout: if a station is moved on purpose, retune them.
	for id in ["continue", "hearth", "map", "green"]:
		_check(by[id].first_view and minf(by[id].sight_vr, by[id].sight_desk) >= 0.8, "%s: sign in view from the spawn without turning (%d deg)" % [by[id].title, roundi(by[id].turn)])
	for id in ["challenges", "cosmetics"]:
		_check(by[id].first_view and minf(by[id].sight_vr, by[id].sight_desk) >= 0.8, "%s: sign in sight between the roof posts" % by[id].title)
	for id in ["guests", "options"]:
		_check(by[id].straight < 3.5 and not by[id].first_view, "%s: by the door, a turn away (%.1f m)" % [by[id].title, by[id].straight])
	_check(rep.all(func(r): return (r.overlaps as Array).is_empty()), "no sign lies across another from the spawn")
	_check(absf(by["hearth"].turn) < 15.0 and absf(by["map"].turn) < 4.0 and by["green"].turn > 20.0, "the table and the hearth beyond it ahead, the practice green right")
	_check(by["map"].vr_s < 2.5, "the map is a couple of steps from the spawn (%.1f s)" % by["map"].vr_s)

	# Signs: the names are cut into boards, nothing floats (Casey, 2026-12-24).
	var hs: Node3D = hub.station("hearth")
	var eye := sp + Vector3(0, hub.EYE_VR, 0)
	_check(hub.stations.all(func(s): return s.sign_board != null and s.sign_board.mesh.get_surface_count() > 0 \
			and s.sign_board.global_position.distance_to(s.sign_point()) < 0.01), "every station's name is on a board of its own")
	_check(hub.find_children("*", "Label3D", true, false).all(func(l): return not l.is_visible_in_tree()), "no words float in the hall at the spawn")
	var two: Vector2 = hs.sign_half_size()
	_check(String(hs.title).contains("\n") and not String(hs.plain_title()).contains("\n") and two.y > 0.2, "a title of two lines gets two boards")
	var blocked_eye: Vector3 = hub.hall.global_position + Vector3(-2.5 + 0.0, hub.EYE_VR, 2.0 + 1.0)   # tight behind a roof post
	_check(hub.sight(blocked_eye, hub.station("cosmetics")) < hub.sight(eye, hub.station("cosmetics")), "a roof post in the way cuts a sign's sight line")
	_check(not by["map"].at_spawn and hub.station_at(hub.station("map").stand_point()) == hub.station("map"), "standing at the map table's mark is at the map table")

	# The way round: a path that bends past the table, never through it.
	var to_hearth: PackedVector3Array = hub.nav.path(sp, hearth.stand_point())
	_check(to_hearth.size() >= 3, "the way to the hearth goes round the long table (%d points)" % to_hearth.size())
	var cos_stand: Vector3 = hub.station("challenges").stand_point()
	var path: PackedVector3Array = hub.nav.path(sp, cos_stand)
	_check(path.size() >= 2 and path[0].distance_to(sp) < 0.3 and path[path.size() - 1].distance_to(cos_stand) < 0.3, "a path runs from the spawn to the challenge board (%d points)" % path.size())
	var clear := true
	for i in path.size() - 1:
		if Scenery.blocked(space, path[i], path[i + 1]):
			clear = false
	_check(clear, "and every leg of it is walkable")

	# Desktop glide: key or click a sign and the camera walks there.
	_check(hub.pick_station(cam.global_position, (hearth.sign_point() - cam.global_position).normalized()) == hearth, "a click on the hearth's sign picks the hearth")
	_check(hub.pick_station(cam.global_position, Vector3.UP) == null, "a click on nothing picks nothing")
	var map: Node3D = hearth   # the far end of the hall, round the table
	_check(hub.glide_to(map) and hub.is_gliding(), "gliding to the hearth starts")
	var frames := 0
	while hub.is_gliding() and frames < 600:
		await process_frame
		frames += 1
	_check(not hub.is_gliding() and player.walker_position().distance_to(map.stand_point()) < 0.3, "and arrives at its mark (%d frames)" % frames)
	await process_frame
	_check(hub.near == map and map.active, "the hearth lights up as the station you are at")
	_check(hub.hub_text().contains("ready ring"), "and the HUD names it")
	_check(hub.title_label.visible and hub.hall.get_node_or_null("Outside") != null, "the title's board keeps hanging, and the door looks out on the fjord")

	# Restoration: what each cleansed chapter changes, within the light budget.
	var feast: Node3D = table.get_node("Feast")
	var tipped: Node3D = table.get_node("Tipped0")
	var fire: Node3D = hearth.get_node("Fire")
	var cold: Node3D = hearth.get_node("Cold")
	var restore: Node3D = hub.world.get_node("Restore")
	var lit := []
	var shown := []
	for level in 4:
		hub.set_restore(level)
		lit.append(hub.lit_lights())
		shown.append(hub.world.find_children("*", "MeshInstance3D", true, false).filter(func(m): return (m as Node3D).is_visible_in_tree()).size())
		match level:
			0: _check(cold.visible and not fire.visible and restore.get_node("RuinedRoof").visible and not restore.get_node("Mended").visible and tipped.visible and not feast.visible and not table.get_node("Tipped1").visible, "ruined: cold hearth, holes in the roof, mugs knocked over")
			1: _check(fire.visible and not cold.visible and hearth.get_node("HearthLight").visible, "one chapter cleansed: the hearth burns")
			2: _check(restore.get_node("Mended").visible and not restore.get_node("RuinedRoof").visible and tipped.visible, "two: banners back, roof mended")
			3: _check(feast.visible and not tipped.visible and restore.get_node("SecondTable").visible, "three: the feast is laid, a second table stands")
	# The long table grows with the restoration, and its blockers with it.
	var tz: float = table.global_position.z
	var tx: float = table.global_position.x
	var far_spot := Vector3(tx, fy, tz - 4.5)
	var mid_spot := Vector3(tx, fy, tz - 2.8)
	var second := Vector3(hub.hall.global_position.x - 4.4, fy, hub.hall.global_position.z - 0.7)
	var free := []
	for level in 4:
		hub.set_restore(level)
		free.append([hub.nav.is_free(mid_spot), hub.nav.is_free(far_spot), hub.nav.is_free(second)])
	_check(free[0] == [true, true, true], "ruined: only the map end of the table stands")
	_check(free[1] == [false, true, true], "one chapter: the middle of the table is mended")
	_check(free[2] == [false, false, true], "two: the whole long table")
	_check(free[3] == [false, false, false], "three: a second table stands in the west aisle")
	hub.set_restore(0)
	_check(table.get_node("Wreck2").visible and not table.get_node("Part2").visible, "the missing parts lie wrecked")
	player.walk_place(far_spot + Vector3(0, 0, 0.6), 0.0, 0.0, true)
	for i in 60:
		player.step_walk(Vector2(0, 1), false, 1.0 / 60.0)
	_check(player.walker_position().z < far_spot.z, "and can be walked over")
	hub.set_restore(3)
	player.walk_place(Vector3(second.x, fy, second.z + 3.6), 0.0, 0.0, true)
	for i in 120:
		player.step_walk(Vector2(0, 1), false, 1.0 / 60.0)
	_check(player.walker_position().z > second.z + 2.0, "the second table stops a walker once it stands")
	player.walk_place(sp, 0.0, 0.0, true)
	_check(lit.max() <= hub.MAX_OMNI and lit[0] >= 1, "lights lit per step: %s (budget %d)" % [lit, hub.MAX_OMNI])
	_check(shown.max() <= MESH_BUDGET, "hall meshes showing per step: %s (budget %d)" % [shown, MESH_BUDGET])
	_check(hub.world.find_children("*", "Light3D", true, false).all(func(l): return not (l as Light3D).shadow_enabled), "no hall light casts shadows")
	hub.set_restore(9)
	_check(hub.restore_level == hub.MAX_RESTORE, "steps past the last are clamped")

	# The practice ball: holing it counts nothing, opens Free play, and it
	# comes back to the tee.
	var launched := []
	hub.launch_hook = func(kind: String, data: Dictionary): launched.append([kind, data])
	hub.strokes = 2
	hub._on_cup_body_entered(hub.ball)
	_check(hub.is_holed, "the practice ball can be holed")
	_check(String(hub._plain_glance()).contains("Free play"), "the cup is marked as Free play")
	for i in int((hub.GREEN_RESET_TIME + 0.5) * 90):
		await physics_frame
	_check(not hub.is_holed and hub.strokes == 0 and hub.ball.global_position.distance_to(tee) < 0.3, "and it is back on the tee a moment later")
	_check(launched.size() == 1 and launched[0][0] == "free_play", "sinking it opens Free play")

	print("\n" + hub.report_text() + "\n")
	await _close(hub)


## Each station does its thing: Continue plays the next chapter, the map and
## options open panels whose buttons work, the guest stone opens the lobby,
## the rest say what they will be.
func _test_stations() -> void:
	print("Stations")
	var hub := await _open()
	var player: Node = hub.player
	var launched := []
	hub.launch_hook = func(kind: String, data: Dictionary): launched.append([kind, data])
	# The campaign's road (bonus chapters are open from the start, off it).
	var chapters: Array[ChapterDef] = []
	chapters.assign(ChapterDef.all().filter(func(c): return not c.bonus))
	var bonuses := ChapterDef.all().filter(func(c): return c.bonus)

	# The hall locks the mouse too (Casey, 2026-12-18: signs are used with E).
	await process_frame
	_check(player.walking and player._walk_captured, "walking the hall locks the mouse")
	# Continue, from where you load in: E plays the first chapter.
	_check(hub.near == hub.station("continue"), "at the Continue stone when you load in")
	_check(hub.hub_text().contains("E: play"), "the HUD says what E does there: %s" % hub.hub_text().get_slice("\n", 2))
	var e := InputEventKey.new()
	e.keycode = KEY_E
	e.pressed = true
	hub._unhandled_input(e)
	_check(launched.size() == 1 and launched[0][0] == "run" and launched[0][1].mode == "normal"
			and (chapters.is_empty() or launched[0][1].chapter.id == chapters[0].id), "E at Continue starts the first chapter on Normal")
	if chapters.size() > 1:
		ChapterDef.mark_cleared(chapters[0].id)
		_check(hub.next_chapter().id == chapters[1].id, "once it is cleansed Continue goes on to the next")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ChapterDef.progress_path))
	var d: RunDirector = hub.begin_run(chapters[0] if not chapters.is_empty() else null, "easy")
	_check(d.return_scene == hub.HUB_SCENE, "a run started here comes back to the hall")
	RunDirector.stop(self)

	# The map: a click on its sign walks there and opens the panel.
	launched.clear()
	hub.go_and_use(hub.station("map"))
	for i in 240:
		await physics_frame
		if hub.panel_id != "":
			break
	_check(hub.panel_id == "map" and hub.near == hub.station("map"), "a click on the map's sign walks there and opens the map")
	await process_frame
	_check(not player._walk_captured, "an open station panel frees the mouse")
	var hard: Button = hub.panel_button("Chapter_%s_hard" % chapters[0].id) if not chapters.is_empty() else null
	_check(chapters.is_empty() or hard != null, "the map lists the first chapter with its modes")
	if chapters.size() > 1:
		# A chapter still being built is a preview (ChapterDef.preview): open early for playtests.
		_check((hub.panel_button("Chapter_%s_normal" % chapters[1].id) != null) == chapters[1].preview,
				"and not the next one while it is locked (a preview chapter is listed)")
	for b in bonuses:
		_check(hub.panel_button("Chapter_%s_normal" % b.id) != null, "a bonus chapter is open on the map from the start: %s" % b.title)
	if hard:
		hard.pressed.emit()
		await process_frame
		_check(launched.size() == 1 and launched[0][1].mode == "hard" and launched[0][1].chapter.id == chapters[0].id and hub.last_mode == "hard",
				"its Hard button plays it on Hard, and Continue remembers that")
	# Practice (Casey 2026-12-18): the back nine and the last hole alone, in the course.
	if not chapters.is_empty():
		for kind in ChapterDef.PRACTICE:
			var pb: Button = hub.panel_button("Practice_%s_%s" % [chapters[0].id, kind])
			_check(pb != null, "the map has the first chapter's practice: %s" % kind)
			if pb:
				pb.pressed.emit()
				await process_frame
				var pc: ChapterDef = launched.back()[1].chapter
				var want := chapters[0].holes.size() if kind == "back9" else 1
				_check(launched.back()[0] == "run" and pc.random_holes == 0 and pc.holes.size() == want and pc.course == chapters[0].course
						and pc.holes.back() == chapters[0].holes.back() and pc.arrangement.entries.size() == want and pc.id == "",
						"%s plays %d handcrafted hole(s) in %s, ending on the last; clearing it cleanses nothing" % [kind, want, pc.course])
		var flag := ChapterDef.practice_from_args(PackedStringArray(["--desktop", "--hole18"]))
		var flag9 := ChapterDef.practice_from_args(PackedStringArray(["--back9=1"]))
		_check(flag != null and flag.holes.size() == 1 and flag9 != null and flag9.holes.size() == chapters[0].holes.size()
				and ChapterDef.practice_from_args(PackedStringArray(["--hub"])) == null, "--hole18 and --back9 pick the same practice runs")
	hub.panel_button("QuickRun_easy").pressed.emit()
	await process_frame
	_check(launched.back()[0] == "run" and launched.back()[1].chapter == null and launched.back()[1].mode == "easy", "Quick play plays a 9-hole run")
	hub.panel_button("FreePlay").pressed.emit()
	await process_frame
	_check(launched.back()[0] == "free_play", "the map also opens Free play, the full hole list")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	hub._input(esc)
	await process_frame
	_check(hub.panel_id == "" and hub.panel_button("Close") == null, "Esc closes the panel")
	await process_frame
	_check(player._walk_captured, "and the mouse is locked again")
	# E with no station at hand uses the sign you face.
	var map_st: Node3D = hub.station("map")
	var back: Vector3 = hub.spawn_point - map_st.stand_point()
	back.y = 0
	for dist in [2.5, 4.0, 6.0]:
		var from: Vector3 = map_st.stand_point() + back.normalized() * dist
		var look: Vector3 = map_st.global_position - from
		player.walk_place(from, atan2(-look.x, -look.z), 0.0, true)
		for i in 3:
			await physics_frame
		if hub.near == null:
			break
	if hub.near == null:
		var aim_dir := Vector3(-sin(player._walk_yaw), 0, -cos(player._walk_yaw))
		var faced: Node3D = hub.pick_station(player.camera.global_position, aim_dir)
		hub._unhandled_input(e)
		for i in 240:
			await physics_frame
			if hub.panel_id != "":
				break
		_check(faced != null and (hub.panel_id == String(faced.id) or hub.near == faced), "E away from a station walks to the sign you face and uses it (%s)" % (faced.id if faced else "none faced"))
	else:
		print("  (no spot away from every station found; E-facing not checked)")
		hub.close_panel()
		await process_frame
	hub.last_mode = "normal"

	# Options.
	hub.use_station(hub.station("options"))
	var trail := BallTrail.enabled
	hub.panel_button("Trail").pressed.emit()
	await process_frame
	_check(BallTrail.enabled != trail and hub.panel_button("Trail").text.contains("on" if BallTrail.enabled else "off"), "options: the ball trail switches and the button says so")
	BallTrail.set_enabled(trail)
	hub.panel_button("FlatMenu").pressed.emit()
	await process_frame
	_check(launched.back()[0] == "flat_menu", "options: Flat menu")
	hub.panel_button("Close").pressed.emit()
	await process_frame
	_check(hub.panel_id == "", "Close closes it")

	# The rest.
	hub.use_station(hub.station("guests"))
	_check(launched.back()[0] == "lobby", "the guest stone opens the multiplayer lobby")
	await _test_cosmetics(hub, player)
	for id in ["hearth", "challenges"]:
		hub.use_station(hub.station(id))
		_check(hub.hub_text().contains(String(hub.NOT_YET[id]).get_slice(" ", 1)), "%s says what it will be" % id)
	player.walk_place(hub.spawn_point, 0.0, 0.0, true)
	await _close(hub)


## Casey (2026-12-18): the cosmetics station picks the ghost body and the
## ball from live previews; the same settings the options cycle.
func _test_cosmetics(hub: Node, player: Node) -> void:
	var ball_was := BallLook.style
	var look_was := GhostLook.current()
	_check(hub.station_prompt(hub.station("cosmetics")) != "", "the cosmetics station says what E does")
	hub.use_station(hub.station("cosmetics"))
	await process_frame
	_check(hub.panel_id == "cosmetics" and hub.panel_button("Ghost_drifter") != null and hub.panel_button("Ghost_shroud") != null,
			"it opens on the ghost bodies")
	var ghost: Node = hub._panel_layer.find_child("Ghost", true, false) if hub._panel_layer else null
	_check(ghost is GhostAvatar, "each body is a live preview")
	await process_frame
	_check(not player._walk_captured, "the mouse is free while it is open")
	hub.panel_button("Ghost_drifter").pressed.emit()
	await process_frame
	await process_frame
	var cfg := ConfigFile.new()
	cfg.load(LOOK_SETTINGS)
	_check(GhostLook.current().body == "drifter" and cfg.get_value("look", "body", "") == "drifter", "picking the drifter saves it")
	_check(hub.panel_id == "cosmetics" and hub.panel_button("Ghost_drifter").get_theme_stylebox("normal").border_width_top == 3,
			"and marks it as picked")
	player.next_look("body")
	_check(player._opt_look.body.text.contains(GhostLook.part_name("body")), "the options picker carries on from it (%s)" % player._opt_look.body.text)
	# Casey (2026-12-26): sheets, helmets and clubs, a tab each.
	for want in [["cloth", "Sheet", "knit"], ["hat", "Helmet", "horned"], ["club", "Club", "axe"]]:
		hub.panel_button("Tab_" + want[0]).pressed.emit()
		await process_frame
		await process_frame
		var all: Array = GhostLook.choices(want[0])
		_check(all.size() == 4 and all.all(func(id): return hub.panel_button("%s_%s" % [want[1], id]) != null), "the %s tab shows all %d" % [want[1], all.size()])
		hub.panel_button("%s_%s" % [want[1], want[2]]).pressed.emit()
		await process_frame
		await process_frame
		cfg.load(LOOK_SETTINGS)
		_check(cfg.get_value("look", want[0], "") == want[2] and player._opt_look[want[0]].text.ends_with(GhostLook.part_name(want[0], want[2])),
				"picking one saves it, and the options show it (%s)" % player._opt_look[want[0]].text)
	_check(PutterModel.style_of(player.club_node()) == "axe", "the club in your hands changes at once")
	hub.panel_button("Tab_ball").pressed.emit()
	await process_frame
	await process_frame
	_check(hub.panel_button("Ball_%d" % (BallLook.STYLES.size() - 1)) != null, "the Ball tab shows every ball")
	hub.panel_button("Ball_3").pressed.emit()
	await process_frame
	await process_frame
	cfg.load(LOOK_SETTINGS)
	_check(BallLook.style == 3 and int(cfg.get_value(BallLook.SETTINGS_SECTION, BallLook.SETTINGS_KEY, -1)) == 3 and hub.ball._look.material_override == BallLook.material(3),
			"picking a ball saves it and repaints the practice ball")
	hub.close_panel()
	await process_frame
	_check(player._walk_captured, "closing it locks the mouse again")
	BallLook.set_style(ball_was)
	GhostLook.set_current(look_was)


## Stations are meant to be dragged about in the editor: the green is built
## where its station went, and the report follows.
func _test_moved() -> void:
	print("Stations moved")
	var base := await _open()
	var map_walk: float = base.report().filter(func(r): return r.id == "map")[0].walk
	await _close(base)
	var hub := await _open(func(h: Node):
		var st := h.get_node("World/Stations")
		(st.get_node("MapTable") as Node3D).position += Vector3(0, 0, 1.0)        # nearer the door
		var g := st.get_node("PracticeGreen") as Node3D
		g.position = Vector3(-4.3, 0, -2.7)                                       # off the grid, west aisle
		g.rotation.y = PI + 0.2)                                                  # running south, not square
	var g: Node3D = hub.station("green")
	var tee: Vector3 = hub.hole.tee
	_check(Vector2(tee.x - g.global_position.x, tee.z - g.global_position.z).length() < 0.02, "a moved green is built where its station went")
	_check((hub.hole.cup - tee).normalized().dot(Vector3(0, 0, 1)) > 0.99, "turned to the nearest quarter turn (now running south)")
	_check(absf(hub.world.position.x) <= 1.0 and absf(hub.world.position.z) <= 1.0, "the hall shifted to keep it on the grid (%.2f, %.2f)" % [hub.world.position.x, hub.world.position.z])
	var row: Dictionary = hub.report().filter(func(r): return r.id == "map")[0]
	_check(row.walk < map_walk - 0.8, "the map table's walk follows it (%.1f m, was %.1f)" % [row.walk, map_walk])
	await _close(hub)


## The VR player stands at the spawn looking down the hall (not at the ball).
func _test_vr_spawn() -> void:
	print("VR spawn")
	var hub := await _open()
	var vr: Node3D = VRP.new()
	vr.game = hub
	hub.add_child(vr)
	await physics_frame
	await physics_frame
	await process_frame
	await process_frame
	var sp: Vector3 = hub.spawn_point
	var head: Vector3 = vr.camera.global_position
	_check(Vector2(head.x - sp.x, head.z - sp.z).length() < 0.05 and absf(vr.global_position.y - sp.y) < 0.05, "the headset is over the spawn, feet on the hall floor")
	var look: Vector3 = -vr.camera.global_basis.z
	look.y = 0
	_check(look.normalized().dot(hub.spawn_dir) > 0.99, "facing down the hall")
	_check(hub.leave_label() == "Flat menu", "the pause menu's last button reads Flat menu")
	# A at a station uses it; the map's panel floats in front to point at.
	var launched := []
	hub.launch_hook = func(kind: String, data: Dictionary): launched.append(kind)
	hub.is_vr = true
	hub.player = vr
	for i in 3:
		await physics_frame
	_check(hub.near == hub.station("continue") and vr._continue() and launched == ["run"], "A at the Continue stone plays on")
	hub.use_station(hub.station("map"))
	await process_frame
	var panel: Node3D = vr.extra_panel
	_check(panel != null and vr.menu_open and vr.pointer.enabled and not vr.putter.visible, "the map opens a board to point at, the putter put away")
	_check(panel != null and (panel.global_position - vr.camera.global_position).dot(-vr.camera.global_basis.z) > 0.5, "in front of the headset")
	vr.toggle_menu()   # stick click
	await process_frame
	await process_frame
	_check(not is_instance_valid(panel) and not vr.menu_open and vr.putter.visible and hub.panel_id == "", "a stick click closes it")
	await _close(hub)


func _test_menu() -> void:
	print("Menu")
	var menu: Node = load("res://menu.tscn").instantiate()
	menu.force_vr = false
	root.add_child(menu)
	var b := menu.find_child("HubButton", true, false) as Button
	_check(b != null and menu.has_method("open_hub"), "the flat menu has a Mead hall button")
	_check(ResourceLoader.exists(menu.HUB_SCENE), "and the scene it opens exists")
	_check(menu.boots_to_hub(PackedStringArray(), "Windows") and not menu.boots_to_hub(PackedStringArray(["--menu"]), "Windows")
			and not menu.boots_to_hub(PackedStringArray(), "headless"), "the game boots into the hall unless --menu")
	menu.free()
