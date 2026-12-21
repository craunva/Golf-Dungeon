class_name PrankPresent
extends Present
## One of the boss's presents on the village square (PrankFight): a wrapped
## box BIG across that is solid for the ball like a rail. Our own ball's touch
## pops it (CombatPlay, as for a small Present) and what it held appears on
## the spot; that part is CombatPlay's, this is only the box.
##
## It has four states. WAIT: still on the pile, nothing here. MARKED: a gold
## ring on the floor where it will come down. LANDED: the box, solid. POPPED:
## gone. HoleBuilder makes every present LANDED, so a hole looked at without
## a fight (the workshop) shows them all; CombatPlay puts the later waves away.
##
## What is inside shows, up close: an enemy's present rattles now and then, a
## pit's sits a little low and crooked in the floor, a lantern's glows at the
## lid's seam, a snow burst's has snow on its lid, and the cup's has the tip
## of the flag poking through the wrapping. An empty one shows nothing.

enum State { WAIT, MARKED, LANDED, POPPED }

const BIG := PrankFight.HALF * 2
const TALL := 0.36
const TOP := 0.07
## A landing present drops from this high, in this long.
const DROP_FROM := 7.0
const DROP_TIME := 0.5
const RATTLE_EVERY := 2.7
const WARM := Color(1.0, 0.74, 0.34)

var holds := PrankFight.EMPTY
var wave := 1
var state := State.LANDED

var _ring: MeshInstance3D
var _touch: Area3D
var _drop: Tween
var _clock := 0.0


static func make_prank(id: int, what: String, in_wave: int) -> PrankPresent:
	var p := PrankPresent.new()
	p.item_id = id
	p.holds = what
	p.wave = in_wave
	p.name = "PrankPresent_%d" % id
	p.collision_layer = 1
	p.collision_mask = 0
	p.physics_material_override = BallPhysics.wall_material()
	p.set_meta("no_merge", true)
	var cs := CollisionShape3D.new()
	cs.name = "Box"
	var box := BoxShape3D.new()
	box.size = Vector3(BIG, TALL + TOP, BIG)
	cs.shape = box
	cs.position.y = (TALL + TOP) / 2
	p.add_child(cs)
	return p


func _ready() -> void:
	_touch = Area3D.new()
	_touch.name = "Touch"
	_touch.collision_layer = 0
	_touch.collision_mask = 2
	_touch.monitorable = false
	var acs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(BIG, TALL + TOP, BIG) + Vector3.ONE * TOUCH_GROW * 2
	acs.shape = box
	acs.position.y = (TALL + TOP) / 2
	_touch.add_child(acs)
	_touch.body_entered.connect(_on_body)
	add_child(_touch)
	_ring = _landing_ring()
	add_child(_ring)
	_build()
	_show_state()


func is_enemy() -> bool:
	return holds in HoleBuilder.ENEMY_TYPES


func _build() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	var look: Array = LOOKS[posmod(item_id * 7 + wave, LOOKS.size())]
	var paper := _mat(look[0])
	var ribbon := _mat(look[1])
	var body := Node3D.new()
	body.name = "Box"
	_model.add_child(body)
	_box(body, Vector3(BIG - 0.03, TALL, BIG - 0.03), Vector3(0, TALL / 2, 0), paper)
	_box(body, Vector3(0.1, TALL + 0.002, BIG - 0.024), Vector3(0, TALL / 2, 0), ribbon)
	_box(body, Vector3(BIG - 0.024, TALL + 0.002, 0.1), Vector3(0, TALL / 2, 0), ribbon)
	_lid = Node3D.new()
	_lid.name = "Lid"
	_lid.position = Vector3(0, TALL, 0)
	_model.add_child(_lid)
	var mid := Vector3(0, TOP / 2, 0)
	_box(_lid, Vector3(BIG, TOP, BIG), mid, paper)
	_box(_lid, Vector3(0.108, TOP + 0.004, BIG + 0.004), mid, ribbon)
	_box(_lid, Vector3(BIG + 0.004, TOP + 0.004, 0.108), mid, ribbon)
	if holds != PrankFight.SNOW and holds != PrankFight.CUP:
		for sx in [-1.0, 1.0]:
			var loop := _box(_lid, Vector3(0.17, 0.09, 0.1), mid + Vector3(sx * 0.1, TOP / 2 + 0.04, 0), ribbon)
			loop.rotation.z = sx * -0.5
		_box(_lid, Vector3(0.08, 0.08, 0.11), mid + Vector3(0, TOP / 2 + 0.028, 0), ribbon)
	match holds:
		PrankFight.SNOW:
			# Snow on the lid.
			var white := _mat(Color(0.95, 0.97, 1.0))
			_box(_lid, Vector3(BIG * 0.92, 0.04, BIG * 0.92), Vector3(0, TOP + 0.02, 0), white)
			_box(_lid, Vector3(BIG * 0.6, 0.035, BIG * 0.55), Vector3(0.04, TOP + 0.055, -0.03), white)
			_box(_lid, Vector3(BIG * 0.28, 0.03, BIG * 0.3), Vector3(0.0, TOP + 0.085, 0.0), white)
		PrankFight.CUP:
			# The tip of the flag pokes through the wrapping.
			_box(_lid, Vector3(0.012, 0.34, 0.012), Vector3(0, TOP + 0.17, 0), _mat(Color(0.9, 0.9, 0.88)))
			_box(_lid, Vector3(0.15, 0.085, 0.006), Vector3(0.081, TOP + 0.29, 0), _mat(Color(0.8, 0.16, 0.15)))
			_box(_lid, Vector3(0.11, 0.012, 0.11), Vector3(0, TOP + 0.007, 0), _mat(Color(0.25, 0.2, 0.16)))
	HoleBuilder.merge_static(body)
	HoleBuilder.merge_static(_lid)
	match holds:
		PrankFight.PIT:
			# It sits a little low and crooked: the floor under it is not all there.
			_model.position = Vector3(0, -0.045, 0)
			_model.rotation = Vector3(0.03, 0, 0.05)
		CombatRules.LANTERN:
			# Light at the seam under the lid.
			var glow := StandardMaterial3D.new()
			glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			glow.albedo_color = WARM
			var band := _box(_model, Vector3(BIG + 0.012, 0.022, BIG + 0.012), Vector3(0, TALL - 0.002, 0), glow)
			band.name = "Seam"
			band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _landing_ring() -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	ring.name = "LandingRing"
	var tm := TorusMesh.new()
	tm.inner_radius = PrankFight.HALF * 1.25
	tm.outer_radius = PrankFight.HALF * 1.5
	tm.rings = 28
	tm.ring_segments = 4
	ring.mesh = tm
	ring.scale = Vector3(1, 0.04, 1)
	ring.position.y = 0.006
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.8, 0.3)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A cross of ribbon inside it, as on a present seen from above.
	for k in 2:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(PrankFight.HALF * 2.5, 0.05, 0.05)
		bar.mesh = bm
		bar.rotation.y = k * PI / 2
		bar.material_override = mat
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.add_child(bar)
	return ring


func _process(delta: float) -> void:
	_clock += delta
	if state == State.MARKED and _ring:
		var k := 1.0 + 0.06 * sin(_clock * 5.0)
		_ring.scale = Vector3(k, 0.04, k)
		return
	if state != State.LANDED or _model == null or not is_enemy() or (_drop and _drop.is_running()):
		return
	# Something in there wants out: the box shakes every few seconds.
	var u := fposmod(_clock + item_id * 0.61, RATTLE_EVERY)
	var k := sin(u / 0.45 * PI) if u < 0.45 else 0.0
	_model.rotation.z = sin(u * 44.0) * 0.06 * k
	_model.position.y = absf(sin(u * 22.0)) * 0.025 * k


## Put it in a state. `animate`: it happens now (a present comes down).
func set_state(s: State, animate := false) -> void:
	if s == state:
		return
	var was := state
	state = s
	popped = s == State.POPPED
	if _model == null:
		return   # not in the tree yet: _ready shows it
	if _tween:
		_tween.kill()
	if _drop:
		_drop.kill()
	if was == State.POPPED:
		remove_child(_model)
		_model.queue_free()
		_build()
	_show_state()
	if s == State.LANDED and animate and is_inside_tree():
		_come_down()


func _show_state() -> void:
	var here := state == State.LANDED
	collision_layer = 1 if here else 0
	_touch.collision_mask = 2 if here else 0
	_ring.visible = state == State.MARKED
	if _model:
		_model.visible = here


## Thrown from the pile: it drops out of the sky onto its ring, solid once down.
func _come_down() -> void:
	var rest := _model.position
	collision_layer = 0
	_touch.collision_mask = 0
	_model.position = rest + Vector3(0, DROP_FROM, 0)
	_model.rotation.y = 1.4
	_drop = create_tween()
	_drop.tween_property(_model, "position", rest, DROP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_drop.parallel().tween_property(_model, "rotation:y", 0.0, DROP_TIME)
	_drop.tween_callback(func():
		if state == State.LANDED:
			collision_layer = 1
			_touch.collision_mask = 2
			CombatSound.play(self, global_position + Vector3(0, 0.1, 0), "snowball", -9.0))
	_drop.tween_property(_model, "scale", Vector3(1.12, 0.8, 1.12), 0.07)
	_drop.tween_property(_model, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Pops open: the lid flies off away from the ball and the box folds flat.
func pop(_found := false, from := Vector3.INF) -> void:
	if state != State.LANDED:
		return
	state = State.POPPED
	popped = true
	_touch.set_deferred("collision_mask", 0)
	get_tree().create_timer(SOLID_AFTER_HIT, true, true).timeout.connect(func():
		if is_instance_valid(self) and state == State.POPPED:
			collision_layer = 0)
	CombatSound.play(self, global_position + Vector3(0, 0.25, 0), "pop", -2.0)
	if _drop:
		_drop.kill()
	_model.rotation = Vector3.ZERO
	_model.scale = Vector3.ONE
	var away := Vector3(0, 0, -1)
	if from != Vector3.INF:
		var d := global_position - from
		d.y = 0
		if d.length() > 0.01:
			away = (global_transform.basis.inverse() * d.normalized()).normalized()
	_scraps()
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_lid, "position", _lid.position + Vector3(0, 0.9, 0) + away * 0.8, 0.5) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_lid, "rotation", Vector3(-2.6, 1.4, 0.9), 0.5)
	_tween.tween_property(_lid, "scale", Vector3.ONE * 0.01, 0.2).set_delay(0.45)
	_tween.tween_property(_model, "scale", Vector3(1.1, 0.01, 1.1), 0.25).set_delay(0.1) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.chain().tween_callback(func(): _model.visible = false)


func remove_now() -> void:
	state = State.POPPED
	popped = true
	if _tween:
		_tween.kill()
	if _drop:
		_drop.kill()
	if _model:
		_show_state()


func restore() -> void:
	set_state(State.LANDED)


func _scraps() -> void:
	var look: Array = LOOKS[posmod(item_id * 7 + wave, LOOKS.size())]
	var p := CPUParticles3D.new()
	p.name = "Scraps"
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 40
	p.lifetime = 1.1
	var m := BoxMesh.new()
	m.size = Vector3(0.06, 0.006, 0.04)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	var ramp := Gradient.new()
	ramp.set_color(0, look[0])
	ramp.set_color(1, look[1])
	p.color_initial_ramp = ramp
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(BIG * 0.3, 0.05, BIG * 0.3)
	p.direction = Vector3.UP
	p.spread = 55.0
	p.initial_velocity_min = 1.4
	p.initial_velocity_max = 3.2
	p.gravity = Vector3(0, -6, 0)
	p.angular_velocity_min = -400
	p.angular_velocity_max = 400
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.5
	p.position = Vector3(0, TALL * 0.7, 0)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.8).timeout.connect(p.queue_free)


# ---------------------------------------------------------------- the pit under one

## The floor over a pit while its present is unpopped: a slab the size of the
## pit whose top is the floor (the hole's small floor leaves those squares
## out), solid for the ball, with the felt on it. CombatPlay takes it away
## when the present pops and puts it back when the fight starts over.
static func make_pit_lid(felt: Material, floor_phys: PhysicsMaterial) -> StaticBody3D:
	var lid := StaticBody3D.new()
	lid.name = "PitLid"
	lid.collision_layer = 1 | HoleBuilder.FLOOR_LAYER
	lid.collision_mask = 0
	lid.physics_material_override = floor_phys
	lid.set_meta("no_merge", true)
	var size := Vector3(PrankFight.PIT_SIZE, 0.06, PrankFight.PIT_SIZE)
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position.y = -size.y / 2
	lid.add_child(cs)
	var top := MeshInstance3D.new()
	top.name = "Top"
	var qm := PlaneMesh.new()
	# A little wider than the gap and a hair above the floor: it covers the pale
	# line of the floor's cut edge, so a covered pit cannot be told from the felt.
	qm.size = Vector2(size.x + 0.05, size.z + 0.05)
	top.mesh = qm
	top.position.y = 0.0015
	top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top.material_override = felt
	lid.add_child(top)
	return lid


## The dark shaft under a pit: four walls and a floor, seen once it is open.
static func make_pit_shaft(depth: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "PitShaft"
	var bm := BoxMesh.new()
	bm.size = Vector3(PrankFight.PIT_SIZE + 0.01, depth, PrankFight.PIT_SIZE + 0.01)
	bm.flip_faces = true
	mi.mesh = bm
	mi.position.y = -depth / 2 - 0.002
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.03, 0.03, 0.05)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_merge", true)
	return mi


static func set_lid_open(lid: StaticBody3D, open: bool) -> void:
	if not is_instance_valid(lid):
		return
	lid.visible = not open
	var cs := lid.get_node_or_null("Shape") as CollisionShape3D
	if cs:
		cs.set_deferred("disabled", open)
