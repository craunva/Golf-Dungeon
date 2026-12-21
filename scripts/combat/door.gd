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
## While a ball lies at rest close to the doorway (HOLD) he holds the door
## shut, so laying up in front of it and putting through is no way past him.
##
## He times the slam (`wants_slam`), so no putt is fast enough to slip through:
##   - A ball heading for the doorway has it shut just before it gets there
##     and bounces off the shut door, as off a rail.
##   - A ball rolling through the open leaf's swing (the +Z side) is caught by
##     the leaf part way round and swatted sideways, no faster than KICK_MAX.
##
## The swinging leaf moves the ball itself (`_sweep`, `swept`), not through
## the physics engine: a thin body turning 5 degrees a tick went through the
## ball as often as it hit it (Casey, 2026-12-20: "it only hits once and then
## stops affecting the ball"). Each tick of a swing, shutting or opening, a
## ball the leaf's leading face has reached is set in front of the face and
## given at least the face's speed at that distance from the hinge, so the
## leaf can never pass it. A ball that runs into the back of the moving leaf
## bounces off it. At rest, open or shut, the leaf is an ordinary solid body.
## Before he slams he runs the swing forward in his head (`_foresee`, the
## same sums on a straight-line ball) and never swats a ball on through the
## doorway.
##
## It works wherever there is physics (the bot's world, the workshop's test
## ball): the door itself watches for the ball. CombatPlay only tells it about
## other golfers' balls (`see_other`), which it slams at for show.

## Clear width between the jambs, and the jambs' thickness (m).
const WIDTH := 0.8
const JAMB := 0.07
const HEIGHT := 0.95
const LEAF_THICK := 0.05
## How much of its speed along the leaf, toward the hinge, a caught ball
## keeps: the rest is lost to the face that hit it. At 1 (no grip) a ball
## putted at the doorway keeps coming and the swat steers it into the far
## jamb or on through the doorway.
const SWAT_GRIP := 0.3
## How much faster than the leaf's face a ball leaves it (1 = rides with it).
const SWAT_BOUNCE := 1.15
## He watches balls this close to the doorway (m): far enough to shut the
## door on the fastest putt.
const WATCH := 1.9
## A ball at rest within this of the doorway (m) has the door shut on it and
## held shut until it is gone: from there the hardest desktop putt would be
## through before he could slam. So a ball that bounced off the door cannot
## simply be putted through on the next stroke; the Lad has to go.
const HOLD := 1.85
## A ball slower than this (about to stop) is left alone.
const TRIGGER_SPEED := 0.15
## Seconds: the slam, how long it stays shut, the swing back open.
const SLAM_TIME := 0.3
const SHUT_TIME := 0.55
const OPEN_TIME := 0.8
## The door is shut this long before a ball heading for the doorway arrives.
const SHUT_LEAD := 0.035
## Swat: he slams when the leaf would catch the ball within this much of its
## swing (radians from open), where it throws the ball sideways. Caught later
## the ball would be carried on through the doorway.
const SWAT_BEARING := deg_to_rad(50.0)
## A swatted ball that would strike within this of the opening's edge (m)
## counts as going through: it comes back off the jamb into the shutting
## door, which pushes it on through the doorway.
const JAMB_SHY := 0.14
## No ball leaves the door faster than this (m/s): a hard swat, never a cannon.
const KICK_MAX := 4.0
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
var _area: Area3D
var _t := 0.0
var _solid := true
var _kick_t := 0.0
var _cap_speed := KICK_MAX
var _bearing := 0.0
var _held_until := 0   # msec: another golfer's ball was close by this recently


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
	_leaf.collision_layer = 0   # while it swings, `_sweep` moves the ball
	_bearing = 0.0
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


## Another golfer's ball (a ghost on this machine) at `pos` moving at `vel`:
## he slams and holds the door for it as he does for ours, for show only.
## CombatPlay calls this every frame for every ghost.
func see_other(pos: Vector3, vel: Vector3) -> void:
	if not manned():
		return
	if state == State.OPEN and wants_slam(pos, vel):
		slam(false)
		return
	var p := global_transform.affine_inverse() * pos
	if p.y < -0.1 or p.y > 0.4 or Vector2(p.x, p.z).length() > HOLD:
		return
	if state != State.OPEN:
		_held_until = Time.get_ticks_msec() + 300
	elif vel.length() < 0.05 and not foresee(Vector2(p.x, p.z), Vector2.ZERO).through:
		slam(false)


## Is a ball lying so close to the doorway that a putt from there would be
## through before the door could shut (see HOLD)? He shuts the door on it and
## holds it shut, and keeps it shut while a ball that close is still rolling.
## An open door is not shut on a ball the leaf would carry through the
## doorway: that one he has to leave.
func _loiterer() -> bool:
	var inv := global_transform.affine_inverse()
	for b in _area.get_overlapping_bodies():
		var ball := b as GolfBall
		if ball == null or ball.puppet:
			continue
		var p := inv * ball.global_position
		if p.y < -0.1 or p.y > 0.4 or Vector2(p.x, p.z).length() > HOLD:
			continue
		if state != State.OPEN:
			return true
		if ball.at_rest and not foresee(Vector2(p.x, p.z), Vector2.ZERO).through:
			return true
	return false


func _has_collision() -> bool:
	return not has_meta("stripped")


## Would he slam now for a ball at `ball_pos` moving at `ball_vel` (world)?
## See the class notes. He swats a ball he can catch early in the swing, where
## the leaf throws it sideways. Otherwise he shuts the door on a ball heading
## for the doorway at the last moment the leaf still gets round in front of
## it, so the ball meets a shut door and is not carried through.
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
	var dt := 1.0 / Engine.physics_ticks_per_second
	if _swats(p, v, dt):
		return true
	var now := foresee(p, v)
	if absf(p.y) < 0.01 or p.y * v.y >= 0.0:
		return false
	var t := -p.y / v.y
	if absf(p.x + v.x * t) > WIDTH / 2 + JAMB:
		return false   # not heading for the doorway
	if p.y < 0.0:
		return t <= SLAM_TIME + SHUT_LEAD   # from the far side: nothing in the leaf's way
	if now.through:
		return false   # too late, the leaf would only help it through
	if now.caught < 0.0:
		# The leaf would get round in front of the ball now. Wait while it
		# still would next tick.
		var next := foresee(p + v * dt, v)
		if not (next.through or next.caught >= 0.0 or t - dt <= SLAM_TIME + SHUT_LEAD):
			return false
	# Now or never for shutting it out. He would sooner swat it: if the ball
	# is about to roll into the leaf's reach where a swat is on, he waits.
	return not _swat_ahead(p, v, dt)


## Will a swat be on a moment after this ball rolls into the leaf's reach?
func _swat_ahead(p: Vector2, v: Vector2, dt: float) -> bool:
	var dir := v.normalized()
	var f := p - Vector2(-WIDTH / 2, 0)
	var reach := WIDTH + GolfBall.RADIUS * 0.5
	var b := f.dot(dir)
	var disc := b * b - (f.length_squared() - reach * reach)
	if disc <= 0.0:
		return false
	var s := -b - sqrt(disc)   # how far along its line it comes into reach
	if s < 0.0:
		return false           # it is in reach already
	for k in [2.0, 4.0]:
		var seen := foresee(p + dir * s + v * dt * k, v)
		if seen.caught >= 0.0 and seen.caught <= SWAT_BEARING and not seen.through:
			return true
	return false


## Slammed now, would the leaf swat this ball away: catch it early in the
## swing and not send it through the doorway? Where the ball ends up turns on
## which tick the leaf meets it, so the answer has to hold a tick early and a
## tick late as well.
func _swats(p: Vector2, v: Vector2, dt: float) -> bool:
	for k in [0.0, -1.0, 1.0]:
		var seen := foresee(p + v * dt * k, v)
		if seen.caught < 0.0 or seen.caught > SWAT_BEARING or seen.through:
			return false
	return true


## Slammed now, what becomes of a ball at `p` moving at `v` (the door's own
## space, x and z; a straight line slowing as on felt, no walls)? Runs the slam a
## tick at a time with the sums `_sweep` uses. `caught`: the leaf's bearing
## (radians from open) when its leading face first reaches the ball, -1 if it
## never does or the ball meets the back of the door first. `through`: the
## ball ends up on the other side of the doorway from where it started.
static func foresee(p: Vector2, v: Vector2) -> Dictionary:
	var dt := 1.0 / Engine.physics_ticks_per_second
	var spin := PI / 2 / SLAM_TIME
	var cap := maxf(KICK_MAX, v.length())
	var far := p.y < 0.0    # it starts on the far side of the doorway
	var caught := -1.0
	var met_back := false   # the ball ran into the back of the door first
	var from := 0.0
	var t := 0.0
	while t < SLAM_TIME:
		t = minf(t + dt, SLAM_TIME)
		var to := PI / 2 * t / SLAM_TIME
		var was := p
		v = v.move_toward(Vector2.ZERO, BallPhysics.felt_decel(v.length()) * dt)
		p += v * dt
		if was.y >= 0.0 and p.y < 0.0:
			var x := was.x + (p.x - was.x) * was.y / (was.y - p.y)
			if absf(x) >= WIDTH / 2 + JAMB_SHY:
				return {"caught": caught, "through": false}   # into the wall, clear of the door
			if absf(x) >= WIDTH / 2 + 0.03:
				# Off a jamb, back into the shutting door, and out through
				# the doorway as likely as not.
				return {"caught": caught, "through": true}
		var hit := swept(Vector2(p.x + WIDTH / 2, p.y), v, from, to, spin, cap, SWAT_BOUNCE, dt)
		if not hit.is_empty():
			if hit[2] < 0:
				met_back = true
			elif caught < 0.0 and not met_back:
				caught = to
			p = hit[0] - Vector2(WIDTH / 2, 0)
			v = (hit[1] as Vector2).limit_length(cap)
		from = to
	return {"caught": caught, "through": (p.y < 0.0) != far and absf(p.x) < WIDTH / 2 + 0.03}


## One tick of the swinging leaf against one ball, as plain sums. `a` is the
## ball from the hinge (x across the doorway, y out along the open leaf), `v`
## its velocity, `from` and `to` the leaf's bearing before and after the tick
## (0 = open, a quarter turn = shut; `to` below `from` is the swing back
## open), `spin` its speed in radians a second, `cap` the fastest a caught
## ball may leave, `bounce` how much faster than the face it leaves, `dt` the
## tick. Which face the ball meets goes by where it was a tick ago, so a fast
## ball cannot jump from behind the leaf to in front of it. Returns [] when
## the leaf does not touch the ball, else
## [new place from the hinge, new velocity, 1 leading face or -1 back].
static func swept(a: Vector2, v: Vector2, from: float, to: float, spin: float, cap: float, bounce: float, dt: float) -> Array:
	var r := a.length()
	var reach := GolfBall.RADIUS + LEAF_THICK / 2
	if r < reach or r > WIDTH + GolfBall.RADIUS * 0.5:
		return []
	var d := 1.0 if to >= from else -1.0   # shutting or opening
	var half := asin(minf(1.0, reach / r))
	var was := a - v * dt
	var side := touch_side(bearing_of(a) * d, bearing_of(was) * d, half, from * d, to * d)
	if side == 0:
		return []
	var set_at := (to * d + half * side) * d
	var push := Vector2(cos(set_at), -sin(set_at)) * d   # the way the face moves there
	var along := v.dot(push)
	var leaf_speed := absf(spin) * r
	if side > 0:
		# Caught by the leading face, which checks a ball sliding in along
		# it toward the hinge, so the swat throws it across the doorway and
		# not into it. It leaves at least this fast.
		var out := a / r
		var slide := v.dot(out)
		if slide < 0.0:
			v -= out * slide * (1.0 - SWAT_GRIP)
		var want := minf(leaf_speed * bounce, cap)
		if along < want:
			v += push * (want - along)
	elif along > leaf_speed:
		# It ran into the back of the leaf: it comes off no faster than the
		# leaf is moving away, less a soft bounce.
		v += push * ((leaf_speed - 0.4 * (along - leaf_speed)) - along)
	return [Vector2(sin(set_at), cos(set_at)) * r, v, side]


## A point's bearing about the hinge (radians, 0 = out along the open leaf,
## a quarter turn = across the doorway), with the join in the numbers put
## straight behind the leaf's swing, where it never matters.
static func bearing_of(a: Vector2) -> float:
	return wrapf(atan2(a.x, a.y) - PI / 4, -PI, PI) + PI / 4


## Which face of the shutting leaf a ball touches this tick: 1 its leading
## face (the ball's centre was ahead of the leaf, which has now reached it),
## -1 its back (the centre was behind the leaf and the ball has run into it),
## 0 neither. `at` is the ball's bearing about the hinge and `was` its
## bearing a tick ago, `half` the angle its radius and half the leaf's
## thickness take up at its distance.
static func touch_side(at: float, was: float, half: float, from: float, to: float) -> int:
	if was >= from:
		return 1 if at - half < to else 0
	return -1 if at + half > to else 0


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
				if state == State.OPEN and _loiterer():
					slam(true)
		State.SLAM:
			_t += delta
			if _t >= SLAM_TIME:
				state = State.SHUT
				_t = 0.0
				_leaf.collision_layer = 1 if _solid and _has_collision() else 0
		State.SHUT:
			_t += delta
			if manned() and _has_collision() and _loiterer():
				_t = 0.0   # held shut; the wait starts once the ball has gone
				_solid = true
				_leaf.collision_layer = 1
			elif manned() and Time.get_ticks_msec() < _held_until:
				_t = 0.0   # held shut on another golfer's ball, for show
			if _t >= SHUT_TIME:
				state = State.OPENING
				_t = 0.0
				_leaf.collision_layer = 0   # `_sweep` moves the ball while it swings
		State.OPENING:
			_t += delta
			if _t >= OPEN_TIME:
				state = State.OPEN
				_t = 0.0
				_leaf.collision_layer = 1 if _has_collision() else 0
	if state != State.OPEN:
		var bearing := PI / 2 + angle()
		if _solid and _has_collision() and not is_equal_approx(bearing, _bearing):
			_sweep(_bearing, bearing, delta)
		_bearing = bearing
		_leaf.transform = Transform3D(Basis(Vector3.UP, angle()), hinge())
	if _kick_t > 0.0:
		_kick_t -= delta
		_cap()


## The leaf turned from bearing `from` to `to` this tick (radians about the
## hinge, 0 = open along local +Z, a quarter turn = shut). Any ball its
## leading face reached is set just in front of the face and leaves at least
## as fast as the face moves there, so the leaf never passes a ball (`swept`).
func _sweep(from: float, to: float, delta: float) -> void:
	var inv := global_transform.affine_inverse()
	var shutting := to > from
	for b in _area.get_overlapping_bodies():
		var ball := b as GolfBall
		if ball == null or ball.puppet:
			continue
		var p := inv * ball.global_position
		if p.y < -0.1 or p.y > HEIGHT:
			continue
		var v3 := inv.basis * ball.linear_velocity
		var hit := swept(Vector2(p.x + WIDTH / 2, p.z), Vector2(v3.x, v3.z), from, to, (to - from) / delta,
				maxf(KICK_MAX, _cap_speed), SWAT_BOUNCE if shutting else 1.0, delta)
		if hit.is_empty():
			continue
		ball.wake()
		var out: Vector2 = hit[0]
		var v: Vector2 = hit[1]
		ball.global_position = global_transform * Vector3(out.x - WIDTH / 2, p.y, out.y)
		var vel := global_transform.basis * Vector3(v.x, v3.y, v.y)
		ball.linear_velocity = vel
		# Rolling the new way at once: left spinning the old way, the green
		# would drag the ball back toward its old line.
		ball.angular_velocity = Vector3.UP.cross(vel) / GolfBall.RADIUS


## Keep a swatted ball's speed sane (the tick after the leaf met it).
func _cap() -> void:
	for b in _area.get_overlapping_bodies():
		if b is GolfBall and not (b as GolfBall).puppet:
			var v: Vector3 = (b as GolfBall).linear_velocity
			if v.length() > _cap_speed:
				(b as GolfBall).linear_velocity = v * (_cap_speed / v.length())


## Put away (hidden, nothing to hit, no watching) until `on` is false again:
## the door in a boss present (PrankFight), which stands in its gap only once
## the present is popped.
func set_dormant(on: bool) -> void:
	visible = not on
	var frame := get_node_or_null("Frame") as StaticBody3D
	if frame:
		frame.collision_layer = 0 if on else 1
	_leaf.collision_layer = 0 if on or state != State.OPEN and state != State.SHUT else 1
	_area.collision_mask = 0 if on else 2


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
	# One mesh a material (the door was 14 draws, each again for every
	# shadow split; now 7).
	HoleBuilder.merge_static(frame)
	HoleBuilder.merge_static(_leaf)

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
