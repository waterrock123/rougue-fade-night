## 多人出发的纯数据屏障：只有同一批次的全部成员加载完成才允许开场。
@tool
class_name CoopDepartureState
extends RefCounted

enum Phase { LOBBY, LOADING, ACTIVE, INTERMISSION, ROUTE, COMPLETED, EVENT, STARTING }
const MAP_ID: String = "grass_test"
const MAP_PATH: String = "res://scenes/battlemap/templates/grass_open_01.tscn"
const TIMEOUT_MS: int = 30000
var phase: Phase = Phase.LOBBY
var ticket: int = 0
var payload: Dictionary = {}
var loaded: Dictionary = {}
var deadline_ms: int = 0


func begin(room: CoopLobbyState, seed_value: int, now_ms: int) -> bool:
	if phase != Phase.LOBBY or not room.all_ready():
		return false
	ticket += 1
	var members: Array = []
	for entry: Dictionary in room.roster_snapshot()["players"]:
		members.append({"peer_id": entry["peer_id"], "name": entry["name"], "character_id": entry["character_id"]})
	payload = {"protocol": CoopLobbyRules.PROTOCOL, "ticket": ticket, "map_id": MAP_ID, "seed": seed_value, "players": members}
	_start_loading(now_ms)
	return true


## 下一关使用新的战斗批次，旧输入、加载回执和奖励请求不能穿越关卡。
func begin_next(now_ms: int) -> bool:
	if phase != Phase.INTERMISSION or payload.is_empty(): return false
	ticket += 1
	payload["ticket"] = ticket
	payload["round"] = int(payload.get("round", 1)) + 1
	_start_loading(now_ms)
	return true


## 客户端只接受固定地图ID，不允许远端指定资源路径；成员必须与可靠名单一致。
func accept(data: Dictionary, room: CoopLobbyState, now_ms: int) -> bool:
	if phase not in [Phase.LOBBY, Phase.INTERMISSION] or not room.all_ready() or not valid_payload(data, room):
		return false
	var expected_round: int = int(payload.get("round", 1)) + 1 if phase == Phase.INTERMISSION else 1
	if int(data.get("round", 1)) != expected_round: return false
	if int(data["ticket"]) <= ticket:
		return false
	ticket = int(data["ticket"])
	payload = data.duplicate(true)
	_start_loading(now_ms)
	return true


func valid_payload(data: Dictionary, room: CoopLobbyState) -> bool:
	if typeof(data.get("protocol")) != TYPE_INT or typeof(data.get("map_id")) != TYPE_STRING:
		return false
	if int(data["protocol"]) != CoopLobbyRules.PROTOCOL or not CoopRouteState.MAPS.has(str(data["map_id"])):
		return false
	if typeof(data.get("ticket")) != TYPE_INT or int(data["ticket"]) <= 0:
		return false
	if typeof(data.get("seed")) != TYPE_INT or not data.get("players") is Array:
		return false
	if not CoopAcceptancePresets.allowed(data.get("qa_preset", 0)): return false
	if data.has("round") and not CoopJourneySnapshot.integer(data["round"], 1, 1000000): return false
	if not CoopJourneySnapshot.integer(data.get("floor_index", 0), 0, CoopCampaignRules.FLOORS.size() - 1): return false
	var preset: int = int(data.get("qa_preset", 0))
	if preset != 0 and (data["seed"] != CoopAcceptancePresets.SEED or int(data.get("floor_index", 0)) < CoopAcceptancePresets.floor_index(preset)): return false
	if data.has("battle_index"):
		if not CoopJourneySnapshot.integer(data.get("room_id"), 0, 127) or not data["battle_index"] is int: return false
		var column: int = int(data["room_id"]) >> 2
		if column >= CoopCampaignRules.column_count(data.get("floor_index", 0)): return false
		if CoopCampaignRules.battle(data.get("floor_index", 0), column, data["battle_index"]) == null: return false
	var entries: Array = data["players"]
	if not CoopLobbyRules.valid_party_size(entries.size()) or entries.size() != room.players.size():
		return false
	var seen: Dictionary = {}
	for value: Variant in entries:
		if not value is Dictionary or typeof(value.get("peer_id")) != TYPE_INT:
			return false
		var id: int = int(value["peer_id"])
		if seen.has(id) or not room.players.has(id):
			return false
		var member: Dictionary = room.players[id]
		if typeof(value.get("character_id")) != TYPE_STRING or typeof(value.get("name")) != TYPE_STRING:
			return false
		if value.get("character_id") != member["character_id"] or value.get("name") != member["name"]:
			return false
		if value.has("loadout") and not _valid_layout(value["loadout"], str(member["character_id"])): return false
		seen[id] = true
	return seen.has(1)


func _valid_layout(value: Variant, character: String) -> bool:
	if not value is Dictionary or value.size() > CoopSkillCatalog.MAX_SLOTS or not CoopSkillRuntime.valid_loadout(value): return false
	if String(value[0]) != String(CoopSkillCatalog.character_loadout(character)[0]): return false
	for slot: int in value:
		if slot == 0: continue
		var source: Resource = CoopSkillCatalog.definition(StringName(value[slot])).source_data()
		if source == null: return false
		var allowed: Array = source.get("allowed_character_ids")
		# 最后两个槽位用于装备提供的额外技能，归属不限制装备授予。
		if slot <= 4 and not allowed.is_empty() and not allowed.has(StringName(character)): return false
	return true


func _start_loading(now_ms: int) -> void:
	phase = Phase.LOADING
	loaded.clear()
	deadline_ms = now_ms + TIMEOUT_MS


func accept_route_loading(data: Dictionary, room: CoopLobbyState, now_ms: int) -> bool:
	if phase != Phase.ROUTE or not valid_payload(data, room) or data["ticket"] != ticket: return false
	if data.get("round", 1) != payload.get("round", 1): return false
	if data.get("qa_preset", 0) != payload.get("qa_preset", 0): return false
	payload = data.duplicate(true)
	_start_loading(now_ms)
	return true


func acknowledge(peer_id: int, batch: int) -> bool:
	if phase != Phase.LOADING or batch != ticket or loaded.has(peer_id):
		return false
	var known: bool = false
	for member: Dictionary in payload.get("players", []):
		known = known or int(member["peer_id"]) == peer_id
	if not known:
		return false
	loaded[peer_id] = true
	return true


func activate(batch: int) -> bool:
	if phase != Phase.LOADING or batch != ticket or loaded.size() != payload.get("players", []).size():
		return false
	phase = Phase.ACTIVE
	deadline_ms = 0
	return true


func is_expired(now_ms: int) -> bool:
	return phase == Phase.LOADING and now_ms >= deadline_ms


## 中止保留批次号，避免上一轮延迟到达的加载回执误开启下一轮。
func cancel() -> void:
	phase = Phase.LOBBY
	payload.clear()
	loaded.clear()
	deadline_ms = 0


func reset() -> void:
	cancel()
	ticket = 0
