extends SceneTree
## The tile kit's stonework (TileKit) is looks only: the same collision as
## the grey-box build.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_tile_kit.gd
## A content suite (run_tests.ps1 -Content, or by name). One check per kind of
## thing, not per piece.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	for path in ["res://holes/tile_showroom.json", "res://holes/new_tiles_showroom.json", "res://holes/sculpt_sampler.json", "res://holes/curve_sampler.json", "res://holes/crypt_sampler.json", "res://holes/moving_sampler.json", "res://holes/pipe_sampler.json", "res://holes/dungeon/c1_16_valkyrie_leap.json"]:
		var solid := []
		var ms := []
		for old in [true, false]:
			var h := HoleData.load_json(path)
			HoleTheme.grey_box = old
			var t0 := Time.get_ticks_usec()
			var built := HoleBuilder.build(h, world, HoleTheme.get_theme("dungeon"))
			ms.append((Time.get_ticks_usec() - t0) / 1000.0)
			solid.append(_collision(built.root))
			built.root.free()
		_check(solid[0] == solid[1] and not solid[0].is_empty(), "%s: the same collision with stonework (%d shapes; built in %.0f ms, grey-box %.0f)" % [path.get_file(), solid[0].size(), ms[1], ms[0]])
	_test_faces()
	await _test_seen_is_solid(world)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


## Stones face outwards, and where a ball touches them they stand on the
## collision box's face, straight or bent.
func _test_faces() -> void:
	var rail := TileKit.rail(Transform3D.IDENTITY, 2.0, 0.2)
	var worst := 0.0
	var inward := 0
	var a := _arrays(rail)
	for i in a[0].size():
		var p: Vector3 = a[0][i]
		worst = maxf(worst, absf(p.z) - 0.1)
		if absf(p.z) > 0.0999 and absf(a[1][i].z) > 0.9 and a[1][i].z * p.z < 0.0:
			inward += 1
	_check(worst < 0.0005 and inward == 0, "a rail's stones stay inside its box and face out")
	rail.free()
	for turn in [1.0, -1.0]:
		var arc := TileKit.arc_rail(Vector2.ZERO, 1.9, 0.0, turn * PI / 2, 0.0)
		a = _arrays(arc)
		var off := 0.0
		inward = 0
		for t in range(0, a[0].size(), 3):
			var mid: Vector3 = (a[0][t] + a[0][t + 1] + a[0][t + 2]) / 3.0
			var r := Vector2(mid.x, mid.z).length()
			var out := Vector2(a[1][t].x, a[1][t].z).dot(Vector2(mid.x, mid.z) / r)
			if mid.y < 0.08 and r < 1.81 and absf(out) > 0.95:
				off = maxf(off, absf(r - 1.8))
				inward += 1 if out > 0.0 else 0
		_check(off < 0.006 and off > 0.0 and inward == 0, "stones round an arc hug its face (%.1f mm off at most)" % (off * 1000))
		arc.free()
	var base := TileKit.base(Vector3(-1, 0, 0), Vector3(1, 0.5, 0), Vector3.BACK, -0.35)
	a = _arrays(base)
	var good := true
	for n: Vector3 in a[1]:
		good = good and n.normalized().z > -0.001   # (square to the wall where a course ends)
	_check(good, "foundation stones face out")
	base.free()


## What you aim at is what the ball hits: at ball height no rail, post or
## curved wall reaches more than SEEN_PAST outside the collision, in any kit
## (stonework, ship's timber, the Christmas timber and candy canes).
const SEEN_PAST := 0.0075   # (a rope lashing stands 6 mm proud)

func _test_seen_is_solid(world: Node3D) -> void:
	for c in [["res://holes/tile_showroom.json", "dungeon"], ["res://holes/tile_showroom.json", "fleet"], ["res://holes/tile_showroom.json", "yule"],
			["res://holes/v_room.json", "dungeon"], ["res://holes/v_room.json", "yule"], ["res://holes/curve_sampler.json", "dungeon"], ["res://holes/curve_sampler.json", "yule"]]:
		var h := HoleData.load_json(c[0])
		HoleTheme.grey_box = false
		var built := HoleBuilder.build(h, world, HoleTheme.get_theme(c[1]), {"merge": false})
		await physics_frame
		await physics_frame
		var root3: Node3D = built.root
		var space := root3.get_world_3d().direct_space_state
		var ball := SphereShape3D.new()
		ball.radius = SEEN_PAST
		var touch := PhysicsShapeQueryParameters3D.new()
		touch.shape = ball
		var layout := HoleLayout.new(h)
		var layers := Sculpt.all(h)
		var seen := 0
		var loose := {}
		for mi: MeshInstance3D in root3.find_children("*", "MeshInstance3D", true, false):
			var what := String(mi.get_meta("piece", ""))
			if not what in ["RailStones", "RailBlock", "PostStone", "Post", "CurveWall"]:
				continue
			for p: Vector3 in _arrays(mi)[0]:
				p = mi.global_transform * p
				var fl := CurveWall.floor_near(layout, layers, Vector2(p.x, p.z), p.y)
				if is_nan(fl) or p.y < fl - 0.06 or p.y > fl + 0.13:
					continue
				seen += 1
				p.y = clampf(p.y, fl + 0.01, fl + 0.1)
				touch.transform.origin = p
				if not space.intersect_shape(touch, 1).is_empty():
					continue
				# Deep inside a curved wall's shell nothing touches: look down on it.
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p)):
					continue
				loose[what] = loose.get(what, 0) + 1
		_check(seen > 100 and loose.is_empty(), "%s in %s: no rail or post stands past what the ball hits (%d points, loose %s)" % [String(c[0]).get_file(), c[1], seen, loose])
		root3.free()


func _arrays(mi: MeshInstance3D) -> Array:
	return HoleBuilder._surface_arrays(mi.mesh, 0)


func _collision(n: Node) -> Array:
	var out := []
	for c: CollisionShape3D in n.find_children("*", "CollisionShape3D", true, false):
		var s := c.shape
		var what: Variant = s.get_faces() if s is ConcavePolygonShape3D else s.points if s is ConvexPolygonShape3D else s.size if s is BoxShape3D else [s.get("radius"), s.get("height")]
		out.append([c.transform, s.get_class(), what])
	return out
