class_name MovingPart
extends AnimatableBody3D
## Moving parts for hand-built holes (builder phase 3; Casey 2026-11-30:
## gates, sliding walls and pistons that fit the cozy crypt).
##   gate:          an iron portcullis across the lane that rises and drops.
##   sliding_wall:  a stone block that slides side to side.
##   piston:        a stone ram that shoots out of its housing and draws back.
## Each one runs on a cycle of `period` seconds, offset by `phase` (0..1 of a
## cycle), so several can be timed against each other. Motion is a function of
## time since the hole started, the same for every part, so later multiplayer
## can keep them in step by sharing the start time.
##
## A gate with `params.hold` (the boss hole's gate, 2026-12-18) runs no
## cycle: it stays shut until `release()` (the Mound-King falls), then lifts
## open in OPEN_TIME and stays open; `shut()` drops it again (the fight
## started over). `params.height` makes a taller portcullis.
##
## A resting golf ball is frozen (so contact jitter cannot make it creep);
## before each move the part looks for a ball in the way and wakes it, so
## the engine pushes it like any other body.

const TYPES := ["gate", "sliding_wall", "piston"]
## Defaults (params): sizes in metres, period in seconds.
const DEFAULTS := {
	"gate": {"width": 1.6, "lift": 0.35, "period": 4.0, "phase": 0.0},
	"sliding_wall": {"size": [0.6, 0.15, 0.2], "travel": 1.0, "period": 3.0, "phase": 0.0},
	"piston": {"size": [0.4, 0.15, 0.3], "travel": 0.6, "period": 3.0, "phase": 0.0},
}
const GATE_HEIGHT := 0.45
const GATE_THICK := 0.05
const OPEN_TIME := 2.5

var kind := "gate"
var params := {}
## Where the part sits at rest (closed gate, wall at one end, ram drawn in).
var home := Transform3D.IDENTITY
## Shared clock: every part reads time from the same physics frame count,
## so the parts on the bench model, in the test-ball copy and in play stay in
## step. `restart_clock()` sets time 0 (main.gd calls it when a hole starts).
static var clock_origin := 0
## Set for tests: a fixed time instead of the clock (NAN = use the clock).
var time_override := NAN
## Held gates: how open (0..1) and since when it was released (NAN: shut).
var _released_at := NAN
var _shape: Shape3D
var _shape_xf := Transform3D.IDENTITY   # the collision shape's transform in body space


static func create(type: String, p: Dictionary, xf: Transform3D, theme: HoleTheme) -> MovingPart:
	var m := MovingPart.new()
	m.kind = type
	m.params = (DEFAULTS.get(type, {}) as Dictionary).duplicate(true)
	m.params.merge(p, true)
	m.home = xf
	m.transform = xf
	m.sync_to_physics = true
	m.name = type.capitalize().replace(" ", "")
	# Rail material for every part, so the ball bounces off them like a rail
	# (a zero-bounce piston made the ball thud and stop dead: Casey 2026-11-30).
	m.physics_material_override = BallPhysics.wall_material()
	m._build(theme)
	m._merge_boxes()
	return m


func period() -> float:
	return maxf(0.5, float(params.get("period", 3.0)))


## Where the part is at time t, as an offset from home (in its own axes).
func offset_at(t: float) -> Vector3:
	if is_held():
		var k := 0.0 if is_nan(_released_at) else smoothstep(0.0, OPEN_TIME, t - _released_at)
		return Vector3(0, float(params.get("lift", 0.35)) * k, 0)
	var u := fposmod(t / period() + float(params.get("phase", 0.0)), 1.0)
	match kind:
		"gate":
			# Closed half the cycle, open the other half, easing between.
			var open := smoothstep(0.0, 0.15, u) * (1.0 - smoothstep(0.5, 0.65, u))
			return Vector3(0, float(params.get("lift", 0.35)) * open, 0)
		"sliding_wall":
			return Vector3(float(params.get("travel", 1.0)) * (0.5 - 0.5 * cos(TAU * u)), 0, 0)
		"piston":
			# Quick shot out (first 12% of the cycle), hold, slow draw back.
			var out := 0.0
			if u < 0.12:
				out = u / 0.12
			elif u < 0.4:
				out = 1.0
			elif u < 0.8:
				out = 1.0 - (u - 0.4) / 0.4
			return Vector3(0, 0, -float(params.get("travel", 0.6)) * out)
	return Vector3.ZERO


## A held gate: shut until release() (see the class notes).
func is_held() -> bool:
	return kind == "gate" and String(params.get("hold", "")) != ""


func release() -> void:
	if is_nan(_released_at):
		_released_at = time()


func shut() -> void:
	_released_at = NAN


func is_open() -> bool:
	return not is_nan(_released_at)


static func restart_clock() -> void:
	clock_origin = Engine.get_physics_frames()


static func now() -> float:
	return float(Engine.get_physics_frames() - clock_origin) / Engine.physics_ticks_per_second


func time() -> float:
	return time_override if not is_nan(time_override) else MovingPart.now()


func _ready() -> void:
	transform = home.translated_local(offset_at(time()))


func _physics_process(_delta: float) -> void:
	var next := home.translated_local(offset_at(time()))
	# Parts on the bench model have no collision (stripped): nothing to wake.
	if collision_layer != 0:
		_wake_balls(next)
	transform = next


## Wake any resting ball the part is about to move into.
func _wake_balls(next: Transform3D) -> void:
	if _shape == null or not is_inside_tree():
		return
	# Only when it actually moves this step.
	if next.origin.is_equal_approx(transform.origin):
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	var parent := get_parent_node_3d()
	q.transform = (parent.global_transform * next if parent else next) * _shape_xf
	q.collision_mask = 2   # the ball
	q.margin = 0.01
	for hit in space.intersect_shape(q, 4):
		var b: Object = hit.get("collider")
		if b is GolfBall:
			(b as GolfBall).wake()


# --- Looks (cozy crypt) -----------------------------------------------------------

func _build(theme: HoleTheme) -> void:
	if theme.tile_kit:
		_build_kit(theme)
		return
	var stone := theme.material("stone_dark")
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("#2B2A30")
	iron.metallic = 0.6
	iron.roughness = 0.45
	var brass := theme.material("gold")
	match kind:
		"gate":
			var w := float(params.get("width", 1.6))
			var gh := float(params.get("height", GATE_HEIGHT))
			_collision(Vector3(w, gh, GATE_THICK), Vector3(0, gh / 2, 0))
			# Vertical bars, a top and a middle rail, brass points at the foot.
			var n := maxi(3, roundi(w / 0.12))
			var bar := 0.022 * maxf(1.0, gh / GATE_HEIGHT * 0.6)
			for i in n + 1:
				var x := -w / 2 + w * i / n
				_box(Vector3(bar, gh, bar), Vector3(x, gh / 2, 0), iron)
				_box(Vector3(0.03, 0.03, 0.03), Vector3(x, 0.012, 0), brass)
			var rails := [gh - 0.02, gh * 0.45] if gh <= GATE_HEIGHT else [gh - 0.03, gh * 0.68, gh * 0.36, 0.08]
			for y in rails:
				_box(Vector3(w, 0.03 * maxf(1.0, gh / GATE_HEIGHT * 0.5), 0.03), Vector3(0, y, 0), iron)
		"sliding_wall":
			var sz: Array = params.get("size", [0.6, 0.15, 0.2])
			var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
			_collision(size, Vector3(0, size.y / 2, 0))
			_box(size, Vector3(0, size.y / 2, 0), stone)
			_box(Vector3(size.x * 0.7, 0.006, 0.03), Vector3(0, size.y + 0.003, 0), theme.material("accent"))
		"piston":
			var sz: Array = params.get("size", [0.4, 0.15, 0.3])
			var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
			_collision(size, Vector3(0, size.y / 2, 0))
			_box(size, Vector3(0, size.y / 2, 0), stone)
			# Brass face plate on the pushing side (local -Z).
			_box(Vector3(size.x * 0.85, size.y * 0.7, 0.012), Vector3(0, size.y / 2, -size.z / 2 - 0.006), brass)


## The same parts in the tile kit's stone, wood and iron (TileKit). Same
## collision boxes; each fills its box, so the ball meets what it sees.
func _build_kit(theme: HoleTheme) -> void:
	TileKit.use(theme)
	if kind == "gate":
		var w := float(params.get("width", 1.6))
		var gh := float(params.get("height", GATE_HEIGHT))
		_collision(Vector3(w, gh, GATE_THICK), Vector3(0, gh / 2, 0))
		add_child(TileKit.portcullis(w, gh, GATE_THICK))
		return
	var sz: Array = params.get("size", [0.6, 0.15, 0.2])
	var size := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	_collision(size, Vector3(0, size.y / 2, 0))
	add_child(TileKit.block(size, Transform3D.IDENTITY))
	if kind == "sliding_wall":
		_box(Vector3(size.x * 0.7, 0.006, 0.03), Vector3(0, size.y + 0.001, 0), theme.material("accent"))
	else:
		# Brass face plate on the pushing side (local -Z).
		_box(Vector3(size.x * 0.85, size.y * 0.7, 0.012), Vector3(0, size.y / 2, -size.z / 2 - 0.006), theme.material("gold"))


## One mesh per material for all the boxes (a portcullis was 30 draw calls).
func _merge_boxes() -> void:
	var by_mat := {}
	for c in get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if not by_mat.has(mi.material_override):
				by_mat[mi.material_override] = []
			by_mat[mi.material_override].append(mi)
	for mat in by_mat:
		var list: Array = by_mat[mat]
		if list.size() < 2:
			continue
		var st := SurfaceTool.new()
		for mi: MeshInstance3D in list:
			st.append_from(mi.mesh, 0, mi.transform)
			remove_child(mi)
			mi.free()
		var merged := MeshInstance3D.new()
		merged.name = "Bars"
		merged.mesh = st.commit()
		merged.material_override = mat
		add_child(merged)


func _collision(size: Vector3, at: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = at
	add_child(cs)
	_shape = box
	_shape_xf = Transform3D(Basis.IDENTITY, at)


func _box(size: Vector3, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	add_child(mi)


## The piston's housing stays put behind the ram (built by HoleBuilder as
## part of the walls).
static func piston_housing_size(p: Dictionary) -> Vector3:
	var sz: Array = p.get("size", [0.4, 0.15, 0.3])
	return Vector3(float(sz[0]) + 0.08, float(sz[1]) + 0.05, 0.25)
