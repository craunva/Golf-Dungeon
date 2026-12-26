extends SceneTree
## Writes the three combat test holes (Casey, 2026-12-24: combat holes felt
## like a chore, one enemy a turn, or too hard on par), each to feel one idea:
##   1 clusters  holes/combat_test_1.json  enemies fall on each other
##   2 zones     holes/combat_test_2.json  the best spot to putt from burns
##   3 summoner  holes/combat_test_3.json  both, and the fallen get up again
## Running it again overwrites hand edits to the holes.
##   godot --headless --path . -s res://tools/make_combat_tests.gd
## With `--` (nothing is written), using the holes as this file lays them:
##   --play=1 [--shots="deg,speed;..."]   plays putts for real (else the hole's
##       own SOLVE) and prints what fell, the hearts and where the ball lay;
##       with --out=<prefix> and a window also pictures. Degrees: 0 is straight
##       up the hole (-Z), positive to the right.
##   --sweep=1 [--shots=...] [--deg=-60,60,2] [--speeds=2,3,4,5,6]   tries every
##       putt after those shots and prints the ones that knock something over.
## Run those headless with --fixed-fps 90, much faster than real time.

const NAMES := {1: "Skittle Hall", 2: "The Crossroads", 3: "The Summoner's Hall"}
## The putts each par is set by: [degrees, m/s]. Found with --sweep.
const SOLVE := {
	1: [[-26, 5], [40, 5], [-81, 4.5], [33, 3]],
	2: [[0, 5.5], [180, 1.5], [-90, 5.5], [-84, 2.6]],   # greedy, 4: a heart lost, won back under par
	3: [[23, 5], [-25, 4], [-137, 5], [59.5, 3.8]],
}

var out := ""
var cam: Camera3D
var main: Node
var cp: CombatPlay


func _initialize() -> void:
	_run.call_deferred()


static func make(n: int) -> HoleData:
	var h := HoleData.new()
	h.id = "combat-test-%d" % n
	h.hole_name = "%s (combat test %d)" % [NAMES[n], n]
	h.author = "Casey"
	h.clear = "sealed"
	h.scenery = "barrow"
	h.add_tile("tee", 0, 0, 0)
	match n:
		1: _clusters(h)
		2: _zones(h)
		3: _summoner(h)
	h.refresh()
	return h


static func _room(h: HoleData, x0: int, x1: int, z0: int, z1: int, cup: Vector2i) -> void:
	for z in range(z0, z1 - 1, -1):
		for x in range(x0, x1 + 1):
			h.add_tile("room_cup" if Vector2i(x, z) == cup else "plaza", x, 0, z)


## Three groups, two or three in each, one behind another like dominoes. Each
## falls on its face or its back, so hit the end one from outside and the row goes.
static func _clusters(h: HoleData) -> void:
	h.par = 4
	_room(h, -2, 2, -1, -4, Vector2i(0, -4))
	# Straight ahead, end on to the tee.
	_enemy(h, CombatRules.SLIME, Vector2(-1.7, -3.4), 15)
	_enemy(h, CombatRules.SLIME, Vector2(-1.87, -3.74), 30)
	# The other two rows open towards the middle of the hall, side on to the tee.
	_enemy(h, CombatRules.SLIME, Vector2(2.0, -5.9), -65)
	_enemy(h, CombatRules.CASTER, Vector2(2.36, -6.03), -75)
	_enemy(h, CombatRules.SLIME, Vector2(2.72, -6.16), -70)
	_enemy(h, CombatRules.SLIME, Vector2(-2.9, -6.5), 70)
	_enemy(h, CombatRules.SLIME, Vector2(-3.26, -6.62), 60)


## The crossing has a straight line down every arm and to the cup, and it
## burns while the caster stands. Its corners don't. The troll's lane runs down
## the way in on odd rounds.
static func _zones(h: HoleData) -> void:
	h.par = 5
	for c in [[0, -1], [-1, -2], [1, -2], [0, -3]]:
		h.add_tile("plaza", c[0], 0, c[1])
	h.add_tile("room_cup", 0, 0, -2)
	_enemy(h, CombatRules.CASTER, Vector2(-1.85, -4), 90, {"ward": Vector2(0, -4), "ward_radius": 0.75}, false)
	_enemy(h, CombatRules.SLIME, Vector2(1.85, -4), -90, {}, false)
	_enemy(h, CombatRules.BOWLER, Vector2(0, -6.5), 0, {}, false)


## The summoner stands behind a screen. The spot with a clear line to him is
## the one the caster burns.
static func _summoner(h: HoleData) -> void:
	h.par = 5
	_room(h, -2, 2, -1, -4, Vector2i(2, -4))
	_rail(h, Vector2(-0.6, -6.9), Vector2(0.6, -6.9))
	_enemy(h, CombatRules.SUMMONER, Vector2(0, -8.2), 0)
	# Dominoes round a bend. The first is turned so the ball goes on across the hall.
	_enemy(h, CombatRules.SLIME, Vector2(-2.2, -4.3), 65)
	_enemy(h, CombatRules.SLIME, Vector2(-2.53, -4.47), 50)
	_enemy(h, CombatRules.SLIME, Vector2(-2.82, -4.72), 35)
	_enemy(h, CombatRules.CASTER, Vector2(2.52, -5.62), 35, {"ward": Vector2(-1.3, -6.2), "ward_radius": 0.75})
	# Open towards the summoner, not the tee.
	_enemy(h, CombatRules.SLIME, Vector2(2.22, -5.87), 45)


## An enemy at hole point `p` (x, z). `params.ward` is a hole point too.
static func _enemy(h: HoleData, kind: String, p: Vector2, r: int, params := {}, topples := true) -> void:
	var o := CombatRules.enemy_object({"kind": kind, "pos": Vector3(p.x, 0, p.y), "r": r})
	o.r = posmod(r, 360)
	if topples:
		o.params["topples"] = true
	for k in params:
		o.params[k] = params[k]
	if params.has("ward"):
		var w := TileCatalog.unrotate_point((params.ward as Vector2) - p, r)
		o.params["ward"] = [snappedf(w.x, 0.001), snappedf(w.y, 0.001)]
	h.objects.append(o)


## A freestanding rail between two hole points.
static func _rail(h: HoleData, a: Vector2, b: Vector2) -> void:
	var cell := Vector2i(roundi(a.x / TileCatalog.CELL), roundi(a.y / TileCatalog.CELL))
	var c := Vector2(cell) * TileCatalog.CELL
	h.add_object("rail", cell.x, 0, cell.y, 0, {"a": [snappedf(a.x - c.x, 0.001), snappedf(a.y - c.y, 0.001)],
			"b": [snappedf(b.x - c.x, 0.001), snappedf(b.y - c.y, 0.001)]})


func _run() -> void:
	var play := 0
	var sweep := 0
	var shots: Variant = null
	var degs := [-60.0, 60.0, 2.0]
	var speeds := [2.0, 3.0, 4.0, 5.0, 5.5]   # 5.5: the most the desktop club gives
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--play="):
			play = int(v)
		elif a.begins_with("--sweep="):
			sweep = int(v)
		elif a.begins_with("--out="):
			out = v
		elif a.begins_with("--deg="):
			degs = Array(v.split_floats(","))
		elif a.begins_with("--speeds="):
			speeds = Array(v.split_floats(","))
		elif a.begins_with("--shots="):
			shots = []
			for s in v.split(";", false):
				shots.append(Array(s.split_floats(",")))
	if play == 0 and sweep == 0:
		for n in NAMES:
			var h := make(n)
			print(h.hole_name, " valid: ", HoleValidator.check(h, false))
			print("saved ", h.save_json(ProjectSettings.globalize_path("res://holes/combat_test_%d.json" % n)))
		quit()
		return
	CombatReferee.enemy_phase_time = 0.05 if out == "" else 1.1
	CombatReferee.settle_time = 0.05 if out == "" else 0.4
	var n := maxi(play, sweep)
	main = load("res://main.tscn").instantiate()
	main.hole_data = make(n)
	root.add_child(main)
	current_scene = main
	await _frames(20)
	cp = main.combat
	if play:
		await _play(SOLVE[n] if shots == null else shots)
	else:
		await _sweep([] if shots == null else shots, degs, speeds)
	quit()


func _play(shots: Array) -> void:
	if out != "":
		cam = Camera3D.new()
		cam.fov = 60
		main.add_child(cam)
		await create_timer(1.5).timeout
		await _view("tee", Vector3(0, 1.6, 1.8), Vector3(0, 0, -4.0))
		await _view("top", Vector3(0, 11.5, 0.5), Vector3(0, 0, -5.4))
	for i in shots.size():
		var r := await _putt(shots[i][0], shots[i][1], "shot%d" % (i + 1))
		print("%d: %s" % [i + 1, _line(shots[i], r)])
		if out != "":
			await _view("after%d" % (i + 1), Vector3(0, 11.5, 0.5), Vector3(0, 0, -5.4))
			for m in cp.rules.marks:
				if m.has("raise"):
					await _view("ring%d" % (i + 1), m.center + Vector3(0.8, 1.2, 2.2), m.center, 60)
		if cp.rules.is_finished():
			break
	print("finished %s, strokes %d, par %d, hearts %d, news %s" % [cp.rules.is_finished(), cp.rules.players[0].strokes, cp.rules.par,
			cp.rules.players[0].hearts, cp.rules.news])


func _sweep(before: Array, degs: Array, speeds: Array) -> void:
	var rows := []
	var tried := 0
	for speed in speeds:
		var d: float = degs[0]
		while d <= degs[1] + 0.001:
			main.reset_hole()
			await _frames(4)
			for s in before:
				await _putt(s[0], s[1])
			var r := await _putt(d, speed)
			tried += 1
			rows.append([(r.fell as Array).size(), [d, speed], r])
			d += degs[2]
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var tally := {}
	for r in rows:
		tally[r[0]] = int(tally.get(r[0], 0)) + 1
		if r[0] > 0 or r[2].holed:
			print(_line(r[1], r[2]))
	print("of %d putts, enemies down -> how many: %s" % [tried, tally])


func _line(shot: Array, r: Dictionary) -> String:
	return "%6.1f deg %4.1f m/s: fell %s, rests (%.2f, %.2f)%s, hearts %d%s" % [shot[0], shot[1], r.fell, r.at.x, r.at.z,
			" HOLED" if r.holed else "", r.hearts, "" if r.raised.is_empty() else ", raised %s" % [r.raised]]


## One putt from where the ball lies, `deg` right of straight up the hole.
func _putt(deg: float, speed: float, shot_name := "") -> Dictionary:
	var up := _up()
	var rnd := cp.rules.round
	main.take_putt(Vector3(sin(deg_to_rad(deg)), 0, -cos(deg_to_rad(deg))), speed, 12.0)
	var fell := []
	for i in 4000:
		await physics_frame
		if fell.is_empty() and cp._knocked.size() > 1 and out != "" and shot_name != "":
			for k in 30:   # the first is nearly down, the next on its way
				await physics_frame
			await _view(shot_name + "_topple", main.ball.global_position + Vector3(0.6, 1.3, 2.0), main.ball.global_position + Vector3(0, 0.1, -0.6), 0)
			fell = cp._knocked.duplicate()
		if cp.is_shooting():
			fell = cp._knocked.duplicate()
		elif cp.rules.is_finished() or (cp.rules.round > rnd and cp.rules.phase == CombatRules.PHASE_PLAYER):
			break
	await _frames(2)
	var now := _up()
	var me: Dictionary = cp.rules.players[0]
	return {"fell": up.filter(func(k): return not k in now), "raised": now.filter(func(k): return not k in up), "at": me.pos,
			"holed": me.holed, "hearts": me.hearts}


func _up() -> Array:
	return cp.rules.enemies.filter(func(e): return e.alive).map(func(e): return "%s%d" % [String(e.kind).left(4), e.id])


func _view(what: String, from: Vector3, at: Vector3, wait := 30) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP if absf(from.x - at.x) + absf(from.z - at.z) > 0.1 else Vector3.FORWARD)
	cam.make_current()
	for i in wait:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out + what + ".png")
	print("saved ", out + what + ".png")


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
