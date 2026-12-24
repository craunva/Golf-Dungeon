class_name ForgeFight
extends BossFight
## Chapter 5's boss: the Forge-Master at his great anvil (2026-12-24, Claude's
## first design while Casey was out; every number is a GUESS).
##
## The rules are BossFight's (three sealed rune cups, each holed by every
## living golfer for a hit; no par; a wipe starts the fight over). What is
## his own is the BELTS: the conveyor belts of his floor (`belt` objects) are
## laid in a ring, and he throws the levers at the start of every round, so
## they run one way round on odd rounds and the other on even, faster in each
## phase (BELT_SPEEDS). They are set before the golfers' turn and hold
## through it, the same for everyone; no ball rests on a belt, so turning
## them moves nobody's lie. Once he is freed they stand still.
##
## His attacks, marked for the whole of the golfers' turn and fired on
## resting balls:
##   phase 1  BLOW     every round, red: he strikes the anvil and the shock
##                     runs out over the floor in a wedge, to his left, his
##                     right, then straight ahead (narrower)
##   phase 2  BELLOWS  every GALE_EVERY rounds, purple over the whole floor
##                     but the shelter behind each standing anvil (the
##                     `cover` objects): a heart, and the ball is blown away
##                     from him
##   phase 3  POUR     every POUR_EVERY rounds, red: molten metal is poured
##                     over the middle of the floor (inside MIDDLE), the next
##                     time all round the rim, in turn; after `enrage_after`
##                     rounds he pours every round
##
## The hole (HoleData, clear "boss") is his when its `boss` object has
## params.kind "forge". His board is ForgeMaster.

const KIND := "forge"
## The belts' speed in each phase (m/s).
const BELT_SPEEDS := [0.7, 0.9, 1.1]
## Phase 1's wedges: [degrees off straight ahead, half its width].
const BLOWS := [[WEDGE_AIM, WEDGE_HALF], [-WEDGE_AIM, WEDGE_HALF], [0, 16.0]]
const POUR_EVERY := 2
## The pour's middle: this share of the floor's own radius.
const MIDDLE := 0.56


static func is_forge(h: HoleData) -> bool:
	if h == null or h.clear != "boss":
		return false
	for o in h.objects:
		if String(o.type) == "boss" and String((o.get("params", {}) as Dictionary).get("kind", "")) == KIND:
			return true
	return false


## BossFight's plan plus plan.forge = {belts: [the way each was laid (hole x
## and z)] in the order of the hole's WindField, eye: the middle of the
## floor, radius: how far its rim is from there}.
static func forge_plan(h: HoleData) -> Dictionary:
	var p := BossFight.plan_from_hole(h)
	p.warnings = (p.warnings as Array).filter(func(w): return not String(w).contains("gather ring"))
	var ways := []
	var eye := Vector2.ZERO
	var wf := WindField.from_hole(h)
	if wf:
		for b in wf.belts:
			ways.append(b.ax)
			eye += b.c as Vector2
	if ways.is_empty():
		p.warnings.append("No belts: the Forge-Master has no levers to throw")
		eye = Vector2(p.at.x, p.at.z)
	else:
		eye /= ways.size()
	# (His arena reaches from the anvil over the middle to the far rim.)
	var radius := maxf(3.0, float(p.arena) - eye.distance_to(Vector2(p.at.x, p.at.z)))
	p["forge"] = {"belts": ways, "eye": eye, "radius": radius}
	return p


# ------------------------------------------------------------------ belts

## The ring this round: +1 the way the belts were laid, -1 the other, 0 still.
func belt_turn() -> int:
	if defeated or stage > STAGES:
		return 0
	return 1 if maxi(1, stage_round) % 2 == 1 else -1


func belt_speed() -> float:
	return 0.0 if belt_turn() == 0 else float(BELT_SPEEDS[clampi(stage, 1, STAGES) - 1])


## Set the hole's belts as they run this round (CombatPlay, on the host and
## on every guest, whenever the fight's state changes).
func apply_belts(field: WindField) -> void:
	if field == null:
		return
	var ways: Array = (plan.get("forge", {}) as Dictionary).get("belts", [])
	var turn := belt_turn()
	var speed := belt_speed()
	for i in mini(ways.size(), field.belts.size()):
		var dir: Vector2 = (ways[i] as Vector2) * (-1.0 if turn < 0 else 1.0)
		var b: Dictionary = field.belts[i]
		if (b.dir as Vector2).distance_to(dir) < 0.001 and absf(float(b.speed) - speed) < 0.001:
			continue
		field.set_belt(i, dir, speed)


# ---------------------------------------------------------------- attacks

## The middle of the floor.
func eye_pos() -> Vector3:
	var e: Vector2 = (plan.get("forge", {}) as Dictionary).get("eye", Vector2.ZERO)
	return Vector3(e.x, boss_pos().y, e.y)


func boss_mark() -> Dictionary:
	var at := boss_pos()
	var arena := float(plan.get("arena", ARENA))
	var n := maxi(1, stage_round)
	match stage:
		1:
			var blow: Array = BLOWS[(n - 1) % BLOWS.size()]
			return {"enemy": BOSS_ID, "kind": "wedge", "effect": "damage", "color": "red", "center": at, "radius": arena,
					"dir": facing(int(plan.get("r", 0)) + int(blow[0])), "half": float(blow[1]), "cut": _tee_cut(),
					"blow": true, "target": 0, "reach": []}
		2:
			if n % GALE_EVERY != 0:
				return {}
			return {"enemy": BOSS_ID, "kind": "field", "effect": "push_damage", "color": "purple", "center": at,
					"radius": arena, "cut": cover_shadows() + _tee_cut(), "push_from": at, "target": 0, "reach": []}
		3:
			if n % POUR_EVERY != 0 and n <= enrage_after:
				return {}
			var eye := eye_pos()
			var radius := float((plan.get("forge", {}) as Dictionary).get("radius", 10.0))
			var middle := {"kind": "circle", "center": eye, "radius": radius * MIDDLE, "reach": []}
			var first := slams % 2 == 0
			slams += 1
			if first:
				middle.merge({"enemy": BOSS_ID, "effect": "damage", "color": "red", "pour": true, "target": 0})
				return middle
			return {"enemy": BOSS_ID, "kind": "field", "effect": "damage", "color": "red", "center": eye,
					"radius": radius + 0.5, "cut": _tee_cut() + [middle], "pour": true, "target": 0, "reach": []}
	return {}


## The sound of one of his attacks as it fires (CombatSound cue).
static func attack_cue(m: Dictionary) -> String:
	if m.get("blow", false):
		return "anvil"
	return "pour" if m.get("pour", false) else "gale"


# ------------------------------------------------------------------- news

func boss_title() -> String:
	return "Forge-Master"


func _wipe_news() -> void:
	news.append("Everyone is down: the hammer falls again, and the fight starts over")


func _hit_news() -> void:
	if defeated:
		news.append("The mask is off: the Forge-Master is free")
		return
	news.append("A hit! A piece of the Forge-Master's mask breaks away (%d of %d)" % [hits_landed, STAGES])
	news.append("He works the bellows, and the belts run faster" if stage == 2 else "He tips the ladle: keep off the marked ground")


# ---------------------------------------------------------------- copies

func to_dict() -> Dictionary:
	var d := super.to_dict()
	d.boss["forge"] = true
	return d
