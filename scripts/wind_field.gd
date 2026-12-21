class_name WindField
extends RefCounted
## The wind lanes of one hole (chapter 2 "The Ascent", 2026-12-21): plain
## data the ball, the planner and the lane's look all read.
##
## A lane is a `wind` object (HoleData.objects): the object stands at the
## middle of the lane, the wind blows towards its local -Z (north at r = 0,
## like a kicker climbs), and params are
##   size      [width, length] in metres (across the wind, along it)
##   strength  the push in m/s^2 (default BallPhysics.WIND_ACCEL)
##   horn      false to leave out the carved horn at the upwind end
##   horn_x    how far across the lane (m, + = its local +X) the horn stands
##             from the middle of the upwind end: a lane that runs along a
##             fairway puts it outside the rail
##   vane      [across, along] (m, in the lane's own frame: + across = its
##             local +X, + along = upwind): a weather vane stands there
##             instead of the horn, its pennant turning with the wind (for a
##             lane a boss turns, see EagleFight)
## Wind is terrain, never an upgrade: inside a lane the ball is pushed with a
## steady acceleration, like a slope that is not there; outside it nothing
## changes. It pushes a ball in the air above the lane too (HEIGHT). Lanes
## may overlap: their pushes add.

const TYPE := "wind"
## Smallest and largest lane (m) and push (m/s^2) the workshop offers.
const MIN_SIZE := 0.5
const MAX_SIZE := 12.0
const MIN_STRENGTH := 0.25
const MAX_STRENGTH := 3.0
const STRENGTH_STEP := 0.25
## A lane reaches this far above its floor (m) and a little below it.
const HEIGHT := 2.5
const BELOW := 0.3

## One entry a lane: {index (object), c: Vector2 (middle), y (floor height),
## half: Vector2 (half width, half length), rot (radians about up), ax:
## Vector2 (unit, hole x and z: the lane's own "along", the way it was laid),
## dir: Vector2 (unit, the way the wind blows now; = ax unless set_wind
## turned it), accel (m/s^2), horn: bool, horn_x, and vane: Vector2 when the
## lane has a weather vane}.
var lanes: Array[Dictionary] = []
## Counts changes to the lanes (a boss turning the wind): looks refresh on it.
var rev := 0


static func is_wind(o: Dictionary) -> bool:
	return String(o.get("type", "")) == TYPE


## The lane a `wind` object makes (see `lanes`).
static func lane_of(o: Dictionary, index := -1) -> Dictionary:
	var params: Dictionary = o.get("params", {})
	var sz: Array = params.get("size", [1.5, 2.0])
	var w := clampf(float(sz[0]) if sz.size() >= 1 else 1.5, MIN_SIZE, MAX_SIZE)
	var l := clampf(float(sz[1]) if sz.size() >= 2 else 2.0, MIN_SIZE, MAX_SIZE)
	var at := HoleBuilder.object_point(o)
	var rot := deg_to_rad(float(o.get("r", 0)))
	var fwd := Basis(Vector3.UP, rot) * Vector3(0, 0, -1)
	var ax := Vector2(fwd.x, fwd.z).normalized()
	var lane := {"index": index, "c": Vector2(at.x, at.z), "y": at.y, "half": Vector2(w, l) / 2.0, "rot": rot,
			"ax": ax, "dir": ax,
			"accel": clampf(float(params.get("strength", BallPhysics.WIND_ACCEL)), 0.0, MAX_STRENGTH),
			"horn": bool(params.get("horn", true)), "horn_x": float(params.get("horn_x", 0.0))}
	var vane: Variant = params.get("vane")
	if vane is Array and (vane as Array).size() >= 2:
		lane["vane"] = Vector2(float(vane[0]), float(vane[1]))
	return lane


## The hole's wind, or null when it has none.
static func from_hole(h: HoleData) -> WindField:
	var out: WindField = null
	for i in h.objects.size():
		if not is_wind(h.objects[i]):
			continue
		if out == null:
			out = WindField.new()
		out.lanes.append(lane_of(h.objects[i], i))
	return out


## A point in a lane's own frame: x across the wind, y along it (+ = upwind).
static func to_lane(lane: Dictionary, p: Vector2) -> Vector2:
	var d: Vector2 = lane.ax
	var q: Vector2 = p - lane.c
	# The lane's local +X is its "along" turned a quarter to the right seen from above.
	return Vector2(q.dot(Vector2(-d.y, d.x)), -q.dot(d))


## A lane's own point (x across, y along with + = upwind) in hole x and z.
static func from_lane(lane: Dictionary, q: Vector2) -> Vector2:
	var d: Vector2 = lane.ax
	return (lane.c as Vector2) + Vector2(-d.y, d.x) * q.x - d * q.y


static func inside(lane: Dictionary, p: Vector2, grow := 0.0) -> bool:
	var q := to_lane(lane, p)
	return absf(q.x) <= lane.half.x + grow and absf(q.y) <= lane.half.y + grow


## The push (m/s^2, hole x and z) on a ball over p, whatever its height.
func accel2(p: Vector2) -> Vector2:
	var a := Vector2.ZERO
	for lane in lanes:
		if inside(lane, p):
			a += (lane.dir as Vector2) * float(lane.accel)
	return a


## The push (m/s^2) on a ball at p: only in a lane and within its height.
func accel_at(p: Vector3) -> Vector3:
	var a := Vector3.ZERO
	var p2 := Vector2(p.x, p.z)
	for lane in lanes:
		var y: float = lane.y
		if p.y < y - BELOW or p.y > y + HEIGHT or not inside(lane, p2):
			continue
		var d: Vector2 = lane.dir
		a += Vector3(d.x, 0.0, d.y) * float(lane.accel)
	return a


## Is p in a lane (or within `grow` of one)?
func in_lane(p: Vector2, grow := 0.0) -> bool:
	for lane in lanes:
		if inside(lane, p, grow):
			return true
	return false


## Does the straight line a -> b pass through a lane?
func crosses(a: Vector2, b: Vector2) -> bool:
	var n := maxi(1, ceili(a.distance_to(b) / 0.1))
	for k in n + 1:
		if in_lane(a.lerp(b, float(k) / n)):
			return true
	return false


## Turn lane `i` to blow along `dir` (hole x and z) at `accel` (a boss
## changing the wind). The lane's rectangle stays where it is.
func set_wind(i: int, dir: Vector2, accel := -1.0) -> void:
	if i < 0 or i >= lanes.size() or dir.length_squared() < 1e-6:
		return
	lanes[i].dir = dir.normalized()
	if accel >= 0.0:
		lanes[i].accel = accel
	rev += 1
