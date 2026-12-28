class_name PaletteIcons
extends RefCounted
## Little pictures of tiles and objects for the builder palette (Casey,
## 2026-12-03: tidier, easier to browse, less text). Each icon is the real
## piece built by HoleBuilder (preview build) and rendered once from a raised
## three-quarter view, so a new catalog tile gets a picture with no art work.
##
## request() builds a hidden render world, one small SubViewport per icon
## sharing it, waits for them to draw, copies each to an ImageTexture and
## frees everything. Icons are kept for the session (`cache`). Headless runs
## (tests) get none, and the palette shows text instead.

const SIZE := 96
## Icons rendered at once. Each viewport takes about 14 of Direct3D 12's 1024
## sampler slots while it stands: all 79 of the palette at once ran out, and
## the last six pictures (the Christmas enemies and presents) stayed empty for
## the session (found 2026-12-28).
const BATCH := 24
## Keys: a TileCatalog id, a HoleEdit.OBJECTS type, or "fine" / "deck".
static var cache := {}
static var _busy := false
static var _queue := []   # requests waiting while one renders: [host, keys, done]


static func available() -> bool:
	return DisplayServer.get_name() != "headless"


## Render the icons for `keys` that are not cached yet, then call
## done(key, texture) for every key that has one (cached ones straight away).
static func request(host: Node, keys: Array, done: Callable) -> void:
	var todo := []
	for k in keys:
		if cache.has(k):
			done.call(k, cache[k])
		else:
			todo.append(k)
	if todo.is_empty() or not available():
		return
	if _busy:
		_queue.append([host, todo, done])
		return
	_busy = true
	var parts := batches(todo)
	for i in range(parts.size() - 1, 0, -1):
		_queue.push_front([host, parts[i], done])
	_render.call_deferred(host, parts[0], done)


## `keys` in runs of at most BATCH, in order.
static func batches(keys: Array) -> Array:
	var out := []
	for i in range(0, keys.size(), BATCH):
		out.append(keys.slice(i, i + BATCH))
	return out


static func _render(host: Node, keys: Array, done: Callable) -> void:
	if not is_instance_valid(host) or not host.is_inside_tree():
		_next()
		return
	var world := World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.72, 0.68)
	env.ambient_light_energy = 0.9
	world.environment = env
	var holder := Node3D.new()
	holder.name = "PaletteIconWorld"
	var views: Array[SubViewport] = []
	var spacing := 16.0
	var cols := 8
	for i in keys.size():
		var vp := SubViewport.new()
		vp.size = Vector2i(SIZE, SIZE)
		vp.transparent_bg = true
		vp.world_3d = world
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		vp.msaa_3d = Viewport.MSAA_4X
		holder.add_child(vp)
		views.append(vp)
	# The first viewport holds the scene; the others share its world.
	var scene := Node3D.new()
	views[0].add_child(scene)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 1.1
	scene.add_child(sun)
	host.add_child(holder)
	var theme := HoleTheme.get_theme("dungeon")
	for i in keys.size():
		var slot := Vector3((i % cols) * spacing, 0, (i / cols) * spacing)
		var piece := Node3D.new()
		piece.position = slot
		scene.add_child(piece)
		var h := icon_hole(keys[i])
		if h == null:
			continue
		HoleBuilder.build(h, piece, theme, {"preview": true})
		for n in piece.find_children("*", "OmniLight3D", true, false):
			n.free()   # torch lights would blow out the picture
		var box := _bounds(piece, not keys[i] in ["crypt_niche", "hammer"])   # tall ones: show all of them
		var cam := Camera3D.new()
		cam.fov = 28.0
		var centre := box.get_center()
		var radius := maxf(box.size.length() / 2, 0.3)
		var dir := Vector3(0.55, 0.95, 0.85).normalized()
		cam.position = centre + dir * radius / sin(deg_to_rad(cam.fov / 2)) * 0.92
		views[i].add_child(cam)
		cam.look_at(centre, Vector3.UP)
		cam.current = true
	for f in 3:
		await RenderingServer.frame_post_draw
	for i in keys.size():
		var img := views[i].get_texture().get_image() if is_instance_valid(views[i]) else null
		if img and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			cache[keys[i]] = tex
			if done.is_valid():
				done.call(keys[i], tex)
	holder.queue_free()
	# The next batch's viewports only once these are gone.
	await host.get_tree().process_frame
	_next()


static func _next() -> void:
	_busy = false
	if not _queue.is_empty():
		var r: Array = _queue.pop_front()
		request(r[0], r[1], r[2])


## World-space bounds of everything visible under `n`.
static func _bounds(n: Node3D, top_only := true) -> AABB:
	var out := AABB()
	var first := true
	for v in n.find_children("*", "VisualInstance3D", true, false):
		var vi := v as VisualInstance3D
		# Sparks and dust claim metres of room; a patroller's long track and a
		# healing ring would shrink the thing itself to a dot too.
		if vi is Light3D or vi is GPUParticles3D or String(vi.name).contains("Track") or String(vi.name).contains("Ring"):
			continue
		var b := vi.global_transform * vi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	if first:
		return AABB(n.global_position - Vector3.ONE * 0.5, Vector3.ONE)
	if not top_only:
		return out
	# The stone base under a tile reaches far down: frame the top part.
	var top := out.end.y
	out.position.y = maxf(out.position.y, top - 0.6)
	out.size.y = top - out.position.y
	return out


## A tiny hole holding just the piece an icon shows.
static func icon_hole(key: String) -> HoleData:
	var h := HoleData.new()
	if key == "fine" or key == "deck":
		# A little patch of small floor (a bridge deck floats over a tile).
		var y := 0.5 if key == "deck" else 0.125
		if key == "deck":
			h.add_tile("plaza", 0, 0, 0, 0)
		for z in range(-3, 3):
			for x in range(-2, 2):
				if key == "fine" and z < -1 and x > -1:
					continue
				h.add_square(x, z, [y, y, y, y], "", 1 if key == "deck" else 0)
		return h
	if key.begins_with("piece:"):
		var sp := SetPiece.load_file(key.trim_prefix("piece:"))
		return sp.hole if sp else null
	if TileCatalog.has(key):
		h.add_tile(key, 0, 0, 0, 0)
		return h
	if HoleEdit.OBJECTS.has(key):
		var params: Dictionary = (HoleEdit.OBJECTS[key] as Dictionary).duplicate(true)
		if key == "pipe":
			params.to = [0.0, -0.5]   # both ends in the picture
		h.add_object(key, 0, 0, 0, 0, params)
		return h
	return null
