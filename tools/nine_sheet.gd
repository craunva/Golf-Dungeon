extends SceneTree
## All nine random holes of a chapter on one sheet, each turned to face up,
## with what the generator put on it: the quickest way to see whether a
## chapter's holes differ from each other and from the other chapters'.
##   godot --path . -s res://tools/nine_sheet.gd -- --desktop --chapter=chapter_1 --out=<path prefix> [--seed=21] [--players=1] [--plan=<name>] [--eye] [--stats] [--fit]
## --eye looks along each hole from over its tee instead of down on it
## (--at=0.3 from further along, --up=1.5 from lower).
## --fit (headless) tries every plan of the chapter at each difficulty and
## says how many of its seeds gave a hole and how long they took.
## --stats (may run headless) prints a line per hole and the chapter's
## averages, no picture. --plan lays that one hole plan nine
## times (--plan=each: the chapter's plans in the order of its file). --chapter takes several, comma separated.

const CELL_M := 27.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"chapter": "chapter_1", "out": "user://nine", "seed": "21", "players": "1", "stats": "", "seeds": "1", "plan": "", "eye": "", "fit": "", "at": "0", "up": "3.4"}
	for a in OS.get_cmdline_user_args():
		if a == "--stats":
			args.stats = "1"
		elif a == "--fit":
			args.fit = "1"
		elif a == "--eye":
			args.eye = "1"
		elif a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	only = String(args.plan)
	for id in String(args.chapter).split(",", false):
		if args.fit != "":
			_fit(id)
		elif args.stats != "":
			_stats(id, args)
		else:
			await _sheet(id, args)
	quit(0)


func _nine(id: String, run_seed: int, players: int) -> Array:
	var ch := ChapterDef.load_file("res://chapters/%s.json" % id)
	var rs := RunState.new()
	var party := []
	for i in players:
		party.append({"id": i + 1, "name": "P%d" % (i + 1)})
	rs.setup_chapter(ch, "normal", party, run_seed)
	var out := []
	for i in rs.random_count:
		var t := Time.get_ticks_msec()
		var h := make(rs, run_seed, i)
		out.append({"hole": h, "ms": Time.get_ticks_msec() - t, "d": rs.difficulty_for(i)})
	return out


## As RunState.make_hole; --plan=<name> puts one plan on every hole.
func make(rs: RunState, run_seed: int, i: int) -> HoleData:
	if only == "":
		return RunState.make_hole(run_seed, i, rs.difficulty_for(i), rs.progress_for(i), rs.random_count, rs.gen_options())
	var opts := rs.gen_options()
	opts["t"] = i / 8.0
	var plans: Array = HoleGenerator.profile_from(opts.profile).plans
	for p in plans:
		if String(p.name) == only:
			opts["plan"] = p
	if only == "each":
		opts["plan"] = plans[i % plans.size()]
	return HoleGenerator.generate(rs.difficulty_for(i), hash([run_seed, i, only]), 60, rs.progress_for(i), null, false, opts)


var only := ""


func _facts(e: Dictionary) -> Dictionary:
	var h: HoleData = e.hole
	var m: Dictionary = h.get_meta("generator")
	var lo := 999
	var hi := -999
	for t in h.tiles:
		lo = mini(lo, int(t.y))
		hi = maxi(hi, int(t.y) + int(TileCatalog.get_def(t.t).get("rise", 0)))
	return {"d": e.d, "par": h.par, "ms": e.ms, "tiles": h.tiles.size(), "levels": hi - lo, "enemies": m.enemies,
			"wind": m.wind, "snow": m.snow, "drops": h.open_edges.size(), "clear": h.clear, "features": m.features, "pieces": m.pieces,
			"attempt": m.attempt, "kind": m.get("plan", "")}


func _fit(id: String) -> void:
	var ch := ChapterDef.load_file("res://chapters/%s.json" % id)
	for p in ch.generator.plans:
		if only != "" and only != String(p.name):
			continue
		var at: Array = p.at
		var bits := PackedStringArray()
		for d in range(ch.difficulty.x, ch.difficulty.y + 1):
			# Where in the nine this difficulty falls, if the plan may come there.
			var t := (d - ch.difficulty.x) / float(maxi(1, ch.difficulty.y - ch.difficulty.x))
			if t > float(at[1]) + 0.2 or t < float(at[0]) - 0.2:
				bits.append("d%d -" % d)
				continue
			var ok := 0
			var ms := Time.get_ticks_msec()
			var pars := {}
			for s in 4:
				var h := HoleGenerator.generate(d, hash([s, d, p.name]), 400, lerpf(ch.progress.x, ch.progress.y, t), null, false, {"profile": ch.generator, "plan": p, "t": t})
				if h:
					ok += 1
					pars[h.par] = true
			bits.append("d%d %d/4 par %s %d ms" % [d, ok, pars.keys(), (Time.get_ticks_msec() - ms) / 4])
		print("%s %-16s %s" % [id, p.name, " | ".join(bits)])


func _stats(id: String, args: Dictionary) -> void:
	var sum := {}
	var n := 0
	var lines := PackedStringArray()
	for s in int(args.seeds):
		var nine := _nine(id, int(args.seed) + s, int(args.players))
		for i in nine.size():
			if nine[i].hole == null:
				lines.append("%s s%d h%d d%d NO HOLE %d ms" % [id, int(args.seed) + s, i + 1, nine[i].d, nine[i].ms])
				continue
			var f := _facts(nine[i])
			n += 1
			for k in ["par", "ms", "tiles", "levels", "enemies", "wind", "snow", "drops"]:
				sum[k] = float(sum.get(k, 0.0)) + float(f[k])
			lines.append("%s s%d h%d d%d %s par %d tiles %d levels %d enemies %d %s wind %d snow %d drops %d %d ms (try %d) %s %s" % [id, int(args.seed) + s, i + 1, f.d, f.kind, f.par, f.tiles,
					f.levels, f.enemies, f.clear, f.wind, f.snow, f.drops, f.ms, f.attempt, f.features, f.pieces])
	var avg := PackedStringArray()
	for k in sum:
		avg.append("%s %.1f" % [k, sum[k] / maxf(1, n)])
	lines.append("%s AVERAGE of %d: %s" % [id, n, ", ".join(avg)])
	print("\n".join(lines))


func _sheet(id: String, args: Dictionary) -> void:
	var nine := _nine(id, int(args.seed), int(args.players))
	root.size = Vector2i(1800, 1800)
	var scene := Node3D.new()
	root.add_child(scene)
	var ui := CanvasLayer.new()
	scene.add_child(ui)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = CELL_M * 3.0
	cam.far = 300.0
	scene.add_child(cam)
	cam.position = Vector3(0, 90, 60)
	cam.look_at(Vector3.ZERO, Vector3.UP)
	cam.current = true
	var tilt := sin(atan2(90.0, 60.0))   # how much the tilt squeezes depth
	var first := true
	var eyes: Array = []
	for i in nine.size():
		var h: HoleData = nine[i].hole
		if h == null:
			continue
		var theme := HoleTheme.get_theme(h.theme)
		if first:
			theme.build_environment(scene, h)
			for c in scene.find_children("*", "WorldEnvironment", true, false):
				(c as WorldEnvironment).environment.fog_enabled = false
				(c as WorldEnvironment).environment.volumetric_fog_enabled = false
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-55, 35, 0)
			sun.light_energy = 0.9
			scene.add_child(sun)
			first = false
		var at := Node3D.new()
		scene.add_child(at)
		var built := HoleBuilder.build(h, at, theme)
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for c in (built.layout as HoleLayout).cells:
			var p := HoleData.cell_center(c.x, c.y, c.z)
			lo = lo.min(p)
			hi = hi.max(p)
		var spot := Vector3((i % 3 - 1) * CELL_M, 0, (i / 3 - 1) * CELL_M / tilt)
		at.position = spot - Vector3((lo.x + hi.x) / 2, 0, (lo.z + hi.z) / 2)
		eyes.append({"tee": h.tee + at.position, "cup": h.cup + at.position})
		var f := _facts(nine[i])
		var label := Label.new()
		var kinds := {}
		for o in h.objects:
			if o.type in HoleBuilder.ENEMY_TYPES or o.type in ["gate", "sliding_wall", "piston", "pipe", "wind", "door_slammer", "present_lad"]:
				kinds[o.type] = int(kinds.get(o.type, 0)) + 1
		label.text = "%d  %s  par %d  %s\n%s" % [i + 1, f.kind, h.par, h.clear, ", ".join(kinds.keys().map(func(k): return "%d %s" % [kinds[k], k]))]
		label.position = Vector2(i % 3, i / 3) * root.get_visible_rect().size / 3.0 + Vector2(10, 6)
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_constant_override("outline_size", 4)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		ui.add_child(label)
	if args.eye != "":
		ui.visible = false
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 62
		var sheet := Image.create(1800, 1800, false, Image.FORMAT_RGB8)
		for i in eyes.size():
			var e: Dictionary = eyes[i]
			var flat := Vector3(e.cup.x - e.tee.x, 0, e.cup.z - e.tee.z).normalized()
			var from: float = float(args.at) * (Vector3(e.cup) - Vector3(e.tee)).length()
			cam.global_position = e.tee + flat * (from - 3.2) + Vector3(0, float(args.up), 0)
			cam.look_at((e.tee as Vector3).lerp(e.cup, minf(1.0, float(args.at) + 0.55)), Vector3.UP)
			for k in 12:
				await process_frame
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			img.resize(600, 600, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(img, Rect2i(0, 0, 600, 600), Vector2i(i % 3 * 600, i / 3 * 600))
		var eye_path := "%s_%s_eye.png" % [args.out, id]
		print("saved %s (%s)" % [eye_path, error_string(sheet.save_png(ProjectSettings.globalize_path(eye_path)))])
		scene.queue_free()
		await process_frame
		return
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := "%s_%s.png" % [args.out, id]
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved %s (%s)" % [path, error_string(err)])
	scene.queue_free()
	await process_frame
