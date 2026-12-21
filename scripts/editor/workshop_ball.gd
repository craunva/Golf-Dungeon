extends "res://scripts/editor/workshop_base.gd"
## Hole workshop, layer 2 of 5: the drop-ball test (Ball tool). A real
## GolfBall rolls in a hidden life-size copy of the hole and is shown on the
## model with a trail. See workshop_base.gd for how the layers fit.

# --- Drop-ball test ----------------------------------------------------------------------

## Build (or rebuild after edits) the hidden life-size copy the test ball rolls in.
func _ensure_sim() -> void:
	if not _sim_dirty and not _sim.is_empty():
		return
	if not _sim.is_empty():
		(_sim.vp as Node).queue_free()
	_sim_dirty = false
	var vp := SubViewport.new()
	vp.name = "BallTestWorld"
	vp.own_world_3d = true
	vp.size = Vector2i(4, 4)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var built := HoleBuilder.build(edit.hole.duplicate_hole(), world)
	for n in world.find_children("*", "OmniLight3D", true, false):
		n.queue_free()
	sim_ball = GolfBall.new()
	world.add_child(sim_ball)
	sim_ball.out_of_bounds_y = edit.hole.min_floor_y() - 2.0
	sim_ball.cups = built.cups
	sim_ball.pipes = built.pipes
	sim_ball.snow = built.snow
	sim_ball.wind = built.wind
	sim_ball.place(Vector3(0, -50, 0))
	_sim = {"vp": vp, "world": world}


func ball_active() -> bool:
	return sim_ball != null and is_instance_valid(sim_ball) and ball_marker != null and ball_marker.visible


## Trigger press with the Ball tool: the ball is in the hand at the tip.
func ball_grab(p: Vector3) -> void:
	_ball_held = true
	_ball_track = [[_sim_time, p]]
	_ball_drop = {}
	_show_marker(p)


## While held: the ball follows the tip; remember where it was for the flick.
func ball_hold(p: Vector3) -> void:
	if not _ball_held:
		return
	_ball_track.append([_sim_time, p])
	while _ball_track.size() > 2 and _sim_time - float(_ball_track[0][0]) > 0.12:
		_ball_track.pop_front()
	_show_marker(p)


## Let go: drop on the floor under the tip, rolling with the hand's speed.
func ball_release(p: Vector3) -> void:
	if not _ball_held:
		return
	_ball_held = false
	var vel := Vector3.ZERO
	if _ball_track.size() >= 2:
		var a: Array = _ball_track[0]
		var dt := _sim_time - float(a[0])
		if dt > 0.0:
			vel = (p - (a[1] as Vector3)) / dt
	vel.y = 0
	drop_ball(p, vel)


## Drop the test ball at a hole-space point with a hole-space velocity.
func drop_ball(p: Vector3, vel := Vector3.ZERO) -> void:
	_ensure_sim()
	_ball_drop = {"at": p, "vel": vel, "wait": 2}
	_trail.clear()
	_show_marker(p)


func clear_ball() -> void:
	_ball_held = false
	_ball_drop = {}
	if ball_marker:
		ball_marker.visible = false
	_trail.clear()
	_draw_trail()


func ball_step(delta: float) -> void:
	_sim_time += delta
	if not _ball_drop.is_empty():
		var space: PhysicsDirectSpaceState3D = sim_ball.get_world_3d().direct_space_state
		var at: Vector3 = _ball_drop.at
		if _ball_drop.has("placed"):
			_ball_drop.wait -= 1
			if _ball_drop.wait <= 0:
				var v: Vector3 = _ball_drop.vel
				# A tiny nudge wakes a ball dropped still; slopes take it from there.
				sim_ball.putt(v if v.length() > 0.02 else Vector3.BACK, maxf(v.length(), 0.01), BallPhysics.MAX_PUTT_SPEED)
				_ball_drop = {}
		else:
			# The floor nearest below the tip (under a bridge when the tip is under it).
			var fy := HoleBuilder.floor_below(space, at.x, at.z, at.y + 1.0, at.y)
			if is_nan(fy):
				# Not over any floor (or the world is not ready yet): try again.
				_ball_drop.tries = int(_ball_drop.get("tries", 0)) + 1
				if _ball_drop.tries > 5:
					_ball_drop = {}
					_set_status("No floor under the ball there.")
			else:
				sim_ball.place(Vector3(at.x, fy, at.z))
				_ball_drop.placed = true
	if sim_ball and is_instance_valid(sim_ball) and not _ball_held and _ball_drop.is_empty() and ball_marker and ball_marker.visible:
		var bp := sim_ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
		_show_marker(bp)
		if not sim_ball.at_rest and (_trail.is_empty() or _trail[_trail.size() - 1].distance_to(bp) > 0.03):
			_trail.append(bp + Vector3(0, 0.01, 0))
			if _trail.size() > TRAIL_POINTS:
				_trail.remove_at(0)
			_draw_trail()


func _show_marker(p: Vector3) -> void:
	if ball_marker == null:
		ball_marker = MeshInstance3D.new()
		ball_marker.name = "TestBall"
		var sm := SphereMesh.new()
		ball_marker.mesh = sm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1, 1, 1)
		m.emission_enabled = true
		m.emission = Color(1, 0.95, 0.8)
		m.emission_energy_multiplier = 0.4
		ball_marker.material_override = m
		content.add_child(ball_marker)
		_trail_mesh = MeshInstance3D.new()
		_trail_mesh.name = "BallTrail"
		_trail_mesh.material_override = _flat_material(Color(1, 0.95, 0.75, 0.9))
		content.add_child(_trail_mesh)
	# Big enough to see on the tabletop model, real size at life size.
	var r := maxf(GolfBall.RADIUS, BALL_MARKER_MIN / table_scale())
	(ball_marker.mesh as SphereMesh).radius = r
	(ball_marker.mesh as SphereMesh).height = r * 2
	ball_marker.visible = true
	ball_marker.position = p + Vector3(0, r, 0)


func _draw_trail() -> void:
	if _trail_mesh == null:
		return
	if _trail.size() < 2:
		_trail_mesh.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in _trail:
		st.add_vertex(p)
	_trail_mesh.mesh = st.commit()
