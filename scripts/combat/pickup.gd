class_name Pickup
extends Node3D
## Recovery items and heal spots on a hole (combat design doc). None of them
## has any collision: a ball rolls straight through, and only where it comes
## to rest counts (CombatRules). They only ever heal: Casey's hard rule is
## no upgrades to ball, putter or player.
##   mead_horn: a drinking horn floating over a gold ring. A ball resting
##              inside the ring refills that golfer's hearts.
##   brazier:   a low iron fire bowl in a gold ring. Refills every living
##              golfer (handcrafted holes only, Casey).
##   heal_spot: a green rune stone. While it has charges and someone is hurt,
##              CombatRules marks a green zone round it; it greys out once used up.
## Made in code (no model files). The object's id is its index in the hole.

const KINDS := ["mead_horn", "brazier", "heal_spot"]

var kind := "mead_horn"
var item_id := 0
var used := false

var _model: Node3D
var _t := 0.0
var _mats: Array[StandardMaterial3D] = []


static func make(id: int, pickup_kind: String) -> Pickup:
	var p := Pickup.new()
	p.item_id = id
	p.kind = pickup_kind
	p.name = "Pickup_%d_%s" % [id, pickup_kind]
	return p


func _ready() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	match kind:
		"mead_horn":
			_build_horn()
		"brazier":
			_build_brazier()
		_:
			_build_rune()
	if kind != "heal_spot":
		add_child(_ring(CombatRules.ITEM_RADIUS, Color(0.95, 0.78, 0.3, 0.35)))


func _process(delta: float) -> void:
	if used:
		return
	_t += delta
	if kind == "mead_horn":
		_model.rotation.y = sin(_t * 0.8) * 0.5   # a slow sway, so it reads side-on
		_model.position.y = 0.16 + sin(_t * 2.2) * 0.02
	elif kind == "brazier":
		var flame := _model.get_node_or_null("Flame") as Node3D
		if flame:
			flame.scale = Vector3.ONE * (1.0 + sin(_t * 9.0) * 0.08 + sin(_t * 13.7) * 0.05)


func _mat(c: Color, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	_mats.append(m)
	return m


func _build_horn() -> void:
	var horn := MeshInstance3D.new()
	horn.name = "Horn"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.008
	cm.bottom_radius = 0.05
	cm.height = 0.24
	horn.mesh = cm
	horn.material_override = _mat(Color(0.93, 0.86, 0.68))
	horn.rotation = Vector3(deg_to_rad(10), deg_to_rad(-45), deg_to_rad(75))
	_model.add_child(horn)
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.046
	tm.outer_radius = 0.058
	band.mesh = tm
	band.material_override = _mat(Color(0.95, 0.75, 0.3), 0.4)
	band.position = Vector3(0, -0.09, 0)
	horn.add_child(band)
	var mead := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.044
	dm.bottom_radius = 0.044
	dm.height = 0.004
	mead.mesh = dm
	mead.material_override = _mat(Color(0.95, 0.6, 0.15), 0.6)
	mead.position = Vector3(0, -0.119, 0)
	horn.add_child(mead)
	_model.position.y = 0.16


func _build_brazier() -> void:
	var bowl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.08
	cm.height = 0.05
	bowl.mesh = cm
	bowl.material_override = _mat(Color(0.2, 0.19, 0.2))
	bowl.position.y = 0.025
	_model.add_child(bowl)
	var coals := MeshInstance3D.new()
	var co := CylinderMesh.new()
	co.top_radius = 0.115
	co.bottom_radius = 0.115
	co.height = 0.006
	coals.mesh = co
	coals.material_override = _mat(Color(0.9, 0.3, 0.08), 1.2)
	coals.position.y = 0.05
	_model.add_child(coals)
	var flame := MeshInstance3D.new()
	flame.name = "Flame"
	var fm := CylinderMesh.new()
	fm.top_radius = 0.0
	fm.bottom_radius = 0.075
	fm.height = 0.2
	flame.mesh = fm
	var fmat := _mat(Color(1.0, 0.45, 0.12), 2.0)
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.albedo_color.a = 0.6
	flame.material_override = fmat
	flame.position.y = 0.15
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(flame)
	var core := MeshInstance3D.new()
	var km := CylinderMesh.new()
	km.top_radius = 0.0
	km.bottom_radius = 0.04
	km.height = 0.12
	core.mesh = km
	var kmat := _mat(Color(1.0, 0.9, 0.45), 2.5)
	kmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core.material_override = kmat
	core.position.y = -0.04
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.add_child(core)


func _build_rune() -> void:
	var stone := MeshInstance3D.new()
	stone.name = "Stone"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.15
	cm.height = 0.012
	cm.radial_segments = 8
	stone.mesh = cm
	stone.material_override = _mat(Color(0.45, 0.47, 0.44))
	stone.position.y = 0.006
	_model.add_child(stone)
	# A leaf-like rune: two crossed glowing bars.
	for a in [0.0, 90.0]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.16, 0.004, 0.03)
		bar.mesh = bm
		bar.material_override = _mat(Color(0.35, 0.95, 0.45), 1.5)
		bar.position.y = 0.013
		bar.rotation.y = deg_to_rad(a + 45.0)
		_model.add_child(bar)


## A thin flat ring lying on the floor (the pickup reach).
func _ring(radius: float, color: Color) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 40
	var w := 0.025
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var o0 := Vector3(cos(a0), 0, sin(a0))
		var o1 := Vector3(cos(a1), 0, sin(a1))
		st.add_vertex(o0 * radius)
		st.add_vertex(o1 * radius)
		st.add_vertex(o1 * (radius - w))
		st.add_vertex(o0 * radius)
		st.add_vertex(o1 * (radius - w))
		st.add_vertex(o0 * (radius - w))
	var mi := MeshInstance3D.new()
	mi.name = "Ring"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = color
	mi.material_override = m
	mi.position.y = 0.013
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Taken: it lifts, swells and fades away.
func collect() -> void:
	if used:
		return
	used = true
	var ring := get_node_or_null("Ring")
	if ring:
		ring.visible = false
	var tw := create_tween()
	tw.tween_property(_model, "position:y", _model.position.y + 0.3, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_model, "scale", Vector3.ONE * 1.6, 0.5)
	tw.tween_property(_model, "scale", Vector3.ONE * 0.01, 0.2)
	tw.tween_callback(func(): _model.visible = false)


## A heal spot with no charges left: the rune goes grey and dark.
func spend() -> void:
	if used:
		return
	used = true
	for m in _mats:
		m.emission_enabled = false
		m.albedo_color = Color(0.4, 0.4, 0.4)


## Back as new (the hole restarted).
func restore() -> void:
	used = false
	_model.visible = true
	_model.scale = Vector3.ONE
	_model.position.y = 0.16 if kind == "mead_horn" else 0.0
	var ring := get_node_or_null("Ring")
	if ring:
		ring.visible = true
	for c in _model.get_children():
		_model.remove_child(c)
		c.queue_free()
	_mats.clear()
	match kind:
		"mead_horn":
			_build_horn()
		"brazier":
			_build_brazier()
		_:
			_build_rune()
