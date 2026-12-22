extends SceneTree
## Writes holes/eagle_test.json ("Wind-Eagle Test Arena"): a plain 22 x 22 m
## field to try the Chapter 2 boss fight's rules (EagleFight, steps 1 and 2
## of the Wind-Eagle design doc): four wind lanes in a pinwheel round a calm
## eye, which he turns every round, and his three attacks that follow the
## wind, the great horns and his boards on a plain gate of his own. No open
## rim yet, and the last cup (east) is played in the calm after the third
## hit.
## With --out=<prefix> (needs a window, not --headless) it plays the hole
## and saves top-down pictures of the wind in each phase and of each attack,
## an arrow drawn on every lane (the arrows are the pictures' own, not the
## game's).
##   godot --path . -s res://tools/make_eagle_test.gd
##   godot --path . -s res://tools/make_eagle_test.gd -- --out=<prefix>
##   ... -- --out=<prefix> --hole=res://holes/fleet/c2_18_eagles_field.json
##       the same pictures of another eagle hole, played alone (writes no hole)
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/eagle_test.json"

# Hole metres: the tee is at (0, 0) facing north; the gateway at the back.
const EYE := Vector3(0, 0, -12)
const GATE := Vector3(0, 0, -22.5)
# West, in the eye, at the gate's foot; then the last cup, east, in the calm.
const CUPS := [Vector3(-8.5, 0, -12.0), Vector3(0, 0, -12.0), Vector3(0, 0, -20.5), Vector3(8.5, 0, -12.0)]
const STEPS := [Vector3(-7.4, 0, -13.0), Vector3(1.2, 0, -12.8), Vector3(1.3, 0, -20.2)]
# The pinwheel: {middle, [across, along], r (0 blows north, 90 west, 180
# south, 270 east as laid)}. Each lane lies along one side of the eye.
const LANES := [
	[Vector3(2.5, 0, -15.5), [3.0, 9.0], 270],    # north of the eye
	[Vector3(3.5, 0, -9.5), [3.0, 9.0], 180],     # east
	[Vector3(-2.5, 0, -8.5), [3.0, 9.0], 90],     # south
	[Vector3(-3.5, 0, -14.5), [3.0, 9.0], 0],     # west
]
# {kind, pos, r, stage, min_players}: two oarsmen (shield walls), two ravens
# (casters), three great horns (rune stones), each by the lane it blows:
# west, north and east. The south lane has none and blows to the end.
const GUARDS := [
	[CombatRules.SHIELD, Vector3(-6.6, 0, -10.4), 45, 1, 0],
	[CombatRules.SHIELD, Vector3(-6.6, 0, -13.6), 135, 1, 0],
	[CombatRules.SHIELD, Vector3(-5.6, 0, -12.0), 90, 1, 2],
	[CombatRules.CASTER, Vector3(7.2, 0, -10.8), -90, 2, 0],
	[CombatRules.CASTER, Vector3(-1.2, 0, -5.6), 0, 2, 0],
	[CombatRules.CASTER, Vector3(0.0, 0, -18.4), 0, 2, 2],
	[CombatRules.RUNE_STONE, Vector3(-3.5, 0, -19.9), 0, 3, 0],
	[CombatRules.RUNE_STONE, Vector3(2.5, 0, -17.9), 0, 3, 0],
	[CombatRules.RUNE_STONE, Vector3(5.9, 0, -12.0), -90, 3, 0],
]
# Standing stones between the lanes, and a mooring spot by each.
const STONES := [Vector3(6.2, 0, -18.2), Vector3(6.2, 0, -5.8), Vector3(-6.2, 0, -5.8), Vector3(-6.2, 0, -18.2)]
const RINGS := [Vector3(7.4, 0, -18.2), Vector3(7.4, 0, -5.8), Vector3(-7.4, 0, -5.8), Vector3(-7.4, 0, -18.2)]

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "eagle-test"
	h.hole_name = "Wind-Eagle Test Arena"
	h.author = "Claude for Casey (first draft)"
	h.par = 0
	h.clear = "boss"
	h.theme = "fleet"
	h.enclosure = "open_sky"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -12, -1):
		for x in range(-5, 6):
			h.add_tile("plaza", x, 0, z)
	# His arena is measured from the eye (the middle of the lanes).
	_put(h, "boss", GATE, 0, {"arena": 16.0, "kind": EagleFight.KIND})
	for i in 4:
		_put(h, "cup", CUPS[i], 0, {"stage": i + 1})
	for i in 3:
		_put(h, "rune_step", STEPS[i], 0, {"stage": i + 1})
	for l in LANES:
		# A weather vane on the outer side (the pinwheel turns clockwise as
		# laid, so that is each lane's left), towards its downwind end.
		var sz: Array = l[1]
		_put(h, WindField.TYPE, l[0], l[2], {"size": sz, "horn": false,
				"vane": [-(float(sz[0]) / 2.0 + 0.35), -float(sz[1]) / 4.0]})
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
	# Recovery: a Mead Horn for phase 2, a Brazier that lights in phase 3.
	_put(h, BossFight.MEAD, Vector3(8.6, 0, -20.6), 0, {"stage": 2})
	_put(h, BossFight.BRAZIER, Vector3(-8.6, 0, -3.4), 0, {"stage": 3})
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
	var other := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		if a.begins_with("--hole="):
			other = a.trim_prefix("--hole=")
	if other != "" and out != "":
		# The same pictures of another eagle hole (hole 18), nothing written.
		await _shots(HoleData.load_json(other), out)
		quit(0)
		return
	var h := make()
	var plan := EagleFight.eagle_plan(h)
	print("plan warnings: ", plan.warnings)
	print("eye ", plan.eagle.eye, "  lanes ", (plan.eagle.lanes as Array).size())
	var err := h.save_json(ProjectSettings.globalize_path(PATH))
	print("saved ", PATH, " err ", err)
	if out != "":
		await _shots(HoleData.load_json(PATH), out)
	quit(0)


## Top-down pictures of the wind in each phase.
func _shots(h: HoleData, out: String) -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var cp: CombatPlay = main.combat
	cp._marks_root.visible = false
	var b := cp.rules as EagleFight
	var field: WindField = main.ball.wind
	cam = Camera3D.new()
	cam.fov = 55
	main.add_child(cam)
	cam.look_at_from_position(Vector3(0, 27, -11.5), Vector3(0, 0, -11.5), Vector3.FORWARD)
	cam.make_current()
	for c in cp.cutouts.values():
		(c as Cutout).set_dormant(false)
	cp.set_process(false)
	cp.set_physics_process(false)
	var arrows := Node3D.new()
	main.add_child(arrows)
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	# {name: [stage, round in it]}: the attack of that round is drawn too.
	var views := {"1_across_round1": [1, 1], "1_across_round2_gust": [1, 2], "2_round_round1": [2, 1],
			"2_round_round2_gale": [2, 2], "2_round_round4_gale": [2, 4], "3_out_round1": [3, 1],
			"3_out_round3_wingbeat": [3, 3], "3_out_round6_wingbeat": [3, 6], "3_out_round8": [3, 8], "4_calm": [4, 1]}
	for key: String in views:
		b.stage = views[key][0]
		b.stage_round = views[key][1]
		b.defeated = b.stage > BossFight.STAGES
		b.slams = maxi(0, b.stage_round / BossFight.SLAM_EVERY - 1)
		b.apply_wind(field)
		print(key, "  ", b.wind_kind(), "  ", b.wind_now())
		for a in arrows.get_children():
			a.free()
		for lane in field.lanes:
			if float(lane.accel) > 0.01:
				arrows.add_child(_arrow(lane))
		var m := b.boss_mark()
		var zone: Node3D = null
		if not m.is_empty():
			zone = CombatPlay.make_area(m, CombatPlay.zone_color(m.color), space)
			main.add_child(zone)
		await _wait(0.6)
		await _shot("%s%s.png" % [out, key])
		if zone:
			zone.free()
	# Phase 3 with one great horn knocked over: its lane is still.
	b.stage = 3
	b.stage_round = 4
	b.defeated = false
	var horns: Dictionary = b.plan.eagle.horns
	var down := int(horns.keys()[0]) if not horns.is_empty() else -1
	if down >= 0:
		b.stilled = [int(horns[down])]
		(cp.cutouts[down] as Cutout).knock_down()
	b.apply_wind(field)
	for a in arrows.get_children():
		a.free()
	for lane in field.lanes:
		if float(lane.accel) > 0.01:
			arrows.add_child(_arrow(lane))
	await _wait(0.8)
	await _shot(out + "3_out_round4_one_horn_down.png")
	# A great horn, close.
	for a in arrows.get_children():
		a.free()
	if horns.size() > 1:
		var horn := cp.cutouts[int(horns.keys()[1])] as Cutout
		var at := horn.global_position
		cam.look_at_from_position(at + horn.facing() * 1.6 + Vector3(0.5, 0.55, 0), at + Vector3(0, 0.32, 0), Vector3.UP)
		await _wait(0.4)
		await _shot(out + "great_horn.png")
	# His boards, from the field: on the gate, down in the gateway, freed.
	var eagle: WindEagle = cp.eagle_board
	if eagle:
		var gate := eagle.global_position
		cam.look_at_from_position(gate + Vector3(0, 2.6, 13.0), gate + Vector3(0, 4.0, 0), Vector3.UP)
		var poses := [[WindEagle.OUT_L, false, 3, false], [WindEagle.OUT_R, false, 3, false], [WindEagle.RAISED, false, 2, false],
				[WindEagle.FORWARD, false, 2, false], [WindEagle.SPREAD, true, 1, false], [WindEagle.RAISED, true, 1, false],
				[WindEagle.FORWARD, true, 1, false], [WindEagle.TUCKED, false, 0, true]]
		eagle.reset()
		for i in poses.size():
			var st: Array = poses[i]
			eagle.show_state(st[0], st[1], st[2], st[3])
			await _wait(1.6)
			await _shot("%seagle_%d_%s_%s.png" % [out, i, "freed" if st[3] else ("gateway" if st[1] else "gate"), st[0]])
		print("the eagle at rest: ", eagle.draws(), " draw calls")
		eagle.reset()
		eagle.show_state(WindEagle.SPREAD, true, 1, false)
		await _wait(1.0)
	# From the tee, as a golfer sees the storm.
	b.stilled = []
	b.stage_round = 1
	b.apply_wind(field)
	cam.look_at_from_position(Vector3(0, 1.6, 1.5), Vector3(0, 0, -12.0), Vector3.UP)
	await _wait(0.6)
	await _shot(out + "from_the_tee.png")


## A flat arrow over a lane, pointing the way its wind blows; longer in a
## stronger wind.
static func _arrow(lane: Dictionary) -> Node3D:
	var n := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#12343B")
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var length := 2.0 * float(lane.accel) / BallPhysics.WIND_ACCEL
	var shaft := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.22, 0.02, length)
	shaft.mesh = box
	shaft.material_override = mat
	n.add_child(shaft)
	var head := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.9, 0.9, 0.02)
	head.mesh = prism
	head.material_override = mat
	# The prism's point is its +Y: lay it flat, pointing along -Z.
	head.rotation.x = -PI / 2.0
	head.position = Vector3(0, 0, -length / 2.0 - 0.4)
	n.add_child(head)
	var c: Vector2 = lane.c
	var d: Vector2 = lane.dir
	n.position = Vector3(c.x, float(lane.y) + 0.25, c.y)
	n.rotation.y = atan2(-d.x, -d.y)
	return n


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path)
