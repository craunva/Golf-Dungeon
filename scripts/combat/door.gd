class_name Door
extends Node3D
## The Door-Slammer's door (The Longest Night, Casey 2026-12-20): a door in a
## free-standing frame on the green, held open by a Yule Lad (the hole's
## "door_slammer" enemy, a Cutout standing beside it). When a rolling ball
## comes for the doorway he slams it, in the middle of the stroke, and the
## door meets the ball as a real moving body: how far and which way the ball
## goes depends on where and how fast they met. A moment later it swings open
## again, ready for the next ball. Knock the Lad over and the door hangs open
## for the rest of the hole.
##
## This is the one enemy piece that touches a rolling ball; everything else
## acts in the enemy phase on balls at rest.
##
## Layout, in the door's own space (HoleBuilder turns the node by the
## object's `r`): the doorway is at the origin and spans local X, a ball goes
## through along local Z. The leaf hinges on the -X jamb and stands open
## along +Z. The Lad stands outside the hinge, beside the open leaf (LAD_AT).
##
## He times the slam (`wants_slam`), so no putt is fast enough to slip through:
##   - A ball heading for the doorway has it shut just before it gets there
##     and bounces off the shut door, as off a rail.
##   - A ball rolling through the open leaf's swing (the +Z side) is caught by
##     the leaf part way round and swatted sideways, no faster than KICK_MAX.
##
## It works wherever there is physics (the bot's world, the workshop's test
## ball): the door itself watches for the ball. CombatPlay only tells it about
## other golfers' balls, which it slams at for show (`slam(false)`).

## Clear width between the jambs, and the jambs' thickness (m).
const WIDTH := 0.8
const JAMB := 0.07
const HEIGHT := 0.95
const LEAF_THICK := 0.05
## During the slam the leaf's collision is this much deeper behind its
## leading face, so a ball the face reaches in one physics step is pushed
## out in front of it and never ends up behind the door.
const SLAM_DEPTH := 0.09
## He watches balls this close to the doorway (m): far enough to shut the
## door on the fastest putt.
const WATCH := 1.5
## A ball slower than this (about to stop) is left alone.
const TRIGGER_SPEED := 0.15
## Seconds: the slam, how long it stays shut, the swing back open.
const SLAM_TIME := 0.2
const SHUT_TIME := 0.55
const OPEN_TIME := 0.8
## The door is shut this long before a ball heading for the doorway arrives.
const SHUT_LEAD := 0.035
## Swat: he slams once the leaf would meet the ball this far or less from
## the hinge (m), where the leaf has some weight behind it, not at its tip.
const CATCH := 0.6
## No ball leaves the door faster than this (m/s): a hard swat, never a cannon.
const KICK_MAX := 3.5
## Where the Lad stands (local x, z).
const LAD_AT := Vector2(-WIDTH / 2 - 0.32, 0.42)

enum State { OPEN, SLAM, SHUT, OPENING }

## The Lad holding it (null: nobody to knock over, it slams for ever).
var lad: Cutout
var state := State.OPEN
## Slams so far (tests, and CombatPlay's sound cue).
var slams := 0

var _leaf: AnimatableBody3D
var _thin: CollisionShape3D
var _deep: CollisionShape3D
var _area: Area3D
var _t := 0.0
var _solid := true
var _kick_t := 0.0
var _cap_speed := KICK_MAX


static func make(theme: HoleTheme = null) -> Door:
	var d := Door.new()
	d.name = "Door"
	d.set_meta("no_merge", true)
	d._build(theme)
	return d


## The hinge, in the door's own space.
static func hinge() -> Vector3:
	return Vector3(-WIDTH / 2, 0, 0)


## Where the Lad stands from the doorway, for a door turned `r` degrees.
static func lad_offset(r: int) -> Vector3:
	var v := TileCatalog.rotate_point(LAD_AT, r)
	return Vector3(v.x, 0, v.y)


## Is anyone still holding the door?
func manned() -> bool:
	return lad == null or (is_instance_valid(lad) and not lad.knocked and not lad.is_dormant())


## Slam now. `solid` false: for show (another golfer's ball went by on their
## machine): the leaf passes through anything in its way.
func slam(solid := true) -> void:
	if state != State.OPEN or not manned():
		return
	state = State.SLAM
	_t = 0.0
	_solid = solid
	slams += 1
	_leaf.collision_layer = 1 if solid and _has_collision() else 0
	_deep.disabled = not solid
	_kick_t = SLAM_TIME + 0.3
	# The cap never slows a ball that came in faster than the swat.
	_cap_speed = KICK_MAX
	if is_inside_tree():
		for b in _area.get_overlapping_bodies():
			if b is GolfBall:
				_cap_speed = maxf(_cap_speed, (b as GolfBall).linear_velocity.length())
	if is_inside_tree():
		CombatSound.play(self, global_position + Vector3(0, 0.4, 0), "door", -3.0)
	if lad and is_instance_valid(lad):
		lad.attack()


func _has_collision() -> bool:
	return not has_meta("stripped")


## Would he slam now for a ball at `ball_pos` moving at `ball_vel` (world)?
## See the class notes: to shut the doorway in time, or to catch the ball
## with the swinging leaf.
func wants_slam(ball_pos: Vector3, ball_vel: Vector3) -> bool:
	var inv := global_transform.affine_inverse()
	var p3 := inv * ball_pos
	var v3 := inv.basis * ball_vel
	if p3.y < -0.1 or p3.y > 0.4:
		return false   # in the air over it, or on another level
	var p := Vector2(p3.x, p3.z)
	var v := Vector2(v3.x, v3.z)
	if v.length() < TRIGGER_SPEED:
		return false
	# Heading for the doorway, from either side: shut it just in time.
	if absf(p.y) > 0.01 and p.y * v.y < 0.0:
		var t := -p.y / v.y
		if t <= SLAM_TIME + SHUT_LEAD and absf(p.x + v.x * t) <= WIDTH / 2 + JAMB:
			return true
	if p.y < 0.0:
		return false
	# In front of the open leaf: slammed now, does the leaf catch up with the
	# ball's bearing from the hinge while the ball is within its length?
	var steps := 16
	var ahead := false
	for k in steps + 1:
		var t := SLAM_TIME * k / steps
		var q := p + v * t
		var a := Vector2(q.x + WIDTH / 2, q.y)   # from the hinge: across, and out along the open leaf
		if a.y < -0.02:
			return false   # through the doorway before the leaf got there
		var gap := atan2(a.x, a.y) - PI / 2 * k / steps
		if ahead and gap <= 0.0:
			return a.length() <= minf(WIDTH - 0.04, maxf(CATCH, a.x + 0.05))
		ahead = gap > 0.0
	return false


## The leaf's angle about the hinge: -90 degrees open (along +Z), 0 shut.
func angle() -> float:
	match state:
		State.SLAM:
			return -PI / 2 * (1.0 - clampf(_t / SLAM_TIME, 0.0, 1.0))
		State.SHUT:
			return 0.0
		State.OPENING:
			return -PI / 2 * smoothstep(0.0, 1.0, clampf(_t / OPEN_TIME, 0.0, 1.0))
	return -PI / 2


func _physics_process(delta: float) -> void:
	match state:
		State.OPEN:
			if manned() and _has_collision():
				for b in _area.get_overlapping_bodies():
					if b is GolfBall and not (b as GolfBall).puppet and not (b as GolfBall).at_rest \
							and wants_slam((b as GolfBall).global_position, (b as GolfBall).linear_velocity):
						slam(true)
						break
		State.SLAM:
			_t += delta
			if _t >= SLAM_TIME:
				state = State.SHUT
				_t = 0.0
				_deep.disabled = true
		State.SHUT:
			_t += delta
			if _t >= SHUT_TIME:
				state = State.OPENING
				_t = 0.0
		State.OPENING:
			_t += delta
			if _t >= OPEN_TIME:
				state = State.OPEN
				_t = 0.0
				_leaf.collision_layer = 1 if _has_collision() else 0
	if state != State.OPEN:
		var next := Transform3D(Basis(Vector3.UP, angle()), hinge())
		if _solid and _has_collision():
			_wake(next)
		_leaf.transform = next
	if _kick_t > 0.0:
		_kick_t -= delta
		_cap()


## Wake a resting ball the leaf is about to move into (a resting ball is frozen).
func _wake(next: Transform3D) -> void:
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _thin.shape
	q.transform = global_transform * next * _thin.transform
	q.collision_mask = 2
	q.margin = 0.02
	for h in space.intersect_shape(q, 4):
		var b: Object = h.get("collider")
		if b is GolfBall:
			(b as GolfBall).wake()


## Keep a swatted ball's speed sane (the tick after the leaf met it).
func _cap() -> void:
	for b in _area.get_overlapping_bodies():
		if b is GolfBall and not (b as GolfBall).puppet:
			var v: Vector3 = (b as GolfBall).linear_velocity
			if v.length() > _cap_speed:
				(b as GolfBall).linear_velocity = v * (_cap_speed / v.length())


## No collision and no watching (the workshop's bench model).
func strip() -> void:
	set_meta("stripped", true)
	_leaf.collision_layer = 0
	_area.collision_mask = 0
	var frame := get_node_or_null("Frame") as StaticBody3D
	if frame:
		frame.collision_layer = 0


# ---------------------------------------------------------------- looks

func _mat(c: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _build(_theme: HoleTheme) -> void:
	var post := _mat(Color(0.3, 0.2, 0.13))
	var plank := _mat(Color(0.5, 0.31, 0.17))
	var iron := _mat(Color(0.14, 0.14, 0.17), 0.5)
	var snow := _mat(Color(0.95, 0.97, 1.0), 0.9)
	# The frame: two jambs and a lintel, solid like a rail.
	var frame := StaticBody3D.new()
	frame.name = "Frame"
	frame.collision_layer = 1
	frame.collision_mask = 0
	frame.physics_material_override = BallPhysics.wall_material()
	add_child(frame)
	var pieces := [
		[Vector3(JAMB, HEIGHT + JAMB, JAMB), Vector3(-WIDTH / 2 - JAMB / 2, (HEIGHT + JAMB) / 2, 0)],
		[Vector3(JAMB, HEIGHT + JAMB, JAMB), Vector3(WIDTH / 2 + JAMB / 2, (HEIGHT + JAMB) / 2, 0)],
		[Vector3(WIDTH + JAMB * 2 + 0.04, JAMB, JAMB + 0.02), Vector3(0, HEIGHT + JAMB / 2 + 0.01, 0)],
	]
	for pc in pieces:
		_box(frame, pc[0], pc[1], post)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = pc[0]
		cs.shape = bs
		cs.position = pc[1]
		frame.add_child(cs)
	_box(frame, Vector3(WIDTH + JAMB * 2 + 0.07, 0.035, JAMB + 0.05), Vector3(0, HEIGHT + JAMB + 0.027, 0), snow)

	# The leaf: planks, two iron straps and a ring handle, a wreath on the
	# face a ball coming through the doorway sees.
	_leaf = AnimatableBody3D.new()
	_leaf.name = "Leaf"
	_leaf.sync_to_physics = true
	_leaf.collision_layer = 1
	_leaf.collision_mask = 0
	_leaf.physics_material_override = BallPhysics.wall_material()
	_leaf.transform = Transform3D(Basis(Vector3.UP, -PI / 2), hinge())
	add_child(_leaf)
	var w := WIDTH - 0.015
	var mid := Vector3(w / 2 + 0.005, HEIGHT / 2 + 0.004, 0)
	_box(_leaf, Vector3(w, HEIGHT - 0.008, LEAF_THICK), mid, plank)
	for i in 4:
		_box(_leaf, Vector3(0.006, HEIGHT - 0.008, LEAF_THICK + 0.004), Vector3(w * (i + 1) / 5.0, mid.y, 0), post)
	for y in [0.2, HEIGHT - 0.2]:
		_box(_leaf, Vector3(w * 0.8, 0.045, LEAF_THICK + 0.012), Vector3(w * 0.42, y, 0), iron)
	_box(_leaf, Vector3(0.035, 0.09, LEAF_THICK + 0.05), Vector3(w - 0.08, HEIGHT * 0.5, 0), iron)
	var wreath := MeshInstance3D.new()
	wreath.name = "Wreath"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.075
	tm.outer_radius = 0.125
	tm.rings = 16
	tm.ring_segments = 8
	wreath.mesh = tm
	wreath.material_override = _mat(Color(0.16, 0.4, 0.2))
	wreath.rotation.x = PI / 2
	wreath.position = Vector3(w / 2, HEIGHT * 0.7, -LEAF_THICK / 2 - 0.02)
	_leaf.add_child(wreath)
	_box(_leaf, Vector3(0.07, 0.04, 0.02), Vector3(w / 2, HEIGHT * 0.7 - 0.1, -LEAF_THICK / 2 - 0.045), _mat(Color(0.8, 0.16, 0.15)))
	_thin = CollisionShape3D.new()
	_thin.name = "Thin"
	var ts := BoxShape3D.new()
	ts.size = Vector3(w, HEIGHT, LEAF_THICK)
	_thin.shape = ts
	_thin.position = mid
	_leaf.add_child(_thin)
	# The leading face is local -Z; the extra depth lies behind it (+Z).
	_deep = CollisionShape3D.new()
	_deep.name = "Deep"
	var ds := BoxShape3D.new()
	ds.size = Vector3(w, HEIGHT, LEAF_THICK + SLAM_DEPTH)
	_deep.shape = ds
	_deep.position = mid + Vector3(0, 0, SLAM_DEPTH / 2)
	_deep.disabled = true
	_leaf.add_child(_deep)

	_area = Area3D.new()
	_area.name = "Watch"
	_area.collision_layer = 0
	_area.collision_mask = 2
	_area.monitorable = false
	var acs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = WATCH
	cyl.height = 0.6
	acs.shape = cyl
	acs.position.y = 0.25
	_area.add_child(acs)
	add_child(_area)
