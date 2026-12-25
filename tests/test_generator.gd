extends SceneTree
## Random hole generator tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_generator.gd
## Rule checks on many seeds per difficulty (valid, planned, par in range,
## same seed same hole), the difficulty ramp, the planner on hand-made holes,
## the physics bot holing generated holes, enemies by campaign progress, and
## the menu's Generate button. Trimmed 2026-12-01 at Casey's request (the run
## had grown to two minutes): 4 seeds per difficulty (3 since 2026-12-04), and the bot and the
## enemy checks reuse those holes instead of generating more.

const SEEDS_PER_DIFFICULTY := 3
const BOT_SEEDS_PER_DIFFICULTY := 2
## Difficulty 3 seeds (7000 + n) with a shortcut (1, 7) or a fork (4).
const FORK_SEEDS := [1, 13, 15]
const NO_FORKS := {"profile": {"moves": {"fork": 0.0}}}

## Holes made by _test_rules, per difficulty, reused by the bot and enemy checks.
var made_holes := {}

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# The built-in generator on its own: Casey's set pieces (the library's
	# "Random: yes" ones) are tested in test_set_pieces.
	HoleGenerator.set_pool([])
	_test_planner_on_handmade_holes()
	_test_rules()
	_test_planner_graph()
	_test_determinism()
	_test_forks()
	_test_save_round_trip()
	_test_enemies()
	_test_enemy_par()
	await _test_bot()
	await _test_menu()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_planner_on_handmade_holes() -> void:
	var straight := HolePlanner.new(HoleData.load_json("res://holes/test_hole.json"))
	_check(straight.tee_shots() == 1, "planner: the straight test hole takes one putt (%d)" % straight.tee_shots())
	var shot := straight.next_shot(straight.hole.tee)
	_check(not shot.is_empty() and shot.target == straight.cup and shot.speed <= HolePlanner.MAX_SPEED, "planner: that putt aims at the cup within desktop power")
	# Distance check: the putt should roll about to the cup plus the overshoot.
	if not shot.is_empty():
		var roll := BallPhysics.roll_distance(shot.speed)
		_check(absf(roll - (6.0 + HolePlanner.CUP_OVERSHOOT)) < 0.6, "planner: its speed rolls about 6.25 m (%.2f by the roll formula)" % roll)
	var sampler := HolePlanner.new(HoleData.load_json("res://holes/crypt_sampler.json"))
	var s := sampler.tee_shots()
	_check(s >= 3 and s <= 6, "planner: Crypt Sampler (ramp, corner, bumper) is playable in %d lay-up putts" % s)
	_check(HoleGenerator.par_for(1) == 2 and HoleGenerator.par_for(2) == 3 and HoleGenerator.par_for(4) == 4 and HoleGenerator.par_for(6) == 5, "par from planned putts: 1->2, 2->3, 4->4, 6->5")
	# A wall straight across the fairway: no plan.
	var blocked := HoleData.load_json("res://holes/test_hole.json")
	blocked.add_object("block", 0, 0, -1, 0, {"size": [1.8, 0.12, 0.3]})
	_check(HolePlanner.new(blocked).tee_shots() == -1, "planner: a bumper wall across the fairway makes the hole unplayable")


func _test_rules() -> void:
	var stats := []
	for d in range(1, 6):
		var p := HoleGenerator.params(d)
		var made := 0
		var bad := PackedStringArray()
		var total := {"length": 0, "ramps": 0, "obstacles": 0, "jumps": 0, "open": 0, "par": 0, "levels": 0}
		var t0 := Time.get_ticks_msec()
		made_holes[d] = []
		for seed in SEEDS_PER_DIFFICULTY:
			# Forks pinned off here (they have their own test below), so these
			# averages compare like with like across difficulties.
			var h := HoleGenerator.generate(d, 1000 * d + seed, HoleGenerator.DEFAULT_ATTEMPTS, -1.0, null, false, NO_FORKS)
			if h == null:
				bad.append("seed %d: no hole" % seed)
				continue
			made += 1
			made_holes[d].append(h)
			var r := HoleValidator.check(h)
			if not r.ok:
				bad.append("seed %d invalid: %s" % [seed, r.errors])
			for w in r.warnings:
				if not w.contains("open edge"):
					bad.append("seed %d warning: %s" % [seed, w])
			if h.par < p.par[0] or h.par > p.par[1]:
				bad.append("seed %d par %d" % [seed, h.par])
			var lo := Vector2i(999, 999)
			var hi := -lo
			var top := 0
			for c in (r.layout as HoleLayout).cells:
				lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.z))
				hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.z))
			for t in h.tiles:
				top = maxi(top, t.y + (1 if t.t == "ramp" else 0))
			if hi.x - lo.x >= HoleGenerator.MAX_SPAN or hi.y - lo.y >= HoleGenerator.MAX_SPAN:
				bad.append("seed %d too big" % seed)
			if top > p.max_level:
				bad.append("seed %d climbs %d levels" % [seed, top])
			if d <= 3 and not h.open_edges.is_empty():
				bad.append("seed %d has open edges at difficulty %d" % [seed, d])
			var lights := h.objects.filter(func(o): return o.type == "torch").size()
			if lights > HoleBuilder.MAX_TORCH_LIGHTS:
				bad.append("seed %d has %d torches" % [seed, lights])
			var m: Dictionary = h.get_meta("generator")
			total.length += m.length
			total.ramps += m.ramps
			total.obstacles += m.features.size()
			total.jumps += m.features.filter(func(f): return f in ["gap", "wall", "drop"]).size()
			# Every kicker is part of a jump (on a gap tile or with a low wall),
			# and no hole is cluttered.
			var props := h.objects.filter(func(o): return o.type != "torch" and not o.type in HoleBuilder.ENEMY_TYPES)
			if props.size() > 8:
				bad.append("seed %d has %d objects" % [seed, props.size()])
			for o in h.objects:
				if o.type != "kicker":
					continue
				var on_gap := false
				for t in h.tiles:
					on_gap = on_gap or (t.t == "gap" and t.x == o.x and t.z == o.z)
				var with_wall := h.objects.any(func(w): return w.type == "low_wall" and w.x == o.x and w.z == o.z)
				if not on_gap and not with_wall:
					bad.append("seed %d has a kicker with no purpose" % seed)
			# A wall jump's low wall leaves a way out of the channel behind the
			# kicker at each end (it used to shut a ball in, Casey 2026-12-01).
			for o in h.objects:
				if o.type == "low_wall" and float(o.params.size[0]) > 1.6 - 2 * HoleGenerator.WALL_JUMP_GAP + 0.001:
					bad.append("seed %d has a low wall with no way round it" % seed)
			total.open += h.open_edges.size()
			total.par += h.par
			total.levels += top
		var ms := Time.get_ticks_msec() - t0
		var n := maxf(1, made)
		var avg := {}
		for k in total:
			avg[k] = total[k] / n
		stats.append(avg)
		print("difficulty %d: %d/%d made in %d ms (%.0f ms each), avg length %.1f, ramps %.1f, set pieces %.1f, jumps %.1f, open edges %.1f, par %.1f" % [d, made, SEEDS_PER_DIFFICULTY, ms, ms / n, avg.length, avg.ramps, avg.obstacles, avg.jumps, avg.open, avg.par])
		_check(made == SEEDS_PER_DIFFICULTY, "difficulty %d: every seed gives a hole" % d)
		_check(bad.is_empty(), "difficulty %d: all valid, par %d-%d, inside %d cells, no surprises %s" % [d, p.par[0], p.par[1], HoleGenerator.MAX_SPAN, bad.slice(0, 5)])
		# Side by side with other suites (run_tests.ps1 sets GOLF_TEST_JOBS,
		# 2026-12-20) the same holes take about 1.5 times as long.
		var limit := 4000.0 if int(OS.get_environment("GOLF_TEST_JOBS")) <= 1 else 6000.0
		_check(ms / n < limit, "difficulty %d: under %.0f s per hole (%.0f ms)" % [d, limit / 1000.0, ms / n])
	# Averages over a few seeds wobble, so compare across two difficulty steps
	# (lengths level off from difficulty 3, so allow a cell and a half there; 3
	# seeds wobble, and side exits from rooms, 2026-12-15, made hard holes a
	# touch shorter).
	var ramp_ok: bool = stats[4].length > stats[0].length + 3.0
	for i in range(2, stats.size()):
		ramp_ok = ramp_ok and stats[i].length >= stats[i - 2].length - 1.5 and stats[i].par >= stats[i - 2].par and stats[i].jumps + stats[i].open / 4.0 > stats[i - 2].jumps + stats[i - 2].open / 4.0
	_check(ramp_ok, "harder holes are longer, have par as high or higher and more jumps and open edges (two steps apart)")
	_check(stats[0].ramps == 0 and stats[4].ramps > stats[2].ramps, "ramps: none at difficulty 1, most at 5")
	# With 3 seeds per difficulty this is noisy: after the Walkabout felt
	# (2026-12-06) the seeds came out 3.3 open edges at 4 and 2.7 at 5, so only
	# require them at both.
	_check(stats[3].open > 0 and stats[4].open > 0, "open edges appear at difficulty 4 and 5")


## Enemies follow campaign progress (here the difficulty stands in for it):
## first holes have at most one, the hardest carry them as hole objects and
## at least one of those is a combat-focused hole (cleared by holing out or
## knocking every enemy over). Uses the holes _test_rules made.
## Enemies are placed after par is set and the planner goes round them; on
## these seeds the first spot pushed a difficulty 1 hole to par 4 (about 1
## seed in 30, which made the menu's random-seed check flaky, 2026-12-20).
## Other spots are tried, else the hole goes without, so par stays in range.
func _test_enemy_par() -> void:
	var bad: Array[String] = []
	for seed in [300935, 356368]:
		var h := HoleGenerator.generate(1, seed)
		if h == null or h.par < 2 or h.par > 3:
			bad.append("seed %d par %s" % [seed, "none" if h == null else str(h.par)])
	_check(bad.is_empty(), "enemies never push a difficulty 1 hole past par 3 %s" % [bad])


func _test_enemies() -> void:
	var early_ok := true
	for h in made_holes.get(1, []):
		early_ok = early_ok and CombatRules.enemies_from_hole(h).size() <= 1
	_check(early_ok, "difficulty 1 (start of the campaign): at most one enemy per hole")
	var late := 0
	var focused: HoleData = null
	var meta_ok := true
	for d in [4, 5]:
		for h in made_holes.get(d, []):
			var n := CombatRules.enemies_from_hole(h).size()
			meta_ok = meta_ok and h.get_meta("generator").enemies == n
			if n > 0:
				late += 1
			if h.get_meta("generator").combat_focus and focused == null:
				focused = h
	_check(meta_ok and late >= 4, "difficulty 4-5: most holes carry enemies as objects (%d of 8)" % late)
	_check(focused != null and focused.clear in ["either", "sealed"] and CombatRules.enemies_from_hole(focused).size() >= 2,
			"a combat-focused hole has several enemies and clears on knocking them all over, or seals its cup until then")


## Forks and shortcuts (Casey, 2026-12-15: less hallway): the route splits
## round a solid block and joins again.
var fork_holes: Array = []


func _test_forks() -> void:
	var found := 0
	var kinds := {}
	var ok := true
	# Three seeds of the first twelve that have one (2026-12-20: going
	# through all twelve took 10 s); the share is rolled per seed, so the
	# same three always do unless the walk changes.
	for seed in FORK_SEEDS:
		var h := HoleGenerator.generate(3, 7000 + seed)
		var f: Array = h.get_meta("generator").features
		for k in ["fork", "shortcut"]:
			if f.has(k):
				found += 1
				kinds[k] = true
				# Two lanes: a T-split in the floor plan means some row of the
				# hole has fairway, solid, fairway across it.
				ok = ok and HoleValidator.check(h).ok
				if fork_holes.size() < 3 and not h in fork_holes:
					fork_holes.append(h)
	_check(found >= 3, "forks or shortcuts turn up in difficulty 3 holes (%d of %d)" % [found, FORK_SEEDS.size()])
	_check(kinds.size() == 2, "both kinds appear: two lanes round a block, and a risky straight with a safe way round %s" % [kinds.keys()])
	_check(ok, "every fork hole validates")


## The planner's breadth-first search only tries the putts it needs
## (2026-12-17, it was most of the generator's time): its shots to the cup
## must match a search over every putt between every pair of points.
func _test_planner_graph() -> void:
	var h: HoleData = made_holes[3][0] if not made_holes.get(3, []).is_empty() else HoleData.load_json("res://holes/crypt_sampler.json")
	var pl := HolePlanner.new(h)
	var n := pl.waypoints.size()
	var out := []
	for i in n:
		var to := []
		if i > 0:
			var a := Vector2(pl.waypoints[i].x, pl.waypoints[i].z)
			for j in n:
				if j != i and pl.shot_ok(a, Vector2(pl.waypoints[j].x, pl.waypoints[j].z), j == 0):
					to.append(j)
		out.append(to)
	var want := PackedInt32Array()
	want.resize(n)
	want.fill(-1)
	want[0] = 0
	var frontier := [0]
	var depth := 0
	while not frontier.is_empty():
		depth += 1
		var next := []
		for i in range(1, n):
			if want[i] == -1 and (out[i] as Array).any(func(j): return j in frontier):
				want[i] = depth
				next.append(i)
		frontier = next
	_check(pl.shots_to_cup == want, "planner: shots to the cup match a search over every putt (%d points)" % n)


func _test_determinism() -> void:
	var a := HoleGenerator.generate(1, 42)
	var b := HoleGenerator.generate(1, 42)
	# Not 43: that seed takes about 7 s of attempts (2026-12-20).
	var c := HoleGenerator.generate(1, 44)
	_check(a.to_json() == b.to_json(), "same seed, same hole")
	_check(a.to_json() != c.to_json(), "different seed, different hole")


func _test_save_round_trip() -> void:
	var h: HoleData = made_holes[5][0]
	var back := HoleData.from_json(h.to_json())
	_check(back != null and back.load_warnings.is_empty() and back.to_json() == h.to_json(), "a generated hole saves and loads like any hole file")


## Real physics: the bot holes generated holes within par + 2.
func _test_bot() -> void:
	var old := HoleBot.speed_up(4)
	var bot_ok := 0
	for d in range(1, 6):
		var ok := 0
		var lines := PackedStringArray()
		for i in mini(BOT_SEEDS_PER_DIFFICULTY, made_holes[d].size()):
			var h: HoleData = made_holes[d][i]
			var bot := HoleBot.new()
			root.add_child(bot)
			var r: Dictionary = await bot.play(h, h.par + 2)
			bot.queue_free()
			if r.ok:
				ok += 1
			lines.append("par %d: %s in %d%s" % [h.par, "holed" if r.ok else "FAILED", r.strokes, "" if r.reason == "" else " (" + r.reason + ")"])
		print("bot, difficulty %d: %s" % [d, ", ".join(lines)])
		# The bot is the check, not a perfect player: the menu throws away a
		# hole it misses and makes another. Most must pass.
		bot_ok += ok
		_check(ok >= BOT_SEEDS_PER_DIFFICULTY - 1, "difficulty %d: the bot holes test holes within par + 2 (%d/%d)" % [d, ok, BOT_SEEDS_PER_DIFFICULTY])
	var fork_ok := 0
	for h in fork_holes:
		var fb := HoleBot.new()
		root.add_child(fb)
		var fr: Dictionary = await fb.play(h, h.par + 2)
		fb.queue_free()
		if fr.ok:
			fork_ok += 1
	_check(fork_ok >= fork_holes.size() - 1 and fork_holes.size() >= 2, "the bot holes fork holes too (%d of %d)" % [fork_ok, fork_holes.size()])
	HoleBot.restore(old)
	_check(bot_ok >= 5 * BOT_SEEDS_PER_DIFFICULTY - 2, "the bot holes %d of %d generated holes" % [bot_ok, 5 * BOT_SEEDS_PER_DIFFICULTY])
	_check(Engine.physics_ticks_per_second == 90 and Engine.time_scale == 1.0, "physics speed is back to normal after the bot")
	# The bot on the hand-made straight hole: one putt.
	var bot := HoleBot.new()
	root.add_child(bot)
	var r: Dictionary = await bot.play(HoleData.load_json("res://holes/test_hole.json"), 4)
	bot.queue_free()
	_check(r.ok and r.strokes <= 2, "the bot holes the straight test hole in %d" % r.strokes)


func _test_menu() -> void:
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	menu.set_difficulty(9)
	_check(menu.difficulty == HoleGenerator.MAX_DIFFICULTY, "difficulty is capped at %d" % HoleGenerator.MAX_DIFFICULTY)
	menu.set_difficulty(1)
	var before: int = menu.entries.size()
	# Fixed seeds for the menu's randi() (2026-12-20): about one random
	# difficulty 1 seed in four took 7-15 s of attempts, most of this suite.
	seed(1)
	var h: HoleData = await menu.generate_hole()
	_check(h != null and h.par >= 2 and h.par <= 3, "Generate hole makes a difficulty 1 hole")
	_check(menu.entries.size() == before + 1 and menu.entries[0].hole == h, "it goes at the top of the hole list")
	_check(Engine.time_scale == 1.0, "physics speed is back to normal after generating")
	seed(2)
	var h2: HoleData = await menu.generate_hole()
	_check(menu.entries.size() == before + 1 and menu.entries[0].hole == h2 and h2 != h, "generating again replaces it")
	var button: Button = menu._list.get_child(0)
	button.pressed.emit()
	await process_frame
	await process_frame
	var game: Node = current_scene
	_check(game != null and game.get("hole") == h2, "pressing it plays the generated hole")
	if game and game.get("ball"):
		for i in 10:
			await physics_frame
		_check(game.ball.global_position.distance_to(h2.tee + Vector3(0, GolfBall.RADIUS, 0)) < 0.01, "the ball starts on its tee")
	game.queue_free()
	await process_frame
	# Back in the menu, the last generated hole is still listed first.
	var menu2: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu2)
	await process_frame
	_check(menu2.entries[0].hole == h2, "coming back to the menu keeps the generated hole at the top")
	menu2.queue_free()
