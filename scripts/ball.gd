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


## Hit the ball. Direction is flattened to the ground plane.
func putt(direction: Vector3, speed: float) -> void:
	var dir := Vector3(direction.x, 0, direction.z)
	if dir.length_squared() < 1e-6:
		return
	_last_safe_position = global_position - Vector3(0, RADIUS, 0)
	at_rest = false
	_slow_time = 0.0
	freeze = false
	sleeping = false
	linear_velocity = dir.normalized() * clampf(speed, 0.0, MAX_PUTT_SPEED)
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
	# Rolling resistance: physics engines model sliding friction but not the
	# drag of grass/carpet, so slow the ball by a constant amount while it rolls.
	var v := linear_velocity
	var flat := Vector3(v.x, 0, v.z)
	var flat_speed := flat.length()
	if absf(v.y) < 0.05 and flat_speed > 0.0:
		var decel := roll_resistance
		if flat_speed < BallPhysics.SLOW_SPEED:
			decel = maxf(decel, BallPhysics.SLOW_DECEL)
		var new_speed := maxf(0.0, flat_speed - decel * delta)
		var new_flat := flat * (new_speed / flat_speed)
		linear_velocity = Vector3(new_flat.x, v.y, new_flat.z)
		angular_velocity = Vector3.UP.cross(new_flat) / RADIUS
	if linear_velocity.length() < REST_SPEED:
		_slow_time += delta
		if _slow_time >= REST_TIME:
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
			at_rest = true
			freeze = true
			came_to_rest.emit()
	else:
		_slow_time = 0.0
