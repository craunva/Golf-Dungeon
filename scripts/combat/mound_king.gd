class_name MoundKing
extends Node3D
## Jarl Haugbui, the Mound-King (Chapter 1 boss, design doc step 3): a giant
## carved and painted board on a burial-ship prow throne, like the enemies'
## boards (CarvedArt; carved by tools/enemy_art/bosses.py, which keeps to the
## grids below). Grumpy and theatrical, not horror.
##
## Boards (Casey, 2026-12-18): seated (about 3 m, phases 1-2) and standing
## (about 4 m, phase 3), each idle, staff RAISED (while his attack is marked
## in the players' turn) and staff POINTED FORWARD (when it fires in the
## enemy phase); a crown board that cracks in three steps, one per hit. He
## jolts back on each hit and at defeat topples forward and crumbles. The
## throne and figure stand on a stone plinth: the only collision, a low
## wall the ball bounces off (he never touches a ball). Fixed facing: the
## picture faces local +Z like every cutout.
##
## Draw calls: plinth, throne, figure, crown (4). One figure quad: a pose
## change swaps its texture, not the mesh.

const IDLE := "idle"
const RAISED := "raised"
const FORWARD := "forward"
const POSES := [IDLE, RAISED, FORWARD]
## Board widths (m); heights follow the grid's aspect.
const SEATED_W := 2.8
const STANDING_W := 2.6
const THRONE_W := 3.4
const CROWN_W := 0.9
const SEATED_GRID := Vector2i(256, 300)
const STANDING_GRID := Vector2i(256, 400)
const THRONE_GRID := Vector2i(256, 320)
const CROWN_GRID := Vector2i(128, 64)
## Head top on the grid (both postures), where the crown sits.
const HEAD_TOP := 28.0
const PLINTH := Vector3(3.6, 0.25, 1.3)

var pose := IDLE
var standing := false
var cracks := 0
var fallen := false

var _figure: MeshInstance3D
var _crown: MeshInstance3D
var _throne: MeshInstance3D
var _tipper: Node3D
var _figure_mat: StandardMaterial3D
var _crown_mat: StandardMaterial3D
var _tween: Tween



static func make() -> MoundKing:
	var k := MoundKing.new()
	k.name = "MoundKing"
	return k


func _ready() -> void:
	var body := StaticBody3D.new()
	body.name = "Plinth"
	body.collision_layer = 1
	body.collision_mask = 0
	body.physics_material_override = BallPhysics.wall_material()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = PLINTH
	cs.shape = box
	cs.position = Vector3(0, PLINTH.y / 2, 0)
	body.add_child(cs)
	var pm := MeshInstance3D.new()
	pm.name = "Stone"
	var bm := BoxMesh.new()
	bm.size = PLINTH
	pm.mesh = bm
	pm.position = cs.position
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.36, 0.35, 0.37)
	stone.roughness = 0.95
	pm.material_override = stone
	body.add_child(pm)
	add_child(body)
	_throne = _board("Throne", "mound_king_throne", THRONE_W, THRONE_GRID)
	_throne.position = Vector3(0, PLINTH.y, -PLINTH.z / 2 + 0.1)
	add_child(_throne)
	_tipper = Node3D.new()
	_tipper.name = "Tipper"
	_tipper.position = Vector3(0, PLINTH.y, -0.15)
	add_child(_tipper)
	_figure = _board("Figure", "mound_king_" + _figure_key(), SEATED_W, SEATED_GRID)
	_figure_mat = _figure.material_override
	_tipper.add_child(_figure)
	_crown = _board("Crown", "mound_king_crown_0", CROWN_W, CROWN_GRID)
	_crown_mat = _crown.material_override
	_crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tipper.add_child(_crown)
	_apply()
	_task = WorkerThreadPool.add_task(prepare, false, "MoundKing boards")


var _task := -1


func _exit_tree() -> void:
	if _task >= 0:
		ThreadJoin.wait_task(_task)
		_task = -1


## A picture quad standing on its bottom edge.
func _board(n: String, key: String, width: float, grid: Vector2i) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = n
	var mesh := QuadMesh.new()
	var size := Vector2(width, width * grid.y / grid.x)
	mesh.size = size
	mesh.center_offset = Vector3(0, size.y / 2, 0)
	q.mesh = mesh
	q.material_override = CarvedArt.material(key)   # one draw; his back faces the wall
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	return q


func _figure_key() -> String:
	return "%s_%s" % ["standing" if standing else "seated", pose]


## Show the boss state: pose (IDLE / RAISED / FORWARD), posture and crown cracks.
func show_state(new_pose: String, is_standing: bool, crown_cracks: int) -> void:
	var hit := crown_cracks > cracks
	pose = new_pose if new_pose in POSES else IDLE
	standing = is_standing
	cracks = clampi(crown_cracks, 0, 3)
	if is_inside_tree():
		_apply()
		if hit and not fallen:
			jolt()


func _apply() -> void:
	if _figure == null:
		return
	CarvedArt.wear(_figure_mat, "mound_king_" + _figure_key())
	var w := STANDING_W if standing else SEATED_W
	var grid := STANDING_GRID if standing else SEATED_GRID
	var size := Vector2(w, w * grid.y / grid.x)
	var qm := _figure.mesh as QuadMesh
	qm.size = size
	qm.center_offset = Vector3(0, size.y / 2, 0)
	CarvedArt.wear(_crown_mat, "mound_king_crown_%d" % cracks)
	# The crown sits on the helm's top.
	_crown.position = Vector3(0, size.y * (1.0 - HEAD_TOP / grid.y) - 0.08, 0.02)


func figure_height() -> float:
	return (_figure.mesh as QuadMesh).size.y if _figure else 0.0


## A hit: he rocks back and the crown hops.
func jolt() -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_tipper, "rotation:x", deg_to_rad(-9.0), 0.12).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_tipper, "rotation:x", 0.0, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var ct := create_tween()
	var y := _crown.position.y
	ct.tween_property(_crown, "position:y", y + 0.25, 0.12)
	ct.tween_property(_crown, "position:y", y, 0.3).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


## Defeat: he topples forward off the throne, face down toward the field
## (Casey 2026-12-18), and crumbles to scraps.
func topple() -> void:
	if fallen:
		return
	fallen = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_tipper, "rotation:x", PI / 2, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_scraps)
	_tween.tween_property(_tipper, "scale", Vector3(0.01, 0.01, 0.01), 0.5)
	_tween.tween_callback(func(): _tipper.visible = false)
	CombatSound.play(self, global_position + Vector3(0, 1.5, 0), "crumble", 0.0)


## Back on the throne (the fight started over).
func stand_up() -> void:
	if _tween:
		_tween.kill()
	fallen = false
	_tipper.rotation = Vector3.ZERO
	_tipper.scale = Vector3.ONE
	_tipper.visible = true


func _scraps() -> void:
	var p := CPUParticles3D.new()
	p.name = "Scraps"
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 60
	p.lifetime = 1.4
	var m := BoxMesh.new()
	m.size = Vector3(0.14, 0.01, 0.1)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.35, 0.2)   # wood chips
	m.material = mat
	p.mesh = m
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(1.2, 0.2, 1.2)
	p.direction = Vector3.UP
	p.spread = 60.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.5
	p.gravity = Vector3(0, -7, 0)
	p.angular_velocity_min = -300
	p.angular_velocity_max = 300
	p.position = Vector3(0, PLINTH.y + 0.3, 1.6)   # where he lands, face down
	add_child(p)
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)


# ---------------------------------------------------------------- pictures

const KEYS := ["seated_idle", "throne", "crown_0", "seated_raised", "seated_forward", "standing_idle",
		"standing_raised", "standing_forward", "crown_1", "crown_2", "crown_3"]


## A board's picture: "seated_<pose>", "standing_<pose>", "throne", "crown_<n>".
static func texture(key: String) -> Texture2D:
	return CarvedArt.picture("mound_king_" + key)


## Reads every picture not read yet (any thread): _ready starts this on a
## worker so a pose change mid-fight doesn't stall a frame.
static func prepare() -> void:
	CarvedArt.prepare(KEYS.map(func(k): return "mound_king_" + k))
