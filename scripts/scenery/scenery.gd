class_name Scenery
extends RefCounted
## Backdrops: hand-assembled rooms of kit pieces (KayKit Dungeon Remastered,
## CC0, in res://assets/kaykit_dungeon) that stand around a hole. Looks and
## walking only: the ball never touches scenery (it is not on the ball's
## SOLID_MASK), holes are still built by HoleBuilder from JSON.
##
## A backdrop is a scene `res://scenery/<id>.tscn` made in the Godot editor:
## a Node3D root at the middle of the room's floor (floor top at y = 0), with
## kit pieces dropped in as children (any depth). On load:
## - it is centred on the hole's footprint, floor top at the bottom of the
##   hole's stone base (`HoleBuilder.BASE_THICKNESS` under the lowest floor),
##   so the hole stands on the room floor like a raised stone plinth;
## - pieces get collision from their file name and size: `floor_*` pieces a
##   walkable slab on `ChapterStage.WALK_LAYER` (desktop walking and VR
##   floor-follow read it), every other piece taller than `WALL_MIN_HEIGHT` a
##   box on `WALL_LAYER` (walking stops at it), small props nothing. Rooms
##   built from generated shapes (not kit pieces) mark nodes instead: meta
##   `collide` = "floor" or "wall" (a box round the node's meshes), and
##   `collide_only` for invisible boxes that are dropped once read;
## - every mesh is merged per material (all kit pieces share one material,
##   so the whole room is one or two draw calls) and casts no shadow; meshes
##   with meta `no_merge` were merged by the tool that made them and stay as
##   they are (the generated barrow keeps its UV2);
## - at most `MAX_LIGHTS` OmniLights are kept, without shadows (Quest 2).
## - optional mood on the room root, applied to main's environment: metas
##   `ambient_color`, `ambient_energy`, `background_color`, `fog_color`,
##   `fog_density`, `moon_energy` (the theme's dim key light).
## Holes name a backdrop by id only (`HoleData.scenery`), and only scenes in
## res://scenery load, so a stranger's hole file cannot pull in other files.

const DIR := "res://scenery"
## Physics layer (bit value) of scenery walls; only the walkers query it.
const WALL_LAYER := 16
const WALL_MIN_HEIGHT := 0.6
const MAX_LIGHTS := 2
## How far from a wall the walkers stop (m).
const WALL_CLEARANCE := 0.3


static func valid_id(id: String) -> bool:
	if id.is_empty() or id.length() > 48:
		return false
	for ch in id:
		if not (ch in "abcdefghijklmnopqrstuvwxyz0123456789_"):
			return false
	return true


static func path_for(id: String) -> String:
	return "%s/%s.tscn" % [DIR, id]


static func exists(id: String) -> bool:
	return valid_id(id) and ResourceLoader.exists(path_for(id))


## Every backdrop id, sorted. "" (no backdrop) is not in the list.
static func list() -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		f = f.trim_suffix(".remap")   # exported builds
		if f.ends_with(".tscn") and valid_id(f.get_basename()):
			out.append(f.get_basename())
	out.sort()
	return out


## "crypt_hall" -> "Crypt hall"; "" -> "None".
static func display_name(id: String) -> String:
	if id.is_empty():
		return "None"
	var s := id.replace("_", " ")
	return s.substr(0, 1).to_upper() + s.substr(1)


## The next backdrop after `id` in "none, a, b, ...", wrapping (builder button).
static func next_id(id: String) -> String:
	var ids := [""] + Array(list())
	var i := ids.find(id)
	return ids[(i + 1) % ids.size()]


## Where the room's origin goes for this hole: the middle of its footprint, on
## the bottom of its stone base.
static func anchor_for(hole: HoleData) -> Vector3:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var half := TileCatalog.CELL / 2.0
	for t in hole.tiles:
		var c := Vector2(t.x, t.z) * TileCatalog.CELL
		lo = lo.min(c - Vector2(half, half))
		hi = hi.max(c + Vector2(half, half))
	var q := Sculpt.Q
	for s in hole.sculpt:
		var c := Vector2(s.x, s.z) * q
		lo = lo.min(c)
		hi = hi.max(c + Vector2(q, q))
	var mid := Vector2.ZERO if lo.x == INF else (lo + hi) / 2.0
	return Vector3(mid.x, hole.min_floor_y() - HoleBuilder.BASE_THICKNESS, mid.y)


## Builds backdrop `id` around `hole` under `parent`. Returns the room node
## (named "Scenery"), or null when there is no such backdrop.
static func add(id: String, hole: HoleData, parent: Node3D) -> Node3D:
	if not exists(id):
		if not id.is_empty():
			push_warning("Unknown scenery '%s'" % id)
		return null
	var packed := load(path_for(id)) as PackedScene
	if packed == null:
		return null
	var room := packed.instantiate() as Node3D
	if room == null:
		return null
	room.name = "Scenery"
	room.position = anchor_for(hole)
	prepare(room)
	parent.add_child(room)
	apply_mood(room, parent)
	return room


## The room's mood metas (see the top of this file) onto `parent`'s
## "Environment" and "Moonlight" (HoleTheme.build_environment makes both).
static func apply_mood(room: Node3D, parent: Node) -> void:
	var we := parent.get_node_or_null("Environment") as WorldEnvironment
	if we and we.environment:
		var e := we.environment
		if room.has_meta("ambient_color"):
			e.ambient_light_color = room.get_meta("ambient_color")
		if room.has_meta("ambient_energy"):
			e.ambient_light_energy = room.get_meta("ambient_energy")
		if room.has_meta("background_color") and e.background_mode == Environment.BG_COLOR:
			e.background_color = room.get_meta("background_color")
		if room.has_meta("fog_color"):
			e.fog_light_color = room.get_meta("fog_color")
		if room.has_meta("fog_density"):
			e.fog_density = room.get_meta("fog_density")
	var moon := parent.get_node_or_null("Moonlight") as DirectionalLight3D
	if moon and room.has_meta("moon_energy"):
		moon.light_energy = room.get_meta("moon_energy")


## The floor top of a room placed for `hole` (kill height for the ball sits
## just above it, so a ball that falls off never sinks through the floor).
static func floor_y(hole: HoleData) -> float:
	return anchor_for(hole).y


## Collision, light cap and mesh merge, in place (see the top of this file).
static func prepare(room: Node3D) -> void:
	var floors := StaticBody3D.new()
	floors.name = "SceneryFloor"
	floors.collision_layer = ChapterStage.WALK_LAYER
	floors.collision_mask = 0
	var walls := StaticBody3D.new()
	walls.name = "SceneryWalls"
	walls.collision_layer = WALL_LAYER
	walls.collision_mask = 0
	_collide(room, Transform3D.IDENTITY, floors, walls)
	for n in room.find_children("*", "", true, false):
		if n.has_meta("collide_only"):
			n.get_parent().remove_child(n)
			n.free()
	var lights := 0
	for l in room.find_children("*", "Light3D", true, false):
		lights += 1
		if lights > MAX_LIGHTS or l is DirectionalLight3D:
			l.get_parent().remove_child(l)
			l.free()
		else:
			(l as Light3D).shadow_enabled = false
	_merge(room)
	room.add_child(floors)
	room.add_child(walls)


## The source file of a kit piece (instanced scene) under `n`, else "".
static func _piece_name(n: Node) -> String:
	return n.scene_file_path.get_file().get_slice(".", 0) if not n.scene_file_path.is_empty() else ""


static func _collide(n: Node, xf: Transform3D, floors: StaticBody3D, walls: StaticBody3D) -> void:
	for c in n.get_children():
		if not (c is Node3D):
			continue
		var cxf: Transform3D = xf * (c as Node3D).transform
		var piece := _piece_name(c)
		var marked: String = c.get_meta("collide", "")
		if marked != "":
			piece = "floor" if marked == "floor" else "marked"
		if piece.is_empty() or c.has_meta("no_collision"):
			_collide(c, cxf, floors, walls)
			continue
		var box := _local_aabb(c, Transform3D.IDENTITY)
		if box.size == Vector3.ZERO:
			continue
		var target: StaticBody3D = null
		if piece.begins_with("floor"):
			# A thin walkable slab level with the piece's top face.
			box = AABB(Vector3(box.position.x, box.end.y - 0.1, box.position.z), Vector3(box.size.x, 0.1, box.size.z))
			target = floors
		elif piece == "marked" or box.size.y * cxf.basis.get_scale().y >= WALL_MIN_HEIGHT:
			target = walls
		if target == null:
			continue
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var k := cxf.basis.get_scale()
		bs.size = box.size * k
		shape.shape = bs
		shape.transform = Transform3D(cxf.basis.orthonormalized(), cxf * box.get_center())
		target.add_child(shape)


## The bounding box of every mesh under `n`, in `n`'s space.
static func _local_aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out = xf * (n as MeshInstance3D).get_aabb()
		first = false
	for c in n.get_children():
		if not (c is Node3D):
			continue
		var b := _local_aabb(c, xf * (c as Node3D).transform)
		if b.size == Vector3.ZERO:
			continue
		out = b if first else out.merge(b)
		first = false
	return out


## Merged meshes per room file, so a room is merged once a session (about
## 40 ms for the barrow with a window open; Quest pass 3, 2026-12-10). The
## merge is in the room's own space, so every hole reuses it.
static var _merged := {}


## Merges every visible mesh under `room` per material (uniform scale only).
static func _merge(room: Node3D) -> void:
	var groups := {}
	var taken: Array[MeshInstance3D] = []
	_collect(room, Transform3D.IDENTITY, groups, taken)
	var keys := groups.keys()
	keys.sort()
	var cache_key := room.scene_file_path
	var made: Array = _merged.get(cache_key, []) if not cache_key.is_empty() else []
	if made.size() != keys.size():
		made = []
		for k in keys:
			var g: Dictionary = groups[k]
			made.append([HoleBuilder._merge_parts(g.parts), g.mat])
		if not cache_key.is_empty():
			_merged[cache_key] = made
	for k in made.size():
		var mi := MeshInstance3D.new()
		mi.name = "SceneryMesh%d" % k
		mi.mesh = made[k][0]
		mi.material_override = made[k][1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		room.add_child(mi)
	for m in taken:
		if is_instance_valid(m):   # a mesh nested in another taken mesh went with it
			m.get_parent().remove_child(m)
			m.free()
	# Empty piece roots stay behind (cheap Node3Ds); drop them to keep the tree small.
	for c in room.get_children():
		if c is Node3D and not (c is MeshInstance3D or c is Light3D or c is CollisionObject3D) and c.find_children("*", "Light3D", true, false).is_empty() \
				and c.find_children("*", "MeshInstance3D", true, false).is_empty():
			room.remove_child(c)
			c.free()


static func _collect(n: Node, xf: Transform3D, groups: Dictionary, taken: Array[MeshInstance3D]) -> void:
	for c in n.get_children():
		if not (c is Node3D) or not (c as Node3D).visible:
			continue
		var cxf: Transform3D = xf * (c as Node3D).transform
		if c.has_meta("no_merge"):
			continue   # already merged by the tool that made it (keeps UV2)
		if c is MeshInstance3D and (c as MeshInstance3D).mesh and _uniform(cxf):
			var mi := c as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(i)
				var key := "%d" % (mat.get_instance_id() if mat else 0)
				if not groups.has(key):
					groups[key] = {"mat": mat, "parts": []}
				(groups[key].parts as Array).append([mi.mesh, i, cxf])
			taken.append(mi)
		_collect(c, cxf, groups, taken)


static func _uniform(xf: Transform3D) -> bool:
	var s := xf.basis.get_scale()
	return xf.basis.determinant() > 0.0 and absf(s.x - s.y) < 1e-3 and absf(s.x - s.z) < 1e-3


## True when a walker moving from `from` to `to` (floor heights) would walk
## into a scenery wall (checked at knee and chest height, `WALL_CLEARANCE` ahead).
static func blocked(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	if space == null:
		return false
	var d := to - from
	d.y = 0
	if d.length() < 1e-5:
		return false
	var ahead := to + d.normalized() * WALL_CLEARANCE
	for h in [0.4, 1.2]:
		var q := PhysicsRayQueryParameters3D.create(from + Vector3(0, h, 0), Vector3(ahead.x, to.y + h, ahead.z), WALL_LAYER)
		q.hit_from_inside = true
		if not space.intersect_ray(q).is_empty():
			return true
	return false
