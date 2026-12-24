class_name ForgeProps
extends RefCounted
## The working parts of the Club Forge (chapter 5): the trip hammer's head and
## the frame it hangs in, and the bellows at a puffing wind lane. Blender
## models (tools/blender/forge_props.py) stretched to a part's own size.
## Looks only: collision is MovingPart's and HoleBuilder's.

## Sizes the models were made at.
const HEAD := Vector3(1.0, 0.3, 0.4)
const STEM := Vector3(0.12, 1.0, 0.12)
const POST := Vector3(0.18, 1.6, 0.26)
const BEAM_UP := 0.24        # the beam's own height
## How far the beam's foot clears a raised head, and the least it stands.
const BEAM_CLEAR := 0.42
const MIN_BEAM := 1.05
## A frame's posts stand this far apart unless `span` says so: the head's
## width and this much more.
const SPAN_MORE := 0.5
## The bellows: how wide they open (radians) and where the hinge is.
const OPEN := 0.5
const SHUT := 0.09
const HINGE := Vector3(0, 0.385, -0.35)


## Height of the frame's beam above the floor.
static func beam_height(head: Vector3, lift: float) -> float:
	return maxf(MIN_BEAM, head.y + lift + BEAM_CLEAR)


static func frame_span(params: Dictionary) -> float:
	var size: Array = params.get("size", [HEAD.x, HEAD.y, HEAD.z])
	return maxf(float(params.get("span", float(size[0]) + SPAN_MORE)), 0.4)


## The head and its shaft, its foot at the origin, as one mesh: it moves.
static func hammer_head(size: Vector3, lift: float, theme: HoleTheme) -> MeshInstance3D:
	TileKit.use(theme)
	var bag := TileKit.Bag.new()
	TileKit.fit(bag, "forge_hammer_head", HEAD, size, Transform3D.IDENTITY)
	var top := beam_height(size, lift) + BEAM_UP * 0.5
	bag.add_at("forge_hammer_stem", Transform3D(Basis.from_scale(Vector3(1, top - size.y * 0.9, 1)), Vector3(0, size.y * 0.9, 0)))
	return bag.node("HammerHead", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## The posts' half size (x, z) and the middle of each, in the hammer's frame.
static func post_places(params: Dictionary) -> Array[Vector2]:
	var half := frame_span(params) / 2.0 + POST.x / 2.0
	return [Vector2(-half, 0), Vector2(half, 0)]


## The frame: two posts, the beam pair over them and the pegged wheel that
## lifts the shaft. `xf` is the middle of the lane on the floor; `feet` how
## far each post's foot hangs below that (they may stand off the green).
static func gantry(params: Dictionary, xf: Transform3D, feet: Array[float], theme: HoleTheme) -> MeshInstance3D:
	TileKit.use(theme)
	var size: Array = params.get("size", [HEAD.x, HEAD.y, HEAD.z])
	var beam := beam_height(Vector3(float(size[0]), float(size[1]), float(size[2])), float(params.get("lift", 0.5)))
	var bag := TileKit.Bag.new()
	var places := post_places(params)
	for i in 2:
		var tall := beam + BEAM_UP + feet[i]
		bag.add_at("forge_gantry_post", xf * Transform3D(Basis.from_scale(Vector3(1, tall / POST.y, 1)), Vector3(places[i].x, -feet[i], places[i].y)))
	var wide := places[1].x - places[0].x + 0.4
	bag.add_at("forge_gantry_beam", xf * Transform3D(Basis.from_scale(Vector3(wide, 1, 1)), Vector3(0, beam, 0)))
	bag.add_at("forge_cam", xf * Transform3D(Basis.IDENTITY, Vector3(0.26, beam + BEAM_UP + 0.12, 0)))
	return bag.node("HammerFrame", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## A pair of bellows blowing to -Z: the stand is still, "Board" and "Bag"
## are what set_bellows moves. All one material, three draws.
static func bellows(theme: HoleTheme) -> Node3D:
	TileKit.use(theme)
	var root := Node3D.new()
	root.name = "Bellows"
	var stand := TileKit.Bag.new()
	stand.add_at("forge_bellows_stand", Transform3D.IDENTITY)
	root.add_child(stand.node("Stand", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))
	for part: Array in [["Board", "forge_bellows_board"], ["Bag", "forge_bellows_bag"]]:
		var bag := TileKit.Bag.new()
		bag.add_at(part[1], Transform3D.IDENTITY)
		var mi := bag.node(part[0], GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		mi.position = HINGE
		mi.set_meta("no_merge", true)
		root.add_child(mi)
	set_bellows(root, 1.0)
	return root


## Open the bellows: 0 squeezed flat, 1 full of air.
static func set_bellows(root: Node3D, open: float) -> void:
	var angle := lerpf(SHUT, OPEN, clampf(open, 0.0, 1.0))
	var board := root.get_node_or_null("Board") as Node3D
	var leather := root.get_node_or_null("Bag") as Node3D
	if board:
		board.rotation.x = -angle
	if leather:
		leather.scale = Vector3(1, tan(angle) * 0.8, 1)


## How full the bellows are at time `t` for a lane's pulse (WindField.puff):
## they are squeezed while it blows and filled again after.
static func fill_at(pulse: Vector3, t: float) -> float:
	var u := fposmod(t / pulse.x + pulse.z, 1.0)
	if u < pulse.y:
		return 1.0 - smoothstep(0.0, pulse.y, u)
	return smoothstep(pulse.y, 1.0, u)


static var _spark_mesh: ArrayMesh

## A few dull sparks as a hammer lands (one draw, gone in half a second).
static func sparks(size: Vector3) -> GPUParticles3D:
	if _spark_mesh == null:
		var quad := QuadMesh.new()
		quad.size = Vector2(0.012, 0.035)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color("#E08A3C")
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_spark_mesh = ArrayMesh.new()
		_spark_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, quad.get_mesh_arrays())
		_spark_mesh.surface_set_material(0, m)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(size.x / 2.0, 0.01, size.z / 2.0)
	pm.direction = Vector3.UP
	pm.spread = 80.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 1.7
	pm.gravity = Vector3(0, -6, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var p := GPUParticles3D.new()
	p.name = "Sparks"
	p.amount = 14
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.one_shot = true
	p.emitting = false
	p.process_material = pm
	p.draw_pass_1 = _spark_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
