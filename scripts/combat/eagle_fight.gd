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
## His attacks follow the wind, and fire on resting balls in the enemy
## phase like every attack (marked for the whole of the golfers' turn):
##   phase 1  GUST      every GUST_EVERY rounds, yellow over the downwind
##                      half of the field: a ball there slides GUST_PUSH with
##                      the wind (over an open rim: a heart, and the ball
##                      stays where it lay)
##   phase 2  GALE      every GALE_EVERY rounds, purple over the whole field
##                      but a strip of lee downwind of each standing stone
##                      (plan.blockers, the `cover` objects): the wind there
##                      is the ring's, so the lee swaps sides when it turns.
##                      A ball it catches loses a heart and is carried
##                      GALE_PUSH round the ring
##   phase 3  WINGBEAT  every SLAM_EVERY rounds, red over the whole field but
##                      gold mooring rings (plan.rings, the `gather_ring`
##                      spots): as many as there are living golfers (two for
##                      one golfer, so there is a choice), moving one spot on
##                      each wingbeat. A ring moors ONE ball: two balls
##                      resting in the same ring are both hit
## The field of an attack is plan.arena round the eye (not round the gate).
## The storm is the soft clock, so the rings never stop appearing.
##
## The great horns: phase 3's guards are rune stones (in chapter 2's themes
## they wear the "great_horn" look). One standing within HORN_REACH of a
## lane is that lane's horn (plan.eagle.horns: guard id -> lane, the nearest
## lane, one horn a lane). A lane whose horn has been knocked over is STILL
## from the start of the next round (`stilled`): never at once, so the wind
## does not change under another golfer's rolling ball. A lane without a
## horn blows to the end. A wipe stands the horns up again.
##
## His boards are WindEagle (HoleBuilder builds one for his `boss` object;
## CombatPlay._sync_eagle poses it from shown_wind and the marks).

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
## Gust: how often, and how far a ball slides with the wind (m). GUESSes.
const GUST_EVERY := 2
const GUST_PUSH := 2.0
## A mooring ring's radius (m): room for one ball and a fair target in a
## storm. GUESS.
const MOOR_RADIUS := 0.8
## A phase 3 rune stone this close to a lane's rectangle (m) is its horn.
const HORN_REACH := 2.0

## How strong the storm of phase 3 starts (1, or HARD_STORM on Hard).
var storm_start := 1.0
## Lanes (their order in the hole) stilled this round: their horns are down.
var stilled: Array = []


static func is_eagle(h: HoleData) -> bool:
	if h == null or h.clear != "boss":
		return false
	for o in h.objects:
		if String(o.type) == "boss" and String((o.get("params", {}) as Dictionary).get("kind", "")) == KIND:
			return true
	return false


## BossFight's plan plus the eagle's wind: plan.eagle = {lanes: [{c, ax,
## half, accel}] in the order of the hole's WindField, eye: Vector2, horns:
## {guard id: lane} for the great horns of phase 3}.
static func eagle_plan(h: HoleData) -> Dictionary:
	var p := BossFight.plan_from_hole(h)
	var lanes := []
	var eye := Vector2.ZERO
	var wf := WindField.from_hole(h)
	if wf:
		for l in wf.lanes:
			lanes.append({"c": l.c, "ax": l.ax, "half": l.half, "accel": l.accel})
			eye += l.c as Vector2
	if lanes.is_empty():
		p.warnings.append("No wind lanes: the eagle has no wind to turn")
		eye = Vector2(p.at.x, p.at.z)
	else:
		eye /= lanes.size()
	# Each phase 3 rune stone is the horn of the nearest lane still without one.
	var horns := {}
	var taken := {}
	for id in p.guards:
		var o: Dictionary = h.objects[int(id)]
		if int(p.guards[id]) != STAGES or String(o.type) != RUNE_STONE:
			continue
		var at := HoleBuilder.object_point(o)
		var best := -1
		var best_d := HORN_REACH
		for i in lanes.size():
			if taken.has(i):
				continue
			var q := WindField.to_lane(lanes[i], Vector2(at.x, at.z))
			var half: Vector2 = lanes[i].half
			var d := Vector2(maxf(0.0, absf(q.x) - half.x), maxf(0.0, absf(q.y) - half.y)).length()
			if d <= best_d:
				best = i
				best_d = d
		if best >= 0:
			horns[int(id)] = best
			taken[best] = true
	p["eagle"] = {"lanes": lanes, "eye": eye, "horns": horns}
	return p


func setup_boss(fight_plan: Dictionary) -> void:
	super.setup_boss(fight_plan)
	var hard := not players.is_empty() and players.all(func(p): return int(p.max_hearts) <= 1)
	storm_start = HARD_STORM if hard else 1.0
	stilled = []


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
	var n := _round()
	var away := gate_out()
	for l in e.get("lanes", []):
		var ax: Vector2 = l.ax
		var base := float(l.accel)
		var dir := ax
		var accel := base
		match kind:
			ACROSS:
				dir = across_dir()
			ROUND:
				var tangent := ring_dir(l.c)
				if tangent == Vector2.ZERO:
					tangent = ax
				# Along the lane itself when it lies round the eye, so its streaks run true.
				var along := tangent.dot(ax)
				dir = ax * signf(along) if absf(along) >= 0.5 else tangent
			OUT:
				dir = away
				accel = 0.0 if stilled.has(out.size()) else base * minf(STORM_MAX, storm_start + STORM_STEP * (n - 1))
			CALM:
				accel = 0.0
		out.append({"dir": dir, "accel": accel})
	return out


## The round of this phase the wind is set for (stage_round is 0 for a
## moment after a hit: the next phase's first wind).
func _round() -> int:
	return maxi(1, stage_round)


## Phase 1's wind this round (hole x and z, unit): to the eagle's left as he
## looks out over the field on odd rounds, to his right on even ones.
func across_dir() -> Vector2:
	var away := gate_out()
	return Vector2(away.y, -away.x) * (1.0 if _round() % 2 == 1 else -1.0)


## Phase 2's ring this round: +1 or -1, reversing every ROUND_EVERY rounds.
func ring_turn() -> float:
	return 1.0 if ((_round() - 1) / ROUND_EVERY) % 2 == 0 else -1.0


## The way the ring blows over `p` this round (hole x and z, unit; zero at
## the eye's very middle).
func ring_dir(p: Vector2) -> Vector2:
	var e: Dictionary = plan.get("eagle", {})
	var radial := p - (e.get("eye", Vector2.ZERO) as Vector2)
	if radial.length() < 0.01:
		return Vector2.ZERO
	return Vector2(-radial.y, radial.x).normalized() * ring_turn()


## The wind his own pose shows this round (hole x and z; zero in the calm):
## phase 1's wind, the ring as it blows on the side of the field away from
## the gate (where the golfers come from), the storm from the gate.
func shown_wind() -> Vector2:
	match wind_kind():
		ACROSS:
			return across_dir()
		ROUND:
			var e: Dictionary = plan.get("eagle", {})
			return ring_dir((e.get("eye", Vector2.ZERO) as Vector2) + gate_out() * 4.0)
		OUT:
			return gate_out()
	return Vector2.ZERO


## The eye, on the floor (the middle of his attacks' field).
func eye_pos() -> Vector3:
	var e: Dictionary = plan.get("eagle", {})
	var eye: Vector2 = e.get("eye", Vector2.ZERO)
	return Vector3(eye.x, boss_pos().y, eye.y)


## The lanes whose great horn lies knocked over (phase 3 only).
func _horns_down() -> Array:
	var out := []
	if stage != STAGES or defeated:
		return out
	var horns: Dictionary = (plan.get("eagle", {}) as Dictionary).get("horns", {})
	for id in horns:
		var e := enemy(int(id))
		if not e.is_empty() and not e.alive and not e.get("absent", false) and not out.has(int(horns[id])):
			out.append(int(horns[id]))
	out.sort()
	return out


## A horn knocked over this round stills its lane from the next one.
func next_round() -> void:
	if phase != PHASE_ENEMY:
		return
	super.next_round()
	var now := _horns_down()
	if now != stilled:
		stilled = now
		version += 1


func knock(enemy_id: int, by := 0) -> bool:
	if not super.knock(enemy_id, by):
		return false
	if ((plan.get("eagle", {}) as Dictionary).get("horns", {}) as Dictionary).has(enemy_id):
		news.append("A great horn falls silent")
	return true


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

## His attack for the round under way, or {} (see the class notes).
func boss_mark() -> Dictionary:
	var at := eye_pos()
	var arena := float(plan.get("arena", ARENA))
	var n := _round()
	match wind_kind():
		ACROSS:
			if n % GUST_EVERY != 0:
				return {}
			var d := across_dir()
			var dir := Vector3(d.x, 0, d.y)
			return {"enemy": BOSS_ID, "kind": "wedge", "effect": "push", "color": "yellow", "center": at,
					"radius": arena, "dir": dir, "half": 90.0, "cut": _tee_cut(), "push_dir": dir,
					"push_dist": GUST_PUSH, "target": 0, "reach": []}
		ROUND:
			if n % GALE_EVERY != 0:
				return {}
			return {"enemy": BOSS_ID, "kind": "field", "effect": "push_damage", "color": "purple", "center": at,
					"radius": arena, "cut": lee_strips() + _tee_cut(), "whirl": true, "eye": _eye_point(at), "turn": ring_turn(), "target": 0, "reach": []}
		OUT:
			if n % SLAM_EVERY != 0:
				return {}
			var cut := _tee_cut() + mooring_rings()
			slams += 1
			return {"enemy": BOSS_ID, "kind": "field", "effect": "damage", "color": "red", "center": at,
					"radius": arena, "cut": cut, "moor": true, "target": 0, "reach": []}
	return {}


## The middle of the ring wind as a floor point (the arrows drawn on the gale).
func _eye_point(at: Vector3) -> Vector3:
	var e: Vector2 = (plan.get("eagle", {}) as Dictionary).get("eye", Vector2.ZERO)
	return Vector3(e.x, at.y, e.y)


## The lee of each standing stone in this round's ring: a strip from the
## stone's middle SHADOW_LEN on downwind, as wide as the stone.
func lee_strips() -> Array:
	var out := []
	for b in plan.get("blockers", []):
		var pos: Vector3 = b.pos
		var d := ring_dir(Vector2(pos.x, pos.z))
		if d == Vector2.ZERO:
			continue
		var u := Vector3(d.x, 0, d.y)
		out.append({"kind": "strip", "a": pos, "b": pos + u * SHADOW_LEN, "width": float(b.radius) * 2,
				"center": pos + u * SHADOW_LEN / 2})
	return out


## The gold rings of the next wingbeat: one for each living golfer (two for
## a golfer alone), starting one spot further on each time.
func mooring_rings() -> Array:
	var out := []
	var spots: Array = plan.get("rings", [])
	if spots.is_empty():
		return out
	for k in mini(spots.size(), maxi(2, living().size())):
		out.append({"kind": "circle", "center": spots[(slams + k) % spots.size()], "radius": MOOR_RADIUS,
				"reach": [], "color": "gold"})
	return out


## A mooring ring holds one ball: a ring with two or more resting in it
## shelters none of them.
func enemy_phase() -> void:
	if phase == PHASE_PLAYER:
		for m in marks:
			if not m.get("moor", false):
				continue
			var kept := []
			for c in m.get("cut", []):
				var crowd := 0
				if String(c.get("color", "")) == "gold":
					for p in players:
						if is_playing(p) and in_mark(c, p.pos):
							crowd += 1
				if crowd <= 1:
					kept.append(c)
			m["cut"] = kept
	super.enemy_phase()


## The gust slides a ball with the wind; the gale carries it round the ring.
func _push(m: Dictionary, pos: Vector3) -> Dictionary:
	if m.has("push_dist") and m.has("push_dir"):
		return _slide(pos, m.push_dir, float(m.push_dist))
	if m.get("whirl", false):
		var d := ring_dir(Vector2(pos.x, pos.z))
		if d == Vector2.ZERO:
			return {"pos": pos, "dist": 0.0, "fell": false}
		return _slide(pos, Vector3(d.x, 0, d.y), GALE_PUSH)
	return super._push(m, pos)


## The sound of one of his attacks as it fires (CombatSound cue).
static func attack_cue(m: Dictionary) -> String:
	if m.has("push_dist"):
		return "gust"
	if m.get("moor", false):
		return "wingbeat"
	return "gale"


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
	d.boss["eagle"] = {"storm_start": storm_start, "stilled": stilled.duplicate()}
	return d


func _fill(d: Dictionary) -> void:
	super._fill(d)
	var e: Dictionary = (d.get("boss", {}) as Dictionary).get("eagle", {})
	storm_start = float(e.get("storm_start", 1.0))
	stilled = (e.get("stilled", []) as Array).duplicate()
