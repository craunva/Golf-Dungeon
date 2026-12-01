class_name NetTransport
extends RefCounted
## How the game reaches other players. Everything above this (lobby, turns,
## ball sync) talks to Godot's high-level multiplayer API and never knows which
## transport is underneath, so swapping LAN for Steam later only means another
## subclass here.
##
## A transport makes a MultiplayerPeer for hosting or joining; NetSession puts
## it on `multiplayer.multiplayer_peer`.
##
##   ENet (EnetTransport): LAN / direct IP, built into Godot. Used now.
##   Steam: planned for release (GodotSteam's SteamMultiplayerPeer: lobbies,
##          friend invites, Valve relays). Not installed yet; `create("steam")`
##          returns null so callers can say so.

## Up to this many players in one match (host included).
const MAX_PLAYERS := 4

var last_error := ""


static func create(kind: String) -> NetTransport:
	match kind:
		"enet":
			return EnetTransport.new()
	return null


func kind() -> String:
	return ""


## Start hosting. `where` is transport specific (a port for ENet). null on failure, see last_error.
func host(_where: Variant) -> MultiplayerPeer:
	last_error = "not implemented"
	return null


## Join a host. `where` is transport specific ("address:port" for ENet).
func join(_where: Variant) -> MultiplayerPeer:
	last_error = "not implemented"
	return null
