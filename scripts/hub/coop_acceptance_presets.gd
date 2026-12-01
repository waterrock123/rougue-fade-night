## Only local, static checkpoint data is used; peers never submit resource paths.
@tool
class_name CoopAcceptancePresets
extends RefCounted

const SEED: int = 654321
const PRESETS: Dictionary = {
	1: {"title": "菌冠古树", "floor": 0, "path": "res://first_battle_pool/mushroom_tree_boss_battle.tres"},
	2: {"title": "草原末关 → 跨层", "floor": 0, "path": "res://first_battle_pool/grass_battle_pool.tres::Resource_r8pbn"},
	3: {"title": "冰原末关 → 结算", "floor": 1, "path": "res://first_battle_pool/frost_07_boss_guard.tres"},
}


static func allowed(id: Variant) -> bool:
	return id is int and (id == 0 or (OS.is_debug_build() and PRESETS.has(id)))


static func title(id: int) -> String:
	return PRESETS.get(id, {}).get("title", "")


static func floor_index(id: int) -> int:
	return int(PRESETS.get(id, {}).get("floor", 0))


## Prepare a valid path in the actual generated topology without executing skipped rooms.
static func commit_checkpoint(route: CoopRouteState, id: int) -> bool:
	if id == 0 or not allowed(id) or route.floor_index != floor_index(id) or route.step != 0 or route.committed >= 0: return false
	var last: int = CoopCampaignRules.column_count(route.floor_index) - 1
	var pool: Array = CoopCampaignRules.battle_pool(route.floor_index, last)
	var battle_index: int = -1
	for index: int in range(pool.size()):
		var battle: Resource = CoopCampaignRules.battle(route.floor_index, last, index)
		if battle != null and battle.resource_path == PRESETS[id]["path"]:
			battle_index = index
			break
	if battle_index < 0: return false

	var path: Array[int] = []
	var available: Array = route.available
	for column: int in range(last + 1):
		if available.is_empty(): return false
		var row: Dictionary = route.find(int(available.min()))
		if row.is_empty() or row["row"] != column: return false
		path.append(row["id"])
		available = row["next"]
	if not available.is_empty(): return false

	var node: Dictionary = route.find(path.back())
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = SEED
	node["map"] = CoopCampaignRules.map_for(route.floor_index, pool[battle_index], random)
	node["battle"] = battle_index
	node.erase("event")
	for room: int in path:
		for peer: int in route.ids:
			if not route.vote(peer, room, route.step): return false
		if room != path.back() and not route.next(): return false
	return CoopRouteState.valid(route.snapshot(), route.ids)
