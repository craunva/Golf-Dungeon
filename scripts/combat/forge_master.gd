class_name ForgeMaster
extends Node3D
## The Forge-Master (chapter 5's boss, ForgeFight): a great dwarf smith behind
## the great anvil, a carved and painted board like the Mound-King and the
## Wind-Eagle (CarvedArt; carved by tools/enemy_art/bosses.py on the grids
## below). Stern, not a horror.
##
## One figure board whose picture is swapped by pose:
##   REST    his hammer laid on the anvil
##   RAISED  the hammer over his head: his attack is marked (golfers' turn)
##   STRUCK  the hammer down on the anvil: it fires
## The corruption is a dark iron mask of three plates, a small board of its
## own over his face: a hit breaks one away (`plates` left), and freed his
## own face looks out and his apron is warm brown again. In phase 3 he steps
## up on the block behind the anvil (`up`).
##
## The anvil (forge_great_anvil) and his block are props with collision the
## ball bounces off; he has none. Fixed facing: local +Z like every cutout.
## Draw calls: anvil and block, figure, mask (3), and for a moment a falling
## plate.

const REST := "rest"
const RAISED := "raised"
const STRUCK := "struck"
const POSES := [REST, RAISED, STRUCK]
const PLATES := 3
const GRID := Vector2i(256, 288)
const MASK_GRID := Vector2i(96, 96)
## Board width (m); height follows the grid's aspect.
const WIDTH := 5.4
## The middle of his face on the figure's grid (the mask's middle).
const FACE := Vector2(128, 104)
## The anvil's place before him and the block he stands on.
const ANVIL := Vector3(0, 0, 0.9)
const BLOCK := Vector3(5.2, 0.7, 1.5)
const STAND := Vector3(0, 0.7, -0.75)
const STAND_UP := Vector3(0, 1.5, -0.75)

var pose := REST
var plates := PLATES
var up := false
var freed := false

var _figure: MeshInstance3D
var _mask: MeshInstance3D
var _rocker: Node3D
var _tween: Tween
var _task := -1

const KEYS := ["dark_rest", "mask_3", "dark_raised", "dark_struck", "mask_2", "mask_1", "warm_rest"]


static func make() -> ForgeMaster:
	var m := ForgeMaster.new()
	m.name = "ForgeMaster"
	return m


func _ready() -> void:
	TileKit.use(HoleTheme.get_theme("forge_hall"))
	var bag := TileKit.Bag.new()
	bag.add_at("forge_great_anvil", Transform3D(Basis.IDENTITY, ANVIL))
	add_child(TileKit.block(BLOCK, Transform3D(Basis.IDENTITY, Vector3(0, 0, STAND.z - 0.1))))
	add_child(bag.node("Anvil", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))
	var body := StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = 1
	body.collision_mask = 0
	body.physics_material_override = BallPhysics.wall_material()
	for b: Array in [[Vector3(3.4, 2.4, 1.8), ANVIL + Vector3(0, 1.2, 0)], [BLOCK, Vector3(0, BLOCK.y / 2, STAND.z - 0.1)]]:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[0]
		cs.shape = shape
		cs.position = b[1]
		body.add_child(cs)
	add_child(body)
	_rocker = Node3D.new()
	_rocker.name = "Rocker"
	add_child(_rocker)
	_figure = _board("Figure", "forge_master_" + _figure_key(), WIDTH, GRID)
	_rocker.add_child(_figure)
	_mask = _board("Mask", "forge_master_mask_%d" % maxi(1, plates), WIDTH * MASK_GRID.x / GRID.x, MASK_GRID)
	_mask.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocker.add_child(_mask)
	var px := WIDTH / GRID.x
	_mask.position = Vector3((FACE.x - GRID.x / 2.0) * px, (GRID.y - FACE.y - MASK_GRID.y / 2.0) * px, 0.05)
	_rocker.position = _stand()
	_apply()
	_task = WorkerThreadPool.add_task(prepare, false, "ForgeMaster boards")


func _exit_tree() -> void:
	if _task >= 0:
		ThreadJoin.wait_task(_task)
		_task = -1


func _board(n: String, key: String, width: float, grid: Vector2i) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = n
	var mesh := QuadMesh.new()
	mesh.size = Vector2(width, width * grid.y / grid.x)
	mesh.center_offset = Vector3(0, mesh.size.y / 2, 0)
	q.mesh = mesh
	q.material_override = CarvedArt.material(key)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	return q


func _figure_key() -> String:
	return "%s_%s" % ["warm" if freed else "dark", pose]


func _stand() -> Vector3:
	return STAND_UP if up else STAND


## Show the fight: his pose, whether he has stepped up, the mask's plates
## left and whether he is freed.
func show_state(new_pose: String, stepped_up: bool, plates_left: int, is_freed := false) -> void:
	var hit := plates_left < plates
	var moved := stepped_up != up
	pose = new_pose if new_pose in POSES else REST
	up = stepped_up
	plates = clampi(plates_left, 0, PLATES)
	freed = is_freed
	if not is_inside_tree() or _figure == null:
		return
	_apply()
	if moved:
		if _tween:
			_tween.kill()
		_rocker.rotation = Vector3.ZERO
		_tween = create_tween()
		_tween.tween_property(_rocker, "position", _stand(), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	elif hit:
		jolt()
	if hit:
		_drop_plate()


func _apply() -> void:
	CarvedArt.wear(_figure.material_override, "forge_master_" + _figure_key())
	_mask.visible = plates > 0 and not freed
	if plates > 0:
		CarvedArt.wear(_mask.material_override, "forge_master_mask_%d" % plates)


## A hit: he rocks back.
func jolt() -> void:
	if _tween:
		_tween.kill()
	_rocker.position = _stand()
	_tween = create_tween()
	_tween.tween_property(_rocker, "rotation:x", deg_to_rad(-9.0), 0.12).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_rocker, "rotation:x", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## The fight from the start: masked, hammer at rest.
func reset() -> void:
	if _tween:
		_tween.kill()
	pose = REST
	plates = PLATES
	up = false
	freed = false
	if _figure:
		_rocker.rotation = Vector3.ZERO
		_rocker.position = _stand()
		_apply()


## A plate of the mask tumbles down in front of the anvil and is gone.
func _drop_plate() -> void:
	var f := MeshInstance3D.new()
	f.name = "Plate"
	f.mesh = PaletteModels.mesh("forge_mask_plate")
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position = _rocker.position + _mask.position + Vector3(0, 1.0, 0.2)
	add_child(f)
	var tw := f.create_tween()
	tw.set_parallel(true)
	tw.tween_property(f, "position:y", 0.1, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(f, "position:z", ANVIL.z + 1.7, 0.9)
	tw.tween_property(f, "rotation", Vector3(5.2, 0.8, 2.4), 0.9)
	tw.tween_property(f, "scale", Vector3.ONE * 0.01, 0.4).set_delay(1.8)
	tw.chain().tween_callback(f.queue_free)


## Visible meshes (the draw calls he costs at rest).
func draws() -> int:
	var n := 0
	for m in find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).is_visible_in_tree():
			n += 1
	return n


# ---------------------------------------------------------------- pictures

## A board's picture: "dark_<pose>", "warm_<pose>" or "mask_<plates>".
static func texture(key: String) -> Texture2D:
	return CarvedArt.picture("forge_master_" + key)


## Reads the pictures a fight needs (any thread), so a pose change mid-fight
## doesn't stall a frame.
static func prepare() -> void:
	CarvedArt.prepare(KEYS.map(func(k): return "forge_master_" + k))
