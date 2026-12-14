extends SceneTree
## Golf ball look: godot --headless --path . -s res://tests/test_ball_look.gd
## The dimple normal map is baked and up to date, dimples are concave (their
## walls tilt toward the centre) with flat land between them, and the real
## ball and remote balls wear it while the collider stays a plain sphere.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_map()
	_test_balls()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## Object-space normal the map gives at a sphere direction.
func _decoded(img: Image, n: Vector3) -> Vector3:
	var v := acos(clampf(n.y, -1, 1)) / PI
	var u := fposmod(atan2(n.x, n.z) / TAU, 1.0)
	var x := clampi(int(u * img.get_width()), 0, img.get_width() - 1)
	var y := clampi(int(v * img.get_height()), 0, img.get_height() - 1)
	var c := img.get_pixel(x, y)
	var tn := Vector3(c.r * 2 - 1, c.g * 2 - 1, c.b * 2 - 1)
	var d := BallLook.uv_direction((x + 0.5) / img.get_width(), (y + 0.5) / img.get_height())
	var t := Vector3(d.z, 0, -d.x).normalized()
	return (t * tn.x + d.cross(t) * tn.y + d * tn.z).normalized()


func _test_map() -> void:
	_check(ResourceLoader.exists(BallLook.NORMAL_PATH), "the baked map is in the project")
	var tex := BallLook.normal_texture()
	var img := tex.get_image()
	_check(img.get_width() == BallLook.BAKE_W and img.get_height() == BallLook.BAKE_H and img.has_mipmaps(),
		"map is %dx%d with mipmaps" % [img.get_width(), img.get_height()])
	var fresh := BallLook.bake()
	var same := true
	for i in 200:
		var x := (i * 7919) % fresh.get_width()
		var y := (i * 104729) % fresh.get_height()
		if not fresh.get_pixel(x, y).is_equal_approx(img.get_pixel(x, y)):
			same = false
	_check(same, "the baked file matches BallLook.bake() (rerun tools/make_ball_look.gd after changing it)")

	var centres := BallLook.dimple_centres()
	_check(centres.size() == BallLook.DIMPLES, "%d dimples" % centres.size())
	var toward := 0
	var flat_centre := 0
	var tested := 0
	var rad := sqrt(4.0 * PI / BallLook.DIMPLES) * 1.05 * BallLook.DIMPLE_SIZE
	for k in range(0, centres.size(), 10):
		var c := centres[k]
		if absf(c.y) > 0.95:
			continue   # texels near the poles are tiny slivers
		tested += 1
		if _decoded(fresh, c).dot(c) > 0.99:
			flat_centre += 1
		# Halfway out the wall, sideways along the equator direction.
		var side := c.cross(Vector3.UP).normalized()
		var wall := (c * cos(rad * 0.6) + side * sin(rad * 0.6)).normalized()
		var pn := _decoded(fresh, wall)
		if pn.dot(c - wall) > 0.0 and pn.dot(wall) < 0.995:
			toward += 1
	_check(flat_centre == tested, "dimple bottoms are flat (%d of %d)" % [flat_centre, tested])
	_check(toward == tested, "dimple walls tilt toward the centre, so dimples are dents (%d of %d)" % [toward, tested])
	# Between two neighbouring dimples: flat land.
	var a := centres[100]
	var best := centres[0]
	for c in centres:
		if c != a and c.dot(a) > best.dot(a):
			best = c
	var mid := (a + best).normalized()
	_check(_decoded(fresh, mid).dot(mid) > 0.99, "the land between neighbours is flat")


func _test_balls() -> void:
	var ball := GolfBall.new()
	root.add_child(ball)
	var shape: Shape3D = null
	var mat: StandardMaterial3D = null
	for c in ball.get_children():
		if c is CollisionShape3D:
			shape = (c as CollisionShape3D).shape
		if c is MeshInstance3D:
			mat = (c as MeshInstance3D).material_override
	_check(shape is SphereShape3D and is_equal_approx((shape as SphereShape3D).radius, GolfBall.RADIUS),
		"the collider is still a plain sphere of the ball's radius")
	_check(mat != null and mat.normal_enabled and mat.normal_texture == BallLook.normal_texture(), "the ball wears the dimples")
	ball.queue_free()
	var ghost := NetPlay.make_ghost("p2", Color.RED)
	var gm: StandardMaterial3D = (ghost.get_child(0) as MeshInstance3D).material_override
	_check(gm.normal_texture == BallLook.normal_texture(), "remote balls wear the same map (one texture shared)")
	ghost.free()
