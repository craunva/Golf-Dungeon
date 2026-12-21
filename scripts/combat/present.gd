class_name Present
extends StaticBody3D
## A wrapped present standing on the green (The Longest Night, Casey
## 2026-12-20). A hole holds two to four of them and a Yule Lad hides in one
## (the hole's "present_lad" object; the others are "present" objects). They
## never move: which one he is in is saved with the hole, and his has a tell,
## the lid ajar with the tip of his cap caught in it and a small wobble now and
## then, easy to see up close and hard to see from the tee.
##
## For the ball a present is a solid box with rail bounce. A ball that hits a
## decoy pops it open, empty, and it is gone. A ball that hits his pops him
## out, beaten, and every other present of his group pops open with it
## (CombatRules.knock). Only CombatPlay pops them (on our own ball's touch);
## in a world without it (the bot, the workshop's test ball) they are boxes.
## Made in code; the object's id is its index in the hole.

## Our own ball (not a puppet) touched it.
signal hit(present: Present, ball: GolfBall)

const SIZE := 0.3
const HEIGHT := 0.22
const LID := 0.045
const TOUCH_GROW := 0.015
## How long after the touch the box stays solid, so the ball bounces off it.
const SOLID_AFTER_HIT := 0.08
## Seconds between the hiding Lad's wobbles.
const WOBBLE_EVERY := 3.4
## Wrapping paper and ribbon, by the present's id.
const LOOKS := [
	[Color(0.72, 0.14, 0.14), Color(0.95, 0.8, 0.35)],
	[Color(0.16, 0.42, 0.25), Color(0.86, 0.2, 0.18)],
	[Color(0.2, 0.36, 0.62), Color(0.95, 0.95, 0.92)],
	[Color(0.93, 0.92, 0.88), Color(0.8, 0.16, 0.15)],
]

static var _materials := {}

var item_id := 0
## The Lad is in this one (it is the hole's "present_lad" enemy).
var has_lad := false
var popped := false

var _model: Node3D
var _lid: Node3D
var _t := 0.0
var _tween: Tween


static func make(id: int, with_lad: bool) -> Present:
	var p := Present.new()
	p.item_id = id
	p.has_lad = with_lad
	p.name = "Present_%d" % id
	p.collision_layer = 1
	p.collision_mask = 0
	p.physics_material_override = BallPhysics.wall_material()
	p.set_meta("no_merge", true)
	var cs := CollisionShape3D.new()
	cs.name = "Box"
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE, HEIGHT + LID, SIZE)
	cs.shape = box
	cs.position.y = (HEIGHT + LID) / 2
	p.add_child(cs)
	return p


func _ready() -> void:
	var area := Area3D.new()
	area.name = "Touch"
	area.collision_layer = 0
	area.collision_mask = 2 if collision_layer != 0 else 0   # the ball (not on a stripped model)
	area.monitorable = false
	var acs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE, HEIGHT + LID, SIZE) + Vector3.ONE * TOUCH_GROW * 2
	acs.shape = box
	acs.position.y = (HEIGHT + LID) / 2
	area.add_child(acs)
	area.body_entered.connect(_on_body)
	add_child(area)
	_build()


func _on_body(body: Node) -> void:
	if popped or not body is GolfBall or (body as GolfBall).puppet:
		return
	hit.emit(self, body)


static func _mat(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.7
		_materials[key] = m
	return _materials[key]


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _build() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	var look: Array = LOOKS[posmod(item_id, LOOKS.size())]
	var paper := _mat(look[0])
	var ribbon := _mat(look[1])
	var body := Node3D.new()
	body.name = "Box"
	_model.add_child(body)
	_box(body, Vector3(SIZE - 0.02, HEIGHT, SIZE - 0.02), Vector3(0, HEIGHT / 2, 0), paper)
	_box(body, Vector3(0.05, HEIGHT + 0.002, SIZE - 0.016), Vector3(0, HEIGHT / 2, 0), ribbon)
	_box(body, Vector3(SIZE - 0.016, HEIGHT + 0.002, 0.05), Vector3(0, HEIGHT / 2, 0), ribbon)
	# The lid hinges on its back edge (local -Z), so the Lad's can sit ajar.
	_lid = Node3D.new()
	_lid.name = "Lid"
	_lid.position = Vector3(0, HEIGHT, -SIZE / 2)
	_model.add_child(_lid)
	var mid := Vector3(0, LID / 2, SIZE / 2)
	_box(_lid, Vector3(SIZE, LID, SIZE), mid, paper)
	_box(_lid, Vector3(0.054, LID + 0.004, SIZE + 0.004), mid, ribbon)
	_box(_lid, Vector3(SIZE + 0.004, LID + 0.004, 0.054), mid, ribbon)
	# The bow: two loops and a knot.
	for sx in [-1.0, 1.0]:
		var loop := _box(_lid, Vector3(0.085, 0.045, 0.05), mid + Vector3(sx * 0.05, LID / 2 + 0.02, 0), ribbon)
		loop.rotation.z = sx * -0.5
	_box(_lid, Vector3(0.04, 0.04, 0.055), mid + Vector3(0, LID / 2 + 0.014, 0), ribbon)
	# Nine boxes a present, up to four presents a hole: one mesh a colour
	# for the box and one for the lid (which still lifts off on its own).
	HoleBuilder.merge_static(body)
	HoleBuilder.merge_static(_lid)
	if has_lad:
		# The tell: the lid a little open at the front, his cap's tip caught in it.
		_lid.rotation.x = deg_to_rad(-9.0)
		var cap := MeshInstance3D.new()
		cap.name = "CapTip"
		var cm := CylinderMesh.new()
		cm.top_radius = 0.004
		cm.bottom_radius = 0.028
		cm.height = 0.09
		cm.radial_segments = 8
		cap.mesh = cm
		cap.material_override = _mat(Color(0.72, 0.16, 0.14))
		cap.position = Vector3(0.07, HEIGHT + 0.018, SIZE / 2 + 0.03)
		cap.rotation = Vector3(deg_to_rad(96.0), 0, deg_to_rad(-12.0))
		_model.add_child(cap)
		var bobble := MeshInstance3D.new()
		bobble.name = "Bobble"
		var sm := SphereMesh.new()
		sm.radius = 0.02
		sm.height = 0.04
		sm.radial_segments = 8
		sm.rings = 4
		bobble.mesh = sm
		bobble.material_override = _mat(Color(0.94, 0.91, 0.82))
		bobble.position = Vector3(0.081, HEIGHT + 0.008, SIZE / 2 + 0.078)
		_model.add_child(bobble)


func _process(delta: float) -> void:
	if not has_lad or popped or _lid == null:
		return
	# Every few seconds the lid lifts and the box shivers: he is giggling in there.
	_t += delta
	var u := fposmod(_t + item_id * 0.37, WOBBLE_EVERY)
	var k := sin(u / 0.5 * PI) if u < 0.5 else 0.0
	_lid.rotation.x = deg_to_rad(-9.0 - 7.0 * k)
	_model.rotation.z = sin(u * 38.0) * 0.035 * k


## Pop open. `found`: the Lad was in here (he springs up, beaten). `from`: the
## ball that did it, so the lid flies off the other way.
func pop(found := false, from := Vector3.INF) -> void:
	if popped:
		return
	popped = true
	get_tree().create_timer(SOLID_AFTER_HIT, true, true).timeout.connect(func():
		if is_instance_valid(self) and popped:
			collision_layer = 0)
	CombatSound.play(self, global_position + Vector3(0, 0.15, 0), "pop", -5.0)
	_model.rotation.z = 0.0
	var away := Vector3(0, 0, -1)
	if from != Vector3.INF:
		var d := global_position - from
		d.y = 0
		if d.length() > 0.01:
			away = (global_transform.basis.inverse() * d.normalized()).normalized()
	_puff()
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	# The lid flies up and off, tumbling; the box sinks flat.
	_tween.tween_property(_lid, "position", _lid.position + Vector3(0, 0.55, 0) + away * 0.45, 0.45) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_lid, "rotation", Vector3(-2.6, 1.4, 0.9), 0.45)
	_tween.tween_property(_lid, "scale", Vector3.ONE * 0.01, 0.2).set_delay(0.4)
	var hold := 0.0
	if found and has_lad:
		hold = 0.9
		var lad := _lad_sprite()
		_model.add_child(lad)
		lad.position.y = HEIGHT * 0.4
		lad.scale = Vector3(1, 0.05, 1)
		_tween.tween_property(lad, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tween.tween_property(lad, "rotation:z", 0.22, 0.12).set_delay(0.3)
		_tween.tween_property(lad, "rotation:z", -0.22, 0.14).set_delay(0.42)
		_tween.tween_property(lad, "rotation:z", 0.0, 0.1).set_delay(0.56)
	_tween.tween_property(_model, "scale", Vector3(1.15, 0.01, 1.15), 0.3).set_delay(0.15 + hold) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.chain().tween_callback(func(): _model.visible = false)


## Already popped when we got here (a late state): just gone.
func remove_now() -> void:
	popped = true
	collision_layer = 0
	if _tween:
		_tween.kill()
	if _model:
		_model.visible = false


## Back as wrapped (the hole restarted).
func restore() -> void:
	if _tween:
		_tween.kill()
	popped = false
	collision_layer = 1
	if _model:
		remove_child(_model)
		_model.queue_free()
	_build()


## The Lad as he pops up: his cardboard picture, the same both ways round.
func _lad_sprite() -> Node3D:
	var root := Node3D.new()
	root.name = "Lad"
	var tex: Array = Cutout.textures(CombatRules.PRESENT_LAD)
	var size := Cutout.picture_size(CombatRules.PRESENT_LAD) * 0.8
	for side in 2:
		var q := MeshInstance3D.new()
		var mesh := QuadMesh.new()
		mesh.size = size
		q.mesh = mesh
		q.material_override = Cutout._picture_material(CombatRules.PRESENT_LAD, side, tex[side])
		q.position = Vector3(0, size.y / 2, 0.003 if side == 0 else -0.003)
		if side == 1:
			q.rotation.y = PI
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(q)
	return root


## A burst of paper scraps and ribbon in the present's colours.
func _puff() -> void:
	var look: Array = LOOKS[posmod(item_id, LOOKS.size())]
	var p := CPUParticles3D.new()
	p.name = "Scraps"
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 26
	p.lifetime = 0.9
	var m := BoxMesh.new()
	m.size = Vector3(0.035, 0.004, 0.025)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	var ramp := Gradient.new()
	ramp.set_color(0, look[0])
	ramp.set_color(1, look[1])
	p.color_initial_ramp = ramp
	p.direction = Vector3.UP
	p.spread = 60.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.2
	p.gravity = Vector3(0, -6, 0)
	p.angular_velocity_min = -400
	p.angular_velocity_max = 400
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.position = Vector3(0, HEIGHT, 0)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)
