class_name GolfBall
extends RigidBody3D
## The golf ball. Real-world size and mass so it feels right in VR.
## Rolling resistance is faked with damping, plus a hard stop when it is slow.

signal came_to_rest
signal fell_out
## The ball's centre crossed the cup rim too fast and it lipped out or skimmed
## over (the desktop camera slows down for it).
signal lipped_out
## The ball could not settle (wedged, creeping along a rail on a slope) for
## BallPhysics.STUCK_TIME and was put back where it was hit from. The stroke
## does not count; came_to_rest follows.
signal got_stuck
## The ball bounced off a wall, rail or other upright surface; `speed` is
## about how fast it was going into it (m/s). Sounds only (GameSound).
signal bounced(speed: float)
## The ball came down onto the floor after a flight (a hop off a kicker, a
## drop); `speed` is how fast it hit (m/s). Sounds only.
signal landed(speed: float)

const RADIUS := HoleBuilder.BALL_RADIUS
const MAX_PUTT_SPEED := BallPhysics.MAX_PUTT_SPEED
const REST_SPEED := 0.03             # below this the ball counts as stopped
const REST_TIME := BallPhysics.REST_TIME   # for this long
const SOLID_MASK := 1                # floors, rails and blocks
## Sideways velocity change in one step (m/s) that counts as a bounce for
## sounds (a 0.2 m/s tap into a wall changes it by about 0.33).
const BOUNCE_SOUND_DV := 0.3
## Rolling resistance as a constant deceleration (m/s^2). Lower = faster green.
## Default and the other ball numbers live in ball_physics.gd.
@export var roll_resistance := BallPhysics.ROLL_DECEL
## Kill zone height; main.gd sets it from the hole (2 m below the lowest floor).
var out_of_bounds_y := -2.0
## Traps in the floor (HoleBuilder.build "traps": spike pits, the prank
## presents' pits): [{pos (rim centre), turn, half}]. Falling into one costs a
## heart as well as the stroke; any other fall only the stroke (Casey, 2026-12-26).
var traps: Array[Dictionary] = []
## Set just before `fell_out`: that fall was into a trap.
var fell_in_trap := false
var _in_trap := false
## How far below its rim a trap still counts as the thing the ball fell into.
const TRAP_DEPTH := 0.6

## Cup centres (at floor level); main.gd sets them from the hole.
var cups: Array[Vector3] = []
## Fresh snow on this hole (HoleBuilder.build "snow"), or null: the ball is
## slowed where its front pushes into fresh snow and packs a track as it rolls.
var snow: SnowField = null
var _snow_fresh := 0.0
## Wind lanes on this hole (HoleBuilder.build "wind"), or null: inside a lane
## the ball is pushed along the wind (BallPhysics.WIND_ACCEL).
var wind: WindField = null
var _wind_push := 0.0
## Hidden pipes (HoleLayout.pipes, from HoleBuilder.build "pipes"): a ball
## that drops into a mouth (the cup's lip rules) is carried out of sight to
## the exit and rolls out (BallPhysics.pipe_exit_speed).
var pipes: Array[Dictionary] = []:
	set(v):
		pipes = v
		_mouths.clear()
		for pp in v:
			_mouths.append(pp.mouth)
var _mouths: Array[Vector3] = []
## While carried through a pipe: {pp, t, time, speed, from, to}.
var _pipe := {}

var at_rest := true
var _slow_time := 0.0
enum CupMode { NONE, DROP, RATTLE, LIP_OUT, SKIM }
var _cup_mode := CupMode.NONE
var _cup := Vector3.ZERO
var _lip_turn := 0.0
var _rattled := false
var _cup_sink := 0.0
var _skim_hop := 0.0
var _was_grounded := false
var _last_velocity := Vector3.ZERO
## Velocity as this script last left it, for spotting bounces (sounds only;
## kept apart from _last_velocity so the physics never sees it).
var _sound_velocity := Vector3.ZERO
var _air_frames := 0
var _last_ground_normal := Vector3.UP
var _last_safe_position := Vector3.ZERO
var _place_transform := Transform3D.IDENTITY
var _place_hold := 0
## Stuck check: where the ball last moved STUCK_RADIUS from, and how long ago.
var _stuck_anchor := Vector3.ZERO
var _stuck_time := 0.0
## True while moving from a putt (a stuck ball then goes back to the putt's
## spot); false when something else woke it (it goes back to where it lay).
var _from_putt := false
var _wake_spot := Vector3.ZERO
## Multiplayer: someone else is putting this ball. It runs no physics or rules
## of its own and only shows where the shooter's stream puts it (CombatPlay).
var puppet := false
var _look: MeshInstance3D
## What the style puts inside the ball (BallLook.extra), if anything.
var _look_extra: Node3D
## Shadow caster or glow pool for see-through styles (BallLook.ground).
var _look_ground: Node3D


func _init() -> void:
	mass = 0.0459
	gravity_scale = BallPhysics.GRAVITY_SCALE
	continuous_cd = true
	can_sleep = false
	# Frozen while at rest so contact jitter cannot make a stopped ball creep.
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = BallPhysics.LINEAR_DAMP
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = BallPhysics.ANGULAR_DAMP
	physics_material_override = BallPhysics.ball_material()
	collision_layer = 2
	collision_mask = SOLID_MASK

	var cs := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = RADIUS
	cs.shape = shape
	add_child(cs)

	var mi := MeshInstance3D.new()
	mi.mesh = BallLook.mesh(RADIUS)
	# The player's pick from BallLook.STYLES (shared materials, dimpled).
	mi.material_override = BallLook.material()
	_look = mi
	add_to_group(BallLook.GROUP)
	add_child(mi)
	_set_look_extra()


## Repaint in the current BallLook style (called when the player picks one).
func apply_look() -> void:
	if _look:
		_look.material_override = BallLook.material()
		_set_look_extra()


func _set_look_extra() -> void:
	if _look_extra:
		_look_extra.free()
		_look_extra = null
	_look_extra = BallLook.extra(RADIUS)
	if _look_extra:
		_look.add_child(_look_extra)
	if _look_ground:
		_look_ground.free()
		_look_ground = null
	_look_ground = BallLook.ground(RADIUS)
	if _look_ground:
		_look.add_child(_look_ground)


## Hit the ball. Direction is flattened to the ground plane. Speed is capped
## at max_speed (the desktop limit unless the caller passes its own).
func putt(direction: Vector3, speed: float, max_speed := MAX_PUTT_SPEED) -> void:
	var dir := Vector3(direction.x, 0, direction.z)
	if dir.length_squared() < 1e-6:
		return
	_stop_roll_in()
	_last_safe_position = global_position - Vector3(0, RADIUS, 0)
	_in_trap = false
	at_rest = false
	_slow_time = 0.0
	_from_putt = true
	_stuck_anchor = global_position
	_stuck_time = 0.0
	freeze = false
	sleeping = false
	linear_velocity = dir.normalized() * clampf(speed, 0.0, max_speed)
	# Start it already rolling (not skidding) so friction does not eat the putt.
	angular_velocity = Vector3.UP.cross(linear_velocity) / RADIUS
	_sound_velocity = linear_velocity


## Is `p` (the ball's centre) down inside one of the hole's traps?
func is_in_trap(p: Vector3) -> bool:
	for t in traps:
		var at: Vector3 = t.pos
		if p.y >= at.y or p.y < at.y - TRAP_DEPTH:
			continue
		var q := (p - at).rotated(Vector3.UP, -float(t.turn))
		if absf(q.x) < t.half.x and absf(q.z) < t.half.z:
			return true
	return false


## True while the ball has been off the floor for a few steps (a jump or a fall).
func is_airborne() -> bool:
	return not at_rest and _air_frames >= 3


## Unfreeze a resting ball without hitting it, so something moving into it
## (a moving part) can push it. It freezes again once it settles.
func wake() -> void:
	if puppet or not freeze or _place_hold > 0 or _cup_mode != CupMode.NONE:
		return
	freeze = false
	sleeping = false
	at_rest = false
	_slow_time = 0.0
	_from_putt = false
	_wake_spot = global_position - Vector3(0, RADIUS, 0)
	_sound_velocity = Vector3.ZERO
	_stuck_anchor = global_position
	_stuck_time = 0.0


## Knocked on its way at `velocity` by something that struck it (a trip
## hammer), resting or rolling.
func knock(velocity: Vector3) -> void:
	wake()
	if puppet or freeze:
		return
	linear_velocity = velocity
	angular_velocity = Vector3.UP.cross(velocity) / RADIUS
	_sound_velocity = velocity
	_last_velocity = velocity


func place(pos: Vector3) -> void:
	_stop_roll_in()
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_place_transform = Transform3D(Basis.IDENTITY, pos + Vector3(0, RADIUS, 0))
	_apply_place()
	# Re-assert the spot for a few physics steps. In VR a reset sometimes left
	# the ball where it was (the physics server handed back its old position),
	# so keep teleporting it until the server agrees.
	_place_hold = 3
	_cup_mode = CupMode.NONE
	_skim_hop = 0.0
	_pipe = {}
	visible = true
	_was_grounded = false
	_last_velocity = Vector3.ZERO
	_sound_velocity = Vector3.ZERO
	collision_mask = SOLID_MASK
	_last_safe_position = pos
	_in_trap = false
	at_rest = true
	_slow_time = 0.0
	_stuck_time = 0.0
	_stuck_anchor = _place_transform.origin


## Seconds a shoved ball takes to roll to where it was put (roll_in).
const ROLL_IN_TIME := 0.5
var _roll_tween: Tween


## The point a share `u` (0 to 1) of the way along `path`.
static func along(path: PackedVector3Array, u: float) -> Vector3:
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i].distance_to(path[i - 1])
	var d := total * u
	for i in range(1, path.size()):
		var leg := path[i].distance_to(path[i - 1])
		if d <= leg and leg > 0.0:
			return path[i - 1].lerp(path[i], d / leg)
		d -= leg
	return path[path.size() - 1]


## The ball has just been placed at the end of `path` (its centres) by
## something that shoves a resting ball: show it rolling there. Only the
## picture moves; the ball itself already lies where the rules put it.
func roll_in(path: PackedVector3Array) -> void:
	_stop_roll_in()
	var way := path[path.size() - 1] - path[0]
	var axis := Vector3.UP.cross(way).normalized()
	var show := func(u: float) -> void:
		_look.position = along(path, u) - path[path.size() - 1]
		if axis.is_normalized():
			_look.basis = Basis(axis, (u - 1.0) * way.length() / RADIUS)
	show.call(0.0)
	_roll_tween = create_tween()
	_roll_tween.tween_method(show, 0.0, 1.0, ROLL_IN_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _stop_roll_in() -> void:
	if _roll_tween:
		_roll_tween.kill()
		_roll_tween = null
		_look.transform = Transform3D.IDENTITY


func _apply_place() -> void:
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, _place_transform)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	global_transform = _place_transform


## Multiplayer: hand the ball to another player's stream (on) or back to
## this machine's physics (off). A puppet is frozen and touches nothing, so
## cup sensors and moving parts ignore it.
func set_puppet(on: bool) -> void:
	puppet = on
	freeze = true
	collision_layer = 0 if on else 2
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	at_rest = true
	_cup_mode = CupMode.NONE
	collision_mask = SOLID_MASK


## On the floor and on its way, by itself or shoved along it (RollSound).
func is_rolling() -> bool:
	if _roll_tween and _roll_tween.is_running():
		return true
	return not at_rest and _was_grounded and _cup_mode == CupMode.NONE and _pipe.is_empty()


## Where the ball is seen: while it is shoved the picture is still on its way.
func shown_position() -> Vector3:
	return _look.global_position


## How much of what lies ahead of the ball is fresh snow (0 to 1).
func snow_ahead() -> float:
	return _snow_fresh if snow else 0.0


## How fast the ball is going, for cameras (a frozen puppet stands still).
func travel_velocity() -> Vector3:
	return Vector3.ZERO if puppet else linear_velocity


## Which way it was rolling (flat) before whatever it has just run into sent it
## back; zero when it hardly moved.
func heading() -> Vector3:
	var v := Vector3(_last_velocity.x, 0, _last_velocity.z)
	return v.normalized() if v.length() > 0.05 else Vector3.ZERO


func _physics_process(delta: float) -> void:
	if puppet:
		return
	if _place_hold > 0:
		_place_hold -= 1
		if at_rest and freeze:
			_apply_place()
	if not _pipe.is_empty():
		_carry_through_pipe(delta)
		return
	_in_trap = _in_trap or is_in_trap(global_position)
	if global_position.y < out_of_bounds_y:
		fell_in_trap = _in_trap
		place(_last_safe_position)
		fell_out.emit()
		came_to_rest.emit()
		return
	if at_rest:
		return
	if _cup_mode == CupMode.NONE and _check_stuck(delta):
		return
	_spot_bounce()
	_update_cup()
	if (_cup_mode == CupMode.DROP or _cup_mode == CupMode.RATTLE) and _cup in _mouths and global_position.y < pipe_hide_y(_cup):
		_enter_pipe()
		return
	_wind_push = 0.0
	if wind and _cup_mode == CupMode.NONE:
		# A wind lane: a steady push, before the felt's drag takes its share
		# (so a push weaker than the felt's hold cannot start a stopped ball).
		var push := wind.accel_at(global_position)
		_wind_push = push.length()
		if push != Vector3.ZERO:
			linear_velocity += push * delta
	var v := linear_velocity
	var ground := _probe_ground()
	if _was_grounded:
		# Over a crest (the top of a ramp) the floor tilts away. Fold up to
		# CREST_HOLD_SPEED of the take-off speed back along the new floor, as a
		# rounded crest would, keeping the ball's speed. Slow and medium balls
		# stay on the felt; only hard hits still hop.
		var under := ground if not ground.is_empty() else _probe_ground(BallPhysics.CREST_PROBE)
		if not under.is_empty() and (under.normal as Vector3).dot(_last_ground_normal) < 0.9999:
			var n2: Vector3 = under.normal
			var lift := v.dot(n2)
			if lift > 0.0:
				var keep := maxf(0.0, lift - BallPhysics.CREST_HOLD_SPEED)
				var speed := v.length()
				var nv := v - n2 * (lift - keep)
				if nv.length() > 1e-4:
					nv = nv.normalized() * speed
				linear_velocity = nv
				v = nv
				if keep == 0.0:
					if under.distance > RADIUS:
						global_position -= n2 * (under.distance - RADIUS)
					ground = under
	# Landing bounce: the felt (and so the engine) has no bounce at all, which
	# made a ball dropping off a kicker land dead. If it came down onto the
	# floor fast enough, send part of that speed back up.
	# Only after a real flight (a few steps off the floor), so rolling onto or
	# off a ramp, where the floor tilts under the ball, never counts.
	if not ground.is_empty() and _cup_mode == CupMode.NONE and _air_frames >= 3:
		var ln: Vector3 = ground.normal
		# Either still falling onto the floor just below, or the engine has
		# just stopped the fall (then last step's speed tells how hard).
		var into := maxf(-v.dot(ln), -_last_velocity.dot(ln))
		if into > BallPhysics.LANDING_MIN_SPEED:
			landed.emit(into)
			v += ln * (into * BallPhysics.LANDING_BOUNCE - v.dot(ln))
			linear_velocity = v
			ground = {}   # it is in the air again
	if _cup_mode == CupMode.NONE:
		v = _bounce_off_floor_faces(v)
	_was_grounded = not ground.is_empty()
	_air_frames = 0 if _was_grounded else _air_frames + 1
	if _was_grounded:
		_last_ground_normal = ground.normal
	var slope_accel := 0.0
	if not ground.is_empty():
		var n: Vector3 = ground.normal
		# Jolt lets a resting contact sink a little each roll and never pushes it
		# back out, so over a round the ball dug into the felt and dragged harder
		# on every stroke. Lift it back onto the surface.
		var sink: float = RADIUS - ground.distance
		if sink > BallPhysics.MAX_SINK:
			global_position += n * sink
		# Downhill pull of gravity on a rolling ball (5/7 g sin(slope)). Slopes
		# keep full gravity's pull (SLOPE_GRAVITY); only flight is floatier.
		var sin_slope := sqrt(maxf(0.0, 1.0 - n.y * n.y))
		slope_accel = BallPhysics.SLOPE_GRAVITY * sin_slope * 5.0 / 7.0
		# Rolling resistance: physics engines model sliding friction but not the
		# drag of felt, so slow the ball while it rolls: a constant part plus a
		# part that grows with speed.
		var along := v - n * v.dot(n)
		# The engine only pulls the ball down a slope with the ball's reduced
		# gravity; add the rest so hills and ramps bite as before.
		if sin_slope > 0.01 and BallPhysics.SLOPE_GRAVITY > BallPhysics.GRAVITY:
			var fall := (Vector3.DOWN - n * Vector3.DOWN.dot(n)).normalized()
			along += fall * (BallPhysics.SLOPE_GRAVITY - BallPhysics.GRAVITY) * sin_slope * 5.0 / 7.0 * delta
			v = along + n * v.dot(n)
			linear_velocity = v
		# Climb assist: give back part of gravity's pull while rolling uphill.
		if slope_accel > 0.01 and BallPhysics.RAMP_CLIMB_GRAVITY < 1.0:
			var downhill := (Vector3.DOWN - n * Vector3.DOWN.dot(n)).normalized()
			if along.dot(downhill) < 0.0:
				along -= downhill * slope_accel * (1.0 - BallPhysics.RAMP_CLIMB_GRAVITY) * delta
				v = along + n * v.dot(n)
		var speed := along.length()
		var belt := wind.belt_at(Vector2(global_position.x, global_position.z), global_position.y) if wind and _cup_mode == CupMode.NONE else {}
		if snow:
			_snow_fresh = 0.0
			var at := Vector2(global_position.x, global_position.z)
			if speed > 0.0:
				_snow_fresh = snow.fresh_ahead(at, Vector2(along.x, along.z).normalized())
			snow.pack(at)
		if not belt.is_empty():
			# A conveyor belt: carried along at its pace, up a ramp too.
			var run := Vector3((belt.dir as Vector2).x, 0, (belt.dir as Vector2).y)
			var carried := WindField.carried(along, (run - n * run.dot(n)).normalized(), belt.speed, delta)
			linear_velocity = v - along + carried
			angular_velocity = n.cross(carried) / RADIUS
		elif speed > 0.0:
			var decel := roll_resistance + BallPhysics.felt_decel(speed) - BallPhysics.ROLL_DECEL
			if _snow_fresh > 0.0:
				# Fresh snow: the felt's drag, SNOW_DRAG times over.
				decel *= 1.0 + (BallPhysics.SNOW_DRAG - 1.0) * _snow_fresh
			# Ease into a stop, only where the ball could really stop. On a ramp
			# the extra brake would hold the ball halfway up.
			# Nor in a wind stronger than the felt's hold: the ball will roll on.
			if n.y > cos(deg_to_rad(BallPhysics.MAX_REST_SLOPE_DEG)) and _wind_push <= BallPhysics.SLOW_DECEL:
				decel = slow_decel(decel, speed)
			var new_along := along * (maxf(0.0, speed - decel * delta) / speed)
			linear_velocity = v - along + new_along
			angular_velocity = n.cross(new_along) / RADIUS
	# Only stop on flat ground, so a ball on a ramp always rolls back down. The
	# exception is gentle tilt (REST_HOLD_ACCEL), mostly a ball sitting still
	# between the facets at the bottom of a bowl; on a real slope that gentle
	# it keeps rolling anyway, since it must stay this slow for REST_TIME.
	var can_rest: bool = not ground.is_empty() and (ground.normal.y > cos(deg_to_rad(BallPhysics.MAX_REST_SLOPE_DEG)) or slope_accel < BallPhysics.REST_HOLD_ACCEL)
	if can_rest and linear_velocity.length() < REST_SPEED:
		_slow_time += delta
		if _slow_time >= REST_TIME:
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
			at_rest = true
			freeze = true
			came_to_rest.emit()
	else:
		_slow_time = 0.0
	_last_velocity = linear_velocity
	_sound_velocity = linear_velocity


## A sudden sideways change of velocity since this script last set it is the
## engine bouncing the ball off something upright (a wall, rail, post or
## moving part). Rolling onto a ramp or landing changes it mostly upward,
## and rubbing along a wall barely at all, so neither counts. Sounds only.
func _spot_bounce() -> void:
	if _cup_mode != CupMode.NONE:
		return
	var dv := linear_velocity - _sound_velocity
	var side := Vector2(dv.x, dv.z).length()
	if side > BOUNCE_SOUND_DV and absf(dv.y) < side * 0.5:
		bounced.emit(side / (1.0 + BallPhysics.WALL_BOUNCE))


## A moving ball that has stayed within STUCK_RADIUS of one spot for
## STUCK_TIME without settling is stuck: back where it was hit from (got_stuck,
## the caller refunds the stroke) or, if a moving part woke it, back where it
## lay. True when it was put back.
func _check_stuck(delta: float) -> bool:
	if global_position.distance_to(_stuck_anchor) > BallPhysics.STUCK_RADIUS:
		_stuck_anchor = global_position
		_stuck_time = 0.0
		return false
	_stuck_time += delta
	if _stuck_time < BallPhysics.STUCK_TIME:
		return false
	unstick()
	return true


## Stop a ball that will not settle: where it rolls, or where it was hit
## from when it is in the air.
func halt() -> void:
	place(_last_safe_position if is_airborne() else global_position - Vector3(0, RADIUS, 0))


## Put a stuck ball back (what the stuck check does; tests call it directly).
func unstick() -> void:
	var from_putt := _from_putt
	place(_last_safe_position if from_putt else _wake_spot)
	if from_putt:
		got_stuck.emit()
	came_to_rest.emit()


## Steep faces of the floor itself (a ledge's step, a trench wall, the edge
## of raised small floor) are part of the CSG floor, which cannot take a
## physics material, so the engine stopped the ball dead on them. Bounce off
## them like a rail: WALL_BOUNCE of the speed into the face comes back.
## Returns the (maybe changed) velocity.
func _bounce_off_floor_faces(v: Vector3) -> Vector3:
	var flat_last := Vector3(_last_velocity.x, 0, _last_velocity.z)
	if flat_last.length() < BallPhysics.FACE_BOUNCE_MIN_SPEED and Vector3(v.x, 0, v.z).length() < BallPhysics.FACE_BOUNCE_MIN_SPEED:
		return v
	for c in cups:
		if Vector2(global_position.x - c.x, global_position.z - c.z).length() < HoleBuilder.CUP_RADIUS + RADIUS * 2:
			return v   # the cup's own wall is the cup code's business
	var q := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = RADIUS + BallPhysics.FACE_PROBE
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, global_position)
	q.collision_mask = HoleBuilder.FLOOR_LAYER
	q.exclude = [get_rid()]
	var pts := get_world_3d().direct_space_state.collide_shape(q, 8)
	var best_n := Vector3.ZERO
	var best_into := 0.0
	for i in range(1, pts.size(), 2):
		var n: Vector3 = global_position - pts[i]
		if n.length() < 1e-5:
			continue
		n = n.normalized()
		if absf(n.y) > 0.5:
			continue   # floor or ceiling, not a face
		var into := maxf(-v.dot(n), -_last_velocity.dot(n))
		if into > best_into:
			best_into = into
			best_n = n
	if best_into < BallPhysics.FACE_BOUNCE_MIN_SPEED:
		return v
	v += best_n * (best_into * BallPhysics.WALL_BOUNCE - v.dot(best_n))
	# A face is a wall: it may not throw the ball upwards. Clipping the top
	# edge of a pit's far wall just below the rim, Jolt pushed the ball off
	# the edge's top face at up to 2.5 m/s, so fast balls flew back out of
	# spike pits (Casey, 2026-12-20). Keep the vertical speed it came in with
	# (a ball rolling into a step keeps at most 0).
	var cap := _last_velocity.y if _air_frames >= 2 else maxf(_last_velocity.y, 0.0)
	v.y = minf(v.y, cap)
	linear_velocity = v
	return v


## The floor under the ball, if it is touching it: {normal, distance} where
## distance is from the ball centre to the surface. Empty when airborne.
func _probe_ground(gap := BallPhysics.GROUND_PROBE) -> Dictionary:
	var from := global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (RADIUS + gap))
	q.collision_mask = SOLID_MASK
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.normal.y < 0.5:
		return {}
	return {"normal": hit.normal, "distance": from.distance_to(hit.position) * hit.normal.y}


## Felt drag near a stop: from `decel` at SLOW_SPEED easing up to SLOW_DECEL
## at a standstill (smoothstep), so there is no sudden jolt of braking.
static func slow_decel(decel: float, speed: float) -> float:
	if speed >= BallPhysics.SLOW_SPEED:
		return decel
	var k := 1.0 - speed / BallPhysics.SLOW_SPEED
	k = k * k * (3.0 - 2.0 * k)
	return lerpf(decel, maxf(decel, BallPhysics.SLOW_DECEL), k)


## Outcome for a ball whose centre has just crossed the cup rim, from its
## horizontal speed and how far its path passes from the cup centre. Returns
## [mode, lip turn in radians]. Static so the tests can map it out.
static func cup_outcome(speed: float, offset: float, side: float) -> Array:
	var r := HoleBuilder.CUP_RADIUS
	var cap := BallPhysics.cup_capture_speed(offset, r)
	if speed < BallPhysics.CUP_ALWAYS_DROP_SPEED or speed < cap * BallPhysics.CUP_RATTLE_FROM:
		return [CupMode.DROP, 0.0]
	if speed < cap:
		return [CupMode.RATTLE, 0.0]
	var ratio := speed / maxf(cap, 0.01)
	if ratio < BallPhysics.CUP_LIP_OUT_RATIO:
		var k := (ratio - 1.0) / (BallPhysics.CUP_LIP_OUT_RATIO - 1.0)
		var deg := lerpf(BallPhysics.CUP_LIP_MAX_DEG, BallPhysics.CUP_LIP_MIN_DEG, k)
		return [CupMode.LIP_OUT, deg_to_rad(deg) * (1.0 if side >= 0.0 else -1.0)]
	return [CupMode.SKIM, 0.0]


## Cup lip. Decides an outcome as the ball's centre first crosses the rim,
## then plays it out until the ball drops or leaves the hole.
func _update_cup() -> void:
	var p := global_position
	var v := linear_velocity
	var flat := Vector3(v.x, 0, v.z)
	if _cup_mode == CupMode.NONE:
		for c in cups + _mouths:
			var rel := Vector3(p.x - c.x, 0, p.z - c.z)
			# Only a ball at floor level rolling over the opening counts.
			if rel.length() >= HoleBuilder.CUP_RADIUS or absf(p.y - RADIUS - c.y) > RADIUS:
				continue
			_cup = c
			var dir := flat.normalized() if flat.length() > 1e-4 else Vector3.ZERO
			# Signed distance of the path from the centre: positive when the
			# cup is to the ball's left. A lip-out swings round the rim on the
			# ball's own side, so it turns away from the cup.
			var side := -dir.cross(-rel).y
			var out := cup_outcome(flat.length(), absf(side), side)
			_cup_mode = out[0]
			_lip_turn = out[1]
			_rattled = false
			# How far (share of its radius) the ball sinks crossing the opening
			# by free fall: a fast ball sinks less, so it hits the far rim
			# higher on its body, losing less but still hopping off it.
			var half := sqrt(maxf(0.0, HoleBuilder.CUP_RADIUS * HoleBuilder.CUP_RADIUS - side * side))
			var t_cross := 2.0 * half / maxf(flat.length(), 0.01)
			_cup_sink = clampf(0.5 * BallPhysics.GRAVITY * t_cross * t_cross / RADIUS, 0.0, 1.0)
			if _cup_mode == CupMode.LIP_OUT or _cup_mode == CupMode.SKIM:
				lipped_out.emit()
				# Crossing on the rim is played out here, so stop colliding for
				# a moment: the engine's contact prediction treats the sharp
				# far edge as a wall and launched the ball off it.
				collision_mask = 0
			break
		if _cup_mode == CupMode.NONE:
			return
	var rel := Vector3(p.x - _cup.x, 0, p.z - _cup.z)
	var over := rel.length() < HoleBuilder.CUP_RADIUS
	match _cup_mode:
		CupMode.DROP, CupMode.RATTLE:
			# The ball is going in. Until it has sunk below the rim it falls
			# with collisions off (the sharp cut edge would otherwise flick it
			# out), and if it reaches the far side it bounces off the back of
			# the cup: a rattle. Once below the rim the real cup walls and
			# bottom take over.
			var sunk := p.y < _cup.y - RADIUS
			if rel.length() > HoleBuilder.CUP_RADIUS + RADIUS:
				# Should not happen, but never leave a ball loose without collisions.
				collision_mask = SOLID_MASK
				_cup_mode = CupMode.NONE
			elif not sunk:
				collision_mask = 0
				var dist := rel.length()
				var outward := flat.dot(rel / dist) if dist > 1e-4 else 0.0
				if dist > HoleBuilder.CUP_RADIUS - RADIUS * 0.5 and outward > 0.0:
					var n := rel / dist
					var back := flat - n * outward * (1.0 + BallPhysics.CUP_RIM_BOUNCE)
					var pop := 0.0 if _rattled or _cup_mode == CupMode.DROP else 0.25
					linear_velocity = Vector3(back.x, maxf(v.y, pop), back.z)
					_rattled = true
			elif collision_mask == 0:
				# Tuck it clear of the cup wall before collisions come back.
				var max_r := HoleBuilder.CUP_RADIUS - RADIUS - 0.001
				if rel.length() > max_r:
					var tucked := rel.normalized() * max_r
					global_position = Vector3(_cup.x + tucked.x, p.y, _cup.z + tucked.z)
				collision_mask = SOLID_MASK
		CupMode.LIP_OUT, CupMode.SKIM:
			if over and flat.length() < BallPhysics.CUP_ALWAYS_DROP_SPEED:
				_cup_mode = CupMode.DROP   # slowed to a crawl over the hole: it falls
				collision_mask = SOLID_MASK
				return
			if not over and not _rattled:
				# Leaving the opening: swing round the rim (lip-out) or carry on.
				var keep := BallPhysics.CUP_LIP_KEEP if _cup_mode == CupMode.LIP_OUT else BallPhysics.CUP_SKIM_KEEP
				var in_speed := flat.length()
				if _cup_mode == CupMode.SKIM:
					# It clips the far rim: the deeper it sank, the more it loses
					# and the higher it hops (Casey, 2026-12-20: fast balls glided
					# over the cup untouched).
					keep -= BallPhysics.CUP_SKIM_RIM_LOSS * _cup_sink
				flat = flat.rotated(Vector3.UP, _lip_turn) * keep
				if _cup_mode == CupMode.SKIM:
					_skim_hop = in_speed * BallPhysics.CUP_SKIM_HOP * _cup_sink
				_rattled = true   # reused here as "exit applied"
			# Carry the ball across the opening level with the felt, cancelling
			# this step's gravity, until it is clear of the far edge. Left to the
			# engine it dips and clips the sharp cut edge, which threw it up or
			# sideways at random.
			if rel.length() < HoleBuilder.CUP_RADIUS + RADIUS:
				global_position.y = _cup.y + RADIUS
				var g := BallPhysics.GRAVITY
				linear_velocity = Vector3(flat.x, maxf(v.y, 0.0) + g * get_physics_process_delta_time(), flat.z)
			else:
				linear_velocity = Vector3(flat.x, maxf(v.y, _skim_hop), flat.z)
				_skim_hop = 0.0
				_cup_mode = CupMode.NONE
				collision_mask = SOLID_MASK


## A ball dropping into a pipe mouth falls on its own (plain physics, the
## shaft's walls round it) and is hidden only once it is wholly below the
## mouth's darkness, so it is seen to go all the way in.
static func pipe_hide_y(mouth: Vector3) -> float:
	return mouth.y - HoleBuilder.PIPE_DARK_DEPTH - RADIUS - 0.005


func in_pipe() -> bool:
	return not _pipe.is_empty()


## The ball has dropped into a pipe mouth: hide it and carry it to the exit.
func _enter_pipe() -> void:
	var pp: Dictionary = {}
	for q in pipes:
		if (q.mouth as Vector3).is_equal_approx(_cup):
			pp = q
	if pp.is_empty():
		return
	var v := linear_velocity
	var speed_in := Vector2(v.x, v.z).length()
	var drop: float = (pp.mouth as Vector3).y - (pp.exit as Vector3).y
	var to := HoleBuilder.pipe_exit_point(pp)
	var run: float = Vector2(to.x - _cup.x, to.z - _cup.z).length() + absf(drop)
	_pipe = {"pp": pp, "t": 0.0, "time": maxf(0.4, run * 1.3 / BallPhysics.PIPE_TRAVEL_SPEED),
			"speed": BallPhysics.pipe_exit_speed(speed_in, drop) * float(pp.get("speed", 1.0)),
			"from": Vector3(_cup.x, pipe_hide_y(_cup), _cup.z), "to": to}
	_cup_mode = CupMode.NONE
	collision_mask = 0
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	visible = false


## Out of sight it waits just under the mouth for the trip's time (cameras
## hold there: Casey found a camera gliding across to the exit gave away
## that there is no real pipe), then rolls out of the exit.
func _carry_through_pipe(delta: float) -> void:
	_pipe.t += delta
	global_position = _pipe.from
	if _pipe.t < _pipe.time:
		return
	global_position = _pipe.to
	var dir: Vector3 = _pipe.pp.dir
	# A little random aim each time (the pipe's spread, degrees either way),
	# so balls don't all land on the same spot.
	var spread := float(_pipe.pp.get("spread", 0.0))
	if spread > 0.0:
		dir = dir.rotated(Vector3.UP, deg_to_rad(randf_range(-spread, spread)))
	var speed: float = _pipe.speed
	_pipe = {}
	visible = true
	freeze = false
	collision_mask = SOLID_MASK
	linear_velocity = dir * speed
	angular_velocity = dir.cross(Vector3.DOWN) * (speed / RADIUS)
	_was_grounded = true
	_air_frames = 0
	_last_velocity = linear_velocity
	_sound_velocity = linear_velocity
	_slow_time = 0.0

