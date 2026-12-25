class_name HoleData
extends Resource
## One hole as plain data: tiles on the grid plus objects placed on top.
## This is the shared format the game, the map designer and the random
## generator all read and write. It saves as versioned JSON (see save_json),
## never as .tres/.tscn, because a Godot resource from a stranger can run code.
##
## JSON layout (format "golfdungeon.hole", version 3):
##   tiles:      [{t, x, y, z, r}]  t = TileCatalog id, x/z = cell, y = height step, r = degrees
##   objects:    [{type, x, y, z, r, params}]  e.g. "block" bumpers, "torch" decor;
##               params.base (metres, optional) = the floor height it stands on
##               when that is small floor or a bridge, not tile level y
##   open_edges: [{x, y, z, d}]  cell edges left without a rail (the ball can fall off)
##   rails:      [{x, y, z, d}]  cell edges that always get a rail, even where two
##               tiles join (version 2; the workshop's edge toggle writes both lists)
##   sculpt:     [{x, z, h: [nw, ne, se, sw], cut?}]  small floor squares on the
##               0.25 m fine grid with their corner heights in metres (version 3,
##               see Sculpt); `cut` ("nw", "ne", "se" or "sw") makes it a half
##               square, that corner cut off along the diagonal; `layer` (1-3)
##               makes it a bridge deck at that level (0 = solid ground, default)
##   sculpt_rails: [{x, z, d}]  fine square edges with a thin rail (squares
##               have no rails unless placed by hand, Casey 2026-11-29)
##   snow:       [{x, z, w, d}]  rectangles of fresh snow on the fine grid
##               (version 7, see SnowField): from fine square (x, z), w squares
##               along x and d along z. Snow lies on whatever floor is under it
##               and slows the ball until it has been ploughed. Saved only
##               when the hole has some.
##   clear:      how the hole is cleared (version 4): "hole_out" (default),
##               "either" (hole out, or knock over every enemy) or, from
##               version 5, "sealed" (a rune seal covers the cup until every
##               enemy is knocked over, then you hole out) and, from version
##               6, "boss" (a boss fight: three sealed rune cups in turn; the
##               boss, rune_step and gather_ring objects and the stage, cover
##               and min_players params are described in BossFight). Enemies are
##               objects ("slime", "caster", "patroller" (params.travel: its
##               track length), "shield_wall", "troll_bowler",
##               "bellows_dwarf": cardboard cutouts, see Cutout). Recovery items and heal spots are
##               objects too ("mead_horn", "brazier", "heal_spot", see Pickup).
##               The Longest Night (2026-12-20) adds the enemies "snowman",
##               "nutcracker", "door_slammer" (the object is the doorway, see
##               Door) and "present_lad" (a Yule Lad in a present, with plain
##               "present" decoys; params.group ties decoys to their Lad when
##               a hole has more than one, see Present), and "lantern" (lights
##               when a ball rolls past, then heals; params.post: how far to
##               its right the lamp post stands). Its boss hole (clear
##               "boss" with a "prank_pile" object, see PrankFight and
##               PrankPile) has "prank_present" objects (params.wave, and
##               params.holds "pit", "snow" or "empty"; a pit's present stands
##               over a gap PrankFight.PIT_SIZE square left in the small
##               floor) and wraps any enemy or lantern that has params.wave.
##               Chapter 2 (2026-12-21) adds "wind", a wind lane (see
##               WindField): the object is the lane's middle, its r the way
##               the wind blows, params.size [across, along] metres,
##               params.strength the push in m/s^2, params.horn / horn_x the
##               carved horn at its upwind end. No format change.
##               The Club Forge (2026-12-24) adds "hammer", a trip hammer over
##               the lane (MovingPart: size, lift, down, period, phase, kick,
##               span), "belt", a conveyor belt running the way of its r
##               (WindField.belts: size [across, along], speed), "anvil", a
##               block to go round, and for "wind" params.pulse [period, share,
##               phase] and params.bellows. A boss of params.kind "forge" is
##               the Forge-Master's (ForgeFight).
##               The combat test holes (2026-12-24) add params.topples to any
##               cutout enemy (it falls the way the ball rolled and takes down
##               any other it lands on), params.ward [x, z] and ward_radius to
##               a "caster" (it burns that spot every round) and the enemy
##               "summoner" (stands a fallen enemy up every second round).
## Version history: 1 = first format; 2 = adds `rails`; 3 = adds `sculpt` and
## `sculpt_rails`; 4 = adds `clear`; 5 = adds the "sealed" clear mode; 6 = adds
## the "boss" clear mode; 7 = adds `snow`. Older files load unchanged.

const FORMAT := "golfdungeon.hole"
const VERSION := 7
## The ways a hole can be cleared (Casey: hole out, clear all enemies, both,
## or either; the first and last are built).
const CLEAR_MODES := ["hole_out", "either", "sealed", "boss"]
const MAX_SCULPT := 16384
## Highest bridge deck layer (squares at layer 1..MAX_LAYER are decks).
const MAX_LAYER := 3
## Size cap so a bad file cannot freeze the game (cells).
const MAX_SIZE := Vector3i(64, 16, 64)
const MAX_TILES := 2048
const MAX_OBJECTS := 512
const MAX_SNOW := 256

@export var id := ""
@export var hole_name := "Untitled Hole"
@export var author := ""
@export var theme := "dungeon"
## "indoor" or "open_sky"; picks a ceiling/fog look or a sky from the theme.
@export var enclosure := "indoor"
## Backdrop room around the hole (`Scenery`, res://scenery/<id>.tscn); "" = none.
## Looks and walking only. Saved only when set, so older files stay unchanged.
@export var scenery := ""
@export var par := 2
## "hole_out", "either", "sealed" or "boss" (see CLEAR_MODES).
@export var clear := "hole_out"
@export var tiles: Array[Dictionary] = []
@export var objects: Array[Dictionary] = []
@export var open_edges: Array[Dictionary] = []
@export var rails: Array[Dictionary] = []
@export var sculpt: Array[Dictionary] = []
@export var sculpt_rails: Array[Dictionary] = []
## Fresh snow: rectangles {x, z, w, d} on the fine grid (see SnowField).
@export var snow: Array[Dictionary] = []

## Derived from the tiles by refresh(): ball start point and cup centre (top of floor).
var tee := Vector3.ZERO
var cup := Vector3(0, 0, -5)
## Problems found while loading (unknown tiles, bad values). Not fatal.
var load_warnings: PackedStringArray = []


func add_tile(t: String, x: int, y: int, z: int, r := 0) -> HoleData:
	tiles.append({"t": t, "x": x, "y": y, "z": z, "r": posmod(r, 360)})
	return self


func add_object(type: String, x: int, y: int, z: int, r := 0, params := {}) -> HoleData:
	objects.append({"type": type, "x": x, "y": y, "z": z, "r": posmod(r, 360), "params": params})
	return self


func add_open_edge(x: int, y: int, z: int, d: String) -> HoleData:
	open_edges.append({"x": x, "y": y, "z": z, "d": d})
	return self


func add_rail(x: int, y: int, z: int, d: String) -> HoleData:
	rails.append({"x": x, "y": y, "z": z, "d": d})
	return self


func is_edge_open(x: int, y: int, z: int, d: String) -> bool:
	return _edge_index(open_edges, x, y, z, d) >= 0


func add_square(x: int, z: int, h: Array, cut := "", layer := 0) -> HoleData:
	var q := {"x": x, "z": z, "h": [float(h[0]), float(h[1]), float(h[2]), float(h[3])]}
	if cut != "":
		q.cut = cut
	if layer > 0:
		q.layer = layer
	sculpt.append(q)
	return self


## Fresh snow over w by d fine squares from (x, z) (see SnowField).
func add_snow(x: int, z: int, w: int, d: int) -> HoleData:
	snow.append({"x": x, "z": z, "w": w, "d": d})
	return self


## Fresh snow over a rectangle in hole metres, snapped to the fine grid.
func add_snow_rect(r: Rect2) -> HoleData:
	var a := (r.position / Sculpt.Q).round()
	var b := (r.end / Sculpt.Q).round()
	return add_snow(int(a.x), int(a.y), maxi(1, int(b.x - a.x)), maxi(1, int(b.y - a.y)))


func is_sculpt_railed(x: int, z: int, d: String, layer := 0) -> bool:
	for e in sculpt_rails:
		if e.x == x and e.z == z and e.d == d and int(e.get("layer", 0)) == layer:
			return true
	return false


## A rail was asked for on this socket's edge, even if it joins a neighbour.
func is_edge_railed(x: int, y: int, z: int, d: String) -> bool:
	return _edge_index(rails, x, y, z, d) >= 0


static func _edge_index(list: Array[Dictionary], x: int, y: int, z: int, d: String) -> int:
	for i in list.size():
		var e: Dictionary = list[i]
		if e.x == x and e.y == y and e.z == z and e.d == d:
			return i
	return -1


## Recompute tee and cup positions from the tiles.
func refresh() -> void:
	for tile in tiles:
		var def := TileCatalog.get_def(tile.t)
		var f: String = def.get("feature", "")
		if f == "tee":
			tee = cell_center(tile.x, tile.y, tile.z)
		elif f == "cup":
			cup = cell_center(tile.x, tile.y, tile.z)
	var lay := HoleLayout.new(self)
	for o in objects:
		if o.get("type", "") == "cup":
			var placed := lay.cup_objects()
			if not placed.is_empty():
				cup = placed[0]
			break
	for o in objects:
		if o.get("type", "") == "tee_spot":
			var placed := lay.tee_objects()
			if not placed.is_empty():
				tee = placed[0]
			break


## Lowest floor in the hole (metres); the kill zone sits below this.
func min_floor_y() -> float:
	var lo := INF
	for tile in tiles:
		lo = minf(lo, tile.y * TileCatalog.STEP)
	for s in sculpt:
		for v in s.h:
			lo = minf(lo, float(v))
	return 0.0 if lo == INF else lo


static func cell_center(x: int, y: int, z: int) -> Vector3:
	return Vector3(x * TileCatalog.CELL, y * TileCatalog.STEP, z * TileCatalog.CELL)


## Facing of the tee tile's open edge (or the way a tee object is turned:
## its local north), so cameras start looking down the fairway.
func tee_direction() -> Vector3:
	for o in objects:
		if o.get("type", "") == "tee_spot":
			var f := TileCatalog.rotate_point(Vector2(0, -1), int(o.get("r", 0)))
			return Vector3(f.x, 0, f.y).normalized()
	for tile in tiles:
		if TileCatalog.get_def(tile.t).get("feature", "") == "tee":
			var d := TileCatalog.rotate_dir("n", tile.r)
			var v: Vector2i = TileCatalog.DIR_VEC[d]
			return Vector3(v.x, 0, v.y)
	return Vector3.FORWARD


# --- JSON ------------------------------------------------------------------

func to_dict() -> Dictionary:
	var d := {
		"format": FORMAT, "version": VERSION, "id": id, "name": hole_name,
		"author": author, "theme": theme, "enclosure": enclosure, "par": par, "clear": clear,
		"catalog_version": TileCatalog.VERSION,
		"tiles": tiles.duplicate(true), "objects": objects.duplicate(true),
		"open_edges": open_edges.duplicate(true), "rails": rails.duplicate(true),
		"sculpt": sculpt.duplicate(true), "sculpt_rails": sculpt_rails.duplicate(true),
	}
	if not scenery.is_empty():
		d["scenery"] = scenery
	if not snow.is_empty():
		d["snow"] = snow.duplicate(true)
	return d


func to_json() -> String:
	# Compact one-line entries keep hand-edited files readable.
	var lines := PackedStringArray()
	lines.append("{")
	var d := to_dict()
	var keys := ["format", "version", "id", "name", "author", "theme", "enclosure", "par", "clear", "catalog_version"]
	if d.has("scenery"):
		keys.append("scenery")
	for k in keys:
		lines.append('  "%s": %s,' % [k, JSON.stringify(d[k])])
	var list_keys := ["tiles", "objects", "open_edges", "rails", "sculpt", "sculpt_rails"]
	if d.has("snow"):
		list_keys.append("snow")
	for list_key in list_keys:
		var arr: Array = d[list_key]
		var last: bool = list_key == list_keys[-1]
		if arr.is_empty():
			lines.append('  "%s": []%s' % [list_key, "" if last else ","])
			continue
		lines.append('  "%s": [' % list_key)
		for i in arr.size():
			lines.append("    %s%s" % [JSON.stringify(arr[i], "", false), "," if i < arr.size() - 1 else ""])
		lines.append("  ]%s" % ("" if last else ","))
	lines.append("}")
	return "\n".join(lines) + "\n"


func save_json(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(to_json())
	return OK


## Strict loader: checks format and version, skips unknown tiles with a warning,
## and enforces the size cap. Returns null if the file is not a hole at all.
static func from_dict(d: Dictionary) -> HoleData:
	if d.get("format", "") != FORMAT:
		push_error("Not a hole file (format=%s)" % d.get("format", "?"))
		return null
	var ver := int(d.get("version", 0))
	if ver < 1 or ver > VERSION:
		push_error("Unsupported hole version %d (this build reads up to %d)" % [ver, VERSION])
		return null
	d = _migrate(d, ver)
	var h := HoleData.new()
	h.id = str(d.get("id", ""))
	if h.id.is_empty():
		h.id = _new_id()
	h.hole_name = str(d.get("name", "Untitled Hole"))
	h.author = str(d.get("author", ""))
	h.theme = str(d.get("theme", "dungeon"))
	h.enclosure = str(d.get("enclosure", "indoor"))
	h.scenery = str(d.get("scenery", ""))
	if not h.scenery.is_empty() and not Scenery.valid_id(h.scenery):
		h.load_warnings.append("Ignored bad scenery id '%s'" % h.scenery)
		h.scenery = ""
	h.par = clampi(int(d.get("par", 2)), 1, 10)
	h.clear = str(d.get("clear", "hole_out"))
	if not h.clear in CLEAR_MODES:
		h.load_warnings.append("Unknown clear mode '%s'; using hole_out" % h.clear)
		h.clear = "hole_out"

	var tiles_in: Array = d.get("tiles", [])
	for t in tiles_in.slice(0, MAX_TILES):
		if not (t is Dictionary) or not TileCatalog.has(str(t.get("t", ""))):
			h.load_warnings.append("Skipped unknown tile %s" % [t])
			continue
		var x := int(t.get("x", 0))
		var y := int(t.get("y", 0))
		var z := int(t.get("z", 0))
		if absi(x) > MAX_SIZE.x or absi(z) > MAX_SIZE.z or absi(y) > MAX_SIZE.y:
			h.load_warnings.append("Skipped tile outside the size cap %s" % [t])
			continue
		h.add_tile(str(t.t), x, y, z, snappedi(int(t.get("r", 0)), 90))
	if tiles_in.size() > MAX_TILES:
		h.load_warnings.append("Too many tiles; kept the first %d" % MAX_TILES)

	for o in (d.get("objects", []) as Array).slice(0, MAX_OBJECTS):
		if not (o is Dictionary):
			continue
		var params: Variant = o.get("params", {})
		h.add_object(str(o.get("type", "")), int(o.get("x", 0)), int(o.get("y", 0)), int(o.get("z", 0)),
				int(o.get("r", 0)), params if params is Dictionary else {})
	for e in (d.get("open_edges", []) as Array).slice(0, MAX_TILES * 4):
		if e is Dictionary and str(e.get("d", "")) in TileCatalog.DIRS:
			h.add_open_edge(int(e.get("x", 0)), int(e.get("y", 0)), int(e.get("z", 0)), str(e.d))
	for e in (d.get("rails", []) as Array).slice(0, MAX_TILES * 4):
		if e is Dictionary and str(e.get("d", "")) in TileCatalog.DIRS:
			h.add_rail(int(e.get("x", 0)), int(e.get("y", 0)), int(e.get("z", 0)), str(e.d))
	var seen := {}
	for q in (d.get("sculpt", []) as Array).slice(0, MAX_SCULPT):
		if not (q is Dictionary) or not (q.get("h") is Array) or (q.h as Array).size() != 4:
			h.load_warnings.append("Skipped a bad sculpt square %s" % [q])
			continue
		var qx := int(q.get("x", 0))
		var qz := int(q.get("z", 0))
		var lim := MAX_SIZE.x * Sculpt.PER_CELL
		var ql := int(q.get("layer", 0))
		var bad := absi(qx) > lim or absi(qz) > lim or seen.has(Vector3i(qx, qz, ql)) or ql < 0 or ql > MAX_LAYER
		for v in q.h:
			bad = bad or not (v is float or v is int) or absf(float(v)) > MAX_SIZE.y * TileCatalog.STEP
		if bad:
			h.load_warnings.append("Skipped a bad sculpt square %s" % [q])
			continue
		seen[Vector3i(qx, qz, ql)] = true
		var cut := str(q.get("cut", ""))
		if cut != "" and not cut in Sculpt.CUTS:
			h.load_warnings.append("Square %s has an unknown cut '%s'; made it whole" % [Vector2i(qx, qz), cut])
			cut = ""
		h.add_square(qx, qz, q.h, cut, ql)
	for e in (d.get("sculpt_rails", []) as Array).slice(0, MAX_SCULPT * 4):
		if e is Dictionary and (str(e.get("d", "")) in TileCatalog.DIRS or str(e.get("d", "")) == "x"):
			var re := {"x": int(e.get("x", 0)), "z": int(e.get("z", 0)), "d": str(e.d)}
			if int(e.get("layer", 0)) > 0:
				re.layer = clampi(int(e.layer), 0, MAX_LAYER)
			h.sculpt_rails.append(re)
	var snow_lim := MAX_SIZE.x * Sculpt.PER_CELL
	for e in (d.get("snow", []) as Array).slice(0, MAX_SNOW):
		var ok: bool = e is Dictionary
		for k in ["x", "z", "w", "d"]:
			ok = ok and (e.get(k) is float or e.get(k) is int) and absf(float(e[k])) <= snow_lim
		if not ok or int(e.w) < 1 or int(e.d) < 1:
			h.load_warnings.append("Skipped a bad snow patch %s" % [e])
			continue
		h.add_snow(int(e.x), int(e.z), int(e.w), int(e.d))
	h.refresh()
	for w in h.load_warnings:
		push_warning(w)
	return h


static func from_json(text: String) -> HoleData:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("Hole file is not valid JSON")
		return null
	return from_dict(parsed)


static func load_json(path: String) -> HoleData:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Cannot open hole file %s" % path)
		return null
	return from_json(f.get_as_text())


## Upgrade older versions in small steps. 1 -> 2 only adds the optional
## `rails` list, so a v1 file needs no changes; the same goes for every step
## since (6 -> 7 adds the optional `snow` list).
static func _migrate(d: Dictionary, _from_version: int) -> Dictionary:
	return d


## A deep copy (for undo snapshots and "copy of an earlier hole"). Field by
## field, not by way of the file format: a run's holes stand far out in the
## world, past the size cap a file has, and lost their tiles (a co-op guest's
## ground then covered the greens; 2026-12-24).
func duplicate_hole() -> HoleData:
	var h := HoleData.new()
	for prop in get_property_list():
		if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v: Variant = get(prop.name)
			h.set(prop.name, v.duplicate(true) if v is Array or v is Dictionary else v)
	h.load_warnings = PackedStringArray()
	return h


static func _new_id() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "%08x%08x" % [rng.randi(), rng.randi()]


## Fallback if the test hole file is missing: the same layout built in code.
static func test_hole() -> HoleData:
	var h := HoleData.new()
	h.id = "test-hole"
	h.hole_name = "Test Hole"
	h.par = 2
	h.add_tile("tee", 0, 0, 0).add_tile("straight", 0, 0, -1).add_tile("straight", 0, 0, -2).add_tile("cup", 0, 0, -3)
	h.refresh()
	return h
