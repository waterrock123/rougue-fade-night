## 联机楼层读取单人配置。网络只发送楼层/战斗索引，不允许传资源路径。
@tool
class_name CoopCampaignRules
extends RefCounted

const FLOORS: Array[String] = ["res://custom_resource/run_floor_01.tres", "res://custom_resource/run_floor_02.tres"]
const GRASS_POOL: String = "res://first_battle_pool/grass_battle_pool.tres"
const FLOOR_MAPS: Array = [["grass_test", "grass_wall", "grass_corridor"], ["frost_open", "frost_cover"]]


static func floor_config(index: int) -> Resource:
	return load(FLOORS[index]) as Resource if index >= 0 and index < FLOORS.size() else null


static func column_count(index: int) -> int:
	var config: Resource = floor_config(index)
	return int(config.get("column_count")) if config != null else 0


static func floor_name(index: int) -> String:
	var config: Resource = floor_config(index)
	return str(config.get("display_name")) if config != null else ""


static func battle_pool(floor_index: int, column: int) -> Array:
	var config: Resource = floor_config(floor_index)
	if config == null: return []
	var columns: Array = config.get("column_battle_pools")
	var pool: Resource = columns[column] if column >= 0 and column < columns.size() else null
	if pool == null: pool = config.get("battle_pool") as Resource
	if pool == null and floor_index == 0: pool = load(GRASS_POOL) as Resource
	return pool.get("pool") if pool != null else []


static func tier(floor_index: int, column: int) -> int:
	if column == column_count(floor_index) - 1: return 3
	var tiers: Array = floor_config(floor_index).get("normal_battle_tiers")
	return int(tiers[mini(column, tiers.size() - 1)]) if not tiers.is_empty() else 0


static func pick_battle(floor_index: int, column: int, random: RandomNumberGenerator) -> int:
	var pool: Array = battle_pool(floor_index, column)
	var total: float = 0.0
	var wanted: int = tier(floor_index, column)
	for battle: Resource in pool:
		if battle != null and int(battle.get("battle_tier")) == wanted: total += maxf(float(battle.get("weight")), 0.0)
	var roll: float = random.randf() * total
	for index: int in range(pool.size()):
		var battle: Resource = pool[index]
		if battle == null or int(battle.get("battle_tier")) != wanted: continue
		roll -= maxf(float(battle.get("weight")), 0.0)
		if roll < 0.0: return index
	return -1


static func battle(floor_index: int, column: int, index: int) -> Resource:
	var pool: Array = battle_pool(floor_index, column)
	if index < 0 or index >= pool.size(): return null
	var result: Resource = pool[index]
	return result if result != null and int(result.get("battle_tier")) == tier(floor_index, column) else null


static func map_for(floor_index: int, battle_data: Resource, random: RandomNumberGenerator) -> String:
	var path: String = str(battle_data.get("battle_map_template_path")) if battle_data != null else ""
	for key: String in CoopRouteState.MAPS:
		if CoopRouteState.MAPS[key] == path: return key
	var maps: Array = FLOOR_MAPS[floor_index]
	return str(maps[random.randi_range(0, maps.size() - 1)])
