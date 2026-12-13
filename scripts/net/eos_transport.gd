class_name EosTransport
extends NetTransport
## Online play through Epic Online Services, using the EOSG plugin
## (github.com/3ddelano/epic-online-services-godot, picked 2026-12-13: Godot
## 4.7, Windows and Android arm64 for Quest, EOSGMultiplayerPeer, Steam login).
## EOS is free, and works between PC (Steam or not) and standalone Quest.
##
## How a game is found: the host signs in, makes an EOS lobby whose bucket is
## "golfdungeon-p<PROTOCOL>-<code>" with a random 6-digit join code (digits so
## the VR keypad can type it), and opens an EOSGMultiplayerPeer server. A guest
## types the code, finds the lobby by bucket, joins it, and connects a peer to
## the lobby owner. Everything above (NetSession, combat co-op) is unchanged:
## the host is still peer 1. Builds with a different PROTOCOL never meet.
##
## Sign-in: anonymous device id by default (no account needed, works on Quest).
## With `login="steam"` in the credentials file and GodotSteam running, it
## signs in with a Steam Web API ticket instead (needs the Steam identity
## provider set up in the Epic portal).
##
## The plugin's classes and autoloads are only reached by name, so this script
## loads and the game runs when the plugin is not installed (`available()`
## says why). Credentials live in eos_credentials.cfg, which git ignores
## (see eos_credentials.example.cfg); they are put in ProjectSettings in memory
## only, never saved.
##
## UNTESTED against the real plugin until Casey has a portal product
## (method names follow the EOSG 3.x docs).

const CREDENTIAL_PATHS: Array[String] = ["res://eos_credentials.cfg", "user://eos_credentials.cfg"]
const CREDENTIAL_KEYS: Array[String] = ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]
## Same for every player; letters and digits only, up to 32.
const SOCKET := "GolfDungeon"
const CODE_DIGITS := 6
const PEER_CLASS := "EOSGMultiplayerPeer"
## Ticket identity for Steam sign-in (must match the Epic portal's Steam provider).
const STEAM_IDENTITY := "epiconlineservices"

## One sign-in per game run, shared by every transport made.
static var _signed_in := false

var _code := ""
var _lobby: Object = null
var _hosting := false


func kind() -> String:
	return "eos"


func join_code() -> String:
	return _code


static func plugin_installed() -> bool:
	return ClassDB.class_exists(PEER_CLASS) and _autoload("HPlatform") != null


static func _autoload(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(node_name) if tree else null


## The first credentials file found, as {key: value} ({} if there is none).
static func load_credentials(paths: Array[String] = CREDENTIAL_PATHS) -> Dictionary:
	for p in paths:
		var cfg := ConfigFile.new()
		if cfg.load(p) != OK:
			continue
		var out := {}
		if cfg.has_section("eos"):
			for k in cfg.get_section_keys("eos"):
				out[k] = str(cfg.get_value("eos", k, "")).strip_edges()
		return out
	return {}


static func missing_keys(creds: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in CREDENTIAL_KEYS:
		if str(creds.get(k, "")) == "":
			out.append(k)
	return out


func available() -> bool:
	if not plugin_installed():
		last_error = "Online play needs the EOS plugin (addons/epic-online-services-godot), which isn't installed yet."
		return false
	var miss := missing_keys(load_credentials())
	if not miss.is_empty():
		last_error = "Online play needs eos_credentials.cfg next to the game (missing %s)." % ", ".join(miss)
		return false
	return true


## A random join code: CODE_DIGITS digits, never starting with 0.
static func make_code(rng: RandomNumberGenerator = null) -> String:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var s := str(rng.randi_range(1, 9))
	for i in CODE_DIGITS - 1:
		s += str(rng.randi_range(0, 9))
	return s


## The digits of what the player typed ("482 913" -> "482913"); "" unless it is a whole code.
static func clean_code(text: String) -> String:
	var s := ""
	for ch in text:
		if ch >= "0" and ch <= "9":
			s += ch
	return s if s.length() == CODE_DIGITS else ""


## The lobby bucket for a code. The protocol is in it, so mismatched builds never meet.
static func bucket_for(code: String) -> String:
	return "golfdungeon-p%d-%s" % [NetSession.PROTOCOL, code]


func host(_where: Variant) -> MultiplayerPeer:
	last_error = "Online games start with host_async."
	return null


func join(_where: Variant) -> MultiplayerPeer:
	last_error = "Online games start with join_async."
	return null


## `where`: the player's display name (or null).
func host_async(where: Variant) -> MultiplayerPeer:
	if not available():
		return null
	if not await _sign_in(str(where) if where != null else "Player"):
		return null
	var lobbies: Variant = _autoload("HLobbies")
	for attempt in 3:
		var code := make_code()
		var taken: Variant = await lobbies.search_by_bucket_id_async(bucket_for(code))
		if taken is Array and not taken.is_empty():
			continue
		_lobby = await lobbies.create_lobby_async({"max_players": MAX_PLAYERS, "bucket_id": bucket_for(code)})
		if _lobby != null:
			_code = code
		break
	if _lobby == null:
		last_error = "Could not make an online lobby. Check the internet connection."
		return null
	_hosting = true
	var peer: Variant = ClassDB.instantiate(PEER_CLASS)
	var err: Error = peer.create_server(SOCKET)
	if err != OK:
		last_error = "Could not start the online game (%s)." % error_string(err)
		close()
		return null
	return peer


## `where`: the join code as typed.
func join_async(where: Variant) -> MultiplayerPeer:
	var code := clean_code(str(where))
	if code == "":
		last_error = "A join code is %d digits." % CODE_DIGITS
		return null
	if not available():
		return null
	if not await _sign_in("Player"):
		return null
	var lobbies: Variant = _autoload("HLobbies")
	var found: Variant = await lobbies.search_by_bucket_id_async(bucket_for(code))
	if not (found is Array) or found.is_empty():
		last_error = "No game with code %s. It may be full, closed, or on a different version." % code
		return null
	_lobby = await lobbies.join_async(found[0])
	if _lobby == null:
		last_error = "Could not join that game (it may be full)."
		return null
	_code = code
	var owner_id := str(_lobby.get("owner_product_user_id"))
	var peer: Variant = ClassDB.instantiate(PEER_CLASS)
	var err: Error = peer.create_client(SOCKET, owner_id)
	if err != OK:
		last_error = "Could not connect to the host (%s)." % error_string(err)
		close()
		return null
	return peer


func close() -> void:
	if _lobby != null:
		# Fire and forget: the coroutine finishes on its own.
		_lobby.call("destroy_async" if _hosting else "leave_async")
	_lobby = null
	_hosting = false
	_code = ""


## Start EOS (once) with the file's credentials, then sign in (once).
func _sign_in(display_name: String) -> bool:
	if _signed_in:
		return true
	var creds := load_credentials()
	for k in CREDENTIAL_KEYS:
		ProjectSettings.set_setting("eosg/credentials/" + k, creds[k])   # memory only, never saved
	var platform: Variant = _autoload("HPlatform")
	if not await platform.setup_eos_async():
		last_error = "Could not start Epic Online Services. Check eos_credentials.cfg."
		return false
	var auth: Variant = _autoload("HAuth")
	var ok := false
	if str(creds.get("login", "")) == "steam" and Engine.has_singleton("Steam"):
		ok = await _steam_login(auth)
	else:
		ok = await auth.login_anonymous_async(display_name)
	if not ok:
		last_error = "Could not sign in to Epic Online Services."
		return false
	_signed_in = true
	return true


## EOS Connect login with a Steam Web API ticket (GodotSteam), hex encoded.
func _steam_login(auth: Variant) -> bool:
	var steam: Variant = Engine.get_singleton("Steam")
	steam.call("getAuthTicketForWebApi", STEAM_IDENTITY)
	var got: Array = await steam.get_ticket_for_web_api
	# get_ticket_for_web_api(auth_ticket, result, ticket_size, ticket_buffer)
	var buffer: PackedByteArray = got[3] if got.size() > 3 else PackedByteArray()
	if buffer.is_empty():
		return false
	var eos: Variant = _global_class("EOS")
	if eos == null:
		return false
	var opts: Variant = eos.Connect.LoginOptions.new()
	opts.credentials = eos.Connect.Credentials.new()
	opts.credentials.type = eos.ExternalCredentialType.SteamSessionTicket
	opts.credentials.token = buffer.hex_encode()
	return await auth.login_game_services_async(opts)


static func _global_class(class_name_text: String) -> Script:
	for c in ProjectSettings.get_global_class_list():
		if c["class"] == class_name_text:
			return load(c["path"])
	return null
