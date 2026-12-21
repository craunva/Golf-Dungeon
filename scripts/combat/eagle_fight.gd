class_name EagleFight
extends BossFight
## Chapter 2's boss: Hræsvelgr the Wind-Eagle, who controls the wind on an
## open field (Casey, 2026-12-18). The fight follows the design doc "Chapter
## 2 boss: Hræsvelgr the Wind-Eagle" (2026-12-21): Claude's proposal, built
## on its recommended answers while Casey's are pending.
##
## The rules are BossFight's (three sealed rune cups, each holed by every
## living golfer for a hit; no par; a wipe starts the fight over). What is
## the eagle's own is the WIND: the field's marked wind lanes (`wind`
## objects) are his, and he turns them at the start of every round. The wind
## is set before the golfers' turn and holds through it, so a putt is never
## turned in mid-roll, and it is the same for every golfer.
##   phase 1  ACROSS  every lane blows across the field, one way on odd
##                    rounds and the other on even
##   phase 2  ROUND   the lanes blow round the calm eye in a ring, which
##                    reverses every ROUND_EVERY rounds
##   phase 3  OUT     he stands in the gateway and every lane blows out from
##                    the gate, STORM_STEP stronger each round up to
##                    STORM_MAX times the lane's own strength (the soft
##                    clock; on Hard it starts HARD_STORM times as strong)
##   after    CALM    he is freed: the lanes fall still for the last cup
## "Across" and "out" are measured from the gate (the `boss` object) to the
## eye (the middle of the lanes), so the field can be turned any way.
##
## The hole (HoleData, clear "boss") is the eagle's when its `boss` object
## has params.kind "eagle". Its wind lanes should have horn: false (the wind
## comes from him, and a lane's horn would stand at the wrong end once the
## lane turns).
##
## Not here yet (the doc's build steps 2 to 4): his attacks that follow the
## wind, the great horns of phase 3 and his boards. Until then he marks
## nothing.

const KIND := "eagle"
const ACROSS := "across"
const ROUND := "round"
const OUT := "out"
const CALM := "calm"
## The ring of phase 2 reverses every this many rounds.
const ROUND_EVERY := 2
## Phase 3: the storm grows this much of a lane's own strength each round, up
## to STORM_MAX times it. GUESSes.
const STORM_STEP := 0.15
const STORM_MAX := 2.0
## On Hard the storm starts this many times a lane's own strength.
const HARD_STORM := 4.0 / 3.0

## How strong the storm of phase 3 starts (1, or HARD_STORM on Hard).
var storm_start := 1.0


static func is_eagle(h: HoleData) -> bool:
	if h == null or h.clear != "boss":
		return false
	for o in h.objects:
		if String(o.type) == "boss" and String((o.get("params", {}) as Dictionary).get("kind", "")) == KIND:
			return true
	return false


## BossFight's plan plus the eagle's wind: plan.eagle = {lanes: [{c, ax,
## accel}] in the order of the hole's WindField, eye: Vector2}.
static func eagle_plan(h: HoleData) -> Dictionary:
	var p := BossFight.plan_from_hole(h)
	var lanes := []
	var eye := Vector2.ZERO
	var wf := WindField.from_hole(h)
	if wf:
		for l in wf.lanes:
			lanes.append({"c": l.c, "ax": l.ax, "accel": l.accel})
			eye += l.c as Vector2
	if lanes.is_empty():
		p.warnings.append("No wind lanes: the eagle has no wind to turn")
		eye = Vector2(p.at.x, p.at.z)
	else:
		eye /= lanes.size()
	p["eagle"] = {"lanes": lanes, "eye": eye}
	return p


func setup_boss(fight_plan: Dictionary) -> void:
	super.setup_boss(fight_plan)
	var hard := not players.is_empty() and players.all(func(p): return int(p.max_hearts) <= 1)
	storm_start = HARD_STORM if hard else 1.0


# ------------------------------------------------------------------- wind

## The wind's pattern in the phase under way.
func wind_kind() -> String:
	if defeated or stage > STAGES:
		return CALM
	return [ACROSS, ROUND, OUT][clampi(stage, 1, STAGES) - 1]


## The way out from the gate over the field (hole x and z, unit).
func gate_out() -> Vector2:
	var e: Dictionary = plan.get("eagle", {})
	var eye: Vector2 = e.get("eye", Vector2.ZERO)
	var at := boss_pos()
	var d := eye - Vector2(at.x, at.z)
	if d.length() < 0.01:
		var f := boss_facing()
		d = Vector2(f.x, f.z)
	return d.normalized()


## The wind of each lane for the round under way: [{dir: Vector2 (hole x and
## z, unit), accel (m/s^2; 0 = still)}], in the order of the hole's lanes.
## It depends only on the phase, the round in it and the plan, so the host
## and every guest have the same wind.
func wind_now() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var e: Dictionary = plan.get("eagle", {})
	var eye: Vector2 = e.get("eye", Vector2.ZERO)
	var kind := wind_kind()
	var n := maxi(1, stage_round)   # 0 for a moment after a hit: the next phase's first wind
	var away := gate_out()
	for l in e.get("lanes", []):
		var ax: Vector2 = l.ax
		var base := float(l.accel)
		var dir := ax
		var accel := base
		match kind:
			ACROSS:
				# To the eagle's left as he looks out over the field, then to his right.
				dir = Vector2(away.y, -away.x) * (1.0 if n % 2 == 1 else -1.0)
			ROUND:
				var radial := (l.c as Vector2) - eye
				var turn := 1.0 if ((n - 1) / ROUND_EVERY) % 2 == 0 else -1.0
				var tangent := (Vector2(-radial.y, radial.x).normalized() if radial.length() > 0.01 else ax) * turn
				# Along the lane itself when it lies round the eye, so its streaks run true.
				var along := tangent.dot(ax)
				dir = ax * signf(along) if absf(along) >= 0.5 else tangent
			OUT:
				dir = away
				accel = base * minf(STORM_MAX, storm_start + STORM_STEP * (n - 1))
			CALM:
				accel = 0.0
		out.append({"dir": dir, "accel": accel})
	return out


## Turn the hole's lanes to the wind of this round (CombatPlay, on the host
## and on every guest, whenever the fight's state changes). Lanes that
## already blow that way are left alone.
func apply_wind(field: WindField) -> void:
	if field == null:
		return
	var now := wind_now()
	for i in mini(now.size(), field.lanes.size()):
		var lane: Dictionary = field.lanes[i]
		var dir: Vector2 = now[i].dir
		var accel := float(now[i].accel)
		if (lane.dir as Vector2).distance_to(dir) < 0.001 and absf(float(lane.accel) - accel) < 0.001:
			continue
		field.set_wind(i, dir, accel)


# ---------------------------------------------------------------- attacks

## His attacks follow the wind: the doc's build step 2. Nothing yet.
func boss_mark() -> Dictionary:
	return {}


# ------------------------------------------------------------------- news

func boss_title() -> String:
	return "Wind-Eagle"


func _wipe_news() -> void:
	news.append("Everyone is down: the wind howls, and the fight starts over")


func _hit_news() -> void:
	if defeated:
		news.append("The Wind-Eagle is free: the wind falls still")
		return
	news.append("A hit! The Wind-Eagle reels (%d of %d)" % [hits_landed, STAGES])
	news.append("He drops to the gateway: the storm blows from the gate" if stage == STAGES else "The wind turns")


# ---------------------------------------------------------------- copies

func to_dict() -> Dictionary:
	var d := super.to_dict()
	d.boss["eagle"] = {"storm_start": storm_start}
	return d


func _fill(d: Dictionary) -> void:
	super._fill(d)
	var e: Dictionary = (d.get("boss", {}) as Dictionary).get("eagle", {})
	storm_start = float(e.get("storm_start", 1.0))
