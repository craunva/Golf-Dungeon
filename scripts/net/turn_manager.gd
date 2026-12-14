class_name TurnManager
extends RefCounted
## The rules of a multiplayer hole: who is playing, whose turn it is, strokes,
## where every ball lies, when the hole is over. Plain data and no networking,
## so it is easy to test and the host can run it as the referee.
##
## Only the host changes it (NetSession calls shot_done / remove_player there)
## and then sends `to_dict()` to everyone; the others keep a read-only copy made
## with `from_dict()`.
##
## Built to grow: `phase` is a string so combat can add its own phases (for
## example an enemy phase after each round) between "play" and "finished", and
## `round_ended` style hooks can hang off `round` (which goes up every time
## the rotation wraps round to the first player still playing).

const PHASE_WAITING := "waiting"     # match set up, players still loading the hole
const PHASE_PLAY := "play"
const PHASE_FINISHED := "finished"

## Who plays next.
## FARTHEST: golf rules, the ball farthest from the cup (ties: join order).
## ROTATION: everyone in join order, one stroke each.
enum Order { FARTHEST, ROTATION }

## Strokes over par at which a ball is picked up (design doc: par + 3).
const PICK_UP_OVER_PAR := 3

## One entry per player in join order:
## {id, name, strokes, pos (floor point under the ball), holed, picked_up, gone}
var players: Array[Dictionary] = []
var current := 0          # peer id whose turn it is (0 = nobody)
var phase := PHASE_WAITING
## Goes up by one every turn. A shooter's report quotes it, so a late report
## from an earlier turn (or a duplicate) is ignored.
var shot := 0
var round := 1
var order := Order.FARTHEST
var cup := Vector3.ZERO
var par := 3


func setup(entries: Array, tee: Vector3, cup_pos: Vector3, hole_par: int, order_mode := Order.FARTHEST) -> void:
	players.clear()
	for e in entries:
		players.append({"id": int(e.id), "name": String(e.name), "strokes": 0, "pos": tee,
				"holed": false, "picked_up": false, "gone": false})
	cup = cup_pos
	par = hole_par
	order = order_mode
	phase = PHASE_WAITING
	current = 0
	shot = 0
	round = 1


## Everyone has the hole loaded: the first player tees off.
func start() -> void:
	phase = PHASE_PLAY
	_begin_turn(_first_playing())


func stroke_limit() -> int:
	return par + PICK_UP_OVER_PAR


func player(id: int) -> Dictionary:
	for p in players:
		if p.id == id:
			return p
	return {}


func is_turn(id: int) -> bool:
	return phase == PHASE_PLAY and current == id


func is_playing(p: Dictionary) -> bool:
	return not (p.holed or p.picked_up or p.gone)


## The shooter's report at the end of a stroke. Applies it and moves the turn
## on. Returns false (and changes nothing) when it is not that player's turn
## or the shot number is stale.
func shot_done(id: int, shot_no: int, pos: Vector3, holed: bool, penalties: int) -> bool:
	if not is_turn(id) or shot_no != shot:
		return false
	var p := player(id)
	p.strokes += maxi(0, 1 + penalties)   # -1: a stuck ball's stroke, refunded
	p.pos = pos
	if holed:
		p.holed = true
		p.pos = cup
	elif p.strokes >= stroke_limit():
		p.picked_up = true
		p.strokes = stroke_limit()
	_advance()
	return true


## A player left. Returns true when that changed anything; if it was their
## turn, the turn moves on.
func remove_player(id: int) -> bool:
	var p := player(id)
	if p.is_empty() or p.gone:
		return false
	p.gone = true
	if phase == PHASE_PLAY and current == id:
		_advance()
	elif phase == PHASE_PLAY and _first_playing() == 0:
		_finish()
	return true


func is_finished() -> bool:
	return phase == PHASE_FINISHED


## Who would play next from the current state (0 = nobody left).
func next_player() -> int:
	var playing: Array[Dictionary] = []
	for p in players:
		if is_playing(p):
			playing.append(p)
	if playing.is_empty():
		return 0
	if order == Order.FARTHEST:
		var best: Dictionary = playing[0]
		var best_d := _flat_distance(best.pos)
		for p in playing:
			var d := _flat_distance(p.pos)
			if d > best_d + 0.001:
				best = p
				best_d = d
		return best.id
	# Rotation: the next player after the current one still playing.
	var idx := _index_of(current)
	for k in range(1, players.size() + 1):
		var p: Dictionary = players[(idx + k) % players.size()]
		if is_playing(p):
			return p.id
	return 0


func _advance() -> void:
	var nxt := next_player()
	if nxt == 0:
		_finish()
		return
	if order == Order.ROTATION and _index_of(nxt) <= _index_of(current):
		round += 1
	_begin_turn(nxt)


func _begin_turn(id: int) -> void:
	if id == 0:
		_finish()
		return
	current = id
	shot += 1


func _finish() -> void:
	if phase == PHASE_FINISHED:
		return
	phase = PHASE_FINISHED
	current = 0
	shot += 1   # a new state everyone reacts to, like a new turn


func _first_playing() -> int:
	if order == Order.FARTHEST:
		return next_player()
	for p in players:
		if is_playing(p):
			return p.id
	return 0


func _index_of(id: int) -> int:
	for i in players.size():
		if players[i].id == id:
			return i
	return -1


func _flat_distance(pos: Vector3) -> float:
	return Vector2(pos.x - cup.x, pos.z - cup.z).length()


## Final or running score lines, in join order: [{name, strokes, holed, picked_up, gone, over_par}]
func scoreboard() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in players:
		out.append({"id": p.id, "name": p.name, "strokes": p.strokes, "holed": p.holed,
				"picked_up": p.picked_up, "gone": p.gone, "over_par": p.strokes - par})
	return out


func to_dict() -> Dictionary:
	return {"players": players.duplicate(true), "current": current, "phase": phase, "shot": shot,
			"round": round, "order": order, "cup": cup, "par": par}


static func from_dict(d: Dictionary) -> TurnManager:
	var t := TurnManager.new()
	for p in d.get("players", []):
		t.players.append((p as Dictionary).duplicate(true))
	t.current = int(d.get("current", 0))
	t.phase = String(d.get("phase", PHASE_WAITING))
	t.shot = int(d.get("shot", 0))
	t.round = int(d.get("round", 1))
	t.order = int(d.get("order", Order.FARTHEST)) as Order
	t.cup = d.get("cup", Vector3.ZERO)
	t.par = int(d.get("par", 3))
	return t
