class_name YuleAnimals
extends RefCounted
## The forest animals of the Christmas bonus chapter "The Longest Night", as
## cutout boards (Casey, 2026-12-20: "these can be cardboard cutouts I think
## and simply placed in the forest"). Scenery only: nothing here collides,
## fights or moves. The pictures are carved and painted wood like the enemies
## and bosses (CarvedArt; carved by tools/enemy_art/bosses.py on a grid 128
## wide).
##
## ForestBuilder stands one or two on the foot of the ridge round a green
## (`board`); tools/make_yule_animals.gd copies the pictures for the contact
## sheet.

## kind -> [grid height, width in metres].
const KINDS := {
	"reindeer_standing": [152, 1.45],
	"reindeer_grazing": [136, 1.45],
	"fox": [116, 0.8],
	"owl": [212, 0.62],
}

static var _materials := {}


## An animal as a board standing on its own origin, the picture on both
## sides. Main thread (it makes a material, kept for the next board).
static func board(kind: String) -> MeshInstance3D:
	if not _materials.has(kind):
		_materials[kind] = CarvedArt.material("yule_" + kind)
	var w := float(KINDS[kind][1])
	var h := w * float(KINDS[kind][0]) / 128.0
	var quad := QuadMesh.new()
	quad.size = Vector2(w, h)
	quad.center_offset = Vector3(0, h / 2.0, 0)
	quad.material = _materials[kind]
	var mi := MeshInstance3D.new()
	mi.name = "Animal_" + kind
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
