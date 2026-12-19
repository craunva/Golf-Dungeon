extends SceneTree
## Where does a chapter's own scenery ground carry the walk between holes?
##   godot --headless --path . -s res://tools/walk_ground_probe.gd -- --seed=11
## Lays out chapter 1 as a run does, builds every scenery piece, and for each
## walk (cup to next tee) samples points every 0.5 m, reporting the ones with
## no walk-layer floor within a step of the walk's height.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var s := 11
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			s = int(a.substr(7))
	var lay := chapter1_layout(s)
	if lay == null:
		print("layout failed")
		quit(1)
		return
	var world := Node3D.new()
	root.add_child(world)
	for e in lay.scenery:
		if not lay.scenery_built.has(e.id):
			lay.scenery_built[e.id] = MoundBuilder.build(e)
		var n: Node3D
		if String(e.kind) == "course":
			n = ChapterStage.make_course(e, lay)
		else:
			n = MoundBuilder.make_node(lay.scenery_built[e.id])
		if n:
			world.add_child(n)
	if "--walks" in OS.get_cmdline_user_args():
		for k in range(1, lay.size()):
			world.add_child(ChapterStage.build_walkway(lay.connector_to(k), HoleTheme.get_theme("dungeon")))
	for k in lay.size():
		var holder := Node3D.new()
		world.add_child(holder)
		HoleBuilder.build(lay.hole(k), holder, HoleTheme.get_theme("dungeon"))
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			await _shots(world, lay, a.substr(8))
			quit(0)
			return
	for i in range(1, lay.size()):
		var gaps := missing(space, lay, i)
		print("walk to hole %d: %s" % [i + 1, "covered" if gaps.is_empty() else "%d gaps, e.g. %s" % [gaps.size(), gaps.slice(0, 4)]])
		if not gaps.is_empty() and "--detail" in OS.get_cmdline_user_args():
			print("  points %s\n  gaps %s" % [lay.walk_points(i), gaps])
			for e in lay.scenery:
				if (e.holes as Array).has(i) or (e.holes as Array).has(i - 1):
					print("  scenery %s %s holes %s" % [e.id, e.kind, e.holes])
	quit(0)


## With a window: for each walk, a view from behind the cup toward the next
## tee and a high view over the whole walk, saved as <prefix>walk<N>_*.png.
func _shots(world: Node3D, lay: ChapterLayout, prefix: String) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.4, 0.5)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.72, 0.8)
	env.environment.ambient_light_energy = 0.8
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	world.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 60
	world.add_child(cam)
	cam.make_current()
	root.size = Vector2i(1280, 720)
	for i in range(1, lay.size()):
		var pts := lay.walk_points(i)
		if pts.size() < 2:
			continue
		var a := pts[0]
		var b := pts[-1]
		var d := Vector3(b.x - a.x, 0, b.z - a.z)
		if d.length() < 0.1:
			d = Vector3.FORWARD
		d = d.normalized()
		var mid := (a + b) * 0.5
		for v in [["eye", a - d * 3.0 + Vector3.UP * 1.6, b], ["high", mid - d * 6.0 + Vector3(0, a.distance_to(b) * 0.8 + 6.0, 0), mid]]:
			cam.look_at_from_position(v[1], v[2])
			for f in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%swalk%02d_%s.png" % [prefix, i + 1, v[0]])
	print("shots saved")


## Points along the walk to hole `i` with no floor (hole floor or walk
## layer) near the walk's height.
static func missing(space: PhysicsDirectSpaceState3D, lay: ChapterLayout, i: int) -> Array:
	var pts := lay.walk_points(i)
	var out: Array = []
	if pts.is_empty():
		return out
	# Feet follow the floor as the desktop walker's do: up at most a step,
	# down onto whatever is within 4 m.
	var feet := pts[0].y
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var n := maxi(1, ceili(Vector2(b.x - a.x, b.z - a.z).length() / 0.25))
		for t in range(1, n + 1):
			var p := a.lerp(b, float(t) / n)
			var y := HoleBuilder.floor_below(space, p.x, p.z, feet + preload("res://scripts/desktop_player.gd").WALK_STEP_UP, feet, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
			if is_nan(y) or y < feet - 2.5:
				out.append("%s feet %.2f" % [p.snapped(Vector3.ONE * 0.1), feet])
			elif Scenery.blocked(space, Vector3(p.x, feet, p.z) - (b - a).normalized() * 0.25, Vector3(p.x, y, p.z)):
				out.append("%s wall" % p.snapped(Vector3.ONE * 0.1))
				feet = y
			else:
				feet = y
	if absf(feet - pts[-1].y) > 0.3:
		out.append("ends at %.2f, tee at %s; last walk points %s" % [feet, pts[-1], pts.slice(-3)])
	return out


static func chapter1_layout(run_seed: int) -> ChapterLayout:
	var def := ChapterDef.load_file("res://chapters/chapter_1.json")
	var st := RunState.new()
	st.setup_chapter(def, "solo", [], run_seed)
	var lay := ChapterLayout.new()
	var plan := def.arranged_plan()
	if not plan.is_empty():
		lay.set_arranged(def.random_holes, plan)
		lay.course = def.course
	lay.mound_groups = MoundPlan.chain_groups(def.random_holes)
	var opts := st.gen_options()
	for i in st.length:
		var h := RunState.make_polished(st.polished_path(i), run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts) if st.is_polished(i) \
				else RunState.make_hole(run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts)
		var got: Variant = lay.copy().plan_next(h) if h else null
		if got == null:
			return null
		lay.add(got)
	return lay
