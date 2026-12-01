## 房主唯一公共事件状态；全队同选后仅结算一次，全员确认后才离开。
@tool
class_name CoopPublicEventState
extends RefCounted

const KEY: String = "treasure_gold"
var ids: Array = []
var ticket: int = 0
var room: int = -1
var serial: int = 1
var votes: Dictionary = {}
var acknowledged: Dictionary = {}
var sequences: Dictionary = {}
var choice: int = -1
var rewarded: bool = false


func configure(members: Array, batch: int, room_id: int) -> void:
	ids = members.duplicate()
	ticket = batch
	room = room_id
	votes.clear()
	acknowledged.clear()
	sequences.clear()
	choice = -1
	serial = 1
	rewarded = false


func accept(peer: int, value: int, sequence: int) -> bool:
	if not ids.has(peer) or sequence <= int(sequences.get(peer, 0)) or sequence > 2147483647: return false
	if choice < 0:
		if value not in [0, 1]: return false
		votes[peer] = value
		if votes.size() == ids.size():
			var same: bool = true
			for vote: int in votes.values(): same = same and vote == value
			if same: choice = value
	else:
		if value != 2 or acknowledged.has(peer): return false
		acknowledged[peer] = true
	sequences[peer] = sequence
	serial += 1
	return true


func complete() -> bool:
	return choice >= 0 and rewarded and acknowledged.size() == ids.size()


func snapshot() -> Dictionary:
	return {"ticket": ticket, "room": room, "serial": serial, "votes": votes.duplicate(), "ack": acknowledged.duplicate(), "choice": choice, "rewarded": rewarded}


static func valid(data: Variant, members: Array) -> bool:
	if members.size() < 2 or members.size() > 4 or not members.has(1): return false
	if not data is Dictionary or data.size() != 7: return false
	if not _integer(data.get("ticket"), 1, 2147483647) or not _integer(data.get("room"), 0, 127): return false
	if not _integer(data.get("serial"), 1, 2147483647) or not _integer(data.get("choice"), -1, 1): return false
	if not data.get("rewarded") is bool or data["rewarded"] != (data["choice"] >= 0): return false
	for key: String in ["votes", "ack"]:
		if not data.get(key) is Dictionary or data[key].size() > members.size(): return false
		for peer: Variant in data[key]:
			if not peer is int or not members.has(peer): return false
			if key == "votes" and not _integer(data[key][peer], 0, 1): return false
			if key == "ack" and (not data[key][peer] is bool or not data[key][peer]): return false
	if data["choice"] < 0:
		if not data["ack"].is_empty(): return false
		if data["votes"].size() == members.size():
			var first: int = data["votes"].values()[0]
			var same: bool = true
			for value: int in data["votes"].values(): same = same and value == first
			if same: return false
		return true
	if data["votes"].size() != members.size(): return false
	for value: int in data["votes"].values():
		if value != data["choice"]: return false
	return true


static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return typeof(value) == TYPE_INT and value >= minimum and value <= maximum
