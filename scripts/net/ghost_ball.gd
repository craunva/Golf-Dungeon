class_name GhostBall
## Another golfer's ball as this machine shows it: a glowing, see-through ball
## in their colour with their name above it. CombatPlay makes one per remote
## golfer and replays their streamed putts on it (moved here from NetPlay
## when the turn-based mode was removed, 2026-12-13).

## Golfer colours, by join order.
const COLORS := [Color(0.95, 0.75, 0.25), Color(0.35, 0.75, 1.0), Color(0.95, 0.4, 0.45), Color(0.5, 0.9, 0.45)]


static func make(player_name: String, color: Color, alpha := 0.45) -> Node3D:
	var root := Node3D.new()
	root.name = "Ghost_" + player_name.validate_node_name()
	var mi := MeshInstance3D.new()
	mi.mesh = BallLook.mesh(GolfBall.RADIUS)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color, alpha)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.4
	BallLook.add_dimples(mat)
	mi.material_override = mat
	root.add_child(mi)
	var label := Label3D.new()
	label.text = player_name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 28
	label.fixed_size = true        # readable from across the hole
	label.pixel_size = 0.0012
	label.outline_size = 8
	label.no_depth_test = true
	label.modulate = color
	label.position = Vector3(0, 0.18, 0)
	root.add_child(label)
	return root
