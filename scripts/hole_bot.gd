class_name HoleBot
extends Node
## Plays a hole with real physics to prove it can be finished: the generator's
## physics check (design doc, "Solvability checks"). Builds the hole and a
## ball in a private world (a SubViewport with its own World3D, so its own
## physics space), then putts shot after shot as HolePlanner suggests,
## replanning from wherever the ball really stops. Falling off costs a stroke,
## as in the game.
##
## Usage (a coroutine):  var bot := HoleBot.new(); add_child(bot)
##                       var result := await bot.play(hole, hole.par + 2)
## result: {ok, strokes, falls, reason, shots: [{from, speed, rest}]}
##
## speed_up() runs physics k times faster with the same 1/90 s step (more
## steps per frame), so the menu's check takes seconds, not a minute.

const TICKS := 90
## Longest a single shot may take to settle (game seconds).
const SHOT_TIMEOUT := 25.0

var _world: Node3D


## Run physics `k` times faster than real time without changing the step
## size. Returns the old settings for restore().
static func speed_up(k: int) -> Dictionary:
	var old := {"ticks": Engine.physics_ticks_per_second, "scale": Engine.time_scale,
			"steps": Engine.max_physics_steps_per_frame}
	Engine.physics_ticks_per_second = TICKS * k
	Engine.time_scale = k
	Engine.max_physics_steps_per_frame = maxi(8, k * 3)
	return old


static func restore(old: Dictionary) -> void:
	Engine.physics_ticks_per_second = old.ticks
	Engine.time_scale = old.scale
	Engine.max_physics_steps_per_frame = old.steps


func play(hole: HoleData, max_strokes: int) -> Dictionary:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(4, 4)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	_world = Node3D.new()
	vp.add_child(_world)
	var built := HoleBuilder.build(hole, _world, HoleTheme.get_theme(hole.theme))
	for seal in built.get("seals", []):
		(seal as Node).free()   # the bot never knocks enemies: it checks the way to the cup as if open
	var ball := GolfBall.new()
	_world.add_child(ball)
	ball.out_of_bounds_y = hole.min_floor_y() - 2.0
	ball.cups = built.cups
	ball.pipes = built.pipes
	ball.snow = built.snow
	ball.wind = built.wind
	ball.place(hole.tee)
	var state := {"holed": false, "falls": 0, "stuck": false}
	(built.cup_sensor as Area3D).body_entered.connect(func(b): if b == ball: state.holed = true)
	ball.fell_out.connect(func(): state.falls += 1)
	ball.got_stuck.connect(func(): state.stuck = true)
	var planner := HolePlanner.new(hole)
	var result := {"ok": false, "strokes": 0, "falls": 0, "reason": "", "shots": []}
	for i in 6:
		await get_tree().physics_frame
	while not state.holed:
		if result.strokes >= max_strokes:
			result.reason = "out of strokes"
			break
		var at: Vector3 = ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
		var shot := planner.next_shot(at)
		if shot.is_empty():
			result.reason = "no shot from %s" % at.snapped(Vector3.ONE * 0.01)
			break
		await _wait_for_hammers(at, shot)
		var falls_before: int = state.falls
		ball.putt(shot.dir, shot.speed)
		result.strokes += 1
		var t := 0.0
		while not ball.at_rest and not state.holed and t < SHOT_TIMEOUT:
			await get_tree().physics_frame
			t += 1.0 / TICKS
		if t >= SHOT_TIMEOUT:
			result.reason = "ball never stopped"
			break
		if state.stuck:
			result.reason = "ball got stuck near %s" % ball.global_position.snapped(Vector3.ONE * 0.01)
			break
		if state.falls > falls_before:
			result.strokes += 1
			planner.ban(at, shot.target)
		result.shots.append({"from": at, "speed": shot.speed, "target": shot.target,
				"rest": ball.global_position - Vector3(0, GolfBall.RADIUS, 0), "fell": state.falls > falls_before})
	result.falls = state.falls
	result.ok = state.holed and result.strokes <= max_strokes
	vp.queue_free()
	return result


## Longest the bot stands over a putt for the hammers (s of play).
const PATIENCE := 9.0

## Trip hammers are there to be timed (the planner aims under them, as
## through a gate): hold the putt until every hammer on its line will be up
## as the ball goes by, reckoned on flat felt.
func _wait_for_hammers(at: Vector3, shot: Dictionary) -> void:
	var dir := Vector2(shot.dir.x, shot.dir.z).normalized()
	var far := BallPhysics.roll_distance(float(shot.speed))
	var passes: Array = []   # [hammer, time it is reached, time it is left]
	for m in _world.find_children("*", "MovingPart", true, false):
		var part := m as MovingPart
		if part.kind != "hammer":
			continue
		var to := Vector2(part.home.origin.x - at.x, part.home.origin.z - at.z)
		var s := to.dot(dir)
		var half := float((part.params.size as Array)[0]) / 2.0
		if s < -0.3 or s - 0.35 > far or absf(to.dot(Vector2(-dir.y, dir.x))) > half + 0.15:
			continue
		passes.append([part, _time_to(float(shot.speed), s - 0.35), _time_to(float(shot.speed), s + 0.35)])
	if passes.is_empty():
		return
	for i in int(PATIENCE * TICKS):
		var t := MovingPart.now()
		if passes.all(func(p: Array) -> bool:
			for k in 6:
				if (p[0] as MovingPart).offset_at(t + lerpf(p[1], p[2], k / 5.0)).y < 0.1:
					return false
			return true):
			return
		await get_tree().physics_frame


## When a ball putted at `speed` on flat felt has rolled `d` metres (when it
## stops, if it never does).
static func _time_to(speed: float, d: float) -> float:
	var t := 0.0
	var v := speed
	while d > 0.0 and v > 0.05:
		d -= v * 0.02
		v -= BallPhysics.felt_decel(v) * 0.02
		t += 0.02
	return t
