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
##   lantern:   The Longest Night's healing (Casey 2026-12-20). A lamp post
##              beside the green, dark at first, with a faint ring on the
##              felt. A ball rolling through the ring lights it (`light`),
##              and from then on its warm pool heals like a heal spot. The
##              post stands `post` metres to the object's right (its `r`
##              turns it), off the green where the builder can manage it;
##              like the rest it has no collision.
## Made in code (no model files). The object's id is its index in the hole.

const KINDS := ["mead_horn", "brazier", "heal_spot", "lantern"]
## Lantern: how high the lamp hangs, and how far its arm reaches in from the post.
const LANTERN_HEIGHT := 1.0
const LANTERN_ARM := 0.3
const LANTERN_WARM := Color(1.0, 0.74, 0.34)
## A heal spot with nothing left in it.
const SPENT := Color(0.4, 0.4, 0.4)

var kind := "mead_horn"
var item_id := 0
var used := false
## Lantern: lit (CombatPlay, from the rules or our own ball rolling past).
var lit := false
## Lantern: where the post stands, metres along local +X from the ring's middle.
var post := 0.95

var _model: Node3D
var _glass: StandardMaterial3D
var _pool: MeshInstance3D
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
		"lantern":
			_build_lantern()
		_:
			_build_rune()
	if kind == "lantern":
		add_child(_ring(CombatRules.LANTERN_LIGHT_RADIUS, Color(0.85, 0.9, 1.0, 0.3)))
	elif kind != "heal_spot":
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
	elif kind == "lantern" and lit and _glass:
		_glass.emission_energy_multiplier = 2.4 + sin(_t * 7.0) * 0.25 + sin(_t * 11.3) * 0.15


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
	# Merged into one mesh (HoleBuilder.merge_static): it sways as one.
	var whole := Node3D.new()
	whole.rotation = Vector3(deg_to_rad(10), deg_to_rad(-45), deg_to_rad(75))
	_model.add_child(whole)
	var horn := MeshInstance3D.new()
	horn.name = "Horn"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.008
	cm.bottom_radius = 0.05
	cm.height = 0.24
	horn.mesh = cm
	horn.material_override = _mat(Color(0.93, 0.86, 0.68))
	whole.add_child(horn)
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.046
	tm.outer_radius = 0.058
	band.mesh = tm
	band.material_override = _mat(Color(0.95, 0.75, 0.3), 0.4)
	band.position = Vector3(0, -0.09, 0)
	whole.add_child(band)
	var mead := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.044
	dm.bottom_radius = 0.044
	dm.height = 0.004
	mead.mesh = dm
	mead.material_override = _mat(Color(0.95, 0.6, 0.15), 0.6)
	mead.position = Vector3(0, -0.119, 0)
	whole.add_child(mead)
	HoleBuilder.merge_static(_model)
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


## `grey`: used up. The stone and its rune are one mesh.
func _build_rune(grey := false) -> void:
	var stone := MeshInstance3D.new()
	stone.name = "Stone"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.15
	cm.height = 0.012
	cm.radial_segments = 8
	stone.mesh = cm
	stone.material_override = _mat(SPENT if grey else Color(0.45, 0.47, 0.44))
	stone.position.y = 0.006
	_model.add_child(stone)
	# A leaf-like rune: two crossed glowing bars.
	for a in [0.0, 90.0]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.16, 0.004, 0.03)
		bar.mesh = bm
		bar.material_override = _mat(SPENT) if grey else _mat(Color(0.35, 0.95, 0.45), 1.5)
		bar.position.y = 0.013
		bar.rotation.y = deg_to_rad(a + 45.0)
		_model.add_child(bar)
	HoleBuilder.merge_static(_model)


## A lamp post with a curled arm and a hanging lamp: iron, a peaked cap, four
## panes. Dark until `light`. The pool of light on the felt is a soft disc
## the size of the healing ring.
func _build_lantern() -> void:
	var iron := _mat(Color(0.13, 0.14, 0.17))
	iron.metallic = 0.5
	iron.roughness = 0.5
	var foot := Vector3(post, 0, 0)
	var parts := [
		# [size, position]: plinth, post, collar, arm, hanger
		[Vector3(0.11, 0.05, 0.11), foot + Vector3(0, 0.025, 0)],
		[Vector3(0.045, LANTERN_HEIGHT + 0.22, 0.045), foot + Vector3(0, (LANTERN_HEIGHT + 0.22) / 2, 0)],
		[Vector3(0.07, 0.03, 0.07), foot + Vector3(0, LANTERN_HEIGHT + 0.2, 0)],
		[Vector3(LANTERN_ARM + 0.03, 0.028, 0.028), foot + Vector3(-LANTERN_ARM / 2, LANTERN_HEIGHT + 0.2, 0)],
		[Vector3(0.012, 0.07, 0.012), foot + Vector3(-LANTERN_ARM, LANTERN_HEIGHT + 0.155, 0)],
	]
	var lamp := foot + Vector3(-LANTERN_ARM, LANTERN_HEIGHT, 0)
	# The lamp's frame: a base, four corner bars and a cap.
	parts.append([Vector3(0.12, 0.016, 0.12), lamp + Vector3(0, -0.07, 0)])
	parts.append([Vector3(0.13, 0.016, 0.13), lamp + Vector3(0, 0.07, 0)])
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			parts.append([Vector3(0.012, 0.13, 0.012), lamp + Vector3(sx * 0.05, 0, sz * 0.05)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in parts:
		var a: Array = HoleBuilder._box_arrays(part[0])
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i in a[Mesh.ARRAY_INDEX]:
			st.set_normal(normals[i])
			st.add_vertex(verts[i] + (part[1] as Vector3))
	var frame := MeshInstance3D.new()
	frame.name = "Post"
	frame.mesh = st.commit()
	frame.material_override = iron
	_model.add_child(frame)
	var cap := MeshInstance3D.new()
	cap.name = "Cap"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.1
	cm.height = 0.06
	cm.radial_segments = 4
	cap.mesh = cm
	cap.rotation.y = PI / 4
	cap.position = lamp + Vector3(0, 0.108, 0)
	cap.material_override = iron
	_model.add_child(cap)
	var panes := MeshInstance3D.new()
	panes.name = "Glass"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.095, 0.125, 0.095)
	panes.mesh = bm
	panes.position = lamp
	_glass = _mat(Color(0.3, 0.34, 0.4))
	_glass.roughness = 0.25
	panes.material_override = _glass
	panes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(panes)
	# The pool of light: bright in the middle, gone at the ring's edge.
	_pool = MeshInstance3D.new()
	_pool.name = "Pool"
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 40
	var r := CombatRules.HEAL_RADIUS
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		st2.set_color(Color(1, 1, 1, 1))
		st2.add_vertex(Vector3.ZERO)
		st2.set_color(Color(1, 1, 1, 0))
		st2.add_vertex(Vector3(cos(a1), 0, sin(a1)) * r)
		st2.set_color(Color(1, 1, 1, 0))
		st2.add_vertex(Vector3(cos(a0), 0, sin(a0)) * r)
	_pool.mesh = st2.commit()
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.vertex_color_use_as_albedo = true
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	pm.albedo_color = Color(LANTERN_WARM.r, LANTERN_WARM.g, LANTERN_WARM.b, 0.0)
	_pool.material_override = pm
	_pool.position.y = 0.011
	_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pool.visible = false
	_model.add_child(_pool)
	if lit:
		_show_lit(false)


## Lantern: lit for the rest of the hole. `fresh`: it happened just now (a
## crackle of fire, the pool swelling in); otherwise it was already lit when we got here.
func light(fresh := true) -> void:
	if kind != "lantern" or lit:
		return
	lit = true
	if _model:
		_show_lit(fresh)
	if fresh and is_inside_tree():
		CombatSound.play(self, global_position + Vector3(0, 0.4, 0), "bell", 2.0)


func _show_lit(fresh: bool) -> void:
	_glass.albedo_color = LANTERN_WARM
	_glass.emission_enabled = true
	_glass.emission = LANTERN_WARM
	_glass.emission_energy_multiplier = 2.4
	var ring := get_node_or_null("Ring") as Node3D
	if ring:
		ring.visible = false
	_pool.visible = true
	var pm: StandardMaterial3D = _pool.material_override
	if fresh and is_inside_tree():
		var tw := create_tween()
		tw.tween_property(pm, "albedo_color:a", 0.5, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		pm.albedo_color.a = 0.5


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
		m.albedo_color = SPENT
	if kind == "heal_spot" and _model:
		for c in _model.get_children():
			_model.remove_child(c)
			c.queue_free()
		_build_rune(true)


## Back as new (the hole restarted).
func restore() -> void:
	used = false
	lit = false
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
		"lantern":
			_build_lantern()
		_:
			_build_rune()
