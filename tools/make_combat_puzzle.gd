extends SceneTree
## Writes holes/combat_puzzle.json ("Troll Hall"), Casey's hand-built combat
## test hole (2026-12-09): an open hall with five enemies where the order
## you knock them over matters. Then, with --play, plays the intended solve
## with real physics in main.tscn and prints what each shot knocked over,
## the hearts and where the ball stopped; with --out=<prefix> (needs a window,
## not --headless) it also saves pictures.
##   godot --path . -s res://tools/make_combat_puzzle.gd
##   godot --path . -s res://tools/make_combat_puzzle.gd -- --play --out=<prefix>
## Running it again overwrites hand edits to the hole.
##
## Intended solve (par 4, clear "either": the last knock ends the hole):
##  1. Caster: it stands straight up the middle (blocks the bank line) and
##     rings your ball every round.
##  2. Shield wall -> troll bowler: the shield is turned 45 degrees, so a putt
##     up the middle glances off it (knocking it) into the troll. Knock the
##     shield any other way and the troll has to be reached the long way.
##     The troll's lane sweeps across the back of the hall on odd rounds.
##  3. Slime: it stands in front of the patroller and covers the only square
##     line onto its board.
##  4. Patroller: knock it from the south once the slime is gone.
## Heal spot (front right) and Mead Horn (front left) mop up early mistakes.

const PATH := "res://holes/combat_puzzle.json"

# Where everything stands (hole metres; the tee is at 0,0 facing north).
const CASTER := Vector3(0, 0, -2.8)
const SHIELD := Vector3(0, 0, -5.4)
const SHIELD_R := 45
const TROLL := Vector3(3.9, 0, -6.0)
const TROLL_R := -90
const SLIME := Vector3(-3.0, 0, -5.3)
const SLIME_R := 90
const PATROL := Vector3(-3.0, 0, -6.9)
const PATROL_TRAVEL := 2.4
# The freestanding rail that walls the back-left pocket (cup and patroller)
# off from the east, so the patroller can only be reached from the south.
const POCKET_RAIL_X := -1.4
const POCKET_RAIL_Z := -6.4

var cam: Camera3D
var out := ""


func _initialize() -> void:
	_run.call_deferred()


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "combat-puzzle"
	h.hole_name = "Troll Hall (combat puzzle)"
	h.author = "Casey"
	h.par = 4
	h.clear = "either"
	h.scenery = "barrow"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -5, -1):
		for x in range(-2, 3):
			h.add_tile("room_cup" if Vector2i(x, z) == Vector2i(-2, -4) else "plaza", x, 0, z)
	for e in [
			{"kind": CombatRules.CASTER, "pos": CASTER, "r": 0},
			{"kind": CombatRules.SHIELD, "pos": SHIELD, "r": SHIELD_R},
			{"kind": CombatRules.BOWLER, "pos": TROLL, "r": TROLL_R},
			{"kind": CombatRules.SLIME, "pos": SLIME, "r": SLIME_R},
			{"kind": CombatRules.PATROLLER, "pos": PATROL, "r": 0, "travel": PATROL_TRAVEL}]:
		h.objects.append(CombatRules.enemy_object(e))
	# Rail objects take metres from their cell centre: cell (-1, -4) is at (-2, -8).
	h.add_object("rail", -1, 0, -4, 0, {"a": [POCKET_RAIL_X + 2.0, POCKET_RAIL_Z + 8.0], "b": [POCKET_RAIL_X + 2.0, -1.0]})
	_put(h, "heal_spot", Vector3(3.4, 0, -2.4), {"charges": 2.0})
	_put(h, "mead_horn", Vector3(-4.2, 0, -1.8), {})
	_put(h, "torch", Vector3(-4.9, 0, -8.9), {})
	_put(h, "torch", Vector3(4.9, 0, -8.9), {})
	_put(h, "torch", Vector3(-0.9, 0, 0.9), {})
	h.refresh()
	return h


## An unturned object at hole point `p` (cell plus offset).
static func _put(h: HoleData, type: String, p: Vector3, params: Dictionary) -> void:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var pr := params.duplicate()
	pr["offset"] = [snappedf(p.x - cell.x * TileCatalog.CELL, 0.001), snappedf(p.z - cell.y * TileCatalog.CELL, 0.001)]
	h.add_object(type, cell.x, 0, cell.y, 0, pr)


func _run() -> void:
	var play := false
	for a in OS.get_cmdline_user_args():
		if a == "--play":
			play = true
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var h := make()
	var report := HoleValidator.check(h, false)
	print("valid: ", report)
	var err := h.save_json(ProjectSettings.globalize_path(PATH))
	print("saved ", PATH, " err ", err)
	if not play:
		quit(0)
		return
	await _play(HoleData.load_json(PATH))
	quit(0)


func _play(h: HoleData) -> void:
	CombatReferee.enemy_phase_time = 0.3
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var cp: CombatPlay = main.combat
	if out != "":
		cam = Camera3D.new()
		cam.fov = 60
		main.add_child(cam)
		_look(Vector3(0, 9.5, 4.5), Vector3(0, 0, -4.6))
		await _wait(0.6)
		await _shot(out + "overview.png")
		_look(Vector3(1.2, 1.3, 1.6), Vector3(0, 0.3, -4.5))
		await _wait(0.4)
		await _shot(out + "tee_view.png")
		_look(Vector3(-0.6, 1.4, -2.0), Vector3(-2.4, 0.2, -6.6))
		await _wait(0.4)
		await _shot(out + "back_left.png")
		_look(Vector3(1.5, 1.2, -3.6), Vector3(3.9, 0.3, -6.0))
		await _wait(0.4)
		await _shot(out + "troll.png")
		main.remove_child(cam)
		cam.free()
		cam = null
	var ids := {}
	for e in cp.rules.enemies:
		ids[e.kind] = e.id
	# 1: the caster, straight up the middle.
	await _shoot(main, cp, "caster", CASTER, 2.6)
	# 2: up the middle at the turned shield; it glances into the troll.
	await _shoot(main, cp, "shield -> troll", SHIELD, 6.0, true)
	# 3: the slime.
	var slime: Vector3 = cp.rules.enemy(ids[CombatRules.SLIME]).pos
	await _shoot(main, cp, "slime", slime, 4.6)
	# 4: the patroller, wherever it stands now: line up south of it first.
	var pat: Vector3 = cp.rules.enemy(ids[CombatRules.PATROLLER]).pos
	await _shoot(main, cp, "patroller", pat, 3.0)
	print("finished: ", cp.rules.is_finished(), " strokes ", cp.rules.players[0].strokes,
			" hearts ", cp.rules.players[0].hearts, " news ", cp.rules.news)


## One putt from wherever the ball is towards `at`; `straight` aims due north
## instead (the bank shot). Prints what fell and where the ball stopped.
func _shoot(main: Node, cp: CombatPlay, label: String, at: Vector3, speed: float, straight := false) -> void:
	var from: Vector3 = main.ball.global_position
	var dir := Vector3.FORWARD if straight else Vector3(at.x - from.x, 0, at.z - from.z).normalized()
	var before := _standing(cp)
	var rnd := cp.rules.round
	main.take_putt(dir, speed, 12.0)
	await _until(func(): return cp.rules.is_finished() or (cp.rules.round > rnd and cp.rules.phase == CombatRules.PHASE_PLAYER))
	await _wait(0.2)
	var fell := before.filter(func(k): return not _standing(cp).has(k))
	print("%s: from (%.2f, %.2f) at %.1f m/s -> knocked %s, ball (%.2f, %.2f), hearts %d, round %d" % [label, from.x, from.z,
			speed, str(fell), main.ball.global_position.x, main.ball.global_position.z, cp.rules.players[0].hearts, cp.rules.round])


func _standing(cp: CombatPlay) -> Array:
	return cp.rules.enemies.filter(func(e): return e.alive).map(func(e): return String(e.kind))


func _look(from: Vector3, at: Vector3) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)
	cam.make_current()


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path) if path.begins_with("user://") else path)
	print("saved ", path)


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _until(f: Callable, limit := 30.0) -> void:
	var start := Time.get_ticks_msec()
	while not f.call() and Time.get_ticks_msec() - start < limit * 1000.0:
		await process_frame
