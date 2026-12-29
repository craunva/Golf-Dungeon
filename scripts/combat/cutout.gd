class_name Cutout
extends StaticBody3D
## A cutout enemy on a little wooden stand (combat design doc): a flat carved
## and painted board standing where the hole's builder put it, facing the
## way they turned it (Casey, 2026-12-01: fixed objects, so a hole can be
## built around the bounces). The picture faces local +Z; HoleBuilder turns
## the whole node by the object's `r`.
##
## For the ball it is a thin flat board with rail bounce (70%,
## `BallPhysics.wall_material`) cut to the picture's outline (the convex hull
## of the picture's silhouette, `outline`), so a ball glancing off its face or
## edge goes where a rail would send it, and a ball in the air meets it as
## high as the picture stands (Casey, 2026-12-13: it used to be a 0.3 m box
## under pictures 0.5-0.8 m tall, so a jumping ball flew through the top).
##
## A ball hitting it tips it over away from the ball; it crumbles into
## chips of wood and is gone, so it never becomes a bump for later shots
## (Casey). Only CombatPlay knocks it down (on our own ball's touch); in a
## world without CombatPlay (the bot, the workshop's test ball) it is just a
## board. The pictures are baked by tools/enemy_art (see "Carved boards").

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
## Picture height on a 128-wide grid (128 unless listed).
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


## A bigger board sounds lower: the pitch of its knocks (1 for most of them).
static func voice(enemy_kind: String) -> float:
	var s := picture_size(enemy_kind)
	return clampf(pow(0.33 / (s.x * s.y), 0.3), 0.8, 1.15)


## How tall the cutout stands (m): the top of its silhouette.
static func height_of(enemy_kind: String) -> float:
	var top := 0.0
	for p in outline(enemy_kind):
		top = maxf(top, p.y)
	return top


static var _outlines := {}   # kind -> PackedVector2Array
static var _outlines_lock := Mutex.new()


## The board's outline in the cutout's local x (across) and y (up), metres:
## the convex hull of the picture's sawn silhouette and the foot, read from
## the pictures' outlines.json (any thread).
static func outline(enemy_kind: String) -> PackedVector2Array:
	_outlines_lock.lock()
	if not _carved_read:
		_read_carved()
	var have: bool = _outlines.has(enemy_kind)
	var out: PackedVector2Array = _outlines.get(enemy_kind, PackedVector2Array())
	_outlines_lock.unlock()
	if have:
		return out
	var art := art_of(enemy_kind)
	if art != enemy_kind:
		return outline(art)
	# No pictures at all (a build without them): the whole board.
	var size := picture_size(enemy_kind)
	return PackedVector2Array([Vector2(-size.x / 2, 0), Vector2(size.x / 2, 0), Vector2(size.x / 2, LIFT + size.y), Vector2(-size.x / 2, LIFT + size.y)])


## Carved boards (2026-12-27; Casey found the pictures once painted here
## from ovals and boxes "very AI drawn"): every kind and look has pictures in
## `assets/enemies/`, a plank carved in low relief and painted, baked by
## `tools/enemy_art/make.py` as <look>_front.png, _back.png and _normal.png
## (the carving, so the hole's own lights rake across it). Its outline comes
## from `outlines.json` beside them, written by the same tool, so nothing has
## to read the pictures' pixels. A look without pictures of its own wears its
## base kind's (`art_of`).
const ART_DIR := "res://assets/enemies/"
static var _carved_read := false
static var _carved := {}   # look -> the sawn edge: rings of points, wood on the left


## Reads outlines.json into `_outlines` (call with `_outlines_lock` held).
static func _read_carved() -> void:
	_carved_read = true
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


## Whether this kind or look has carved pictures of its own.
static func is_carved(key: String) -> bool:
	_outlines_lock.lock()
	if not _carved_read:
		_read_carved()
	var out: bool = _carved.has(key)
	_outlines_lock.unlock()
	return out


## The look whose pictures a kind or look wears: its own, or without any its
## base kind's (and failing that the slime's).
static func art_of(key: String) -> String:
	if is_carved(key):
		return key
	var base := base_of(key)
	return base if is_carved(base) else CombatRules.SLIME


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
		if side == 0:   # the carving's relief (the back is a bare plank)
			mat.normal_enabled = true
			mat.normal_texture = _carved_picture(enemy_kind, "normal")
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
	# The board is a plank as thick as what the ball hits.
	var art := art_of(enemy_look)
	var face := THICKNESS / 2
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
	for ring: PackedVector2Array in _carved.get(art, []):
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
	CombatSound.play(self, global_position + Vector3(0, 0.15, 0), "knock", -4.0, voice(look))
	# Tip about the foot: the axis is horizontal, across the fall direction.
	var axis := Vector3.UP.cross(away).normalized()
	var local_axis := (_pivot.global_transform.basis.inverse() * axis).normalized()
	_tween = create_tween()
	_tween.tween_method(func(a: float): _tipper.transform.basis = Basis(local_axis, a), 0.0, PI / 2, TIP_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_callback(func():
		CombatSound.play(self, global_position + away * 0.25, "topple", -7.0, voice(look))
		_puff())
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


## A one-shot burst of scraps: chips of wood off the board.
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

## [front, back] textures for an enemy kind or look, read once and kept.
static func textures(enemy_kind: String) -> Array:
	if not _textures.has(enemy_kind):
		_textures[enemy_kind] = [_carved_picture(enemy_kind, "front"), _carved_picture(enemy_kind, "back")]
	return _textures[enemy_kind]


## Read the pictures for these enemy kinds now (any thread; the run director
## does it for the next hole), so the first cutout of a kind does not wait
## for the disk on the main thread.
static func prepare(kinds: Array) -> void:
	for k in kinds:
		for part in ["front", "back", "normal"]:
			_carved_picture(k, part)
		if carved_behind(k):
			_carved_picture(k, "back_normal")


## A board carved and painted on its back too (the nutcracker, who falls
## only to a ball in the back: `tools/enemy_art` bakes a relief for it).
static func carved_behind(enemy_look: String) -> bool:
	return ResourceLoader.exists("%s%s_back_normal.png" % [ART_DIR, art_of(enemy_look)])


## A picture's pixels, readable (carved pictures are stored compressed).
static func pixels(tex: Texture2D) -> Image:
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	return img


## Whether `prepare` has this kind's pictures ready (tests).
static func ready_ahead(enemy_kind: String) -> bool:
	_loaded_lock.lock()
	var out: bool = _loaded.has(enemy_kind + ":front")
	_loaded_lock.unlock()
	return out


## A board's picture ("front", "back", "normal" or "back_normal"), read from
## disk once (any thread: `prepare` reads them ahead).
static var _loaded := {}
static var _loaded_lock := Mutex.new()


static func _carved_picture(enemy_look: String, part: String) -> Texture2D:
	var key := enemy_look + ":" + part
	_loaded_lock.lock()
	var tex: Texture2D = _loaded.get(key)
	_loaded_lock.unlock()
	if tex == null:
		tex = load("%s%s_%s.png" % [ART_DIR, art_of(enemy_look), part])
		_loaded_lock.lock()
		_loaded[key] = tex
		_loaded_lock.unlock()
	return tex
