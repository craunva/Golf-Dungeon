extends SceneTree
## Hole plans (Casey, 2026-12-24: each chapter's random holes much more its
## own), a content suite (about 25 s: run with -Content or by name when plans,
## profiles or the generator change):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_hole_plans.gd
## A run deals its nine holes nine different plans; every plan of every
## chapter makes a hole that validates and plans; the chapters really differ
## (height, wind, snow, moving parts, their own enemies); the new floor shapes
## and a ball rolled off a terrace behave.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.set_environment("GOLF_TEST_NO_LIBRARY", "1")
	var chapters := {}
	for f in DirAccess.get_files_at("res://chapters"):
		if f.ends_with(".json"):
			var ch := ChapterDef.load_file("res://chapters/" + f)
			if ch != null and not (ch.generator.get("plans", []) as Array).is_empty():
				chapters[f.get_basename()] = ch
	_check(chapters.size() >= 4, "the chapters have plans of their own (%d)" % chapters.size())
	_test_deal(chapters)
	_test_openings(chapters)
	_test_plans(chapters)
	_test_fallback(chapters)
	_test_shapes()
	_test_signature(chapters)
	await _test_terrace_drop()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_deal(chapters: Dictionary) -> void:
	for id in chapters:
		var plans: Array = chapters[id].generator.plans
		var worst := 9
		var firsts := {}
		var bad := 0
		for run_seed in 40:
			var names := {}
			for i in 9:
				var p := HolePlans.deal(plans, run_seed, i)
				names[p.name] = true
				var t := i / 8.0
				if t < float(p.at[0]) - 0.01 or t > float(p.at[1]) + 0.01:
					bad += 1
				if i == 0:
					firsts[p.name] = true
			worst = mini(worst, names.size())
		_check(worst >= 7 and bad == 0 and firsts.size() >= 2,
				"%s: a run's nine holes are at least 7 different plans (worst %d), each in its place, and runs open differently (%d ways)" % [id, worst, firsts.size()])
	var some: Array = chapters.values()[0].generator.plans
	_check(HolePlans.deal(some, 5, 3) == HolePlans.deal(some, 5, 3), "the same run deals the same plan")


## Holes start in different ways (Casey, 2026-12-25), not all in a one-lane
## pocket: a run mixes them, and each kind makes a hole with its tee where
## it should be, room to putt round it and a way for the party to walk up.
func _test_openings(chapters: Dictionary) -> void:
	var kinds := {}   # opening -> [chapter, plan, slot] that has it
	for id in chapters:
		var ch: ChapterDef = chapters[id]
		var prof := HoleGenerator.profile_from(ch.generator)
		var pockets := 0
		var fewest := 9
		for run_seed in 20:
			var mix := {}
			for i in 9:
				var plan := HolePlans.deal(prof.plans, run_seed, i)
				var op := HolePlans.deal_opening(prof.plans, prof.openings, run_seed, i)
				mix[op] = true
				pockets += 1 if op == "pocket" else 0
				if op in HolePlans.openings_of(plan) and not kinds.has(op):
					plan["opening"] = op
					kinds[op] = [ch, plan, i]
			fewest = mini(fewest, mix.size())
		_check(pockets < 20 * 9 * 0.4 and fewest >= 2, "%s: a run's holes start in at least 2 ways (worst %d), %d of 180 in the pocket" % [id, fewest, pockets])
	var bad: Array = []
	for op in kinds:
		var ch: ChapterDef = kinds[op][0]
		var t: float = kinds[op][2] / 8.0
		var d := ch.difficulty.x + int(t * (ch.difficulty.y - ch.difficulty.x))
		var h: HoleData = null
		for s in 4:
			h = HoleGenerator.generate(d, hash([op, s]), HolePlans.OPENING_TRIES, lerpf(ch.progress.x, ch.progress.y, t), null, false, {"profile": ch.generator, "plan": kinds[op][1], "t": t})
			if h:
				break
		if h == null:
			bad.append(op + ": no hole")
			continue
		var free := h.objects.any(func(o): return o.type == "tee_spot")
		var f := h.tee_direction()
		var ways := ChapterLayout.tee_ways(ChapterLayout._cell_of(h.tee), Vector2i(roundi(f.x), roundi(f.z)), ChapterLayout.footprint(h))
		if free == (op == "pocket") or HolePlanner.new(h).clearance(Vector2(h.tee.x, h.tee.z)) < 0.35 or ways.is_empty():
			bad.append(op)
	_check(bad.is_empty() and kinds.size() == HolePlans.OPENINGS.size(), "each start %s makes a hole with a clear tee that can be walked up to %s" % [kinds.keys(), bad])


## Every plan, once at the middle of where it may come.
func _test_plans(chapters: Dictionary) -> void:
	var sums := {}
	for id in chapters:
		var ch: ChapterDef = chapters[id]
		var none: Array = []
		var bad: Array = []
		var sum := {"height": 0, "wind": 0, "snow": 0, "moving": 0, "enemies": {}, "n": 0}
		for p in ch.generator.plans:
			var t := (float(p.at[0]) + float(p.at[1])) / 2.0
			var d := ch.difficulty.x + int(t * (ch.difficulty.y - ch.difficulty.x))
			var h: HoleData = null
			for s in 3:
				h = HoleGenerator.generate(d, hash([p.name, s]), 100, lerpf(ch.progress.x, ch.progress.y, t), null, false, {"profile": ch.generator, "plan": p, "t": t})
				if h:
					break
			if h == null:
				none.append(p.name)
				continue
			var rep := HoleValidator.check(h)
			if not rep.ok or h.par < 2 or h.par > 5 or HolePlanner.new(h).tee_shots() < 1:
				bad.append(p.name)
			sum.n += 1
			var lo := 99
			var hi := 0
			for tile in h.tiles:
				lo = mini(lo, tile.y)
				hi = maxi(hi, tile.y + int(TileCatalog.get_def(tile.t).get("rise", 0)))
			sum.height += hi - lo
			sum.snow += 1 if not h.snow.is_empty() else 0
			for o in h.objects:
				if o.type == "wind":
					sum.wind += 1
				elif o.type in ["sliding_wall", "gate", "pipe"]:
					sum.moving += 1
				elif o.type in HoleBuilder.ENEMY_TYPES:
					sum.enemies[o.type] = true
		sums[id] = sum
		_check(none.is_empty(), "%s: every plan makes a hole %s" % [id, none])
		_check(bad.is_empty(), "%s: they validate and can be planned, par 2 to 5 %s" % [id, bad])
	print("what each chapter's plans hold: %s" % sums)
	var barrow: Dictionary = sums.get("chapter_1", {})
	var ascent: Dictionary = sums.get("chapter_2", {})
	var sea: Dictionary = sums.get("bonus_drowned_hall", {})
	var night: Dictionary = sums.get("bonus_longest_night", {})
	_check(ascent.height > ascent.n and barrow.height < ascent.height / 3.0, "the Ascent climbs (%d steps over %d holes), the Barrow hardly does (%d)" % [ascent.height, ascent.n, barrow.height])
	_check(ascent.wind > 0 and barrow.wind + sea.wind + night.wind == 0, "only the Ascent has wind")
	_check(sea.moving > 0 and barrow.moving + ascent.moving + night.moving == 0, "only the Drowned Hall has gates, sliding walls and currents")
	_check(night.snow == night.n and barrow.snow + ascent.snow + sea.snow == 0, "only the Longest Night has snow, on every hole")


## A plan that cannot be laid gives way: make_hole still returns a hole.
func _test_fallback(chapters: Dictionary) -> void:
	var prof: Dictionary = chapters.values()[0].generator.duplicate(true)
	prof.plans = [{"name": "impossible", "at": [0.0, 1.0], "steps": [["cascade", {"n": 3}]]}]
	var h := RunState.make_hole(3, 0, 1, 0.0, 9, {"profile": prof, "players": 1})
	_check(h != null and String(h.get_meta("generator").plan) == "", "a plan that never fits gives way to a free walk")


## The chapters' own drawn pieces: found by name, entered by their first lane
## only, never in the ordinary random pool.
func _test_signature(chapters: Dictionary) -> void:
	var missing: Array = []
	var turned := 0
	var n := 0
	for id in chapters:
		for p in chapters[id].generator.plans:
			for spec in (p.get("steps", []) as Array) + [p.get("cup", "lane")]:
				if not (spec is Array and spec[0] == "piece"):
					continue
				for name in spec[1].names:
					n += 1
					for mirror in [false, true]:
						var pc := HoleGenerator.signature_piece(name, mirror)
						if pc.is_empty():
							missing.append(name)
							continue
						for k in 4:
							var port: Dictionary = pc.rots[k].ports[0]
							turned += 0 if port.d == ["s", "e", "n", "w"][k] else 1
						if HoleGenerator.piece_pool().any(func(q): return q.name == name):
							missing.append(name + " is in the pool")
	_check(n >= 8 and missing.is_empty(), "every signature piece the plans name is there (%d) %s" % [n, missing])
	_check(turned == 0, "and is entered by its first lane, whichever way it is turned")


func _test_shapes() -> void:
	for q in [["knoll", TileCatalog.KNOLL_HEIGHT], ["basin", -TileCatalog.BASIN_DEPTH]]:
		var h := HoleData.new()
		h.add_tile(q[0], 0, 0, 0, 90)
		var lay := HoleLayout.new(h)
		# Turned 90 degrees its cells run west and north of the first.
		var mid := Vector2.ZERO
		for c in lay.cells2:
			mid += Vector2(c) * TileCatalog.CELL / 4.0
		_check(lay.cells2.size() == 4 and absf(lay.floor_at(mid) - q[1]) < 0.001, "%s: 2 x 2 cells, %.2f m in the middle" % [q[0], lay.floor_at(mid)])
		var edge := 0.0
		for c in lay.cells2:
			var away := (Vector2(c) * TileCatalog.CELL - mid) * 1.99
			edge = maxf(edge, absf(lay.floor_at(mid + away)))
		_check(edge < 0.001, "%s: level at its corners" % q[0])


## A ball rolled off a terrace's open edge drops onto the one below, with no
## penalty.
func _test_terrace_drop() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 1, 0).add_tile("plaza", 0, 1, -1).add_tile("plaza", 0, 0, -2).add_tile("cup", 0, 0, -3)
	h.add_tile("plaza", 1, 1, -1).add_tile("ramp", 1, 0, -3, 180)
	h.add_open_edge(0, 1, -1, "n").add_open_edge(0, 0, -2, "s")
	h.par = 3
	h.refresh()
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	for i in 10:
		await physics_frame
	var falls := [0]
	main.ball.fell_out.connect(func(): falls[0] += 1)
	main.ball.place(Vector3(0.5, 0.5, -1.5))
	for i in 4:
		await physics_frame
	main.ball.putt(Vector3.FORWARD, 1.8)
	for i in 700:
		await physics_frame
		if main.ball.at_rest:
			break
	var p: Vector3 = main.ball.global_position
	_check(falls[0] == 0 and main.ball.at_rest and absf(p.y - GolfBall.RADIUS) < 0.01, "a ball rolled off a terrace lands on the one below and plays on (%s)" % p.snapped(Vector3.ONE * 0.01))
	main.queue_free()
	await process_frame
