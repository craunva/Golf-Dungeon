class_name NetTransport
extends RefCounted
## How the game reaches other players. Everything above this (lobby, turns,
## ball sync) talks to Godot's high-level multiplayer API and never knows which
## transport is underneath, so swapping LAN for online only means another
## subclass here.
##
## A transport makes a MultiplayerPeer for hosting or joining; NetSession puts
## it on `multiplayer.multiplayer_peer`.
##
##   ENet (EnetTransport): LAN / direct IP, built into Godot. Always works,
##        kept as the fallback.
##   EOS (eos_transport.gd): online through Epic Online Services (EOSG plugin):
##        lobbies found by a join code, P2P with Epic's relays, PC and Quest.
##        Steam is only a way to sign in to it (and later friends / invites),
##        so there is one network path for every platform (Casey, 2026-12-13).

## Up to this many players in one match (host included).
const MAX_PLAYERS := 4

var last_error := ""


static func create(kind: String) -> NetTransport:
	match kind:
		"enet":
			return EnetTransport.new()
		"eos":
			# By path, not class name: the EOS plugin's scripts only compile
			# once its autoloads exist (see OnlineRooms).
			return load("res://scripts/net/eos_transport.gd").new()
	return null


func kind() -> String:
	return ""


## Whether this transport can be used on this build (its plugin is installed
## and configured). If not, `last_error` says why.
func available() -> bool:
	return true


## Start hosting. `where` is transport specific (a port for ENet). null on failure, see last_error.
func host(_where: Variant) -> MultiplayerPeer:
	last_error = "not implemented"
	return null


## Join a host. `where` is transport specific ("address:port" for ENet).
func join(_where: Variant) -> MultiplayerPeer:
	last_error = "not implemented"
	return null


## Hosting that may have to wait (sign in, make a lobby). Plain transports just host.
func host_async(where: Variant) -> MultiplayerPeer:
	return host(where)


func join_async(where: Variant) -> MultiplayerPeer:
	return join(where)


## What others type to join this host ("" if the transport has no codes).
func join_code() -> String:
	return ""


## The session is closing: leave any lobby. The peer itself is closed by NetSession.
func close() -> void:
	pass
