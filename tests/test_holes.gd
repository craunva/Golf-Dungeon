extends SceneTree
## Hole format and tile kit tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_holes.gd
## Covers rotation maths, JSON round trips, the strict loader, the validator,
## and physics on the sampler hole (ramp climb and falling off an open edge).

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_rotation()
	_test_files()
	_test_round_trip()
	_test_strict_loader()
	_test_validator()
	_test_sampler_layout()
	await _test_ramp_climb()
	await _test_ramp_crest_at_vr_cap()
	await _test_seams_and_crest_hops()
	await _test_ramp_roll_back()
	await _test_fall_off_open_edge()
	await _test_menu()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_rotation() -> void:
	_check(TileCatalog.rotate_dir("n", 90) == "w" and TileCatalog.rotate_dir("n", 270) == "e" and TileCatalog.rotate_dir("e", 180) == "w", "rotate_dir follows Godot +Y rotation")
	_check(TileCatalog.rotate_cell(Vector2i(0, -1), 90) == Vector2i(-1, 0) and TileCatalog.rotate_cell(Vector2i(0, -1), 270) == Vector2i(1, 0), "rotate_cell matches rotate_dir")
	var p := TileCatalog.rotate_point(Vector2(0, -1), 90)
	_check(p.distance_to(Vector2(-1, 0)) < 1e-5, "rotate_point matches rotate_cell")


## A fixed list, not every file in holes/ (Casey, 2026-12-04: new holes,
## tiles and set pieces must never join the default run on their own). These
## are the holes the other default suites play; the content holes
## (new_tiles_showroom, pipe_sampler) are checked by the content suites.
const CHECKED_HOLES := ["test_hole", "crypt_sampler", "v_room", "moving_sampler",
		"physics_lab", "bounce_lab", "tile_showroom", "sculpt_sampler", "bridge_sampler",
		"combat_puzzle"]  # load and validate only (Casey: keep the suite lean)


func _test_files() -> void:
	for name in CHECKED_HOLES:
		var f: String = name + ".json"
		var h := HoleData.load_json("res://holes/" + f)
		_check(h != null and h.load_warnings.is_empty(), "%s loads cleanly" % f)
		if h:
			var r := HoleValidator.check(h)
			_check(r.ok, "%s passes validation %s" % [f, r.errors])


func _test_round_trip() -> void:
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	var again := HoleData.from_json(h.to_json())
	_check(again != null and JSON.stringify(again.to_dict()) == JSON.stringify(h.to_dict()), "JSON save -> load round trip keeps every field")
	var path := "user://test_round_trip.json"
	_check(h.save_json(path) == OK and HoleData.load_json(path).tiles.size() == h.tiles.size(), "save_json writes a loadable file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var file := HoleData.load_json("res://holes/test_hole.json")
	var code := HoleData.test_hole()
	_check(JSON.stringify(file.tiles) == JSON.stringify(code.tiles), "test_hole.json matches the built-in fallback layout")
	_check(file.tee == Vector3.ZERO and file.cup == Vector3(0, 0, -6), "tee and cup come from the tee and cup tiles")


func _test_strict_loader() -> void:
	_check(HoleData.from_dict({"format": "something.else", "version": 1}) == null, "rejects a file that is not a hole")
	_check(HoleData.from_dict({"format": HoleData.FORMAT, "version": 99}) == null, "rejects a newer version")
	var h := HoleData.from_dict({"format": HoleData.FORMAT, "version": 1, "tiles": [
		{"t": "tee", "x": 0, "y": 0, "z": 0, "r": 0}, {"t": "laser_shark", "x": 0, "y": 0, "z": -1},
		{"t": "straight", "x": 9999, "y": 0, "z": 0}]})
	_check(h != null and h.tiles.size() == 1 and h.load_warnings.size() == 2, "skips unknown and out-of-range tiles with warnings")
	_check(not h.id.is_empty(), "missing id gets a fresh one")


func _test_validator() -> void:
	var no_tee := HoleData.new().add_tile("straight", 0, 0, 0).add_tile("cup", 0, 0, -1)
	_check(not HoleValidator.check(no_tee).ok, "hole without a tee fails")
	var overlap := HoleData.test_hole().add_tile("straight", 0, 0, -1)
	_check(not HoleValidator.check(overlap).ok, "overlapping tiles fail")
	# Cup turned away from the fairway: walls block the only way in.
	var blocked := HoleData.new().add_tile("tee", 0, 0, 0).add_tile("straight", 0, 0, -1).add_tile("cup", 0, 0, -2, 180)
	_check(not HoleValidator.check(blocked).ok, "cup that does not join the fairway fails")
	# Step without a ramp: the edges are at different heights, so they do not join.
	var step := HoleData.new().add_tile("tee", 0, 0, 0).add_tile("cup", 0, 1, -1)
	_check(not HoleValidator.check(step).ok, "a height step without a ramp does not join")
	var ok := HoleValidator.check(HoleData.test_hole())
	_check(ok.ok and ok.warnings.is_empty(), "test hole is valid with no warnings")
	# An edge opened by hand is a drop, unless small floor runs along all of it
	# (Casey, 2026-12-02: a railed strip of squares widening a lane).
	var opened := HoleData.test_hole().add_open_edge(0, 0, -1, "e")
	opened.refresh()
	_check(HoleValidator.check(opened).warnings.size() == 1, "an edge opened by hand warns: the ball can fall off")
	for z in range(-12, -4):
		opened.add_square(4, z, [0.0, 0.0, 0.0, 0.0])
	opened.refresh()
	var covered := HoleValidator.check(opened)
	_check(covered.ok and covered.warnings.is_empty(), "with small floor along all of it, no drop warning %s" % [covered.warnings])


func _test_sampler_layout() -> void:
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	var r := HoleValidator.check(h)
	var layout: HoleLayout = r.layout
	_check(layout.links.size() == 9, "sampler: all 10 tiles join up (%d links)" % layout.links.size())
	_check(layout.open_drop_edges().size() == 2, "sampler: two open edges where the ball can fall off")
	_check(r.warnings.size() == 1, "sampler: validator warns about the open edges %s" % [r.warnings])
	var ramp: Dictionary = h.tiles[4]
	var low := HoleLayout.floor_height(ramp, Vector2(3.0, -4.0))
	var high := HoleLayout.floor_height(ramp, Vector2(7.0, -4.0))
	var mid := HoleLayout.floor_height(ramp, Vector2(4.0, -4.0))
	var landing := HoleLayout.floor_height(ramp, Vector2(6.0, -4.0))
	_check(is_equal_approx(low, 0.0) and is_equal_approx(high, 0.5), "ramp climbs one 0.5 m step from west to east")
	_check(is_equal_approx(mid, 0.25) and is_equal_approx(landing, 0.5), "ramp slope is the first cell, then a flat landing")


func _fresh_main(path: String) -> Node:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = path
	root.add_child(main)
	for i in 20:
		await physics_frame
	return main


func _wait_rest(main: Node, timeout: float) -> void:
	var t := 0.0
	while t < timeout:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if main.is_holed or (main.ball.at_rest and t > 0.2):
			return


func _test_ramp_climb() -> void:
	# Start just before the foot of the ramp (x = 3, slope up to x = 5, landing
	# to x = 7) and putt east. Find the softest putt that gets onto the landing.
	var crest := INF
	var speed := 2.6
	while speed <= BallPhysics.MAX_PUTT_SPEED + 0.01 and crest == INF:
		var top: Vector3 = await _ramp_top(speed)
		if top.y > 0.5 + GolfBall.RADIUS - 0.03:
			crest = speed
		speed += 0.1
	print("ramp: softest putt onto the upper level from 0.5 m out is %.1f m/s (desktop max %.1f)" % [crest, BallPhysics.MAX_PUTT_SPEED])
	# 4.3 m/s since the Walkabout felt (2026-12-06; was 3.55): about the same
	# swing as before, as the swing curve now gives a faster ball. 4.6 since
	# the climb assist went (2026-12-07): ramps are real slopes now.
	_check(crest <= 4.6, "a medium putt (%.1f m/s, about %d%% power) climbs the ramp" % [crest, roundi(crest / BallPhysics.MAX_PUTT_SPEED * 100)])


## The hardest VR slam up the ramp: the ball may hop off the crest (and fly
## off the hole, costing a stroke), but no higher than a real ball would, and
## it must not sink through the floor.
func _test_ramp_crest_at_vr_cap() -> void:
	var main := await _fresh_main("res://holes/crypt_sampler.json")
	main.ball.place(Vector3(2.5, 0, -4))
	main.take_putt(Vector3.RIGHT, 99.0, BallPhysics.MAX_VR_PUTT_SPEED)
	var top := -INF
	var low := INF
	var fell := [false]
	main.ball.fell_out.connect(func(): fell[0] = true)
	var t := 0.0
	while t < 10.0 and not main.ball.at_rest and not fell[0]:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		var p: Vector3 = main.ball.global_position
		top = maxf(top, p.y)
		if p.x < 3.0:
			low = minf(low, p.y)   # on the lower level, before the ramp
	var landing := 0.5 + GolfBall.RADIUS
	print("ramp at VR cap %.0f m/s: highest y %.2f (landing %.2f), lowest on the lower level %.3f, fell %s" % [BallPhysics.MAX_VR_PUTT_SPEED, top, landing, low, fell[0]])
	# A real ball leaving a 0.5 m over 2 m slope at speed v rises at most
	# (v sin a)^2 / 2g above the crest. Any higher and the physics added energy.
	var slope_sin := sin(atan(0.5 / 2.0))
	var v := BallPhysics.MAX_VR_PUTT_SPEED
	var max_hop := pow(v * slope_sin, 2) / (2.0 * BallPhysics.GRAVITY)
	_check(top - landing < max_hop + 0.02, "a %.0f m/s VR slam hops off the crest no higher than real physics allows (%.2f m, limit %.2f m)" % [v, top - landing, max_hop])
	_check(low == INF or low > GolfBall.RADIUS - 0.01, "the slam never sinks through the lower floor (lowest %.3f)" % low)
	main.queue_free()
	await process_frame


## Highest point the ball reaches when putted east from the ramp's foot.
func _ramp_top(speed: float) -> Vector3:
	var main := await _fresh_main("res://holes/crypt_sampler.json")
	main.ball.place(Vector3(2.5, 0, -4))
	main.take_putt(Vector3.RIGHT, speed)
	var top := Vector3(-INF, -INF, 0)
	var t := 0.0
	while t < 8.0 and not main.ball.at_rest:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		var p: Vector3 = main.ball.global_position
		if p.y > top.y:
			top = p
	main.queue_free()
	await process_frame
	return top


## A putt too soft to crest the ramp rolls straight back down (within 2 s of
## stalling) and never stops on the slope.
func _test_ramp_roll_back() -> void:
	for speed in [1.2, 1.8, 2.4, 3.0]:
		var main := await _fresh_main("res://holes/crypt_sampler.json")
		main.ball.place(Vector3(2.5, 0, -4))
		main.take_putt(Vector3.RIGHT, speed)
		var top_x := -INF
		var stall_t := -1.0
		var back_t := -1.0
		var t := 0.0
		while t < 20.0 and not main.ball.at_rest:
			await physics_frame
			t += 1.0 / Engine.physics_ticks_per_second
			var p: Vector3 = main.ball.global_position
			if p.x > top_x:
				top_x = p.x
				stall_t = t
			if back_t < 0.0 and top_x > 3.1 and p.x < 3.0:
				back_t = t
		var p: Vector3 = main.ball.global_position
		var on_slope := p.x > 3.05 and p.x < 4.95
		var took := back_t - stall_t if back_t > 0.0 else INF
		print("ramp %.1f m/s: up to x=%.2f, back at the foot %.1f s after stalling, rests at %s" % [speed, top_x, took, p.snapped(Vector3.ONE * 0.01)])
		_check(main.ball.at_rest and not on_slope, "%.1f m/s up the ramp: ball does not stop on the slope (rests at x=%.2f)" % [speed, p.x])
		if top_x > 3.1 and top_x < 4.95:
			_check(took <= 2.0, "%.1f m/s up the ramp: rolls back to the foot within 2 s of stalling (%.1f s)" % [speed, took])
		main.queue_free()
		await process_frame


## Highest the ball gets above the floor under it on one putt.
func _max_hop(path: String, start: Vector3, dir: Vector3, speed: float) -> float:
	var main := await _fresh_main(path)
	main.ball.place(start)
	main.ball.putt(dir, speed, 20.0)
	var hop := 0.0
	for i in 150:
		await physics_frame
		var p: Vector3 = main.ball.global_position
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN * 2)
		q.collision_mask = 1
		q.exclude = [main.ball.get_rid()]
		var hit: Dictionary = main.ball.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			hop = maxf(hop, p.y - hit.position.y - GolfBall.RADIUS)
		if main.ball.at_rest:
			break
	main.queue_free()
	await process_frame
	return hop


## Tile seams are smooth at any speed, and the ramp crest only launches hard hits.
func _test_seams_and_crest_hops() -> void:
	for speed in [4.5, 12.0]:
		var h := await _max_hop("res://holes/test_hole.json", Vector3(-0.6, 0, 0.5), Vector3.FORWARD, speed)
		_check(h < 0.002, "%.1f m/s down the test hole: no hop at tile seams (%.1f mm)" % [speed, h * 1000])
	var crest_desktop := await _max_hop("res://holes/crypt_sampler.json", Vector3(2.0, 0, -4), Vector3.RIGHT, 6.5)
	var crest_medium := await _max_hop("res://holes/crypt_sampler.json", Vector3(2.0, 0, -4), Vector3.RIGHT, 2.5)
	var crest_slam := await _max_hop("res://holes/crypt_sampler.json", Vector3(2.0, 0, -4), Vector3.RIGHT, 12.0)
	print("ramp crest hop: %.1f mm at 2.5 m/s, %.1f mm at 6.5 m/s, %.0f mm at 12 m/s" % [crest_medium * 1000, crest_desktop * 1000, crest_slam * 1000])
	# Casey (2026-12-03): hard shots should leave the ground over a crest, a
	# little or a lot with speed and steepness; gentle ones stay on the felt.
	_check(crest_medium < 0.003, "a medium putt stays on the felt over the ramp crest (%.1f mm)" % (crest_medium * 1000))
	_check(crest_desktop > 0.008, "a firm 6.5 m/s putt lifts off the ramp crest (%.1f mm)" % (crest_desktop * 1000))
	_check(crest_slam > crest_desktop * 3.0, "a hard VR hit lifts off much further (%.0f mm)" % (crest_slam * 1000))


func _test_fall_off_open_edge() -> void:
	var main := await _fresh_main("res://holes/crypt_sampler.json")
	var start := Vector3(10.4, 0.5, -6.0)
	main.ball.place(start)
	main.take_putt(Vector3.RIGHT, 1.5)
	var fell := [false]
	main.ball.fell_out.connect(func(): fell[0] = true)
	await _wait_rest(main, 10.0)
	_check(fell[0] and main.strokes == 2, "ball off the open edge costs a stroke (strokes=%d)" % main.strokes)
	_check(not main.ball.fell_in_trap and main.combat.rules.player(1).hearts == 3, "but no heart")
	_check(main.ball.global_position.distance_to(start + Vector3(0, GolfBall.RADIUS, 0)) < 0.01, "and goes back to where it was hit from")
	main.queue_free()
	await process_frame


func _test_menu() -> void:
	var listed: Array = (load("res://scripts/hole_menu.gd") as GDScript).list_holes()
	var names: Array = listed.map(func(e): return e.hole.hole_name)
	_check("Test Hole" in names and "Crypt Sampler" in names, "menu lists the hole files %s" % [names])
	# Headless skips the menu on first load only when --hole is given, so this shows the list.
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	var buttons: Array = menu.hole_buttons
	_check(buttons.size() == listed.size(), "menu shows one button per hole (%d)" % buttons.size())
	# Sections by folder: built-in holes first, each header folds its holes.
	var first: Control = menu._list.get_child(0)
	_check(menu.section_headers.has("Built-in and test holes") and first == menu.section_headers["Built-in and test holes"], "list opens with the built-in holes section")
	var fake := {"path": "user://holes/neutral/x.json", "folder": "neutral"}
	_check(menu.section_of(fake) == "Neutral holes" and menu.section_of({"path": "user://holes/x.json"}) == "Your holes", "theme folders and your own holes get their own sections")
	var test_button: Button = buttons[listed.map(func(e): return e.hole.hole_name).find("Test Hole")]
	menu.toggle_section("Built-in and test holes")
	_check(not test_button.is_visible_in_tree() and first.text.begins_with("▶"), "folding a section hides its holes")
	menu.toggle_section("Built-in and test holes")
	_check(test_button.is_visible_in_tree(), "and unfolding shows them again")
	var game: Node = menu.start_game("res://holes/crypt_sampler.json")
	for i in 5:
		await physics_frame
	_check(current_scene == game and game.hole.hole_name == "Crypt Sampler" and not is_instance_valid(menu), "picking a hole loads it into the game")
	game.back_to_menu()
	for i in 3:
		await process_frame
	_check(current_scene != null and current_scene.scene_file_path == "res://menu.tscn", "M key path returns to the menu")
	current_scene.queue_free()
	await process_frame
	await _test_menu_skip()


## VR and --hole skip the menu straight from its _ready (the boot path).
func _test_menu_skip() -> void:
	var menu_script: GDScript = load("res://scripts/hole_menu.gd")
	menu_script.force_skip = true
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	for i in 5:
		await process_frame
	menu_script.force_skip = false
	var game := current_scene
	_check(game != null and game != menu and game.get("hole") != null and game.get_parent() == root, "skipping the menu at boot loads the game scene")
	if game:
		game.queue_free()
	await process_frame
