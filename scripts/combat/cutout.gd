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
		CombatRules.SHIELD: 0.9, CombatRules.BOWLER: 0.5, CombatRules.RUNE_STONE: 0.42}
## Picture width in metres (0.5 unless listed); height follows the picture's aspect.
const WIDTH := 0.5
const WIDTHS := {CombatRules.SHIELD: 0.95, CombatRules.BOWLER: 0.6}
## Picture height on the 128-wide paint grid (128 unless listed).
const GRID_HEIGHT := {CombatRules.CASTER: 176, CombatRules.PATROLLER: 176, CombatRules.SHIELD: 80, CombatRules.BOWLER: 160,
		CombatRules.RUNE_STONE: 160}
## How long after the touch the collision goes, so the ball still bounces off.
const SOLID_AFTER_HIT := 0.08
const TIP_TIME := 0.35
const CRUMBLE_TIME := 0.35

static var _textures := {}   # kind -> [front, back]

## The enemy's id in the rules: its index in the hole's objects.
var enemy_id := 0
var kind := CombatRules.SLIME
var knocked := false

var _pivot: Node3D
var _tipper: Node3D    # rotates about the stand's foot when knocked
var _tween: Tween


static func make(id: int, enemy_kind: String) -> Cutout:
	var c := Cutout.new()
	c.enemy_id = id
	c.kind = enemy_kind
	c.name = "Enemy_%d_%s" % [id, enemy_kind]
	# Set here, not in _ready, so a caller can strip collision (the workshop
	# model) before it enters the tree.
	c.collision_layer = 1
	c.collision_mask = 0
	c.physics_material_override = BallPhysics.wall_material()
	var cs := CollisionShape3D.new()
	cs.name = "Board"
	cs.shape = board_shape(enemy_kind)
	c.add_child(cs)
	return c


static func body_width(enemy_kind: String) -> float:
	return float(BODY_WIDTH.get(enemy_kind, 0.44))


## Picture size in metres (width, height) for a kind.
static func picture_size(enemy_kind: String) -> Vector2:
	var wide := float(WIDTHS.get(enemy_kind, WIDTH))
	return Vector2(wide, wide * float(GRID_HEIGHT.get(enemy_kind, 128)) / 128.0)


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
	acs.shape = board_shape(kind, TOUCH_GROW)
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


static func _wood_material() -> StandardMaterial3D:
	if not _materials.has("wood"):
		var wood := StandardMaterial3D.new()
		wood.albedo_color = Color(0.45, 0.3, 0.18)
		wood.roughness = 0.85
		_materials["wood"] = wood
	return _materials["wood"]


func _build_visual() -> void:
	var tex: Array = textures(kind)
	var front: ImageTexture = tex[0]
	var size := picture_size(kind)
	var lift := LIFT
	for side in 2:
		var q := MeshInstance3D.new()
		q.name = "Front" if side == 0 else "Back"
		var mesh := QuadMesh.new()
		mesh.size = size
		q.mesh = mesh
		q.material_override = _picture_material(kind, side, tex[side])
		q.position = Vector3(0, lift + size.y / 2, -0.004 if side == 1 else 0.004)
		if side == 1:
			q.rotation.y = PI
			# The front casts for both (double sided, same outline): one shadow draw.
			q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		_tipper.add_child(q)
	# The stand: a small wooden foot and a strut behind the picture, one mesh
	# (one draw; Quest pass 3, 2026-12-10).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var foot_xf := Transform3D(Basis(), Vector3(0, FOOT_HEIGHT / 2, 0))
	var strut_xf := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-12)), Vector3(0, lift + size.y * 0.27, -0.05))
	for part in [[Vector3(body_width(kind), FOOT_HEIGHT, THICKNESS), foot_xf], [Vector3(0.03, size.y * 0.55, 0.02), strut_xf]]:
		var a: Array = HoleBuilder._box_arrays(part[0])
		var xf: Transform3D = part[1]
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in a[Mesh.ARRAY_INDEX]:
			st.set_normal(xf.basis * normals[i])
			st.add_vertex(xf * verts[i])
	var stand := MeshInstance3D.new()
	stand.name = "Stand"
	stand.mesh = st.commit()
	stand.material_override = _wood_material()
	_tipper.add_child(stand)


func _on_body(body: Node) -> void:
	if knocked or not body is GolfBall or (body as GolfBall).puppet:
		return
	hit.emit(self, body)


## Which way the picture faces (world, flat).
func facing() -> Vector3:
	var f := global_transform.basis.z
	f.y = 0
	return f.normalized()


## Tip over away from `from` (a ball position), crumble and vanish.
func knock_down(from := Vector3.INF) -> void:
	if knocked:
		return
	knocked = true
	var away := -facing()
	if from != Vector3.INF:
		var d := global_position - from
		d.y = 0
		if d.length() > 0.01:
			away = d.normalized()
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


## Enemy phase: the patroller slides to its next stop on its track (it
## never turns, Casey: holes are built around fixed facings).
func move_to(pos: Vector3, time := 0.45) -> void:
	if knocked:
		global_position = pos
		return
	var tw := create_tween()
	tw.tween_property(self, "global_position", pos, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Enemy phase: a little hop as its attack lands.
func attack() -> void:
	if knocked:
		return
	var tw := create_tween()
	tw.tween_property(_tipper, "position:y", 0.12, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_tipper, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## A one-shot burst of cardboard scraps.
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


## The front picture and the cardboard back of a kind (pure image work,
## safe on any thread).
static func paint_images(enemy_kind: String) -> Array:
	var shapes := _shapes(enemy_kind)
	var w := 128 * PAINT_SCALE
	var h := int(GRID_HEIGHT.get(enemy_kind, 128)) * PAINT_SCALE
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
	var back := Image.create(w, h, false, Image.FORMAT_RGBA8)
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


static func _shapes(enemy_kind: String) -> Array:
	var bone := Color(0.92, 0.88, 0.76)
	var dark := Color(0.07, 0.05, 0.08)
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
