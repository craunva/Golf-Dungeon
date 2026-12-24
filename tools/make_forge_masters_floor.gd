extends SceneTree
## Writes hole 18 of Chapter 5, "The Forge-Master's Floor": the boss fight
## (ForgeFight). A round stone floor at the end of the great hall, open to
## the melt between its low kerbs, the master at his great anvil on the far
## side. Four conveyor belts run round the middle in a ring; three sealed
## rune cups (west, east, at the anvil's foot under a trip hammer); standing
## anvils that shelter a ball from his bellows. When he is freed the grate
## behind him lifts and a last lane runs past the anvil to the cup.
##   godot --headless --path . -s res://tools/make_forge_masters_floor.gd
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/forge/c5_18_forge_masters_floor.json"
const LN := preload("res://tools/make_longest_night.gd")
const EAGLE := preload("res://tools/make_eagles_field.gd")

# Hole metres: the tee is at (0, 0) facing north.
const EYE := Vector3(0, 0, -11.5)
const RADIUS := 10.0
## The master stands here, off the floor's west of north; his anvil before him.
const MASTER := Vector3(0, 0, -23.4)
const CUPS := [Vector3(-7.6, 0, -11.0), Vector3(7.4, 0, -12.6), Vector3(0, 0, -19.0)]
const STEPS := [Vector3(-6.4, 0, -9.8), Vector3(6.2, 0, -11.4), Vector3(1.6, 0, -18.2)]
## The last lane leaves the floor to the north-east, round behind the anvil.
const LANE := [Vector2(6.4, -17.6), Vector2(8.6, -20.4), Vector2(9.0, -24.0), Vector2(8.8, -27.6)]
const LANE_CUP := Vector3(8.8, 0, -27.0)
# [middle, [across, along], r]: the ring, clockwise as laid.
const BELTS := [
	[Vector3(0, 0, -16.0), [1.5, 5.6], 270],
	[Vector3(4.4, 0, -11.5), [1.5, 5.6], 180],
	[Vector3(0, 0, -7.0), [1.5, 5.6], 90],
	[Vector3(-4.4, 0, -11.5), [1.5, 5.6], 0],
]
# {kind, pos, r (faces along local +Z), stage, min_players}
const GUARDS := [
	[CombatRules.SHIELD, Vector3(-5.9, 0, -12.6), 60, 1, 0],
	[CombatRules.SHIELD, Vector3(-6.0, 0, -8.4), 100, 1, 0],
	[CombatRules.CASTER, Vector3(-1.4, 0, -13.2), 20, 1, 2],
	[CombatRules.CASTER, Vector3(6.6, 0, -15.4), -30, 2, 0],
	[CombatRules.CASTER, Vector3(6.0, 0, -8.0), -70, 2, 0],
	[CombatRules.SHIELD, Vector3(1.4, 0, -10.6), 0, 2, 2],
	[CombatRules.SHIELD, Vector3(-1.9, 0, -17.6), 20, 3, 0],
	[CombatRules.SHIELD, Vector3(1.9, 0, -17.4), -20, 3, 0],
	[CombatRules.CASTER, Vector3(-5.2, 0, -16.6), 40, 3, 2],
]
# Anvils that shelter a ball from the bellows (radius of the shelter).
const ANVILS := [Vector3(-2.6, 0, -9.6), Vector3(2.7, 0, -9.2), Vector3(-2.3, 0, -14.0), Vector3(2.5, 0, -13.8), Vector3(-7.0, 0, -15.0), Vector3(7.9, 0, -9.6)]
const MEAD := Vector3(8.6, 0, -13.9)
const BRAZIER := Vector3(-3.0, 0, -4.6)
## Kerbs on the rim: [middle (deg: 0 east, 90 south, 180 west, 270 north), half width (deg)].
const KERBS := [[180, 26], [2, 24], [270, 34], [122, 14], [58, 14]]
const KERB_HEIGHT := 0.15


func _initialize() -> void:
	var h := make()
	var plan := BossFight.plan_from_hole(h)
	print("plan warnings: ", plan.warnings)
	var rep := HoleValidator.check(h, false)
	print("valid ", rep.ok, " ", rep.errors, "  small squares ", h.sculpt.size(), "  objects ", h.objects.size())
	print("saved ", PATH, " ", error_string(h.save_json(ProjectSettings.globalize_path(PATH))))
	quit(0)


static func make() -> HoleData:
	var ed := LN._new("c5-18-forge-masters-floor", "The Forge-Master's Floor", 0)
	var h := ed.hole
	h.theme = "forge_hall"
	h.author = "Claude for Casey (first draft)"
	h.clear = "boss"
	var eye := Vector2(EYE.x, EYE.z)
	var neck := LN._ribbon(PackedVector2Array([Vector2(0, 0.65), Vector2(0, -0.6), Vector2(0, -2.6)]), 1.1)
	var lane := LN._line(LANE)
	var outline := LN._fill(ed, LN._union([LN._circle(eye, RADIUS, 72), neck, LN._ribbon(lane, 0.9), LN._circle(Vector2(LANE_CUP.x, LANE_CUP.z), 1.3)]))
	LN._rim(ed, outline, func(p: Vector2) -> int:
		if p.y > -2.4 and absf(p.x) < 1.4:
			return LN.WALL
		if p.distance_to(eye) > RADIUS + 0.35:
			return LN.WALL    # the last lane
		var a := fposmod(rad_to_deg(atan2(p.y - eye.y, p.x - eye.x)), 360.0)
		for k in KERBS:
			if absf(angle_difference(deg_to_rad(a), deg_to_rad(float(k[0])))) < deg_to_rad(float(k[1])):
				return LN.BANK
		return LN.OPEN, 0.0, KERB_HEIGHT)
	# (The kerbs are plain low walls: a banked one would lift a ball over.)
	for o in h.objects:
		if String(o.type) == "curve_wall" and o.params.has("bank"):
			for key in ["bank", "bank_height", "bank_width"]:
				o.params.erase(key)
	LN._obj(ed, "tee_spot", Vector2.ZERO)
	EAGLE._put(h, "boss", MASTER, 0, {"arena": RADIUS + 13.0, "kind": ForgeFight.KIND})
	for i in 3:
		EAGLE._put(h, "cup", CUPS[i], 0, {"stage": i + 1})
		EAGLE._put(h, "rune_step", STEPS[i], 0, {"stage": i + 1})
	EAGLE._put(h, "cup", LANE_CUP, 0, {"stage": BossFight.LANE})
	for b in BELTS:
		EAGLE._put(h, WindField.BELT, b[0], b[2], {"size": b[1], "speed": ForgeFight.BELT_SPEEDS[0]})
	for g in GUARDS:
		var e := CombatRules.enemy_object({"kind": g[0], "pos": g[1], "r": posmod(int(g[2]), 360)})
		e.params["stage"] = g[3]
		if int(g[4]) > 0:
			e.params["min_players"] = g[4]
		h.objects.append(e)
	for i in ANVILS.size():
		EAGLE._put(h, "anvil", ANVILS[i], [20, 160, 200, 340, 90, 250][i], {"cover": 0.5})
	EAGLE._put(h, "hammer", CUPS[2] + Vector3(0, 0, 1.15), 0, {"size": [1.5, 0.3, 0.45], "span": 2.2, "period": 3.4, "phase": 0.0})
	EAGLE._put(h, BossFight.MEAD, MEAD, 0, {"stage": 2})
	EAGLE._put(h, BossFight.BRAZIER, BRAZIER, 0, {"stage": 3})
	# The grate across the last lane, lifted when he is freed.
	EAGLE._put(h, "gate", Vector3(6.9, 0, -18.1), 323, {"width": 1.8, "height": 1.2, "lift": 1.3, "hold": "boss"})
	h.refresh()
	return h
