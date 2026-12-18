## 房主先到先占；全员选择后各自结算一次，全员确认后才离开。
@tool
class_name CoopPublicEventState
extends RefCounted

const KEY: String = "guardian_vault"
const ROOM_ROWS: Array[int] = [1, 4]
const CONFIRM: int = -1
const MAX_OPTIONS: int = 32
var ids: Array = []
var ticket: int = 0
var room: int = -1
var serial: int = 1
var option_count: int = 0
var claims: Dictionary[int, int] = {}
var acknowledged: Dictionary = {}
var sequences: Dictionary = {}
var rewarded: bool = false
var results: Dictionary = {}


func configure(members: Array, batch: int, room_id: int, choices: int) -> void:
	ids = members.duplicate()
	ticket = batch
	room = room_id
	option_count = choices
	claims.clear()
	acknowledged.clear()
	sequences.clear()
	results.clear()
	serial = 1
	rewarded = false


func accept(peer: int, value: int, sequence: int) -> bool:
	if not ids.has(peer) or sequence <= int(sequences.get(peer, 0)) or sequence > 2147483647: return false
	if rewarded:
		if value != CONFIRM or acknowledged.has(peer): return false
		acknowledged[peer] = true
	else:
		if value < 0 or value >= option_count or claims.has(peer) or claims.find_key(value) != null: return false
		claims[peer] = value
	sequences[peer] = sequence
	serial += 1
	return true


func all_claimed() -> bool:
	return not ids.is_empty() and claims.size() == ids.size()


func complete() -> bool:
	return rewarded and acknowledged.size() == ids.size()


func snapshot() -> Dictionary:
	return {"ticket": ticket, "room": room, "serial": serial, "claims": claims.duplicate(), "ack": acknowledged.duplicate(), "option_count": option_count, "rewarded": rewarded, "results": results.duplicate()}


static func valid(data: Variant, members: Array, expected_option_count: int) -> bool:
	if not CoopLobbyRules.valid_party_size(members.size()) or not members.has(1): return false
	if not data is Dictionary or data.size() != 8: return false
	if not _integer(data.get("ticket"), 1, 2147483647) or not _integer(data.get("room"), 0, 127): return false
	if not _integer(data.get("serial"), 1, 2147483647) or not _integer(data.get("option_count"), members.size(), MAX_OPTIONS): return false
	if data["option_count"] != expected_option_count or not data.get("rewarded") is bool: return false
	if not data.get("claims") is Dictionary or not data.get("ack") is Dictionary: return false
	var choices: Dictionary = {}
	for peer: Variant in data["claims"]:
		if not peer is int or not members.has(peer): return false
		var value: Variant = data["claims"][peer]
		if not _integer(value, 0, expected_option_count - 1) or choices.has(value): return false
		choices[value] = true
	if data["rewarded"] != (choices.size() == members.size()): return false
	if not data["rewarded"] and not data["ack"].is_empty(): return false
	if not data.get("results") is Dictionary or data["results"].size() != (members.size() if data["rewarded"] else 0): return false
	for peer: Variant in data["results"]:
		if not data["claims"].has(peer) or not data["results"][peer] is String or data["results"][peer].length() > 240: return false
	for peer: Variant in data["ack"]:
		if not peer is int or not data["claims"].has(peer) or not data["ack"][peer] is bool or not data["ack"][peer]: return false
	return true


static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return typeof(value) == TYPE_INT and value >= minimum and value <= maximum
