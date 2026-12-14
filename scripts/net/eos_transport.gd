extends NetTransport
## Online play through Epic Online Services, using the EOSG plugin 3.0.0
## (addons/epic-online-services-godot, github.com/3ddelano/epic-online-services-godot,
## picked 2026-12-13: Godot 4.7, Windows and Android arm64 for Quest,
## EOSGMultiplayerPeer, Steam login). EOS is free and works between PC (Steam
## or not) and standalone Quest. Calls go straight to the plugin's classes and
## autoloads (HPlatform, HAuth, HLobbies, EOS), so a plugin update that changes
## them fails to parse here instead of failing mid-game. When updating the
## plugin, trust its sources over its online docs (they describe 3.1).
##
## Rooms: a room is an EOS lobby whose bucket is "golfdungeon-p<PROTOCOL>-<NAME>".
## The host picks the 6-character name (letters and digits, Casey 2026-12-13:
## "more like a room name, anybody using the name can join") or gets a random
## one; a name already in use is refused. Guests type the name, the lobby is
## found by bucket and joined, and a peer connects to the lobby owner. The host
## is still peer 1, so NetSession and combat co-op don't change. The EOS peer
## is wrapped in a ChunkedPeer (EOS packets hold 1170 bytes). Builds with a
## different PROTOCOL never meet.
##
## Sign-in: anonymous device id by default (no account needed, works on Quest).
## A second copy on the same PC needs `--eos-new-user` (a new device id).
## With `login="steam"` in the credentials file and GodotSteam running, it
## signs in with a Steam Web API ticket (needs the Steam identity provider in
## the Epic portal; untested until there is a Steam app).
##
## Credentials live in eos_credentials.cfg, which git ignores (see
## eos_credentials.example.cfg); they go straight into an HCredentials object.
## Room names, buckets and the credentials file are in OnlineRooms. This
## script has no class_name on purpose (see OnlineRooms): NetTransport.create
## loads it by path.

## Same for every player; letters and digits only, up to 32.
const SOCKET := "GolfDungeon"
## Joining: searches for the room SEARCH_TRIES times, SEARCH_WAIT s apart (new lobbies take a few seconds to be found).
const SEARCH_TRIES := 5
const SEARCH_WAIT := 2.0
## Ticket identity for Steam sign-in (must match the Epic portal's Steam provider).
const STEAM_IDENTITY := "epiconlineservices"

## The plugin's autoloads, typed by their scripts. Not named directly
## (_lobbies().x): a `-s` script (the tests) is compiled before autoload names
## exist, which made this whole file fail to compile there.
const PlatformScript := preload("res://addons/epic-online-services-godot/heos/hplatform.gd")
const AuthScript := preload("res://addons/epic-online-services-godot/heos/hauth.gd")
const LobbiesScript := preload("res://addons/epic-online-services-godot/heos/hlobbies.gd")

## One sign-in per game run, shared by every transport made.
static var _signed_in := false
static var _platform_up := false

var _code := ""
var _lobby: HLobby = null
var _hosting := false


func kind() -> String:
	return "eos"


func join_code() -> String:
	return _code


func available() -> bool:
	if not OnlineRooms.plugin_installed():
		last_error = "Online play needs the EOS plugin library, which didn't load. Restart the editor."
		return false
	var miss := OnlineRooms.missing_keys(OnlineRooms.load_credentials())
	if not miss.is_empty():
		last_error = "Online play needs eos_credentials.cfg next to the game (missing %s)." % ", ".join(miss)
		return false
	return true


func host(_where: Variant) -> MultiplayerPeer:
	last_error = "Online games start with host_async."
	return null


func join(_where: Variant) -> MultiplayerPeer:
	last_error = "Online games start with join_async."
	return null


## `where`: {"name": display name, "room": the room name to use ("" = random)}.
func host_async(where: Variant) -> MultiplayerPeer:
	var opts: Dictionary = where if where is Dictionary else {"name": str(where) if where != null else "Player"}
	var wanted := str(opts.get("room", "")).strip_edges()
	var picked := OnlineRooms.clean_code(wanted)
	if wanted != "" and picked == "":
		last_error = "A room name is %d letters or digits." % OnlineRooms.CODE_LENGTH
		return null
	if not available():
		return null
	if not await _sign_in(str(opts.get("name", "Player"))):
		return null
	for attempt in (1 if picked != "" else 3):
		var code := picked if picked != "" else OnlineRooms.make_code()
		var taken: Variant = await _lobbies().search_by_bucket_id_async(OnlineRooms.bucket_for(code))
		if taken is Array and not taken.is_empty():
			if picked != "":
				last_error = "Room %s is already in use. Pick another name." % code
				return null
			continue
		var lo := EOS.Lobby.CreateLobbyOptions.new()
		lo.max_lobby_members = MAX_PLAYERS
		lo.bucket_id = OnlineRooms.bucket_for(code)
		lo.permission_level = EOS.Lobby.LobbyPermissionLevel.PublicAdvertised
		lo.presence_enabled = false   # found by name, not shown on friends lists (yet)
		_lobby = await _lobbies().create_lobby_async(lo)
		if _lobby != null:
			_code = code
		break
	if _lobby == null:
		if last_error == "":
			last_error = "Could not make an online room. Check the internet connection."
		return null
	_hosting = true
	var peer := EOSGMultiplayerPeer.new()
	peer.set_auto_accept_connection_requests(true)
	var err := int(peer.create_server(SOCKET))
	if err != OK:
		last_error = "Could not start the online game (%s)." % error_string(err)
		close()
		return null
	return ChunkedPeer.new(peer)   # EOS packets hold 1170 bytes; holes are bigger


## `where`: the room name as typed.
func join_async(where: Variant) -> MultiplayerPeer:
	var code := OnlineRooms.clean_code(str(where))
	if code == "":
		last_error = "A room name is %d letters or digits." % OnlineRooms.CODE_LENGTH
		return null
	if not available():
		return null
	if not await _sign_in("Player"):
		return null
	var found: Variant = null
	for attempt in SEARCH_TRIES:
		found = await _lobbies().search_by_bucket_id_async(OnlineRooms.bucket_for(code))
		if (found is Array and not found.is_empty()) or attempt == SEARCH_TRIES - 1:
			break
		await (Engine.get_main_loop() as SceneTree).create_timer(SEARCH_WAIT).timeout
	if not (found is Array) or found.is_empty():
		last_error = "No room called %s. It may be full, closed, or on a different version." % code
		return null
	var target: HLobby = found[0]
	if target.owner_product_user_id == _auth().product_user_id:
		last_error = "You're signed in as the same player as the host. A second copy on the same PC needs --eos-new-user."
		return null
	_lobby = await _lobbies().join_async(target)
	if _lobby == null:
		last_error = "Could not join that room (it may be full)."
		return null
	_code = code
	var peer := EOSGMultiplayerPeer.new()
	var err := int(peer.create_client(SOCKET, _lobby.owner_product_user_id))
	if err != OK:
		last_error = "Could not connect to the host (%s)." % error_string(err)
		close()
		return null
	return ChunkedPeer.new(peer)


func close() -> void:
	if _lobby != null:
		# Fire and forget: the coroutine finishes on its own.
		if _hosting:
			_lobby.destroy_async()
		else:
			_lobby.leave_async()
	_lobby = null
	_hosting = false
	_code = ""


## Start EOS (once) with the file's credentials, then sign in (once).
func _sign_in(display_name: String) -> bool:
	if _signed_in:
		return true
	if not await _start_platform():
		last_error = "Could not start Epic Online Services. Check eos_credentials.cfg."
		return false
	var creds := OnlineRooms.load_credentials()
	var ok := false
	if "--eos-new-user" in OS.get_cmdline_user_args():
		# A second copy on the same PC: a new device id makes it a different
		# EOS user (the same one would be the host itself).
		await _auth().delete_device_id_async()
	if str(creds.get("login", "")) == "steam" and Engine.has_singleton("Steam"):
		ok = await _steam_login()
	else:
		ok = await _auth().login_anonymous_async(display_name)
	if not ok:
		last_error = "Could not sign in to Epic Online Services."
		return false
	_signed_in = true
	return true


## Start the EOS platform (once per run) with the file's credentials.
func _start_platform() -> bool:
	if _platform_up:
		return true
	var creds := OnlineRooms.load_credentials()
	var hc := HCredentials.new()
	hc.product_name = "Golf Dungeon"
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	hc.product_version = version if version != "" else "0.1"
	hc.product_id = creds.product_id
	hc.sandbox_id = creds.sandbox_id
	hc.deployment_id = creds.deployment_id
	hc.client_id = creds.client_id
	hc.client_secret = creds.client_secret
	_platform_up = await _platform().setup_eos_async(hc)
	return _platform_up


## EOS Connect login with a Steam Web API ticket (GodotSteam), hex encoded.
## GodotSteam is not installed yet, so it is reached by name.
func _steam_login() -> bool:
	var steam: Variant = Engine.get_singleton("Steam")
	steam.call("getAuthTicketForWebApi", STEAM_IDENTITY)
	var got: Array = await steam.get_ticket_for_web_api
	# get_ticket_for_web_api(auth_ticket, result, ticket_size, ticket_buffer)
	var buffer: PackedByteArray = got[3] if got.size() > 3 else PackedByteArray()
	if buffer.is_empty():
		return false
	var opts := EOS.Connect.LoginOptions.new()
	opts.credentials = EOS.Connect.Credentials.new()
	opts.credentials.type = EOS.ExternalCredentialType.SteamSessionTicket
	opts.credentials.token = buffer.hex_encode()
	return await _auth().login_game_services_async(opts)


static func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root


static func _platform() -> PlatformScript:
	return _root().get_node("HPlatform")


static func _auth() -> AuthScript:
	return _root().get_node("HAuth")


static func _lobbies() -> LobbiesScript:
	return _root().get_node("HLobbies")
