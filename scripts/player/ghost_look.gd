class_name GhostLook
extends RefCounted
## What a player's ghost looks like (Casey, 2026-12-18: bedsheet ghosts, four
## bodies to pick from; later cosmetics swap the cloth texture and add hats).
## A look is a plain Dictionary {body, cloth, hat} of ids, so it can be saved
## in user://settings.cfg [look] and sent over the network as it is.
## Unknown ids (an older or newer copy of the game) fall back to the default.

const SETTINGS_SECTION := "look"
const DIR := "res://assets/player/ghost/"

## Body ids in picker order, with their menu names.
const BODIES := ["shroud", "wanderer", "little_one", "drifter"]
const BODY_NAMES := {"shroud": "Shroud", "wanderer": "Wanderer", "little_one": "Little one", "drifter": "Drifter"}
## Cloth textures by id. Only the listed ones are offered in the menus; the
## rest are kept for dev testing until cosmetics unlock them.
const CLOTHS := {"plain": "cloth_plain.png", "argyle": "cloth_argyle.png"}
const LISTED_CLOTHS := ["plain"]
## Hats by id ("" = no hat); each glb's origin sits on the body's hat_anchor.
const HATS := {"none": "", "test_helm": "hat_test.glb"}
const LISTED_HATS := ["none"]

const DEFAULT := {"body": "shroud", "cloth": "plain", "hat": "none"}

## Local players' ghosts join this group, so a new pick repaints them at once.
const GROUP := "ghost_look_local"

## Tests and shot tools point this at a scratch file. Kept in an Engine meta,
## not the script: this script is reloaded on its first static call (it and
## NetSession refer to each other), which reset a plain static var, so a test
## that set its scratch path first went on to use the player's real settings
## (2026-12-18: test_ghost failing in the full suite, test_hub writing a pick
## into Casey's settings).
const PATH_META := &"ghost_look_settings_path"
const DEFAULT_PATH := "user://settings.cfg"
static var settings_path: String:
	get:
		return String(Engine.get_meta(PATH_META, DEFAULT_PATH))
	set(v):
		Engine.set_meta(PATH_META, v)
static var _current := {}


## A known-good copy of `d` (anything unknown becomes the default).
static func clean(d: Variant) -> Dictionary:
	var out := DEFAULT.duplicate()
	if d is Dictionary:
		var src: Dictionary = d
		if str(src.get("body", "")) in BODIES:
			out.body = str(src.body)
		if CLOTHS.has(str(src.get("cloth", ""))):
			out.cloth = str(src.cloth)
		if HATS.has(str(src.get("hat", ""))):
			out.hat = str(src.hat)
	return out


## This player's saved look (read once per run).
static func current() -> Dictionary:
	if _current.is_empty():
		var cfg := ConfigFile.new()
		var d := {}
		if cfg.load(settings_path) == OK:
			for k in DEFAULT:
				d[k] = cfg.get_value(SETTINGS_SECTION, k, DEFAULT[k])
		_current = clean(d)
	return _current.duplicate()


## Save a new look for this player, repaint local ghosts and tell the others.
static func set_current(d: Dictionary) -> void:
	_current = clean(d)
	var cfg := ConfigFile.new()
	cfg.load(settings_path)   # keep any other saved settings
	for k in _current:
		cfg.set_value(SETTINGS_SECTION, k, _current[k])
	cfg.save(settings_path)
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group(GROUP, "set_look", _current)
		var session := NetSession.current(tree)
		if session and session.active:
			session.send_look(_current)


## Forget the cached look (tests switch settings files).
static func reload() -> void:
	_current = {}


static func next_body() -> void:
	var d := current()
	d.body = BODIES[(BODIES.find(d.body) + 1) % BODIES.size()]
	set_current(d)


static func body_name(d: Dictionary = {}) -> String:
	var look := current() if d.is_empty() else clean(d)
	return String(BODY_NAMES[look.body])


static func body_path(body: String) -> String:
	return DIR + "ghost_%s.glb" % body


static func cloth_path(cloth: String) -> String:
	return DIR + String(CLOTHS.get(cloth, CLOTHS.plain))


static func hat_path(hat: String) -> String:
	var f := String(HATS.get(hat, ""))
	return DIR + f if f != "" else ""
