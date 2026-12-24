class_name MoltenLake
extends MeshInstance3D
## The molten metal under the Club Forge (chapter 5): one flat sheet of dark
## crust with dull orange cracks (themes/molten.gdshader). Looks only: a ball
## is lost as it falls past `GolfBall.out_of_bounds_y`, a little above it.

const SHADER := preload("res://scripts/themes/molten.gdshader")
const CRUST := "res://assets/forge/molten_crust.png"
## The lake lies this far under the lowest felt (m): a ball that rolls off is
## called back 2 m down, just as it would touch.
const BELOW := 2.3

static var _mat: ShaderMaterial


static func material_() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
		_mat.set_shader_parameter("crust", load(CRUST))
	return _mat


## A sheet over `area` (x, z in metres) at height y.
static func make(area: Rect2, y: float) -> MoltenLake:
	var n := MoltenLake.new()
	n.name = "MoltenLake"
	var pm := PlaneMesh.new()
	pm.size = area.size
	n.mesh = pm
	n.position = Vector3(area.get_center().x, y, area.get_center().y)
	n.material_override = material_()
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n
