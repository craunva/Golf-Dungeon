class_name CombatReferee
extends Node
## Runs a combat hole's CombatRules over time: takes stroke reports, starts
## the enemy phase once every ball is at rest, holds it long enough for
## everyone to see the zones fire, then starts the next round. Also runs the
## last-golfer timer (doc: a timer only starts when one golfer is left who
## has not shot; never in solo).
##
## The host's NetSession owns one in a match; CombatPlay owns one in solo. It
## emits `changed` after every change; the owner sends that state out.

signal changed(state: Dictionary)

## How long the enemy phase is shown before the next round (seconds).
static var enemy_phase_time := 1.1
## The last golfer's time to take their stroke (doc: about 30 s).
static var last_golfer_time := 30.0
## Short pause after the last ball stops before the enemy phase.
static var settle_time := 0.4
## A connected run's later holes start while the party is still walking over
## (2026-12-03: a slow walker got the 30 s last-golfer timer the moment the
## others had putted). A golfer who has not reached their ball yet gets this
## long to walk over instead; once they arrive the normal timer starts fresh.
static var walk_grace := 90.0

var rules: CombatRules
var _enemy_t := -1.0
var _settle_t := -1.0
var _timer_id := 0
var _timer_left := -1.0
## Golfers whose stroke is under way this phase (shot started, not reported).
var _rolling := {}
## Golfers still walking to this hole (id -> true); see walk_grace.
var away := {}
## The running timer is the walk-over allowance, not the stroke timer.
var _timer_walk := false


## Enemies and the clear condition come from the hole (`enemies` overrides
## them, for tests). Balls start at the tee, or `start` (the workshop's
## "play from here"). `walk_in`: the golfers are walking over from the last
## hole (a connected run) and each reports `arrived` at their ball.
func setup(entries: Array, h: HoleData, hearts := CombatRules.DEFAULT_HEARTS, enemies: Variant = null,
		start := Vector3.INF, walk_in := false) -> void:
	var boss := h.clear == "boss"
	var prank := boss and PrankFight.is_prank(h)
	var eagle := boss and not prank and EagleFight.is_eagle(h)
	var forge := boss and not prank and ForgeFight.is_forge(h)
	if prank:
		rules = PrankFight.new()
	elif eagle:
		rules = EagleFight.new()
	elif forge:
		rules = ForgeFight.new()
	else:
		rules = BossFight.new() if boss else CombatRules.new()
	var list: Array = CombatRules.enemies_from_hole(h) if enemies == null else enemies
	rules.setup(entries, h.tee if start == Vector3.INF else start, h.cup, h.par, list, hearts, CombatRules.clear_from_hole(h),
			CombatRules.items_from_hole(h), CombatRules.spots_from_hole(h))
	if boss:
		(rules as BossFight).setup_boss(PrankFight.prank_plan(h) if prank
				else (EagleFight.eagle_plan(h) if eagle
				else (ForgeFight.forge_plan(h) if forge else BossFight.plan_from_hole(h))))
	_enemy_t = -1.0
	_settle_t = -1.0
	_timer_left = -1.0
	_timer_walk = false
	_rolling.clear()
	away.clear()
	if walk_in:
		for e in entries:
			away[int(e.id)] = true


func start() -> void:
	rules.start()
	_emit()


func state() -> Dictionary:
	var d := rules.to_dict()
	d["timer_id"] = _timer_id if _timer_left >= 0.0 else 0
	d["timer"] = _timer_left
	d["timer_walk"] = _timer_walk and _timer_left >= 0.0
	return d


## Golfer `id` has reached their ball on this hole (or putted). If the walk
## allowance was running for them, the normal stroke timer starts fresh.
func arrived(id: int) -> void:
	if not away.has(id):
		return
	away.erase(id)
	if _timer_left >= 0.0 and _timer_id == id and _timer_walk:
		_timer_left = -1.0
		_update_timer()
		_emit()


## A golfer hit their ball (stops the last-golfer timer if it was theirs).
## `round_no`: the round they hit it in. A putt that crossed with the end of
## their time belongs to the round before: taken for one of this round, it
## held the timer for a stroke that never came in, and everyone waited.
func shot_started(id: int, round_no := -1) -> void:
	if not rules.can_shoot(id) or (round_no >= 0 and round_no != rules.round):
		return
	away.erase(id)
	_rolling[id] = true
	if _timer_id == id and _timer_left >= 0.0:
		_timer_left = -1.0
		_emit()


func shot_done(id: int, round_no: int, pos: Vector3, holed: bool, falls := 0, knocked: Array = [], trapped := 0) -> bool:
	if not rules.shot_done(id, round_no, pos, holed, falls, knocked, trapped):
		return false
	_rolling.erase(id)
	_after_change()
	return true


## A golfer's stroke was void (their ball got stuck and went back): they
## shoot again this round.
func shot_void(id: int, round_no: int, falls := 0, knocked: Array = [], trapped := 0) -> bool:
	if not rules.shot_void(id, round_no, falls, knocked, trapped):
		return false
	_rolling.erase(id)
	_after_change()
	return true


## Late join (see CombatRules.add_player).
func add_player(e: Dictionary) -> void:
	if rules.add_player(e):
		_after_change()


## Rejoin: golfer `old_id` is back as `new_id` (see CombatRules.rejoin_player).
func rejoin_player(old_id: int, new_id: int) -> void:
	_rolling.erase(old_id)
	if away.has(old_id):
		away.erase(old_id)
		away[new_id] = true
	if rules.rejoin_player(old_id, new_id):
		_after_change()


func remove_player(id: int) -> void:
	_rolling.erase(id)
	if rules.remove_player(id):
		_after_change()


func _after_change() -> void:
	if rules.all_shot() and rules.marks.is_empty():
		# Nothing marked (no enemies standing): no enemy phase to wait for,
		# the next round starts at once, like plain minigolf.
		_timer_left = -1.0
		rules.enemy_phase()
		rules.next_round()
		_rolling.clear()
		_update_timer()
	elif rules.all_shot():
		_settle_t = 0.0
		_timer_left = -1.0
	else:
		_update_timer()
	_emit()


func _update_timer() -> void:
	var left := rules.waiting_on()
	var playing := 0
	for p in rules.players:
		if rules.is_playing(p):
			playing += 1
	if left.size() == 1 and playing > 1 and _rolling.is_empty():
		var walking := away.has(left[0])
		if _timer_left < 0.0 or _timer_id != left[0] or _timer_walk != walking:
			_timer_id = left[0]
			_timer_walk = walking
			_timer_left = walk_grace if walking else last_golfer_time
	else:
		_timer_left = -1.0


func _process(delta: float) -> void:
	if rules == null:
		return
	if _settle_t >= 0.0:
		_settle_t += delta
		if _settle_t >= settle_time:
			_settle_t = -1.0
			if rules.all_shot():
				rules.enemy_phase()
				_enemy_t = 0.0
				_emit()
	elif _enemy_t >= 0.0:
		_enemy_t += delta
		if _enemy_t >= enemy_phase_time:
			_enemy_t = -1.0
			rules.next_round()
			_rolling.clear()
			if rules.all_shot():
				_settle_t = 0.0   # e.g. everyone left is a revived golfer sitting out
			else:
				_update_timer()
			_emit()
	elif _timer_left >= 0.0:
		_timer_left -= delta
		if _timer_left <= 0.0:
			_timer_left = -1.0
			if rules.time_out(_timer_id):
				_after_change()


func _emit() -> void:
	changed.emit(state())
