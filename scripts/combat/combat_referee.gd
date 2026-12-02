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

var rules: CombatRules
var _enemy_t := -1.0
var _settle_t := -1.0
var _timer_id := 0
var _timer_left := -1.0
## Golfers whose stroke is under way this phase (shot started, not reported).
var _rolling := {}


## Enemies and the clear condition come from the hole (`enemies` overrides
## them, for tests). Balls start at the tee, or `start` (the workshop's
## "play from here").
func setup(entries: Array, h: HoleData, hearts := CombatRules.DEFAULT_HEARTS, enemies: Variant = null,
		start := Vector3.INF) -> void:
	rules = CombatRules.new()
	var list: Array = CombatRules.enemies_from_hole(h) if enemies == null else enemies
	rules.setup(entries, h.tee if start == Vector3.INF else start, h.cup, h.par, list, hearts, CombatRules.clear_from_hole(h),
			CombatRules.items_from_hole(h), CombatRules.spots_from_hole(h))
	_enemy_t = -1.0
	_settle_t = -1.0
	_timer_left = -1.0
	_rolling.clear()


func start() -> void:
	rules.start()
	_emit()


func state() -> Dictionary:
	var d := rules.to_dict()
	d["timer_id"] = _timer_id if _timer_left >= 0.0 else 0
	d["timer"] = _timer_left
	return d


## A golfer hit their ball (stops the last-golfer timer if it was theirs).
func shot_started(id: int) -> void:
	if not rules.can_shoot(id):
		return
	_rolling[id] = true
	if _timer_id == id and _timer_left >= 0.0:
		_timer_left = -1.0
		_emit()


func shot_done(id: int, round_no: int, pos: Vector3, holed: bool, falls := 0, knocked: Array = []) -> bool:
	if not rules.shot_done(id, round_no, pos, holed, falls, knocked):
		return false
	_rolling.erase(id)
	_after_change()
	return true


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
		if _timer_left < 0.0 or _timer_id != left[0]:
			_timer_id = left[0]
			_timer_left = last_golfer_time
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
