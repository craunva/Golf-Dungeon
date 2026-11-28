class_name GolfBall
extends RigidBody3D
## The golf ball. Real-world size and mass so it feels right in VR.
## Rolling resistance is faked with damping, plus a hard stop when it is slow.

signal came_to_rest
signal fell_out

const RADIUS := HoleBuilder.BALL_RADIUS
const MAX_PUTT_SPEED := BallPhysics.MAX_PUTT_SPEED
const REST_SPEED := 0.03             # below this the ball counts as stopped
const REST_TIME := 0.35              # for this long
## Rolling resistance as a constant deceleration (m/s^2). Lower = faster green.
## Default and the other ball numbers live in ball_physics.gd.
@export var roll_resistance := BallPhysics.ROLL_DECEL
## Kill zone height; main.gd sets it from the hole (2 m below the lowest floor).
var out_of_bounds_y := -2.0

var at_rest := true
var _slow_time := 0.0
var _last_safe_position := Vector3.ZERO
var _place_transform := Transform3D.IDENTITY
var _place_hold := 0


func _init() -> void:
	mass = 0.0459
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
	collision_mask = 1

	var cs := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = RADIUS
	cs.shape = shape
	add_child(cs)

	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = RADIUS
	mesh.height = RADIUS * 2
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	# Off-white with a faint glow so the ball never gets lost in crypt shadows.
	mat.albedo_color = Color(0.97, 0.95, 0.9)
	mat.roughness = 0.35
	mat.emission_enabled = true
	mat.emission = Color(1, 0.97, 0.9)
	mat.emission_energy_multiplier = 0.25
	mi.material_override = mat
	add_child(mi)


## Hit the ball. Direction is flattened to the ground plane. Speed is capped
## at max_speed (the desktop limit unless the caller passes its own).
func putt(direction: Vector3, speed: float, max_speed := MAX_PUTT_SPEED) -> void:
	var dir := Vector3(direction.x, 0, direction.z)
	if dir.length_squared() < 1e-6:
		return
	_last_safe_position = global_position - Vector3(0, RADIUS, 0)
	at_rest = false
	_slow_time = 0.0
	freeze = false
	sleeping = false
	linear_velocity = dir.normalized() * clampf(speed, 0.0, max_speed)
	# Start it already rolling (not skidding) so friction does not eat the putt.
	angular_velocity = Vector3.UP.cross(linear_velocity) / RADIUS


func place(pos: Vector3) -> void:
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_place_transform = Transform3D(Basis.IDENTITY, pos + Vector3(0, RADIUS, 0))
	_apply_place()
	# Re-assert the spot for a few physics steps. In VR a reset sometimes left
	# the ball where it was (the physics server handed back its old position),
	# so keep teleporting it until the server agrees.
	_place_hold = 3
	_last_safe_position = pos
	at_rest = true
	_slow_time = 0.0


func _apply_place() -> void:
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, _place_transform)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	global_transform = _place_transform


func _physics_process(delta: float) -> void:
	if _place_hold > 0:
		_place_hold -= 1
		if at_rest and freeze:
			_apply_place()
	if global_position.y < out_of_bounds_y:
		place(_last_safe_position)
		fell_out.emit()
		came_to_rest.emit()
		return
	if at_rest:
		return
	var v := linear_velocity
	var ground := _probe_ground()
	var slope_accel := 0.0
	if not ground.is_empty():
		var n: Vector3 = ground.normal
		# Jolt lets a resting contact sink a little each roll and never pushes it
		# back out, so over a round the ball dug into the felt and dragged harder
		# on every stroke. Lift it back onto the surface.
		var sink: float = RADIUS - ground.distance
		if sink > BallPhysics.MAX_SINK:
			global_position += n * sink
		# Downhill pull of gravity on a rolling ball (5/7 g sin(slope)).
		slope_accel = 9.81 * sqrt(maxf(0.0, 1.0 - n.y * n.y)) * 5.0 / 7.0
		# Rolling resistance: physics engines model sliding friction but not the
		# drag of felt, so slow the ball while it rolls: a constant part plus a
		# part that grows with speed.
		var along := v - n * v.dot(n)
		# Climb assist: give back part of gravity's pull while rolling uphill.
		if slope_accel > 0.01 and BallPhysics.RAMP_CLIMB_GRAVITY < 1.0:
			var downhill := (Vector3.DOWN - n * Vector3.DOWN.dot(n)).normalized()
			if along.dot(downhill) < 0.0:
				along -= downhill * slope_accel * (1.0 - BallPhysics.RAMP_CLIMB_GRAVITY) * delta
				v = along + n * v.dot(n)
		var speed := along.length()
		if speed > 0.0:
			var decel := roll_resistance + BallPhysics.ROLL_DRAG * speed
			# Extra brake to kill a creeping ball, only where it could really
			# stop. On a ramp it would hold the ball halfway up.
			if speed < BallPhysics.SLOW_SPEED and n.y > cos(deg_to_rad(BallPhysics.MAX_REST_SLOPE_DEG)):
				decel = maxf(decel, BallPhysics.SLOW_DECEL)
			var new_along := along * (maxf(0.0, speed - decel * delta) / speed)
			linear_velocity = v - along + new_along
			angular_velocity = n.cross(new_along) / RADIUS
	# Only stop on flat ground, so a ball on a ramp always rolls back down. The
	# one exception is a slope too gentle for gravity to beat the felt (none in
	# the tile kit yet), where the ball would otherwise never count as stopped.
	var can_rest: bool = not ground.is_empty() and (ground.normal.y > cos(deg_to_rad(BallPhysics.MAX_REST_SLOPE_DEG)) or slope_accel < roll_resistance * 0.9)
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


## The floor under the ball, if it is touching it: {normal, distance} where
## distance is from the ball centre to the surface. Empty when airborne.
func _probe_ground() -> Dictionary:
	var from := global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (RADIUS + BallPhysics.GROUND_PROBE))
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.normal.y < 0.5:
		return {}
	return {"normal": hit.normal, "distance": from.distance_to(hit.position) * hit.normal.y}
