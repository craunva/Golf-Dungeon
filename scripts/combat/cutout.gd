class_name Cutout
extends StaticBody3D
## A cardboard cutout enemy on a little wooden stand (combat design doc): a
## flat painted picture standing where the hole's builder put it, facing the
## way they turned it (Casey, 2026-12-01: fixed objects, so a hole can be
## built around the bounces). The picture faces local +Z; HoleBuilder turns
## the whole node by the object's `r`.
##
## For the ball it is a thin flat board with rail bounce (70%,
## `BallPhysics.wall_material`) cut to the picture's outline (the convex hull
## of the painted silhouette, `outline`), so a ball glancing off its face or
## edge goes where a rail would send it, and a ball in the air meets it as
## high as the picture stands (Casey, 2026-12-13: it used to be a 0.3 m box
## under pictures 0.5-0.8 m tall, so a jumping ball flew through the top).
##
## A ball hitting it tips it over away from the ball; it crumbles into
## cardboard scraps and is gone, so it never becomes a bump for later shots
## (Casey). Only CombatPlay knocks it down (on our own ball's touch); in a
## world without CombatPlay (the bot, the workshop's test ball) it is just a
## board. The pictures are painted in code at first use (no image files).

## Our own ball (not a puppet) touched it. CombatPlay records the knockdown.
signal hit(cutout: Cutout, ball: GolfBall)

## The board's thickness (its outline follows the picture, `outline`).
const THICKNESS := 0.04
## The touch sensor reaches this much past the board on every side.
const TOUCH_GROW := 0.015
## The picture's bottom edge sits this far above the floor, on the foot.
const LIFT := 0.035
## The wooden foot's height.
const FOOT_HEIGHT := 0.04
## Foot width per kind (the picture's silhouette near the floor).
const BODY_WIDTH := {CombatRules.SLIME: 0.44, CombatRules.CASTER: 0.42, CombatRules.PATROLLER: 0.4,
		CombatRules.SHIELD: 0.9, CombatRules.BOWLER: 0.5, CombatRules.RUNE_STONE: 0.42,
		CombatRules.SNOWMAN: 0.42, CombatRules.NUTCRACKER: 0.32, CombatRules.DOOR_SLAMMER: 0.32, CombatRules.PRESENT_LAD: 0.3,
		CombatRules.BELLOWS_DWARF: 0.42, CombatRules.SUMMONER: 0.42}
## Picture width in metres (0.5 unless listed); height follows the picture's aspect.
const WIDTH := 0.5
const WIDTHS := {CombatRules.SHIELD: 0.95, CombatRules.BOWLER: 0.6}
## Picture height on the 128-wide paint grid (128 unless listed).
const GRID_HEIGHT := {CombatRules.CASTER: 176, CombatRules.PATROLLER: 176, CombatRules.SHIELD: 80, CombatRules.BOWLER: 160,
		CombatRules.RUNE_STONE: 160, CombatRules.SNOWMAN: 160, CombatRules.NUTCRACKER: 176, CombatRules.DOOR_SLAMMER: 176,
		CombatRules.BELLOWS_DWARF: 152, CombatRules.SUMMONER: 176}
## How long after the touch the collision goes, so the ball still bounces off.
## Looks: another picture for a kind, for a chapter whose enemies are the
## same enemies in other clothes (chapter 2's reef, 2026-12-21: the shield
## wall as ghost oarsmen at a ship's side, the caster as a raven on a broken
## yard, the troll bowler as a drowned deckhand with a barrel). A look keeps
## its kind's rules, picture size and foot, and stands within a few cm of
## its height (the planner goes by the kind); its board is cut to its own
## picture. A theme names its looks in `HoleTheme.enemy_looks`.
const LOOK_BASE := {"oarsmen": CombatRules.SHIELD, "raven": CombatRules.CASTER, "barrel_roller": CombatRules.BOWLER,
		"great_horn": CombatRules.RUNE_STONE, "strikers": CombatRules.SHIELD, "stoker": CombatRules.CASTER,
		"slag_roller": CombatRules.BOWLER, "slag": CombatRules.SLIME}
const SOLID_AFTER_HIT := 0.08
const TIP_TIME := 0.35
const CRUMBLE_TIME := 0.35

static var _textures := {}   # kind -> [front, back]

## The enemy's id in the rules: its index in the hole's objects.
var enemy_id := 0
var kind := CombatRules.SLIME
## The picture it wears: its kind, or one of LOOK_BASE's looks for that kind.
var look := CombatRules.SLIME
var knocked := false

var _pivot: Node3D
var _tipper: Node3D    # rotates about the stand's foot when knocked
var _tween: Tween


## The kind a picture key stands for: itself, or a look's kind.
static func base_of(key: String) -> String:
	return String(LOOK_BASE.get(key, key))


## `enemy_look`: a look of that kind (LOOK_BASE), else it wears its kind's picture.
static func make(id: int, enemy_kind: String, enemy_look := "") -> Cutout:
	var c := Cutout.new()
	c.enemy_id = id
	c.kind = enemy_kind
	c.look = enemy_look if String(LOOK_BASE.get(enemy_look, "")) == enemy_kind else enemy_kind
	c.name = "Enemy_%d_%s" % [id, enemy_kind]
	# Set here, not in _ready, so a caller can strip collision (the workshop
	# model) before it enters the tree.
	c.collision_layer = 1
	c.collision_mask = 0
	c.physics_material_override = BallPhysics.wall_material()
	var cs := CollisionShape3D.new()
	cs.name = "Board"
	cs.shape = board_shape(c.look)
	c.add_child(cs)
	return c


static func body_width(enemy_kind: String) -> float:
	return float(BODY_WIDTH.get(base_of(enemy_kind), 0.44))


## Picture size in metres (width, height) for a kind.
static func picture_size(enemy_kind: String) -> Vector2:
	var base := base_of(enemy_kind)
	var wide := float(WIDTHS.get(base, WIDTH))
	return Vector2(wide, wide * float(GRID_HEIGHT.get(base, 128)) / 128.0)


## How tall the cutout stands (m): the top of its painted silhouette.
static func height_of(enemy_kind: String) -> float:
	var top := 0.0
	for p in outline(enemy_kind):
		top = maxf(top, p.y)
	return top


static var _outlines := {}   # kind -> PackedVector2Array
static var _outlines_lock := Mutex.new()


## The board's outline in the cutout's local x (across) and y (up), metres:
## the convex hull of the painted picture's opaque pixels and the foot.
## Worked out once per kind from the same paint (any thread).
static func outline(enemy_kind: String) -> PackedVector2Array:
	_outlines_lock.lock()
	if not _carved_read:
		_read_carved()
	var have: bool = _outlines.has(enemy_kind)
	var out: PackedVector2Array = _outlines.get(enemy_kind, PackedVector2Array())
	_outlines_lock.unlock()
	if have:
		return out
	_images_lock.lock()
	var images: Array = _images.get(enemy_kind, [])
	_images_lock.unlock()
	if images.is_empty():
		images = paint_images(enemy_kind)
		_images_lock.lock()
		_images[enemy_kind] = images
		_images_lock.unlock()
	var img: Image = images[0]
	var size := picture_size(enemy_kind)
	var w := img.get_width()
	var h := img.get_height()
	var pts := PackedVector2Array()
	var half_foot := body_width(enemy_kind) / 2
	pts.append(Vector2(-half_foot, 0.0))
	pts.append(Vector2(half_foot, 0.0))
	pts.append(Vector2(-half_foot, FOOT_HEIGHT))
	pts.append(Vector2(half_foot, FOOT_HEIGHT))
	# Leftmost and rightmost opaque pixel of each row (both pixel edges).
	for y in range(0, h, PAINT_SCALE):
		var left := -1
		for x in w:
			if img.get_pixel(x, y).a > 0.5:
				left = x
				break
		if left < 0:
			continue
		var right := left
		for x in range(w - 1, left, -1):
			if img.get_pixel(x, y).a > 0.5:
				right = x
				break
		for yy in [y, mini(h, y + PAINT_SCALE)]:
			var py := LIFT + size.y * (1.0 - float(yy) / h)
			pts.append(Vector2((float(left) / w - 0.5) * size.x, py))
			pts.append(Vector2((float(right + 1) / w - 0.5) * size.x, py))
	out = Geometry2D.convex_hull(pts)
	if out.size() > 1 and out[0] == out[out.size() - 1]:
		out.remove_at(out.size() - 1)   # convex_hull closes the loop
	_outlines_lock.lock()
	_outlines[enemy_kind] = out
	_outlines_lock.unlock()
	return out


## Carved boards (2026-12-27; Casey found the pictures painted here from
## ovals and boxes "very AI drawn"): a kind or look with pictures in
## `assets/enemies/` wears those, a plank carved in low relief and painted,
## baked by `tools/enemy_art/make.py` as <look>_front.png, _back.png and
## _normal.png (the carving, so the hole's own lights rake across it). Its
## outline comes from `outlines.json` beside them, written by the same tool,
## so nothing has to read the pictures' pixels. A kind without them is still
## painted in code as before.
const ART_DIR := "res://assets/enemies/"
static var _carved_read := false
static var _carved := {}   # look -> the sawn edge: rings of points, wood on the left


## Reads outlines.json into `_outlines` (call with `_outlines_lock` held).
static func _read_carved() -> void:
	_carved_read = true
	if OS.get_environment("GOLF_OLD_ENEMIES") == "1":   # tools: the painted ones, to compare
		return
	var path := ART_DIR + "outlines.json"
	if not FileAccess.file_exists(path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return
	for key in data:
		if not ResourceLoader.exists(ART_DIR + String(key) + "_front.png"):
			continue
		var pts := PackedVector2Array()
		for p in data[key].outline:
			pts.append(Vector2(float(p[0]), float(p[1])))
		_outlines[String(key)] = pts
		var rings := []
		for ring in data[key].edge:
			var line := PackedVector2Array()
			for p in ring:
				line.append(Vector2(float(p[0]), float(p[1])))
			rings.append(line)
		_carved[String(key)] = rings


## Whether this kind or look wears a carved board.
static func is_carved(key: String) -> bool:
	_outlines_lock.lock()
	if not _carved_read:
		_read_carved()
	var out: bool = _carved.has(key)
	_outlines_lock.unlock()
	return out


## The board's collision: the outline as a thin slab. `grow` widens it on
## every side (the touch sensor).
static func board_shape(enemy_kind: String, grow := 0.0) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	var half_z := THICKNESS / 2 + grow
	for p in outline(enemy_kind):
		for g in ([Vector2.ZERO] if grow == 0.0 else [Vector2(-grow, -grow), Vector2(grow, -grow), Vector2(-grow, grow), Vector2(grow, grow)]):
			var q: Vector2 = p + g
			q.y = maxf(q.y, 0.0)
			pts.append(Vector3(q.x, q.y, -half_z))
			pts.append(Vector3(q.x, q.y, half_z))
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return shape


func _ready() -> void:
	var area := Area3D.new()
	area.name = "Touch"
	area.collision_layer = 0
	area.collision_mask = 2 if collision_layer != 0 else 0   # the ball (not on a stripped model)
	area.monitorable = false
	var acs := CollisionShape3D.new()
	acs.shape = board_shape(look, TOUCH_GROW)
	area.add_child(acs)
	area.body_entered.connect(_on_body)
	add_child(area)

	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	_tipper = Node3D.new()
	_tipper.name = "Tipper"
	_pivot.add_child(_tipper)
	_build_visual()


## Shared per kind and side (and one wood), so cutouts on a hole do not
## each bring new materials to set up on their first frame (2026-12-02
## load-time pass). Nothing changes a cutout's material later.
static var _materials := {}


static func _picture_material(enemy_kind: String, side: int, tex: Texture2D) -> StandardMaterial3D:
	var key := "%s:%d" % [enemy_kind, side]
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
		mat.roughness = 0.9
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_materials[key] = mat
	return _materials[key]


## Picture, back and stand as one mesh and one draw (2026-12-26; they were
## three, and a forge hole has five enemies), shared by every cutout with the
## same look. UV2.x says which is which (cutout.gdshader).
const SHADER := preload("res://scripts/themes/cutout.gdshader")
static var _meshes := {}   # look -> [the cutout, what casts its shadow]


static func _look_material(enemy_look: String) -> ShaderMaterial:
	var key := enemy_look + ":all"
	if not _materials.has(key):
		var tex: Array = textures(enemy_look)
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("front", tex[0])
		mat.set_shader_parameter("back", tex[1])
		if is_carved(enemy_look):
			mat.set_shader_parameter("relief", _carved_picture(enemy_look, "normal"))
			if carved_behind(enemy_look):
				mat.set_shader_parameter("relief_back", _carved_picture(enemy_look, "back_normal"))
		_materials[key] = mat
	return _materials[key]


static func _look_meshes(enemy_look: String) -> Array:
	if _meshes.has(enemy_look):
		return _meshes[enemy_look]
	var size := picture_size(enemy_look)
	var mid := LIFT + size.y / 2
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var tan := PackedFloat32Array()
	# A carved board is a plank as thick as what the ball hits; a painted one
	# is card.
	var carved := is_carved(enemy_look)
	var face := THICKNESS / 2 if carved else 0.004
	for side in 2:
		var w := size.x / 2 * (1.0 if side == 0 else -1.0)
		var z := face if side == 0 else -face
		for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			pos.append(Vector3((c.x * 2.0 - 1.0) * w, mid + (0.5 - c.y) * size.y, z))
			nrm.append(Vector3(0, 0, signf(z)))
			uv.append(c)
			uv2.append(Vector2(side, 0))
			tan.append_array([1.0 if side == 0 else -1.0, 0.0, 0.0, 1.0])
	# What casts: the picture alone, from both sides (the stand's shadow is
	# lost in it).
	var shade := []
	shade.resize(Mesh.ARRAY_MAX)
	shade[Mesh.ARRAY_VERTEX] = pos.slice(0, 6)
	shade[Mesh.ARRAY_NORMAL] = nrm.slice(0, 6)
	shade[Mesh.ARRAY_TEX_UV] = uv.slice(0, 6)
	# The plank's sawn edge, all the way round.
	if carved:
		for ring: PackedVector2Array in _carved[enemy_look]:
			for i in ring.size():
				var a := ring[i]
				var b := ring[(i + 1) % ring.size()]
				var n := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
				for c: Vector2 in [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]:
					var p := a.lerp(b, c.x)
					pos.append(Vector3(p.x, p.y, face if c.y > 0.5 else -face))
					nrm.append(n)
					uv.append(Vector2.ZERO)
					uv2.append(Vector2(2, 1))
					tan.append_array([0.0, 0.0, 1.0, 1.0])
	# The stand: a small wooden foot and a strut behind the picture.
	var foot_xf := Transform3D(Basis(), Vector3(0, FOOT_HEIGHT / 2, 0))
	var strut_xf := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-12)), Vector3(0, LIFT + size.y * 0.27, -0.05 - (face - 0.004)))
	for part in [[Vector3(body_width(enemy_look), FOOT_HEIGHT, THICKNESS), foot_xf], [Vector3(0.03, size.y * 0.55, 0.02), strut_xf]]:
		var a: Array = HoleBuilder._box_arrays(part[0])
		var xf: Transform3D = part[1]
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in a[Mesh.ARRAY_INDEX]:
			pos.append(xf * verts[i])
			nrm.append(xf.basis * normals[i])
			uv.append(Vector2.ZERO)
			uv2.append(Vector2(2, 0))
			tan.append_array([1.0, 0.0, 0.0, 1.0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_TANGENT] = tan
	var out := []
	for a in [arrays, shade]:
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.append(m)
	_meshes[enemy_look] = out
	return out


func _build_visual() -> void:
	var meshes := _look_meshes(look)
	var board := MeshInstance3D.new()
	board.name = "Picture"
	board.mesh = meshes[0]
	board.material_override = _look_material(look)
	board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tipper.add_child(board)
	var key := look + ":shadow"
	if not _materials.has(key):
		var mat := _picture_material(look, 0, textures(look)[0]).duplicate() as StandardMaterial3D
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_materials[key] = mat
	var shadow := MeshInstance3D.new()
	shadow.name = "Shadow"
	shadow.mesh = meshes[1]
	shadow.material_override = _materials[key]
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_tipper.add_child(shadow)


func _on_body(body: Node) -> void:
	if knocked or not body is GolfBall or (body as GolfBall).puppet:
		return
	hit.emit(self, body)


## Which way the picture faces (world, flat).
func facing() -> Vector3:
	var f := global_transform.basis.z
	f.y = 0
	return f.normalized()


## Tip over away from `from` (a ball position), or towards `toward` when
## given, crumble and vanish.
func knock_down(from := Vector3.INF, toward := Vector3.ZERO) -> void:
	if knocked:
		return
	knocked = true
	var away := -facing()
	if toward != Vector3.ZERO:
		away = CombatRules.snap_fall(facing(), toward)
	elif from != Vector3.INF:
		away = CombatRules.snap_fall(facing(), global_position - from)
	# Keep the collision a moment so the ball bounces off the way it hit.
	get_tree().create_timer(SOLID_AFTER_HIT, true, true).timeout.connect(func():
		if is_instance_valid(self) and knocked:
			collision_layer = 0)
	CombatSound.play(self, global_position + Vector3(0, 0.15, 0), "knock")
	# Tip about the foot: the axis is horizontal, across the fall direction.
	var axis := Vector3.UP.cross(away).normalized()
	var local_axis := (_pivot.global_transform.basis.inverse() * axis).normalized()
	_tween = create_tween()
	_tween.tween_method(func(a: float): _tipper.transform.basis = Basis(local_axis, a), 0.0, PI / 2, TIP_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_puff)
	_tween.tween_property(_tipper, "scale", Vector3(0.01, 0.01, 0.01), CRUMBLE_TIME)
	_tween.tween_callback(func(): _tipper.visible = false)


## Already down when we got here (a late state): just gone.
func remove_now() -> void:
	knocked = true
	collision_layer = 0
	_tipper.visible = false


## Boss holes: a guard of another phase is put away (hidden, no collision,
## no touch) until its phase comes.
func set_dormant(on: bool) -> void:
	visible = not on
	collision_layer = 0 if on or knocked else 1
	var area := get_node_or_null("Touch") as Area3D
	if area:
		area.set_deferred("monitoring", not on)


func is_dormant() -> bool:
	return not visible


## Back on its stand (the hole restarted).
func stand_up() -> void:
	if _tween:
		_tween.kill()
	knocked = false
	collision_layer = 1
	_tipper.transform = Transform3D.IDENTITY
	_tipper.visible = true


## Enemy phase: a summoner stands it up again, out of the floor.
func rise() -> void:
	stand_up()
	_puff()
	_tipper.scale = Vector3(1, 0.02, 1)
	_tween = create_tween()
	_tween.tween_property(_tipper, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## On its way down or crumbling this moment.
func is_tipping() -> bool:
	return knocked and _tween != null and _tween.is_running()


## Enemy phase: the patroller slides to its next stop on its track (it
## never turns, Casey: holes are built around fixed facings).
func move_to(pos: Vector3, time := 0.45) -> void:
	if knocked:
		global_position = pos
		return
	var tw := create_tween()
	tw.tween_property(self, "global_position", pos, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## A ball bounced off without knocking it over (a nutcracker's front): a
## quick stiff rattle.
func flinch() -> void:
	if knocked or (_tween and _tween.is_running()):
		return
	CombatSound.play(self, global_position + Vector3(0, 0.3, 0), "clack", -4.0)
	_tween = create_tween()
	for a in [0.09, -0.07, 0.04, 0.0]:
		_tween.tween_property(_tipper, "rotation:z", a, 0.05)


## Enemy phase: a little hop as its attack lands.
func attack() -> void:
	if knocked:
		return
	var tw := create_tween()
	if kind == CombatRules.BELLOWS_DWARF:
		# He leans on the bellows: down hard, slowly up again.
		tw.tween_property(_tipper, "scale", Vector3(1.06, 0.84, 1.0), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(_tipper, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_SINE)
		return
	tw.tween_property(_tipper, "position:y", 0.12, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_tipper, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## A one-shot burst of scraps: cardboard, or chips of wood off a carved board.
func _puff() -> void:
	var p := CPUParticles3D.new()
	p.name = "Scraps"
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 28
	p.lifetime = 0.9
	var m := BoxMesh.new()
	m.size = Vector3(0.04, 0.004, 0.03)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.56, 0.36)
	m.material = mat
	p.mesh = m
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.8
	p.gravity = Vector3(0, -6, 0)
	p.angular_velocity_min = -400
	p.angular_velocity_max = 400
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.position = Vector3(0, 0.12, 0)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


# ---------------------------------------------------------------- pictures

const CARD := Color(0.78, 0.63, 0.43)
## Pictures are drawn on a 128-wide grid and painted at this many pixels per unit.
const PAINT_SCALE := 2
const CARD_DARK := Color(0.6, 0.46, 0.3)

## [front, back] textures for an enemy kind, painted once and kept.
static func textures(enemy_kind: String) -> Array:
	if _textures.has(enemy_kind):
		return _textures[enemy_kind]
	if is_carved(enemy_kind):
		_textures[enemy_kind] = [_carved_picture(enemy_kind, "front"), _carved_picture(enemy_kind, "back")]
		return _textures[enemy_kind]
	_images_lock.lock()
	var images: Array = _images.get(enemy_kind, [])
	_images_lock.unlock()
	if images.is_empty():
		images = paint_images(enemy_kind)
	var out := [ImageTexture.create_from_image(images[0]), ImageTexture.create_from_image(images[1])]
	_textures[enemy_kind] = out
	return out


## Painted pictures ready for `textures` (kind -> [front, back] Images),
## made ahead on the run director's thread by `prepare` (Quest pass 2,
## 2026-12-10: painting is per-pixel script, 20+ ms a kind on first use, a
## visible hitch when a later hole of a connected run brings a new enemy).
static var _images := {}
static var _images_lock := Mutex.new()


## Paint the pictures for these enemy kinds now (any thread), so the first
## cutout of a kind costs nothing extra on the main thread.
static func prepare(kinds: Array) -> void:
	for k in kinds:
		if is_carved(k):
			for part in ["front", "back", "normal"]:
				_carved_picture(k, part)
			if carved_behind(k):
				_carved_picture(k, "back_normal")
			continue
		_images_lock.lock()
		var have: bool = _images.has(k)
		_images_lock.unlock()
		if have:
			continue
		var images := paint_images(k)
		_images_lock.lock()
		_images[k] = images
		_images_lock.unlock()
		outline(k)   # the board's collision outline, from the same paint


## A board carved and painted on its back too (the nutcracker, who falls
## only to a ball in the back: `tools/enemy_art` bakes a relief for it).
static func carved_behind(enemy_look: String) -> bool:
	return is_carved(enemy_look) and ResourceLoader.exists("%s%s_back_normal.png" % [ART_DIR, enemy_look])


## A picture's pixels, readable (carved pictures are stored compressed).
static func pixels(tex: Texture2D) -> Image:
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	return img


## Whether `prepare` has this kind's pictures ready (tests).
static func ready_ahead(enemy_kind: String) -> bool:
	_images_lock.lock()
	var out: bool = _loaded.has(enemy_kind + ":front") if is_carved(enemy_kind) else _images.has(enemy_kind)
	_images_lock.unlock()
	return out


## A carved board's picture ("front", "back" or "normal"), read from disk
## once (any thread: `prepare` reads them ahead, so the first board of a
## kind does not wait for the disk on the main thread).
static var _loaded := {}


static func _carved_picture(enemy_look: String, part: String) -> Texture2D:
	var key := enemy_look + ":" + part
	_images_lock.lock()
	var tex: Texture2D = _loaded.get(key)
	_images_lock.unlock()
	if tex == null:
		tex = load("%s%s_%s.png" % [ART_DIR, enemy_look, part])
		_images_lock.lock()
		_loaded[key] = tex
		_images_lock.unlock()
	return tex


## The front picture and the cardboard back of a kind (pure image work,
## safe on any thread).
static func paint_images(enemy_kind: String) -> Array:
	var shapes := _shapes(enemy_kind)
	var w := 128 * PAINT_SCALE
	var h := int(GRID_HEIGHT.get(base_of(enemy_kind), 128)) * PAINT_SCALE
	var front := Image.create(w, h, false, Image.FORMAT_RGBA8)
	front.fill(Color(0, 0, 0, 0))
	# The cut-out margin, the dark outline, then the paint.
	for s in shapes:
		if s.get("body", false):
			_paint(front, s, 6.0, CARD)
	for s in shapes:
		if s.get("body", false):
			_paint(front, s, 2.0, s.get("line", Color(0.1, 0.08, 0.1)))
	for s in shapes:
		_paint(front, s, 0.0, s.col)
	# The back: plain cardboard in the same outline, with corrugation stripes.
	# A kind with a painted back (the nutcracker: his back is where he falls)
	# gets that instead; its shapes are drawn as seen from behind.
	var back := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var behind := _back_shapes(enemy_kind)
	if not behind.is_empty():
		back.fill(Color(0, 0, 0, 0))
		for s in behind:
			if s.get("body", false):
				_paint(back, s, 6.0, CARD)
		for s in behind:
			if s.get("body", false):
				_paint(back, s, 2.0, s.get("line", Color(0.1, 0.08, 0.1)))
		for s in behind:
			_paint(back, s, 0.0, s.col)
		front.generate_mipmaps()
		back.generate_mipmaps()
		return [front, back]
	for y in h:
		for x in w:
			if front.get_pixel(x, y).a > 0.5:
				var stripe := 0.04 if (x / (5 * PAINT_SCALE)) % 2 == 0 else 0.0
				back.set_pixel(w - 1 - x, y, CARD_DARK.lightened(stripe))
			else:
				back.set_pixel(w - 1 - x, y, Color(0, 0, 0, 0))
	front.generate_mipmaps()
	back.generate_mipmaps()
	return [front, back]


## A Yule Lad's head on the paint grid, its chin at about y = `top` + 84: a
## pointed red wool cap with a pale brim and bobble, a big nose, a grey beard
## and a prankster's grin.
static func _lad_head(top: float) -> Array:
	var skin := Color(0.93, 0.74, 0.6)
	var dark := Color(0.07, 0.05, 0.08)
	var wool := Color(0.72, 0.16, 0.14)
	var cream := Color(0.94, 0.91, 0.82)
	var o := Vector2(0, top)
	return [
		{"t": "ellipse", "c": Vector2(64, 62) + o, "r": Vector2(24, 24), "col": skin, "body": true},
		{"t": "ellipse", "c": Vector2(38, 62) + o, "r": Vector2(6, 8), "col": skin, "body": true},
		{"t": "ellipse", "c": Vector2(90, 62) + o, "r": Vector2(6, 8), "col": skin, "body": true},
		{"t": "ellipse", "c": Vector2(64, 78) + o, "r": Vector2(21, 14), "col": Color(0.72, 0.72, 0.74), "body": true},
		{"t": "trap", "y0": 6.0 + top, "y1": 44.0 + top, "cx": 64.0, "w0": 4.0, "w1": 26.0, "col": wool, "body": true},
		{"t": "rect", "a": Vector2(52, 24) + o, "b": Vector2(76, 28) + o, "col": wool.darkened(0.25)},
		{"t": "rect", "a": Vector2(38, 40) + o, "b": Vector2(90, 49) + o, "col": cream, "body": true},
		{"t": "ellipse", "c": Vector2(64, 9) + o, "r": Vector2(8, 8), "col": cream, "body": true},
		{"t": "ellipse", "c": Vector2(54, 58) + o, "r": Vector2(3.2, 3.2), "col": dark},
		{"t": "ellipse", "c": Vector2(74, 58) + o, "r": Vector2(3.2, 3.2), "col": dark},
		{"t": "line", "a": Vector2(47, 51) + o, "b": Vector2(58, 54) + o, "w": 3.0, "col": dark},
		{"t": "line", "a": Vector2(81, 51) + o, "b": Vector2(70, 54) + o, "w": 3.0, "col": dark},
		{"t": "rect", "a": Vector2(53, 73) + o, "b": Vector2(75, 79) + o, "col": dark},
		{"t": "rect", "a": Vector2(56, 73) + o, "b": Vector2(72, 76) + o, "col": Color(1, 1, 1)},
		{"t": "ellipse", "c": Vector2(64, 66) + o, "r": Vector2(7, 6), "col": Color(0.9, 0.55, 0.5)},
	]


## A kind's back when it is more than bare cardboard, drawn as seen from
## behind (the silhouette must mirror the front's; the nutcracker is the same
## both ways). His wind-up key is where a ball has to hit him.
static func _back_shapes(enemy_kind: String) -> Array:
	if enemy_kind != CombatRules.NUTCRACKER:
		return []
	var out := _nutcracker_body(true)
	var gold := Color(0.93, 0.76, 0.3)
	var coat := Color(0.74, 0.15, 0.14)
	out.append_array([
		{"t": "ellipse", "c": Vector2(64, 94), "r": Vector2(25, 17), "col": coat.lightened(0.22)},
		{"t": "rect", "a": Vector2(61, 92), "b": Vector2(67, 112), "col": gold},
		{"t": "ellipse", "c": Vector2(53, 90), "r": Vector2(11, 9), "col": gold},
		{"t": "ellipse", "c": Vector2(75, 90), "r": Vector2(11, 9), "col": gold},
		{"t": "ellipse", "c": Vector2(53, 90), "r": Vector2(5, 4), "col": coat.lightened(0.22)},
		{"t": "ellipse", "c": Vector2(75, 90), "r": Vector2(5, 4), "col": coat.lightened(0.22)},
		{"t": "ellipse", "c": Vector2(64, 93), "r": Vector2(5, 5), "col": gold.darkened(0.25)},
	])
	return out


## The nutcracker's uniform, the same outline front and back: tall black hat,
## red coat with gold epaulettes, white breeches, black boots.
static func _nutcracker_body(from_behind: bool) -> Array:
	var skin := Color(0.93, 0.74, 0.6)
	var black := Color(0.1, 0.1, 0.13)
	var coat := Color(0.74, 0.15, 0.14)
	var gold := Color(0.93, 0.76, 0.3)
	var white := Color(0.95, 0.94, 0.9)
	var out := [
		{"t": "rect", "a": Vector2(44, 160), "b": Vector2(60, 176), "col": black, "body": true},
		{"t": "rect", "a": Vector2(68, 160), "b": Vector2(84, 176), "col": black, "body": true},
		{"t": "rect", "a": Vector2(47, 122), "b": Vector2(60, 162), "col": white, "body": true},
		{"t": "rect", "a": Vector2(68, 122), "b": Vector2(81, 162), "col": white, "body": true},
		{"t": "trap", "y0": 70.0, "y1": 128.0, "cx": 64.0, "w0": 26.0, "w1": 31.0, "col": coat, "body": true},
		{"t": "rect", "a": Vector2(24, 72), "b": Vector2(38, 116), "col": coat, "body": true},
		{"t": "rect", "a": Vector2(90, 72), "b": Vector2(104, 116), "col": coat, "body": true},
		{"t": "ellipse", "c": Vector2(31, 121), "r": Vector2(7, 7), "col": skin, "body": true},
		{"t": "ellipse", "c": Vector2(97, 121), "r": Vector2(7, 7), "col": skin, "body": true},
		{"t": "rect", "a": Vector2(24, 108), "b": Vector2(38, 113), "col": gold},
		{"t": "rect", "a": Vector2(90, 108), "b": Vector2(104, 113), "col": gold},
		{"t": "ellipse", "c": Vector2(31, 72), "r": Vector2(11, 6), "col": gold, "body": true},
		{"t": "ellipse", "c": Vector2(97, 72), "r": Vector2(11, 6), "col": gold, "body": true},
		{"t": "rect", "a": Vector2(34, 110), "b": Vector2(94, 118), "col": black},
		{"t": "rect", "a": Vector2(44, 36), "b": Vector2(84, 72), "col": white if from_behind else skin, "body": true},
		{"t": "rect", "a": Vector2(37, 40), "b": Vector2(45, 68), "col": white, "body": true},
		{"t": "rect", "a": Vector2(83, 40), "b": Vector2(91, 68), "col": white, "body": true},
		{"t": "rect", "a": Vector2(42, 2), "b": Vector2(86, 38), "col": black, "body": true},
		{"t": "rect", "a": Vector2(42, 30), "b": Vector2(86, 36), "col": gold},
	]
	return out


static func _shapes(enemy_kind: String) -> Array:
	var bone := Color(0.92, 0.88, 0.76)
	var dark := Color(0.07, 0.05, 0.08)
	if enemy_kind == CombatRules.SNOWMAN:
		# Three snowballs, a top hat and scarf, one stick arm raised with a snowball.
		var snow := Color(0.96, 0.97, 1.0)
		var shade := Color(0.83, 0.89, 0.97)
		var line := Color(0.22, 0.3, 0.42)
		var twig := Color(0.42, 0.28, 0.16)
		var scarf := Color(0.78, 0.17, 0.15)
		var out := [
			{"t": "line", "a": Vector2(38, 80), "b": Vector2(12, 62), "w": 4.0, "col": twig, "body": true, "line": line},
			{"t": "line", "a": Vector2(90, 78), "b": Vector2(112, 48), "w": 4.0, "col": twig, "body": true, "line": line},
			{"t": "ellipse", "c": Vector2(113, 38), "r": Vector2(11, 11), "col": snow, "body": true, "line": line},
			{"t": "ellipse", "c": Vector2(64, 126), "r": Vector2(40, 33), "col": snow, "body": true, "line": line},
			{"t": "ellipse", "c": Vector2(64, 84), "r": Vector2(30, 26), "col": snow, "body": true, "line": line},
			{"t": "ellipse", "c": Vector2(64, 46), "r": Vector2(22, 20), "col": snow, "body": true, "line": line},
			{"t": "ellipse", "c": Vector2(72, 134), "r": Vector2(24, 18), "col": shade},
			{"t": "ellipse", "c": Vector2(70, 90), "r": Vector2(18, 14), "col": shade},
			{"t": "ellipse", "c": Vector2(60, 122), "r": Vector2(26, 20), "col": snow},
			{"t": "ellipse", "c": Vector2(61, 82), "r": Vector2(20, 16), "col": snow},
			{"t": "rect", "a": Vector2(40, 60), "b": Vector2(88, 69), "col": scarf, "body": true, "line": line},
			{"t": "rect", "a": Vector2(74, 66), "b": Vector2(85, 92), "col": scarf, "body": true, "line": line},
			{"t": "rect", "a": Vector2(74, 84), "b": Vector2(85, 87), "col": Color(0.95, 0.93, 0.85)},
			{"t": "rect", "a": Vector2(40, 26), "b": Vector2(88, 32), "col": Color(0.12, 0.12, 0.16), "body": true, "line": line},
			{"t": "rect", "a": Vector2(48, 4), "b": Vector2(80, 28), "col": Color(0.12, 0.12, 0.16), "body": true, "line": line},
			{"t": "rect", "a": Vector2(48, 19), "b": Vector2(80, 25), "col": scarf},
			{"t": "ellipse", "c": Vector2(56, 41), "r": Vector2(3, 3), "col": dark},
			{"t": "ellipse", "c": Vector2(72, 41), "r": Vector2(3, 3), "col": dark},
			{"t": "line", "a": Vector2(64, 47), "b": Vector2(80, 51), "w": 5.0, "col": Color(0.95, 0.5, 0.12)},
			{"t": "ellipse", "c": Vector2(64, 78), "r": Vector2(3, 3), "col": dark},
			{"t": "ellipse", "c": Vector2(64, 92), "r": Vector2(3, 3), "col": dark},
			{"t": "ellipse", "c": Vector2(64, 114), "r": Vector2(3, 3), "col": dark},
		]
		for i in 5:
			out.append({"t": "ellipse", "c": Vector2(54 + i * 5, 55.0 + [0.0, 2.5, 3.5, 2.5, 0.0][i]), "r": Vector2(1.6, 1.6), "col": dark})
		return out
	if enemy_kind == CombatRules.NUTCRACKER:
		# A stiff toy soldier with a great square jaw, glaring straight ahead.
		var out := _nutcracker_body(false)
		var gold := Color(0.93, 0.76, 0.3)
		var white := Color(0.95, 0.94, 0.9)
		out.append_array([
			{"t": "ellipse", "c": Vector2(64, 18), "r": Vector2(7, 9), "col": gold},
			{"t": "rect", "a": Vector2(52, 78), "b": Vector2(76, 81), "col": gold},
			{"t": "rect", "a": Vector2(52, 88), "b": Vector2(76, 91), "col": gold},
			{"t": "rect", "a": Vector2(52, 98), "b": Vector2(76, 101), "col": gold},
			{"t": "rect", "a": Vector2(57, 108), "b": Vector2(71, 120), "col": gold},
			{"t": "ellipse", "c": Vector2(54, 45), "r": Vector2(4.5, 4.5), "col": Color(1, 1, 1)},
			{"t": "ellipse", "c": Vector2(74, 45), "r": Vector2(4.5, 4.5), "col": Color(1, 1, 1)},
			{"t": "ellipse", "c": Vector2(55, 46), "r": Vector2(2.2, 2.2), "col": dark},
			{"t": "ellipse", "c": Vector2(73, 46), "r": Vector2(2.2, 2.2), "col": dark},
			{"t": "line", "a": Vector2(47, 38), "b": Vector2(60, 41), "w": 3.5, "col": dark},
			{"t": "line", "a": Vector2(81, 38), "b": Vector2(68, 41), "w": 3.5, "col": dark},
			{"t": "rect", "a": Vector2(61, 45), "b": Vector2(67, 54), "col": Color(0.85, 0.62, 0.5)},
			{"t": "rect", "a": Vector2(46, 54), "b": Vector2(82, 58), "col": dark},
			{"t": "rect", "a": Vector2(48, 58), "b": Vector2(80, 72), "col": dark},
			{"t": "rect", "a": Vector2(50, 60), "b": Vector2(78, 68), "col": white},
			{"t": "trap", "y0": 72.0, "y1": 86.0, "cx": 64.0, "w0": 16.0, "w1": 9.0, "col": white},
		])
		for x in [57.0, 64.0, 71.0]:
			out.append({"t": "rect", "a": Vector2(x - 0.7, 60), "b": Vector2(x + 0.7, 68), "col": dark})
		return out
	if enemy_kind == CombatRules.DOOR_SLAMMER:
		# A Yule Lad in a green tunic and striped stockings, one arm out to his door.
		var skin := Color(0.93, 0.74, 0.6)
		var tunic := Color(0.2, 0.46, 0.27)
		var cream := Color(0.94, 0.91, 0.82)
		var out := [
			{"t": "rect", "a": Vector2(48, 140), "b": Vector2(60, 168), "col": cream, "body": true},
			{"t": "rect", "a": Vector2(68, 140), "b": Vector2(80, 168), "col": cream, "body": true},
			{"t": "ellipse", "c": Vector2(51, 170), "r": Vector2(12, 6), "col": Color(0.4, 0.26, 0.15), "body": true},
			{"t": "ellipse", "c": Vector2(79, 170), "r": Vector2(12, 6), "col": Color(0.4, 0.26, 0.15), "body": true},
			{"t": "trap", "y0": 88.0, "y1": 144.0, "cx": 64.0, "w0": 23.0, "w1": 31.0, "col": tunic, "body": true},
			{"t": "rect", "a": Vector2(26, 92), "b": Vector2(38, 128), "col": tunic, "body": true},
			{"t": "ellipse", "c": Vector2(32, 132), "r": Vector2(7, 7), "col": skin, "body": true},
			{"t": "line", "a": Vector2(88, 98), "b": Vector2(116, 88), "w": 12.0, "col": tunic, "body": true},
			{"t": "ellipse", "c": Vector2(119, 86), "r": Vector2(8, 8), "col": skin, "body": true},
			{"t": "rect", "a": Vector2(35, 118), "b": Vector2(93, 125), "col": Color(0.4, 0.26, 0.15)},
			{"t": "rect", "a": Vector2(58, 116), "b": Vector2(70, 127), "col": Color(0.93, 0.76, 0.3)},
		]
		for i in 4:
			for x in [48.0, 68.0]:
				out.append({"t": "rect", "a": Vector2(x, 143 + i * 7), "b": Vector2(x + 12, 146 + i * 7), "col": Color(0.72, 0.16, 0.14)})
		out.append_array(_lad_head(4.0))
		return out
	if enemy_kind == CombatRules.PRESENT_LAD:
		# The Lad found in his present: head, shoulders and both hands up.
		var skin := Color(0.93, 0.74, 0.6)
		var tunic := Color(0.2, 0.46, 0.27)
		var out := [
			{"t": "trap", "y0": 96.0, "y1": 128.0, "cx": 64.0, "w0": 24.0, "w1": 30.0, "col": tunic, "body": true},
			{"t": "line", "a": Vector2(42, 104), "b": Vector2(22, 70), "w": 11.0, "col": tunic, "body": true},
			{"t": "line", "a": Vector2(86, 104), "b": Vector2(106, 70), "w": 11.0, "col": tunic, "body": true},
			{"t": "ellipse", "c": Vector2(20, 64), "r": Vector2(8, 8), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(108, 64), "r": Vector2(8, 8), "col": skin, "body": true},
		]
		out.append_array(_lad_head(8.0))
		return out
	if enemy_kind == CombatRules.PATROLLER:
		# A skeleton guard with a spear and a round shield.
		return [
			{"t": "rect", "a": Vector2(96, 10), "b": Vector2(102, 176), "col": Color(0.45, 0.3, 0.17), "body": true},
			{"t": "trap", "y0": 0.0, "y1": 22.0, "cx": 99.0, "w0": 1.0, "w1": 8.0, "col": Color(0.7, 0.72, 0.75), "body": true},
			{"t": "rect", "a": Vector2(50, 120), "b": Vector2(60, 176), "col": bone, "body": true},
			{"t": "rect", "a": Vector2(68, 120), "b": Vector2(78, 176), "col": bone, "body": true},
			{"t": "rect", "a": Vector2(44, 62), "b": Vector2(84, 124), "col": bone, "body": true},
			{"t": "rect", "a": Vector2(48, 72), "b": Vector2(80, 76), "col": dark},
			{"t": "rect", "a": Vector2(48, 84), "b": Vector2(80, 88), "col": dark},
			{"t": "rect", "a": Vector2(48, 96), "b": Vector2(80, 100), "col": dark},
			{"t": "rect", "a": Vector2(62, 62), "b": Vector2(66, 124), "col": bone.darkened(0.15)},
			{"t": "rect", "a": Vector2(84, 70), "b": Vector2(98, 78), "col": bone, "body": true},
			{"t": "ellipse", "c": Vector2(64, 40), "r": Vector2(20, 22), "col": bone, "body": true},
			{"t": "ellipse", "c": Vector2(56, 38), "r": Vector2(6, 7), "col": dark},
			{"t": "ellipse", "c": Vector2(72, 38), "r": Vector2(6, 7), "col": dark},
			{"t": "ellipse", "c": Vector2(56, 39), "r": Vector2(2, 2), "col": Color(1, 0.45, 0.2)},
			{"t": "ellipse", "c": Vector2(72, 39), "r": Vector2(2, 2), "col": Color(1, 0.45, 0.2)},
			{"t": "rect", "a": Vector2(56, 52), "b": Vector2(72, 56), "col": dark},
			{"t": "ellipse", "c": Vector2(36, 104), "r": Vector2(26, 28), "col": Color(0.55, 0.36, 0.2), "body": true},
			{"t": "ellipse", "c": Vector2(36, 104), "r": Vector2(19, 21), "col": Color(0.62, 0.62, 0.66)},
			{"t": "ellipse", "c": Vector2(36, 104), "r": Vector2(6, 6), "col": Color(0.9, 0.72, 0.3)},
		]
	if enemy_kind == "oarsmen":
		# Ghost oarsmen (the reef's shield wall): a length of a longship's
		# side with three sea-faded shields hung on it, three pale drowned
		# rowers in iron caps looking over the gunwale, their oars shipped.
		var wood := Color(0.36, 0.24, 0.15)
		var ghost := Color(0.76, 0.92, 0.9)
		var iron := Color(0.5, 0.53, 0.6)
		var oar := Color(0.72, 0.6, 0.42)
		var faded := [Color(0.24, 0.5, 0.52), Color(0.84, 0.8, 0.68), Color(0.62, 0.3, 0.2)]
		var out := []
		for i in 3:
			var x := 24.0 + i * 40.0
			out.append({"t": "trap", "y0": 24.0, "y1": 44.0, "cx": x, "w0": 11.0, "w1": 17.0, "col": ghost.darkened(0.16), "body": true})
			out.append({"t": "ellipse", "c": Vector2(x, 20), "r": Vector2(12, 14), "col": ghost, "body": true})
			out.append({"t": "ellipse", "c": Vector2(x, 10), "r": Vector2(13, 8), "col": iron, "body": true})
			out.append({"t": "rect", "a": Vector2(x - 13, 10), "b": Vector2(x + 13, 14), "col": iron.darkened(0.25)})
			out.append({"t": "rect", "a": Vector2(x - 2, 12), "b": Vector2(x + 2, 22), "col": iron.darkened(0.25)})
			out.append({"t": "ellipse", "c": Vector2(x - 6, 21), "r": Vector2(3, 4), "col": dark})
			out.append({"t": "ellipse", "c": Vector2(x + 6, 21), "r": Vector2(3, 4), "col": dark})
			out.append({"t": "ellipse", "c": Vector2(x, 30), "r": Vector2(3, 2), "col": dark})
		out.append({"t": "rect", "a": Vector2(4, 44), "b": Vector2(124, 80), "col": wood, "body": true})
		out.append({"t": "rect", "a": Vector2(2, 40), "b": Vector2(126, 47), "col": wood.lightened(0.16), "body": true})
		out.append({"t": "rect", "a": Vector2(4, 62), "b": Vector2(124, 64), "col": wood.darkened(0.3)})
		for i in 3:
			var x := 24.0 + i * 40.0
			var col: Color = faded[i]
			out.append({"t": "ellipse", "c": Vector2(x - 3, 60), "r": Vector2(16, 18), "col": col, "body": true})
			out.append({"t": "ellipse", "c": Vector2(x - 3, 60), "r": Vector2(11, 13), "col": col.lightened(0.12)})
			out.append({"t": "ellipse", "c": Vector2(x - 3, 60), "r": Vector2(4.5, 4.5), "col": iron.lightened(0.2)})
			out.append({"t": "line", "a": Vector2(x + 14, 36), "b": Vector2(x + 18, 70), "w": 3.5, "col": oar, "body": true})
			out.append({"t": "line", "a": Vector2(x + 17.5, 64), "b": Vector2(x + 18.5, 76), "w": 8.0, "col": oar.lightened(0.08), "body": true})
		return out
	if enemy_kind == "raven":
		# A raven (the reef's caster) on a broken yard lashed to a post, a
		# rag of sail hanging from it, one wing lifted as it calls.
		var black := Color(0.13, 0.14, 0.21)
		var sheen := Color(0.25, 0.29, 0.42)
		var wood := Color(0.4, 0.27, 0.16)
		var gold := Color(0.95, 0.8, 0.35)
		var beak := Color(0.32, 0.32, 0.37)
		return [
			{"t": "rect", "a": Vector2(56, 112), "b": Vector2(66, 172), "col": wood, "body": true},
			{"t": "rect", "a": Vector2(36, 164), "b": Vector2(86, 172), "col": wood.darkened(0.2), "body": true},
			{"t": "rect", "a": Vector2(84, 116), "b": Vector2(96, 142), "col": Color(0.6, 0.17, 0.15), "body": true},
			{"t": "rect", "a": Vector2(84, 134), "b": Vector2(90, 148), "col": Color(0.6, 0.17, 0.15), "body": true},
			{"t": "rect", "a": Vector2(26, 108), "b": Vector2(100, 117), "col": wood.lightened(0.12), "body": true},
			{"t": "line", "a": Vector2(54, 110), "b": Vector2(68, 120), "w": 2.5, "col": Color(0.8, 0.74, 0.58)},
			{"t": "line", "a": Vector2(68, 110), "b": Vector2(54, 120), "w": 2.5, "col": Color(0.8, 0.74, 0.58)},
			{"t": "line", "a": Vector2(50, 98), "b": Vector2(38, 132), "w": 12.0, "col": black.darkened(0.2), "body": true},
			{"t": "line", "a": Vector2(46, 72), "b": Vector2(26, 46), "w": 24.0, "col": black, "body": true},
			{"t": "line", "a": Vector2(22, 44), "b": Vector2(5, 32), "w": 7.0, "col": black, "body": true},
			{"t": "line", "a": Vector2(22, 40), "b": Vector2(9, 18), "w": 7.0, "col": black, "body": true},
			{"t": "line", "a": Vector2(26, 38), "b": Vector2(21, 10), "w": 7.0, "col": black, "body": true},
			{"t": "line", "a": Vector2(32, 38), "b": Vector2(34, 12), "w": 7.0, "col": black, "body": true},
			{"t": "line", "a": Vector2(40, 42), "b": Vector2(46, 20), "w": 7.0, "col": black, "body": true},
			{"t": "line", "a": Vector2(44, 68), "b": Vector2(27, 46), "w": 9.0, "col": sheen},
			{"t": "line", "a": Vector2(24, 40), "b": Vector2(12, 22), "w": 2.0, "col": sheen},
			{"t": "line", "a": Vector2(28, 38), "b": Vector2(23, 15), "w": 2.0, "col": sheen},
			{"t": "line", "a": Vector2(33, 38), "b": Vector2(35, 17), "w": 2.0, "col": sheen},
			{"t": "ellipse", "c": Vector2(60, 76), "r": Vector2(25, 33), "col": black, "body": true},
			{"t": "ellipse", "c": Vector2(73, 38), "r": Vector2(17, 16), "col": black, "body": true},
			{"t": "line", "a": Vector2(86, 38), "b": Vector2(106, 45), "w": 8.0, "col": beak, "body": true},
			{"t": "line", "a": Vector2(104, 45), "b": Vector2(110, 50), "w": 4.0, "col": beak, "body": true},
			{"t": "line", "a": Vector2(88, 41), "b": Vector2(104, 46), "w": 1.5, "col": dark},
			{"t": "ellipse", "c": Vector2(68, 80), "r": Vector2(13, 24), "col": sheen},
			{"t": "ellipse", "c": Vector2(72, 84), "r": Vector2(11, 22), "col": black},
			{"t": "ellipse", "c": Vector2(66, 30), "r": Vector2(7, 4), "col": sheen},
			{"t": "ellipse", "c": Vector2(78, 34), "r": Vector2(4.5, 4.5), "col": gold},
			{"t": "ellipse", "c": Vector2(79, 34), "r": Vector2(2, 2), "col": dark},
			{"t": "line", "a": Vector2(54, 104), "b": Vector2(54, 110), "w": 3.0, "col": gold.darkened(0.3)},
			{"t": "line", "a": Vector2(66, 104), "b": Vector2(66, 110), "w": 3.0, "col": gold.darkened(0.3)},
		]
	if enemy_kind == "barrel_roller":
		# A drowned deckhand (the reef's troll bowler): sea-grey skin, a
		# kelp beard and a leather cap, a barrel held across his chest.
		var skin := Color(0.5, 0.64, 0.6)
		var tunic := Color(0.27, 0.36, 0.5)
		var cask := Color(0.58, 0.4, 0.22)
		var hoop := Color(0.3, 0.31, 0.36)
		var kelp := Color(0.22, 0.4, 0.3)
		return [
			{"t": "rect", "a": Vector2(34, 120), "b": Vector2(54, 160), "col": Color(0.24, 0.25, 0.32), "body": true},
			{"t": "rect", "a": Vector2(74, 120), "b": Vector2(94, 160), "col": Color(0.24, 0.25, 0.32), "body": true},
			{"t": "rect", "a": Vector2(30, 152), "b": Vector2(56, 160), "col": Color(0.3, 0.2, 0.14), "body": true},
			{"t": "rect", "a": Vector2(72, 152), "b": Vector2(98, 160), "col": Color(0.3, 0.2, 0.14), "body": true},
			{"t": "ellipse", "c": Vector2(64, 92), "r": Vector2(44, 40), "col": tunic, "body": true},
			{"t": "rect", "a": Vector2(32, 114), "b": Vector2(96, 126), "col": Color(0.4, 0.28, 0.18), "body": true},
			{"t": "ellipse", "c": Vector2(64, 42), "r": Vector2(25, 25), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(64, 24), "r": Vector2(22, 13), "col": Color(0.5, 0.26, 0.18), "body": true},
			{"t": "rect", "a": Vector2(42, 25), "b": Vector2(86, 30), "col": Color(0.36, 0.18, 0.12)},
			{"t": "ellipse", "c": Vector2(54, 40), "r": Vector2(5.5, 4.5), "col": Color(1, 0.9, 0.4)},
			{"t": "ellipse", "c": Vector2(74, 40), "r": Vector2(5.5, 4.5), "col": Color(1, 0.9, 0.4)},
			{"t": "ellipse", "c": Vector2(54, 40), "r": Vector2(1.8, 1.8), "col": dark},
			{"t": "ellipse", "c": Vector2(74, 40), "r": Vector2(1.8, 1.8), "col": dark},
			{"t": "ellipse", "c": Vector2(64, 48), "r": Vector2(5, 4), "col": skin.darkened(0.15)},
			{"t": "ellipse", "c": Vector2(64, 58), "r": Vector2(17, 9), "col": kelp},
			{"t": "rect", "a": Vector2(57, 55), "b": Vector2(71, 58), "col": dark},
			{"t": "ellipse", "c": Vector2(64, 100), "r": Vector2(37, 24), "col": cask, "body": true},
			{"t": "line", "a": Vector2(30, 94), "b": Vector2(98, 94), "w": 1.5, "col": cask.darkened(0.25)},
			{"t": "line", "a": Vector2(30, 106), "b": Vector2(98, 106), "w": 1.5, "col": cask.darkened(0.25)},
			{"t": "line", "a": Vector2(42, 82), "b": Vector2(42, 118), "w": 4.5, "col": hoop},
			{"t": "line", "a": Vector2(86, 82), "b": Vector2(86, 118), "w": 4.5, "col": hoop},
			{"t": "ellipse", "c": Vector2(56, 90), "r": Vector2(9, 4), "col": cask.lightened(0.18)},
			{"t": "line", "a": Vector2(52, 60), "b": Vector2(49, 76), "w": 6.0, "col": kelp},
			{"t": "line", "a": Vector2(60, 62), "b": Vector2(60, 82), "w": 6.0, "col": kelp.lightened(0.12)},
			{"t": "line", "a": Vector2(68, 62), "b": Vector2(70, 78), "w": 6.0, "col": kelp},
			{"t": "line", "a": Vector2(76, 60), "b": Vector2(80, 72), "w": 5.0, "col": kelp.lightened(0.12)},
			{"t": "ellipse", "c": Vector2(27, 100), "r": Vector2(10, 9), "col": skin.lightened(0.05), "body": true},
			{"t": "ellipse", "c": Vector2(101, 100), "r": Vector2(10, 9), "col": skin.lightened(0.05), "body": true},
		]
	if enemy_kind == CombatRules.SHIELD:
		# Three round shields locked together on a plank, helmets peeking over.
		var out := [{"t": "rect", "a": Vector2(4, 40), "b": Vector2(124, 80), "col": Color(0.45, 0.3, 0.17), "body": true}]
		var cols := [Color(0.72, 0.22, 0.18), Color(0.25, 0.38, 0.62), Color(0.78, 0.6, 0.25)]
		for i in 3:
			var x := 24.0 + i * 40.0
			out.append({"t": "ellipse", "c": Vector2(x, 16), "r": Vector2(13, 12), "col": Color(0.55, 0.56, 0.6), "body": true})
			out.append({"t": "rect", "a": Vector2(x - 10, 16), "b": Vector2(x + 10, 20), "col": dark})
		for i in 3:
			var x := 24.0 + i * 40.0
			out.append({"t": "ellipse", "c": Vector2(x, 50), "r": Vector2(23, 28), "col": cols[i], "body": true})
			out.append({"t": "ellipse", "c": Vector2(x, 50), "r": Vector2(17, 22), "col": (cols[i] as Color).lightened(0.12)})
			out.append({"t": "rect", "a": Vector2(x - 2, 26), "b": Vector2(x + 2, 74), "col": (cols[i] as Color).darkened(0.3)})
			out.append({"t": "ellipse", "c": Vector2(x, 50), "r": Vector2(6, 6), "col": Color(0.8, 0.8, 0.82)})
		return out
	if enemy_kind == CombatRules.BOWLER:
		# A big grey-green troll holding a boulder up to roll.
		var skin := Color(0.5, 0.6, 0.42)
		return [
			{"t": "rect", "a": Vector2(30, 120), "b": Vector2(52, 160), "col": skin.darkened(0.2), "body": true},
			{"t": "rect", "a": Vector2(76, 120), "b": Vector2(98, 160), "col": skin.darkened(0.2), "body": true},
			{"t": "ellipse", "c": Vector2(64, 96), "r": Vector2(48, 42), "col": skin, "body": true},
			{"t": "rect", "a": Vector2(30, 112), "b": Vector2(98, 128), "col": Color(0.45, 0.32, 0.2), "body": true},
			{"t": "ellipse", "c": Vector2(64, 40), "r": Vector2(28, 26), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(54, 36), "r": Vector2(5, 4), "col": Color(1, 0.9, 0.4)},
			{"t": "ellipse", "c": Vector2(74, 36), "r": Vector2(5, 4), "col": Color(1, 0.9, 0.4)},
			{"t": "ellipse", "c": Vector2(64, 46), "r": Vector2(7, 5), "col": skin.darkened(0.15)},
			{"t": "rect", "a": Vector2(52, 54), "b": Vector2(76, 58), "col": dark},
			{"t": "rect", "a": Vector2(55, 50), "b": Vector2(58, 55), "col": bone},
			{"t": "rect", "a": Vector2(70, 50), "b": Vector2(73, 55), "col": bone},
			{"t": "ellipse", "c": Vector2(34, 18), "r": Vector2(6, 10), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(94, 18), "r": Vector2(6, 10), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(64, 98), "r": Vector2(30, 28), "col": Color(0.52, 0.5, 0.48), "body": true},
			{"t": "ellipse", "c": Vector2(56, 90), "r": Vector2(10, 8), "col": Color(0.62, 0.6, 0.58)},
			{"t": "ellipse", "c": Vector2(74, 108), "r": Vector2(6, 4), "col": Color(0.42, 0.4, 0.38)},
			{"t": "ellipse", "c": Vector2(30, 98), "r": Vector2(10, 9), "col": skin.lightened(0.05), "body": true},
			{"t": "ellipse", "c": Vector2(98, 98), "r": Vector2(10, 9), "col": skin.lightened(0.05), "body": true},
		]
	if enemy_kind == "great_horn":
		# A great horn (the Wind-Eagle's phase 3 guard, the rune stone in
		# chapter 2): a long bone lur on a timber trestle, its bell lifted
		# to blow down a wind lane, iron bands and a gold rim.
		var lur := Color(0.87, 0.81, 0.66)
		var shade := lur.darkened(0.22)
		var wood := Color(0.42, 0.29, 0.17)
		var iron := Color(0.3, 0.31, 0.35)
		var gold := Color(0.83, 0.66, 0.28)
		return [
			{"t": "rect", "a": Vector2(20, 150), "b": Vector2(108, 160), "col": wood.darkened(0.25), "body": true},
			{"t": "line", "a": Vector2(36, 152), "b": Vector2(60, 104), "w": 8.0, "col": wood, "body": true},
			{"t": "line", "a": Vector2(92, 152), "b": Vector2(68, 104), "w": 8.0, "col": wood, "body": true},
			{"t": "line", "a": Vector2(42, 134), "b": Vector2(86, 134), "w": 6.0, "col": wood.lightened(0.1), "body": true},
			{"t": "line", "a": Vector2(22, 122), "b": Vector2(46, 116), "w": 8.0, "col": shade, "body": true},
			{"t": "line", "a": Vector2(46, 116), "b": Vector2(68, 102), "w": 13.0, "col": lur, "body": true},
			{"t": "line", "a": Vector2(68, 102), "b": Vector2(84, 78), "w": 18.0, "col": lur, "body": true},
			{"t": "line", "a": Vector2(84, 78), "b": Vector2(91, 46), "w": 25.0, "col": lur, "body": true},
			{"t": "ellipse", "c": Vector2(93, 30), "r": Vector2(26, 15), "col": lur.lightened(0.1), "body": true},
			{"t": "ellipse", "c": Vector2(93, 30), "r": Vector2(26, 15), "col": gold},
			{"t": "ellipse", "c": Vector2(93, 29), "r": Vector2(21, 11), "col": Color(0.16, 0.12, 0.1)},
			{"t": "line", "a": Vector2(60, 110), "b": Vector2(74, 94), "w": 3.0, "col": shade},
			{"t": "line", "a": Vector2(78, 84), "b": Vector2(88, 58), "w": 3.5, "col": lur.lightened(0.2)},
			{"t": "line", "a": Vector2(51, 104), "b": Vector2(59, 120), "w": 3.5, "col": iron},
			{"t": "line", "a": Vector2(72, 80), "b": Vector2(92, 90), "w": 3.5, "col": iron},
			{"t": "line", "a": Vector2(77, 56), "b": Vector2(104, 62), "w": 3.5, "col": iron},
			{"t": "ellipse", "c": Vector2(22, 122), "r": Vector2(5, 6), "col": iron, "body": true},
		]
	if enemy_kind == CombatRules.RUNE_STONE:
		# A standing rune stone (boss phase 3 guard): grey slab, rounded top,
		# a glowing purple rune down its face.
		var stone := Color(0.55, 0.56, 0.58)
		var glow := Color(0.78, 0.45, 1.0)
		return [
			{"t": "trap", "y0": 36.0, "y1": 160.0, "cx": 64.0, "w0": 40.0, "w1": 50.0, "col": stone, "body": true},
			{"t": "ellipse", "c": Vector2(64, 40), "r": Vector2(40, 34), "col": stone, "body": true},
			{"t": "ellipse", "c": Vector2(48, 34), "r": Vector2(12, 8), "col": stone.lightened(0.15)},
			{"t": "rect", "a": Vector2(61, 40), "b": Vector2(67, 140), "col": glow},
			{"t": "rect", "a": Vector2(64, 58), "b": Vector2(84, 63), "col": glow},
			{"t": "rect", "a": Vector2(44, 84), "b": Vector2(64, 89), "col": glow},
			{"t": "rect", "a": Vector2(64, 108), "b": Vector2(82, 113), "col": glow},
			{"t": "rect", "a": Vector2(20, 150), "b": Vector2(108, 160), "col": stone.darkened(0.25), "body": true},
		]
	if enemy_kind == CombatRules.CASTER:
		var robe := Color(0.42, 0.28, 0.62)
		return [
			{"t": "rect", "a": Vector2(101, 22), "b": Vector2(109, 172), "col": Color(0.45, 0.3, 0.17), "body": true},
			{"t": "ellipse", "c": Vector2(105, 20), "r": Vector2(11, 11), "col": Color(0.95, 0.35, 0.3), "body": true},
			{"t": "ellipse", "c": Vector2(102, 17), "r": Vector2(4, 3), "col": Color(1, 0.8, 0.7)},
			{"t": "trap", "y0": 66.0, "y1": 172.0, "cx": 60.0, "w0": 18.0, "w1": 46.0, "col": robe, "body": true},
			{"t": "ellipse", "c": Vector2(60, 56), "r": Vector2(28, 32), "col": robe.darkened(0.15), "body": true},
			{"t": "ellipse", "c": Vector2(60, 62), "r": Vector2(16, 19), "col": Color(0.07, 0.05, 0.1)},
			{"t": "ellipse", "c": Vector2(53, 60), "r": Vector2(4, 4), "col": Color(1, 0.85, 0.3)},
			{"t": "ellipse", "c": Vector2(67, 60), "r": Vector2(4, 4), "col": Color(1, 0.85, 0.3)},
			{"t": "ellipse", "c": Vector2(98, 108), "r": Vector2(10, 8), "col": Color(0.85, 0.75, 0.6), "body": true},
			{"t": "rect", "a": Vector2(16, 158), "b": Vector2(104, 165), "col": Color(0.9, 0.72, 0.3)},
			{"t": "ellipse", "c": Vector2(60, 118), "r": Vector2(7, 7), "col": Color(0.9, 0.72, 0.3)},
		]
	if enemy_kind == CombatRules.SUMMONER:
		# A grave-seer in a ragged cloak, both hands up, a bone mask with
		# antlers: she wakes the fallen. (No red or gold: she wounds nobody.)
		var cloak := Color(0.16, 0.27, 0.36)
		var horn := Color(0.62, 0.53, 0.4)
		var skin := Color(0.66, 0.68, 0.66)
		var out := [
			{"t": "line", "a": Vector2(56, 34), "b": Vector2(40, 16), "w": 5.0, "col": horn, "body": true},
			{"t": "line", "a": Vector2(40, 16), "b": Vector2(42, 4), "w": 4.0, "col": horn, "body": true},
			{"t": "line", "a": Vector2(43, 19), "b": Vector2(28, 13), "w": 4.0, "col": horn, "body": true},
			{"t": "line", "a": Vector2(72, 34), "b": Vector2(89, 17), "w": 5.0, "col": horn, "body": true},
			{"t": "line", "a": Vector2(89, 17), "b": Vector2(85, 5), "w": 4.0, "col": horn, "body": true},
			{"t": "line", "a": Vector2(85, 20), "b": Vector2(101, 15), "w": 4.0, "col": horn, "body": true},
			{"t": "line", "a": Vector2(44, 88), "b": Vector2(18, 58), "w": 15.0, "col": cloak.lightened(0.06), "body": true},
			{"t": "line", "a": Vector2(84, 88), "b": Vector2(110, 58), "w": 15.0, "col": cloak.lightened(0.06), "body": true},
			{"t": "ellipse", "c": Vector2(15, 50), "r": Vector2(7, 8), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(113, 50), "r": Vector2(7, 8), "col": skin, "body": true},
			{"t": "trap", "y0": 72.0, "y1": 170.0, "cx": 64.0, "w0": 24.0, "w1": 46.0, "col": cloak, "body": true},
			{"t": "ellipse", "c": Vector2(64, 56), "r": Vector2(26, 29), "col": cloak.darkened(0.2), "body": true},
			{"t": "ellipse", "c": Vector2(64, 57), "r": Vector2(16, 21), "col": bone},
			{"t": "ellipse", "c": Vector2(57, 54), "r": Vector2(4.5, 5.5), "col": dark},
			{"t": "ellipse", "c": Vector2(71, 54), "r": Vector2(4.5, 5.5), "col": dark},
			{"t": "line", "a": Vector2(64, 60), "b": Vector2(62, 66), "w": 2.5, "col": dark},
			{"t": "line", "a": Vector2(56, 72), "b": Vector2(72, 72), "w": 2.0, "col": dark},
			{"t": "line", "a": Vector2(48, 100), "b": Vector2(40, 166), "w": 2.5, "col": cloak.darkened(0.35)},
			{"t": "line", "a": Vector2(80, 100), "b": Vector2(87, 166), "w": 2.5, "col": cloak.darkened(0.35)},
			{"t": "line", "a": Vector2(65, 108), "b": Vector2(63, 168), "w": 2.5, "col": cloak.darkened(0.3)},
		]
		# Finger bones on a cord.
		for i in 5:
			var x := 48.0 + i * 8.0
			var sag := 90.0 + 6.0 * sin(PI * i / 4.0)
			out.append({"t": "line", "a": Vector2(x, sag), "b": Vector2(x + (i - 2) * 0.8, sag + 8), "w": 3.0, "col": bone.darkened(0.08)})
		return out
	if enemy_kind == "slag":
		# A lump of slag with a temper (the Club Forge's slime): dark crust,
		# dull metal in its cracks.
		var crust := Color(0.27, 0.22, 0.22)
		var metal := Color(0.78, 0.36, 0.14)
		return [
			{"t": "ellipse", "c": Vector2(64, 86), "r": Vector2(54, 36), "col": crust, "body": true},
			{"t": "ellipse", "c": Vector2(60, 60), "r": Vector2(35, 36), "col": crust, "body": true},
			{"t": "ellipse", "c": Vector2(88, 72), "r": Vector2(22, 24), "col": crust.lightened(0.06), "body": true},
			{"t": "rect", "a": Vector2(12, 100), "b": Vector2(116, 120), "col": crust.darkened(0.15), "body": true},
			{"t": "line", "a": Vector2(20, 88), "b": Vector2(36, 98), "w": 3.5, "col": metal},
			{"t": "line", "a": Vector2(36, 98), "b": Vector2(30, 114), "w": 3.0, "col": metal.darkened(0.15)},
			{"t": "line", "a": Vector2(36, 98), "b": Vector2(56, 106), "w": 3.0, "col": metal.darkened(0.1)},
			{"t": "line", "a": Vector2(92, 96), "b": Vector2(108, 86), "w": 3.5, "col": metal},
			{"t": "line", "a": Vector2(92, 96), "b": Vector2(98, 114), "w": 3.0, "col": metal.darkened(0.15)},
			{"t": "line", "a": Vector2(62, 27), "b": Vector2(54, 42), "w": 3.0, "col": metal},
			{"t": "line", "a": Vector2(54, 42), "b": Vector2(66, 50), "w": 2.5, "col": metal.darkened(0.1)},
			{"t": "ellipse", "c": Vector2(40, 48), "r": Vector2(9, 5), "col": crust.lightened(0.2)},
			{"t": "ellipse", "c": Vector2(47, 72), "r": Vector2(10, 8), "col": Color(0.98, 0.8, 0.45)},
			{"t": "ellipse", "c": Vector2(79, 72), "r": Vector2(10, 8), "col": Color(0.98, 0.8, 0.45)},
			{"t": "ellipse", "c": Vector2(50, 74), "r": Vector2(4, 5), "col": dark},
			{"t": "ellipse", "c": Vector2(82, 74), "r": Vector2(4, 5), "col": dark},
			{"t": "line", "a": Vector2(35, 61), "b": Vector2(57, 67), "w": 5.0, "col": crust.darkened(0.35)},
			{"t": "line", "a": Vector2(91, 61), "b": Vector2(69, 67), "w": 5.0, "col": crust.darkened(0.35)},
			{"t": "line", "a": Vector2(52, 92), "b": Vector2(76, 92), "w": 5.0, "col": dark},
		]
	if enemy_kind == "strikers":
		# Three dwarf strikers behind riveted plates (the forge's shield
		# wall): iron caps, soot-dark faces, beards over the edge.
		var iron := Color(0.42, 0.42, 0.46)
		var skin := Color(0.6, 0.46, 0.38)
		var beards := [Color(0.6, 0.32, 0.15), Color(0.32, 0.27, 0.25), Color(0.66, 0.6, 0.52)]
		var out := []
		for i in 3:
			var x := 24.0 + i * 40.0
			out.append({"t": "ellipse", "c": Vector2(x, 21), "r": Vector2(14, 14), "col": skin, "body": true})
			out.append({"t": "ellipse", "c": Vector2(x, 12), "r": Vector2(15, 9), "col": iron, "body": true})
			out.append({"t": "rect", "a": Vector2(x - 15, 12), "b": Vector2(x + 15, 16), "col": iron.darkened(0.3)})
			for sx: float in [-1.0, 1.0]:
				out.append({"t": "ellipse", "c": Vector2(x + sx * 6, 21), "r": Vector2(3, 2.4), "col": Color(1.0, 0.86, 0.55)})
			out.append({"t": "ellipse", "c": Vector2(x, 32), "r": Vector2(15, 9), "col": beards[i], "body": true})
		for i in 3:
			var x := 24.0 + i * 40.0
			var plate := iron.darkened(0.12 + 0.1 * (i % 2))
			out.append({"t": "rect", "a": Vector2(x - 20, 34 + (i % 2) * 2), "b": Vector2(x + 20, 80), "col": plate, "body": true})
			out.append({"t": "rect", "a": Vector2(x - 20, 52), "b": Vector2(x + 20, 58), "col": Color(0.5, 0.33, 0.18)})
			for q: Vector2 in [Vector2(-15, 41), Vector2(15, 41), Vector2(-15, 73), Vector2(15, 73)]:
				out.append({"t": "ellipse", "c": Vector2(x + q.x, q.y), "r": Vector2(2.4, 2.4), "col": iron.lightened(0.25)})
			out.append({"t": "line", "a": Vector2(x - 11, 65), "b": Vector2(x + 4, 69), "w": 1.8, "col": plate.darkened(0.25)})
		return out
	if enemy_kind == CombatRules.BELLOWS_DWARF:
		# The bellows dwarf: broad and red-cheeked, leaning on the handles of
		# a great pair of bellows with its nozzle to the floor.
		var skin := Color(0.72, 0.5, 0.4)
		var shirt := Color(0.4, 0.42, 0.36)
		var beard := Color(0.6, 0.27, 0.12)
		var iron := Color(0.36, 0.36, 0.4)
		var wood := Color(0.74, 0.55, 0.33)
		var hide := Color(0.3, 0.18, 0.13)
		var out := [
			{"t": "rect", "a": Vector2(24, 116), "b": Vector2(50, 150), "col": hide.darkened(0.2), "body": true},
			{"t": "rect", "a": Vector2(78, 116), "b": Vector2(104, 150), "col": hide.darkened(0.2), "body": true},
			{"t": "ellipse", "c": Vector2(64, 88), "r": Vector2(46, 40), "col": shirt, "body": true},
			{"t": "ellipse", "c": Vector2(64, 34), "r": Vector2(27, 26), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(64, 17), "r": Vector2(28, 13), "col": hide, "body": true},
			{"t": "rect", "a": Vector2(35, 18), "b": Vector2(93, 25), "col": hide.darkened(0.35)},
			{"t": "ellipse", "c": Vector2(53, 33), "r": Vector2(4, 3.6), "col": Color(0.12, 0.09, 0.08)},
			{"t": "ellipse", "c": Vector2(75, 33), "r": Vector2(4, 3.6), "col": Color(0.12, 0.09, 0.08)},
			{"t": "line", "a": Vector2(46, 26), "b": Vector2(58, 29), "w": 4.0, "col": beard.darkened(0.25)},
			{"t": "line", "a": Vector2(82, 27), "b": Vector2(70, 29), "w": 4.0, "col": beard.darkened(0.25)},
			# Cheeks blown out with the effort.
			{"t": "ellipse", "c": Vector2(44, 43), "r": Vector2(9, 8), "col": Color(0.8, 0.44, 0.34)},
			{"t": "ellipse", "c": Vector2(84, 43), "r": Vector2(9, 8), "col": Color(0.8, 0.44, 0.34)},
			{"t": "trap", "y0": 44.0, "y1": 74.0, "cx": 64.0, "w0": 27.0, "w1": 17.0, "col": beard, "body": true},
			{"t": "ellipse", "c": Vector2(64, 41), "r": Vector2(8, 6), "col": skin.darkened(0.12)},
			{"t": "ellipse", "c": Vector2(64, 52), "r": Vector2(5, 4), "col": Color(0.2, 0.1, 0.08)},
			{"t": "line", "a": Vector2(50, 54), "b": Vector2(56, 70), "w": 2.0, "col": beard.darkened(0.25)},
			{"t": "line", "a": Vector2(77, 55), "b": Vector2(71, 70), "w": 2.0, "col": beard.darkened(0.25)},
			# The bellows: two handles, a studded board with leather folds
			# showing on both sides, an iron nozzle.
			{"t": "line", "a": Vector2(46, 66), "b": Vector2(54, 88), "w": 8.0, "col": wood.darkened(0.2), "body": true},
			{"t": "line", "a": Vector2(82, 66), "b": Vector2(74, 88), "w": 8.0, "col": wood.darkened(0.2), "body": true},
			{"t": "trap", "y0": 82.0, "y1": 134.0, "cx": 64.0, "w0": 37.0, "w1": 9.0, "col": hide, "body": true},
			{"t": "trap", "y0": 82.0, "y1": 132.0, "cx": 64.0, "w0": 27.0, "w1": 7.0, "col": wood, "body": true},
			{"t": "line", "a": Vector2(64, 86), "b": Vector2(64, 128), "w": 1.8, "col": wood.darkened(0.3)},
			{"t": "ellipse", "c": Vector2(64, 97), "r": Vector2(7, 6), "col": wood.darkened(0.45)},
			{"t": "trap", "y0": 130.0, "y1": 151.0, "cx": 64.0, "w0": 9.0, "w1": 6.0, "col": iron, "body": true},
			{"t": "rect", "a": Vector2(54, 128), "b": Vector2(74, 133), "col": iron.lightened(0.15)},
			{"t": "line", "a": Vector2(20, 78), "b": Vector2(42, 70), "w": 15.0, "col": skin, "body": true},
			{"t": "line", "a": Vector2(108, 78), "b": Vector2(86, 70), "w": 15.0, "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(46, 69), "r": Vector2(9, 8), "col": hide.lightened(0.08), "body": true},
			{"t": "ellipse", "c": Vector2(82, 69), "r": Vector2(9, 8), "col": hide.lightened(0.08), "body": true},
		]
		for q: Vector2 in [Vector2(43, 88), Vector2(85, 88), Vector2(50, 107), Vector2(78, 107)]:
			out.append({"t": "ellipse", "c": q, "r": Vector2(2.2, 2.2), "col": iron.lightened(0.3)})
		for y: float in [92.0, 102.0, 112.0]:
			for sx: float in [-1.0, 1.0]:
				var x := lerpf(33.0, 12.0, (y - 82.0) / 52.0)
				out.append({"t": "line", "a": Vector2(64 + sx * x, y), "b": Vector2(64 + sx * (x - 6), y - 1), "w": 1.6, "col": hide.darkened(0.45)})
		return out
	if enemy_kind == "stoker":
		# The stoker (the forge's caster): a hooded dwarf in a leather coat, a
		# brazier of coals on his pole.
		var coat := Color(0.42, 0.26, 0.17)
		var iron := Color(0.3, 0.3, 0.33)
		return [
			{"t": "rect", "a": Vector2(101, 34), "b": Vector2(109, 172), "col": Color(0.33, 0.23, 0.15), "body": true},
			{"t": "ellipse", "c": Vector2(105, 16), "r": Vector2(11, 9), "col": Color(0.86, 0.42, 0.16), "body": true},
			{"t": "ellipse", "c": Vector2(102, 14), "r": Vector2(5, 4), "col": Color(1.0, 0.72, 0.36)},
			{"t": "trap", "y0": 18.0, "y1": 36.0, "cx": 105.0, "w0": 15.0, "w1": 8.0, "col": iron, "body": true},
			{"t": "trap", "y0": 74.0, "y1": 172.0, "cx": 58.0, "w0": 26.0, "w1": 44.0, "col": coat, "body": true},
			{"t": "rect", "a": Vector2(20, 126), "b": Vector2(98, 135), "col": coat.darkened(0.4)},
			{"t": "rect", "a": Vector2(50, 123), "b": Vector2(66, 138), "col": Color(0.8, 0.62, 0.27)},
			{"t": "ellipse", "c": Vector2(58, 56), "r": Vector2(30, 32), "col": coat.darkened(0.22), "body": true},
			{"t": "ellipse", "c": Vector2(58, 58), "r": Vector2(19, 19), "col": Color(0.1, 0.07, 0.07)},
			{"t": "ellipse", "c": Vector2(51, 56), "r": Vector2(4, 3.4), "col": Color(1.0, 0.72, 0.34)},
			{"t": "ellipse", "c": Vector2(66, 56), "r": Vector2(4, 3.4), "col": Color(1.0, 0.72, 0.34)},
			{"t": "trap", "y0": 68.0, "y1": 112.0, "cx": 58.0, "w0": 19.0, "w1": 7.0, "col": Color(0.4, 0.33, 0.3), "body": true},
			{"t": "line", "a": Vector2(52, 72), "b": Vector2(56, 104), "w": 2.0, "col": Color(0.55, 0.47, 0.42)},
			{"t": "line", "a": Vector2(65, 72), "b": Vector2(60, 104), "w": 2.0, "col": Color(0.55, 0.47, 0.42)},
			{"t": "line", "a": Vector2(80, 92), "b": Vector2(98, 108), "w": 14.0, "col": coat.lightened(0.05), "body": true},
			{"t": "ellipse", "c": Vector2(101, 110), "r": Vector2(11, 9), "col": Color(0.24, 0.18, 0.15), "body": true},
			{"t": "rect", "a": Vector2(16, 160), "b": Vector2(100, 168), "col": coat.darkened(0.3)},
		]
	if enemy_kind == "slag_roller":
		# The slag roller (the forge's bowler): a soot-grey troll in a smith's
		# apron, holding up a cooling ball of slag.
		var skin := Color(0.5, 0.46, 0.44)
		var hide := Color(0.4, 0.26, 0.17)
		var metal := Color(0.76, 0.35, 0.14)
		return [
			{"t": "rect", "a": Vector2(30, 120), "b": Vector2(52, 160), "col": skin.darkened(0.25), "body": true},
			{"t": "rect", "a": Vector2(76, 120), "b": Vector2(98, 160), "col": skin.darkened(0.25), "body": true},
			{"t": "ellipse", "c": Vector2(64, 96), "r": Vector2(48, 42), "col": skin, "body": true},
			{"t": "trap", "y0": 76.0, "y1": 144.0, "cx": 64.0, "w0": 28.0, "w1": 38.0, "col": hide, "body": true},
			{"t": "ellipse", "c": Vector2(34, 18), "r": Vector2(6, 10), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(94, 18), "r": Vector2(6, 10), "col": skin, "body": true},
			{"t": "ellipse", "c": Vector2(64, 40), "r": Vector2(28, 26), "col": skin, "body": true},
			{"t": "rect", "a": Vector2(38, 28), "b": Vector2(90, 36), "col": hide.darkened(0.3)},
			{"t": "ellipse", "c": Vector2(53, 34), "r": Vector2(9, 8), "col": Color(0.27, 0.27, 0.3)},
			{"t": "ellipse", "c": Vector2(75, 34), "r": Vector2(9, 8), "col": Color(0.27, 0.27, 0.3)},
			{"t": "ellipse", "c": Vector2(53, 34), "r": Vector2(5.5, 5), "col": Color(0.9, 0.66, 0.34)},
			{"t": "ellipse", "c": Vector2(75, 34), "r": Vector2(5.5, 5), "col": Color(0.9, 0.66, 0.34)},
			{"t": "ellipse", "c": Vector2(64, 46), "r": Vector2(7, 5), "col": skin.darkened(0.18)},
			{"t": "rect", "a": Vector2(52, 54), "b": Vector2(76, 58), "col": dark},
			{"t": "rect", "a": Vector2(55, 50), "b": Vector2(58, 55), "col": bone},
			{"t": "rect", "a": Vector2(70, 50), "b": Vector2(73, 55), "col": bone},
			{"t": "ellipse", "c": Vector2(64, 98), "r": Vector2(30, 28), "col": Color(0.25, 0.21, 0.21), "body": true},
			{"t": "line", "a": Vector2(46, 84), "b": Vector2(60, 96), "w": 3.0, "col": metal},
			{"t": "line", "a": Vector2(60, 96), "b": Vector2(54, 116), "w": 3.0, "col": metal.darkened(0.12)},
			{"t": "line", "a": Vector2(60, 96), "b": Vector2(82, 92), "w": 3.0, "col": metal},
			{"t": "line", "a": Vector2(74, 78), "b": Vector2(82, 92), "w": 2.5, "col": metal.darkened(0.12)},
			{"t": "line", "a": Vector2(82, 92), "b": Vector2(84, 110), "w": 2.5, "col": metal.darkened(0.12)},
			{"t": "ellipse", "c": Vector2(30, 98), "r": Vector2(10, 9), "col": hide.darkened(0.2), "body": true},
			{"t": "ellipse", "c": Vector2(98, 98), "r": Vector2(10, 9), "col": hide.darkened(0.2), "body": true},
		]
	var green := Color(0.42, 0.78, 0.36)
	return [
		{"t": "ellipse", "c": Vector2(64, 86), "r": Vector2(54, 36), "col": green, "body": true, "line": Color(0.1, 0.25, 0.1)},
		{"t": "ellipse", "c": Vector2(64, 62), "r": Vector2(36, 38), "col": green, "body": true, "line": Color(0.1, 0.25, 0.1)},
		{"t": "rect", "a": Vector2(12, 100), "b": Vector2(116, 120), "col": green.darkened(0.12), "body": true, "line": Color(0.1, 0.25, 0.1)},
		{"t": "ellipse", "c": Vector2(44, 46), "r": Vector2(10, 6), "col": green.lightened(0.45)},
		{"t": "ellipse", "c": Vector2(49, 76), "r": Vector2(11, 12), "col": Color(1, 1, 1)},
		{"t": "ellipse", "c": Vector2(79, 76), "r": Vector2(11, 12), "col": Color(1, 1, 1)},
		{"t": "ellipse", "c": Vector2(52, 79), "r": Vector2(5, 6), "col": Color(0.08, 0.08, 0.1)},
		{"t": "ellipse", "c": Vector2(82, 79), "r": Vector2(5, 6), "col": Color(0.08, 0.08, 0.1)},
		{"t": "ellipse", "c": Vector2(64, 98), "r": Vector2(11, 4), "col": Color(0.15, 0.3, 0.12)},
	]


## Paints shape `s` ("ellipse" c r, "rect" a b, "trap" y0 y1 cx w0 w1 (half
## widths), "line" a b w) on `img` at `k` pixels per grid unit, grown by `grow`.
static func _paint(img: Image, s: Dictionary, grow: float, col: Color, k := float(PAINT_SCALE)) -> void:
	var w := img.get_width()
	var h := img.get_height()
	grow *= k
	match s.t:
		"line":
			var a: Vector2 = s.a * k
			var b: Vector2 = s.b * k
			var half: float = float(s.w) * k / 2 + grow
			var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(half, half)
			var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(half, half)
			var ab := b - a
			var len2 := maxf(ab.length_squared(), 1e-6)
			for y in range(maxi(0, int(lo.y)), mini(h, int(hi.y) + 1)):
				for x in range(maxi(0, int(lo.x)), mini(w, int(hi.x) + 1)):
					var p := Vector2(x + 0.5, y + 0.5)
					var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
					if p.distance_squared_to(a + ab * t) <= half * half:
						img.set_pixel(x, y, col)
		"ellipse":
			var c: Vector2 = s.c * k
			var r: Vector2 = s.r * k + Vector2(grow, grow)
			for y in range(maxi(0, int(c.y - r.y)), mini(h, int(c.y + r.y) + 1)):
				for x in range(maxi(0, int(c.x - r.x)), mini(w, int(c.x + r.x) + 1)):
					var dx := (x + 0.5 - c.x) / r.x
					var dy := (y + 0.5 - c.y) / r.y
					if dx * dx + dy * dy <= 1.0:
						img.set_pixel(x, y, col)
		"rect":
			var a: Vector2 = s.a * k - Vector2(grow, grow)
			var b: Vector2 = s.b * k + Vector2(grow, grow)
			for y in range(maxi(0, int(a.y)), mini(h, int(b.y))):
				for x in range(maxi(0, int(a.x)), mini(w, int(b.x))):
					img.set_pixel(x, y, col)
		"trap":
			var y0: float = s.y0 * k - grow
			var y1: float = s.y1 * k + grow
			var cx: float = s.cx * k
			for y in range(maxi(0, int(y0)), mini(h, int(y1))):
				var f := clampf((y - s.y0 * k) / ((s.y1 - s.y0) * k), 0.0, 1.0)
				var half: float = lerpf(s.w0, s.w1, f) * k + grow
				for x in range(maxi(0, int(cx - half)), mini(w, int(cx + half))):
					img.set_pixel(x, y, col)
