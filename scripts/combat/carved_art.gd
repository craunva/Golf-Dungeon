class_name CarvedArt
extends RefCounted
## The big carved boards: the bosses and the forest's animals. Their pictures
## are carved and baked by `tools/enemy_art` (bosses.py) into `assets/bosses/`
## as <name>_front.png (paint, clear where the board is sawn away) and
## <name>_normal.png (the carving's relief), like the enemies' (Cutout).
## A board is a quad with one material; a pose change swaps its two textures.

const DIR := "res://assets/bosses/"

static var _loaded := {}
static var _lock := Mutex.new()


## A board's picture ("front") or relief ("normal"), read once and kept. Any
## thread: `prepare` reads ahead so a pose change mid-fight costs no frame.
static func picture(board: String, part := "front") -> Texture2D:
	var key := board + ":" + part
	_lock.lock()
	var tex: Texture2D = _loaded.get(key)
	_lock.unlock()
	if tex == null:
		tex = load("%s%s_%s.png" % [DIR, board, part])
		_lock.lock()
		_loaded[key] = tex
		_lock.unlock()
	return tex


static func prepare(boards: Array) -> void:
	for b in boards:
		picture(b, "front")
		picture(b, "normal")


static func ready_ahead(board: String) -> bool:
	_lock.lock()
	var out := _loaded.has(board + ":front") and _loaded.has(board + ":normal")
	_lock.unlock()
	return out


## The material every such board wears: sawn out by the picture's alpha, the
## same from behind (one draw).
static func material(board := "") -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mat.normal_enabled = true
	if board != "":
		wear(mat, board)
	return mat


## Put a board's picture and relief on a material.
static func wear(mat: StandardMaterial3D, board: String) -> void:
	mat.albedo_texture = picture(board, "front")
	mat.normal_texture = picture(board, "normal")


## A picture's pixels, readable (the pictures are stored compressed).
static func pixels(tex: Texture2D) -> Image:
	return Cutout.pixels(tex)


## A picture quad standing on its bottom edge, `width` m wide, as tall as
## its picture makes it.
static func quad(node_name: String, board: String, width: float) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = node_name
	var tex := picture(board)
	var mesh := QuadMesh.new()
	var size := Vector2(width, width * tex.get_height() / float(tex.get_width()))
	mesh.size = size
	mesh.center_offset = Vector3(0, size.y / 2, 0)
	q.mesh = mesh
	q.material_override = material(board)
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	return q
