extends SceneTree
## Writes holes/boss_test.json ("Mound-King Test Arena"): a plain 14 x 14 m
## arena to try the Chapter 1 boss fight's rules (BossFight, step 1 of the
## boss design). No boss art, chamber, gate or victory lane yet: the throne
## is a marker at the back, and holing the third cup finishes the hole.
## With --out=<prefix> (needs a window, not --headless) it plays the hole
## and saves top-down pictures of the three boss attacks.
##   godot --path . -s res://tools/make_boss_test.gd
##   godot --path . -s res://tools/make_boss_test.gd -- --out=<prefix>
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/boss_test.json"

# Hole metres: the tee is at (0, 0) facing north; the throne at the back.
const THRONE := Vector3(0, 0, -14.2)
const CUPS := [Vector3(-4.0, 0, -4.5), Vector3(4.6, 0, -9.2), Vector3(0, 0, -12.2)]
const STEPS := [Vector3(-3.0, 0, -4.9), Vector3(3.6, 0, -9.4), Vector3(1.1, 0, -12.0)]
# {kind, pos, r, stage, min_players}
const GUARDS := [
	[CombatRules.SHIELD, Vector3(-2.2, 0, -5.8), 0, 1, 0],
	[CombatRules.SHIELD, Vector3(2.0, 0, -4.4), 0, 1, 0],
	[CombatRules.SHIELD, Vector3(0.0, 0, -7.0), 0, 1, 2],
	[CombatRules.CASTER, Vector3(2.0, 0, -8.6), -30, 2, 0],
	[CombatRules.CASTER, Vector3(5.4, 0, -11.6), -45, 2, 0],
	[CombatRules.CASTER, Vector3(-2.6, 0, -9.8), 30, 2, 2],
	[CombatRules.RUNE_STONE, Vector3(-2.0, 0, -12.0), 20, 3, 0],
	[CombatRules.RUNE_STONE, Vector3(2.6, 0, -11.2), -20, 3, 0],
	[CombatRules.RUNE_STONE, Vector3(0.0, 0, -10.0), 0, 3, 0],
]
# Blockers: rocks whose shadow is cover from the grave-wind.
const STONES := [Vector3(-3.4, 0, -8.0), Vector3(0.9, 0, -8.6), Vector3(3.6, 0, -6.6), Vector3(-1.2, 0, -5.0)]
const RINGS := [Vector3(-3.4, 0, -10.6), Vector3(3.4, 0, -6.0), Vector3(0, 0, -6.4)]

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "boss-test"
	h.hole_name = "Mound-King Test Arena"
	h.author = "Casey"
	h.par = 0
	h.clear = "boss"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -8, -1):
		for x in range(-3, 4):
			h.add_tile("plaza", x, 0, z)
	_put(h, "boss", THRONE, 0, {"arena": 15.0})
	for i in 3:
		_put(h, "cup", CUPS[i], 0, {"stage": i + 1})
		_put(h, "rune_step", STEPS[i], 0, {"stage": i + 1})
	for g in GUARDS:
		var e := CombatRules.enemy_object({"kind": g[0], "pos": g[1], "r": posmod(int(g[2]), 360)})
		e.params["stage"] = g[3]
		if int(g[4]) > 0:
			e.params["min_players"] = g[4]
		h.objects.append(e)
	for s in STONES:
		_put(h, "rock", s, 0, {"radius": 0.32, "cover": 0.4})
	for r in RINGS:
		_put(h, "gather_ring", r, 0, {})
	_put(h, "brazier", Vector3(-5.6, 0, -13.0), 0, {"stage": 3})
	_put(h, "torch", Vector3(-6.4, 0, -14.4), 0, {})
	_put(h, "torch", Vector3(6.4, 0, -14.4), 0, {})
	h.refresh()
	return h


## An object at hole point `p` (cell plus offset), turned `r`.
static func _put(h: HoleData, type: String, p: Vector3, r: int, params: Dictionary) -> void:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var pr := params.duplicate()
	var local := TileCatalog.unrotate_point(Vector2(p.x - cell.x * TileCatalog.CELL, p.z - cell.y * TileCatalog.CELL), r)
	pr["offset"] = [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]
	h.add_object(type, cell.x, 0, cell.y, r, pr)


func _run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var h := make()
	print("plan warnings: ", BossFight.plan_from_hole(h).warnings)
	var err := h.save_json(ProjectSettings.globalize_path(PATH))
	print("saved ", PATH, " err ", err)
	if out != "":
		await _shots(HoleData.load_json(PATH), out)
	quit(0)


## Top-down pictures of each boss attack drawn on the arena.
func _shots(h: HoleData, out: String) -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var cp: CombatPlay = main.combat
	cp._marks_root.visible = false   # only the pictures' own zones
	var b := cp.rules as BossFight
	cam = Camera3D.new()
	cam.fov = 55
	main.add_child(cam)
	cam.look_at_from_position(Vector3(0, 19, -2.5), Vector3(0, 0, -8.2), Vector3.FORWARD)
	cam.make_current()
	# Every guard standing so the pictures show them all.
	for c in cp.cutouts.values():
		(c as Cutout).set_dormant(false)
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var marks := {}
	for st in [1, 2, 3]:
		b.stage = st
		b.stage_round = {1: 1, 2: 2, 3: 3}[st]
		b.slams = 0
		marks[st] = b.boss_mark()
	for st in [1, 2, 3]:
		var m: Dictionary = marks[st]
		var z := CombatPlay.make_area(m, CombatPlay.zone_color(m.color), space)
		main.add_child(z)
		await _wait(0.3)
		await _shot("%sphase%d.png" % [out, st])
		z.queue_free()
	cam.look_at_from_position(Vector3(5.5, 3.2, -1.5), Vector3(0, 0, -9.0), Vector3.UP)
	var gale := CombatPlay.make_area(marks[2], CombatPlay.zone_color("purple"), space)
	main.add_child(gale)
	await _wait(0.3)
	await _shot(out + "gale_low.png")
	gale.queue_free()
	# The Mound-King's boards, from in front.
	var king: MoundKing = cp.boss_board
	cp.set_process(false)
	cp.set_physics_process(false)
	var t0 := Time.get_ticks_msec()
	for key in ["seated_idle", "seated_raised", "seated_forward", "standing_idle", "standing_raised", "standing_forward",
			"throne", "crown_0", "crown_1", "crown_2", "crown_3"]:
		MoundKing.texture(key)
	print("boss boards ready in %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	MoundKing.paint("standing_raised")
	print("one standing board paints in %d ms" % (Time.get_ticks_msec() - t0))
	cam.look_at_from_position(THRONE + Vector3(0, 2.2, 7.5), THRONE + Vector3(0, 1.9, 0), Vector3.UP)
	var n := 0
	for st in [false, true]:
		for pose in MoundKing.POSES:
			king.show_state(pose, st, n % 4)
			await _wait(0.8)
			await _shot("%sking_%s_%s_c%d.png" % [out, "standing" if st else "seated", pose, n % 4])
			n += 1
	king.show_state(MoundKing.IDLE, true, 3)
	king.topple()
	await _wait(0.5)
	await _shot(out + "king_toppling.png")
	cam.look_at_from_position(Vector3(4.5, 2.0, -6.0), THRONE + Vector3(0, 1.6, 0), Vector3.UP)
	king.stand_up()
	king.show_state(MoundKing.RAISED, false, 1)
	await _wait(0.8)
	await _shot(out + "king_field.png")


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path)
