## 房主维护的共同路线。只同步有限基础数据；一致同意前绝不推进，也不接受资源路径。
@tool
class_name CoopRouteState
extends RefCounted

const MAPS: Dictionary = {
	"grass_test": "res://scenes/battlemap/templates/grass_open_01.tscn",
	"grass_wall": "res://scenes/battlemap/templates/grass_center_wall_01.tscn",
	"grass_corridor": "res://scenes/battlemap/templates/grass_corridor_01.tscn",
	"frost_open": "res://scenes/battlemap/templates/frost_open_01.tscn",
	"frost_cover": "res://scenes/battlemap/templates/frost_cover_01.tscn",
	"frost_boss": "res://scenes/battlemap/templates/frost_boss_arena_01.tscn",
}
var floor_index: int = 0
var nodes: Array[Dictionary] = []
var available: Array[int] = []
var visited: Array[int] = []
var votes: Dictionary = {}
var ids: Array = []
var step: int = 0
var committed: int = -1


func configure(members: Array, rows: Array[Dictionary], floor_number: int = 0) -> void:
	floor_index = floor_number
	ids = members.duplicate()
	nodes = rows.duplicate(true)
	available.clear()
	visited.clear()
	votes.clear()
	step = 0
	committed = -1
	for row: Dictionary in nodes:
		if row["row"] == 0: available.append(row["id"])


func vote(peer: int, room: int, expected_step: int) -> bool:
	if not ids.has(peer) or expected_step != step or committed >= 0 or not available.has(room): return false
	votes[peer] = room
	if votes.size() != ids.size(): return true
	for value: int in votes.values():
		if value != room: return true
	committed = room
	visited.append(room)
	return true


func next() -> bool:
	if committed < 0: return false
	available.assign(find(committed)["next"])
	step += 1
	committed = -1
	votes.clear()
	return not available.is_empty()


func find(id: int) -> Dictionary:
	for row: Dictionary in nodes:
		if row["id"] == id: return row
	return {}


func snapshot() -> Dictionary:
	return {"floor_index": floor_index, "nodes": nodes.duplicate(true), "available": available.duplicate(), "visited": visited.duplicate(), "votes": votes.duplicate(), "step": step, "committed": committed}


static func valid(data: Variant, members: Array) -> bool:
	if not data is Dictionary or not data.get("nodes") is Array or data["nodes"].size() < 2 or data["nodes"].size() > 64: return false
	if not CoopJourneySnapshot.integer(data.get("floor_index", 0), 0, CoopCampaignRules.FLOORS.size() - 1): return false
	if not CoopJourneySnapshot.integer(data.get("step"), 0, 32) or not CoopJourneySnapshot.integer(data.get("committed"), -1, 127): return false
	var known: Dictionary = {}
	for row: Variant in data["nodes"]:
		if not row is Dictionary or not CoopJourneySnapshot.integer(row.get("row"), 0, 31) or not CoopJourneySnapshot.integer(row.get("column"), 0, 3): return false
		if not CoopJourneySnapshot.integer(row.get("id"), 0, 127): return false
		if row.get("id") != row["row"] * 4 + row["column"] or known.has(row["id"]): return false
		if not row.get("position") is Vector2 or not row["position"].is_finite() or row["position"].length() > 20000: return false
		if not MAPS.has(row.get("map")) or not row.get("next") is Array or row["next"].size() > 4: return false
		if row.has("event") and (row["event"] != CoopPublicEventState.KEY or not CoopPublicEventState.ROOM_ROWS.has(row["row"]) or row.get("boss", false) or row["next"].is_empty()): return false
		if row.has("battle"):
			if row["row"] >= CoopCampaignRules.column_count(data.get("floor_index", 0)): return false
			if not row["battle"] is int or CoopCampaignRules.battle(data.get("floor_index", 0), row["row"], row["battle"]) == null: return false
			if not row.get("boss") is bool or row["boss"] != (row["row"] == CoopCampaignRules.column_count(data.get("floor_index", 0)) - 1): return false
		known[row["id"]] = row
	for row: Dictionary in data["nodes"]:
		for target: Variant in row["next"]:
			if not target is int or not known.has(target) or known[target]["row"] != row["row"] + 1: return false
	for key: String in ["available", "visited"]:
		if not data.get(key) is Array or data[key].size() > 32: return false
		var seen: Array = []
		for value: Variant in data[key]:
			if not value is int or not known.has(value) or seen.has(value): return false
			seen.append(value)
	if not data.get("votes") is Dictionary or data["votes"].size() > members.size(): return false
	for peer: Variant in data["votes"]:
		if not members.has(peer) or not data["votes"][peer] is int or not data["available"].has(data["votes"][peer]): return false
	for key: int in data["available"]:
		if known[key]["row"] != data["step"]: return false
	if data["visited"].size() != data["step"] + int(data["committed"] >= 0): return false
	for index: int in range(data["visited"].size()):
		var key: int = data["visited"][index]
		if known[key]["row"] != index: return false
		if index > 0 and not known[data["visited"][index - 1]]["next"].has(key): return false
	if data["committed"] == -1: return true
	if not data["available"].has(data["committed"]) or data["votes"].size() != members.size(): return false
	for vote: int in data["votes"].values():
		if vote != data["committed"]: return false
	return data["visited"].back() == data["committed"]
