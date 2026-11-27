class_name HoleBuilder
extends RefCounted
## Builds playable geometry (floor with a real cup, walls, obstacles) from HoleData.

const BALL_RADIUS := 0.02135   # regulation golf ball
const CUP_RADIUS := 0.054      # regulation cup (108 mm)
const CUP_DEPTH := 0.10
const FLOOR_THICKNESS := 0.15
const WALL_THICKNESS := 0.08


static func build(data: HoleData, parent: Node3D) -> Dictionary:
	var root := Node3D.new()
	root.name = "Hole"
	parent.add_child(root)

	var turf := _mat(Color(0.18, 0.55, 0.22), 0.9)
	var wall_mat := _mat(Color(0.45, 0.3, 0.18), 0.7)
	var cup_mat := _mat(Color(0.95, 0.95, 0.95), 0.5)
	var block_mat := _mat(Color(0.55, 0.55, 0.6), 0.6)

	var floor_phys := PhysicsMaterial.new()
	floor_phys.friction = 0.6
	floor_phys.bounce = 0.05
	var wall_phys := PhysicsMaterial.new()
	wall_phys.friction = 0.2
	wall_phys.bounce = 0.65

	# Floor: CSG so the cup is an actual hole the ball can drop into.
	var csg := CSGCombiner3D.new()
	csg.name = "Floor"
	csg.use_collision = true
	csg.collision_layer = 1
	root.add_child(csg)
	for r in data.floor_rects:
		var box := CSGBox3D.new()
		box.size = Vector3(r.size.x, FLOOR_THICKNESS, r.size.y)
		box.position = Vector3(r.position.x + r.size.x / 2, -FLOOR_THICKNESS / 2, r.position.y + r.size.y / 2)
		box.material = turf
		csg.add_child(box)
	var cut := CSGCylinder3D.new()
	cut.operation = CSGShape3D.OPERATION_SUBTRACTION
	cut.radius = CUP_RADIUS
	cut.height = FLOOR_THICKNESS * 3
	cut.sides = 32
	cut.position = data.cup
	cut.material = cup_mat
	csg.add_child(cut)
	# CSG has no physics material slot, so friction comes from the ball's material.

	# Cup bottom and liner.
	var cup_body := StaticBody3D.new()
	cup_body.name = "Cup"
	cup_body.physics_material_override = floor_phys
	cup_body.position = data.cup + Vector3(0, -CUP_DEPTH, 0)
	root.add_child(cup_body)
	_add_box(cup_body, Vector3(CUP_RADIUS * 3, 0.02, CUP_RADIUS * 3), Vector3(0, -0.01, 0), cup_mat)

	# Area that decides "holed": the ball centre has to be below the lip.
	var sensor := Area3D.new()
	sensor.name = "CupSensor"
	sensor.monitoring = true
	sensor.collision_layer = 0
	sensor.collision_mask = 2   # the ball
	var sshape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = CUP_RADIUS
	cyl.height = CUP_DEPTH - BALL_RADIUS * 1.5
	sshape.shape = cyl
	sensor.add_child(sshape)
	sensor.position = data.cup + Vector3(0, -CUP_DEPTH + cyl.height / 2, 0)
	root.add_child(sensor)

	# Flag so the cup is easy to find, especially in VR.
	var flag := Node3D.new()
	flag.position = data.cup
	root.add_child(flag)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.006
	pm.bottom_radius = 0.006
	pm.height = 1.2
	pole.mesh = pm
	pole.position = Vector3(0, 0.6 - CUP_DEPTH, 0)
	pole.material_override = cup_mat
	flag.add_child(pole)
	var cloth := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.25, 0.16, 0.005)
	cloth.mesh = cm
	cloth.position = Vector3(0.125, 1.0 - CUP_DEPTH, 0)
	cloth.material_override = _mat(Color(0.9, 0.15, 0.15), 0.8)
	flag.add_child(cloth)

	# Walls around every floor rect (simple: one wall per edge).
	var walls := StaticBody3D.new()
	walls.name = "Walls"
	walls.physics_material_override = wall_phys
	root.add_child(walls)
	var h := data.wall_height
	for r in data.floor_rects:
		var x0 := r.position.x
		var z0 := r.position.y
		var w := r.size.x
		var d := r.size.y
		var t := WALL_THICKNESS
		_add_box(walls, Vector3(w + 2 * t, h, t), Vector3(x0 + w / 2, h / 2, z0 - t / 2), wall_mat)
		_add_box(walls, Vector3(w + 2 * t, h, t), Vector3(x0 + w / 2, h / 2, z0 + d + t / 2), wall_mat)
		_add_box(walls, Vector3(t, h, d), Vector3(x0 - t / 2, h / 2, z0 + d / 2), wall_mat)
		_add_box(walls, Vector3(t, h, d), Vector3(x0 + w + t / 2, h / 2, z0 + d / 2), wall_mat)

	for o in data.obstacles:
		_add_box(walls, o.size, o.position + o.size / 2, block_mat)

	# Tee marker.
	var tee := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.06
	tm.bottom_radius = 0.06
	tm.height = 0.002
	tee.mesh = tm
	tee.position = data.tee + Vector3(0, 0.001, 0)
	tee.material_override = _mat(Color(0.12, 0.4, 0.15), 1.0)
	root.add_child(tee)

	return {"root": root, "cup_sensor": sensor}


static func _add_box(body: StaticBody3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	body.add_child(mi)


static func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m
