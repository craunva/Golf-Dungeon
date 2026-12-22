class_name Beacon
extends Node3D
## The beacon at the end of the jetty (Chapter 1 boss design step 5): cold
## until the final cup of the boss hole is sunk, then it catches and burns,
## the signal that the ship can come (the ship scene is a later step).
## Warm and modest, not casino-bright: a few flame tongues and one light.
##
## `pole`: build its own iron pole and basket (false where the course's
## jetty already has them, so only the coals and fire go in its basket).
## `height`: the basket's floor above the object's point.

const LIGHT_ENERGY := 3.0
## The modelled stand's basket floor is this far up (m).
const MODEL_HEIGHT := 2.75
const CATCH_TIME := 1.6

var lit := false
var _fire: Node3D
var _light: OmniLight3D
var _t := 0.0


static func make(theme: HoleTheme, pole := true, height := 2.75) -> Beacon:
	var b := Beacon.new()
	b.name = "Beacon"
	b._build(theme, pole, height)
	return b


func _build(theme: HoleTheme, pole: bool, height: float) -> void:
	var iron := theme.material("stone_dark")
	# The Blender stand (tools/blender/ascent_props.py) at its own height,
	# else a plain pole and basket.
	var stand := PaletteModels.mesh("beacon_post") if pole and is_equal_approx(height, MODEL_HEIGHT) else null
	if stand:
		var sm := MeshInstance3D.new()
		sm.name = "Stand"
		sm.mesh = stand
		add_child(sm)
	elif pole:
		var pm := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.07
		cm.height = height
		cm.radial_segments = 6
		cm.rings = 1
		pm.mesh = cm
		pm.position = Vector3(0, height / 2, 0)
		pm.material_override = iron
		add_child(pm)
		var bk := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.55
		bm.bottom_radius = 0.2
		bm.height = 0.5
		bm.radial_segments = 8
		bm.rings = 1
		bk.mesh = bm
		bk.position = Vector3(0, height + 0.25, 0)
		bk.material_override = iron
		add_child(bk)
	# Coals in the basket: dark until lit.
	var coals := MeshInstance3D.new()
	var co := SphereMesh.new()
	co.radius = 0.42
	co.height = 0.36
	co.radial_segments = 8
	co.rings = 3
	coals.mesh = co
	coals.position = Vector3(0, height + 0.32, 0)
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.16, 0.12, 0.1)
	cmat.roughness = 1.0
	coals.material_override = cmat
	coals.name = "Coals"
	add_child(coals)
	# The fire: three flame tongues in one mesh, hidden until lit.
	_fire = Node3D.new()
	_fire.name = "Fire"
	_fire.position = Vector3(0, height + 0.42, 0)
	_fire.visible = false
	_fire.scale = Vector3.ONE * 0.01
	var st := SurfaceTool.new()
	for k in 3:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.26 - k * 0.05
		cone.height = 0.95 - k * 0.2
		cone.radial_segments = 7
		cone.rings = 1
		var a := TAU * k / 3.0
		st.append_from(cone, 0, Transform3D(Basis(Vector3.UP, a * 2.0), Vector3(cos(a), 0, sin(a)) * 0.13 * k + Vector3(0, cone.height / 2, 0)))
	var flame := MeshInstance3D.new()
	flame.mesh = st.commit()
	flame.material_override = theme.material("torch")
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire.add_child(flame)
	add_child(_fire)
	_light = OmniLight3D.new()
	_light.light_color = theme.palette.torch
	_light.light_energy = 0.0
	_light.omni_range = 9.0
	_light.omni_attenuation = 1.3
	_light.position = Vector3(0, height + 1.0, 0)
	_light.visible = false
	add_child(_light)


func _ready() -> void:
	set_process(lit)


## The final cup is sunk: the beacon catches.
func light() -> void:
	if lit:
		return
	lit = true
	_t = 0.0
	_fire.visible = true
	if is_instance_valid(_light):   # model views (look_only) free lights
		_light.visible = true
	(get_node("Coals") as MeshInstance3D).material_override.set("albedo_color", Color(0.55, 0.2, 0.08))
	set_process(true)


## Cold again (a test, or the fight started over).
func douse() -> void:
	lit = false
	_fire.visible = false
	_fire.scale = Vector3.ONE * 0.01
	if is_instance_valid(_light):
		_light.visible = false
		_light.light_energy = 0.0
	(get_node("Coals") as MeshInstance3D).material_override.set("albedo_color", Color(0.16, 0.12, 0.1))
	set_process(false)


func _process(delta: float) -> void:
	_t += delta
	var grow := smoothstep(0.0, CATCH_TIME, _t)
	var flicker := 1.0 + 0.08 * sin(_t * 11.0) + 0.05 * sin(_t * 23.0 + 1.3)
	_fire.scale = Vector3(grow, grow * flicker, grow)
	_fire.rotation.y = _t * 0.6
	if is_instance_valid(_light):
		_light.light_energy = LIGHT_ENERGY * grow * (0.92 + 0.08 * flicker)
