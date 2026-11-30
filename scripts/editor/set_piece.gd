class_name SetPiece
extends RefCounted
## A saved set piece (builder phase 3): a group of tiles, small floor, rails
## and objects kept in the set piece library, placed into any hole as a plain
## copy (Casey, 2026-11-30: copies, not linked). `random_ok` marks pieces the
## random generator may use later; the others stay for hand-built holes.
##
## File (JSON, never .tres/.tscn, like holes):
##   {format: "golfdungeon.setpiece", version: 1, name, random_ok,
##    hole: <a golfdungeon.hole dict holding the piece round the origin cell>}
## The piece's own anchor is cell (0, 0): what was the selection's corner.

const FORMAT := "golfdungeon.setpiece"
const VERSION := 1
## Library folders: the project's (ships with the game, written from the
## editor) and the player's. Tests point `user_dir` elsewhere.
const SHIPPED_DIR := "res://setpieces"
static var user_dir := "user://setpieces"

var name := "Set piece"
var random_ok := false
var hole: HoleData
## Where it was loaded from or last saved ("" = not saved yet).
var path := ""


## A set piece from a clip (HoleEdit.clip_from), anchored at its corner.
static func from_clip(clip: Dictionary, piece_name: String) -> SetPiece:
	var sp := SetPiece.new()
	sp.name = piece_name
	sp.hole = HoleEdit.clip_hole(clip)
	sp.hole.id = HoleData._new_id()
	sp.hole.hole_name = piece_name
	return sp


## The piece as a clip ready to stamp (paste_clip) with its corner at a cell.
func to_clip() -> Dictionary:
	var ed := HoleEdit.new(hole.duplicate_hole())
	var lim := HoleData.MAX_SIZE.x
	return ed.clip_from(ed.select_box(Vector2i(-lim, -lim), Vector2i(lim, lim)), Vector2i.ZERO)


func is_empty() -> bool:
	return hole == null or (hole.tiles.is_empty() and hole.sculpt.is_empty() and hole.objects.is_empty())


func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "name": name, "random_ok": random_ok, "hole": hole.to_dict()}


## The folder new pieces are saved to: the project's when running from the
## editor (so they ship), else the player's.
static func save_dir() -> String:
	return SHIPPED_DIR if OS.has_feature("editor") and user_dir == "user://setpieces" else user_dir


func save(to := "") -> Error:
	if to == "":
		to = path
	if to == "":
		DirAccess.make_dir_recursive_absolute(save_dir())
		to = "%s/%s_%s.json" % [save_dir(), _slug(name), hole.id.substr(0, 6)]
	var f := FileAccess.open(to, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "  "))
	path = to
	return OK


static func load_file(p: String) -> SetPiece:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or d.get("format", "") != FORMAT or int(d.get("version", 0)) > VERSION:
		push_warning("Not a set piece: %s" % p)
		return null
	if not (d.get("hole") is Dictionary):
		return null
	var h := HoleData.from_dict(d.hole)
	if h == null:
		return null
	var sp := SetPiece.new()
	sp.name = str(d.get("name", "Set piece"))
	sp.random_ok = bool(d.get("random_ok", false))
	sp.hole = h
	sp.path = p
	return sp


## Every set piece in the library, shipped first, by name.
static func list_all() -> Array[SetPiece]:
	var out: Array[SetPiece] = []
	var seen := {}
	for dir in [SHIPPED_DIR, user_dir]:
		if seen.has(dir) or not DirAccess.dir_exists_absolute(dir):
			continue
		seen[dir] = true
		var files := Array(DirAccess.get_files_at(dir))
		files.sort()
		for f in files:
			if f.ends_with(".json"):
				var sp := load_file(dir + "/" + f)
				if sp:
					out.append(sp)
	return out


static func _slug(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return out.substr(0, 24) if out != "" else "piece"
