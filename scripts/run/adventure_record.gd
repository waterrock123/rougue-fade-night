@tool
extends RefCounted

## Only completed encounters enter the checkpoint. No scene or entity references.
var seconds := 0.0
var partial := false
var route: Array = []
var battles: Array = []


func visit(floor_index: int, floor_name: String, row: int, column: int, kind: int) -> void:
	var key := "%d:%d:%d" % [floor_index, row, column]
	if not route.is_empty() and route.back().get("key") == key:
		return
	var types := ["未知", "战斗", "宝藏", "营地", "商店", "首领", "事件"]
	route.append({"key": key, "floor": floor_name, "row": row + 1, "column": column + 1,
		"type": types[kind] if kind >= 0 and kind < types.size() else "未知"})


func record(model: BattleStatisticsModel) -> void:
	if model.running or not model.has_record or model.outcome == "中途离开":
		return
	battles.append({"floor": model.context.get("floor", ""), "room": model.context.get("room", ""),
		"result": model.outcome, "seconds": model.elapsed_seconds, "kills": model.player_kills,
		"direct": model.direct_damage, "summon": model.summon_damage, "taken": model.damage_taken,
		"breaks": model.poise_breaks, "fatal": model.fatal_hit, "basic": model.basic_casts,
		"active": model.active_casts})


func totals() -> Dictionary:
	var sums := {"seconds": 0.0, "kills": 0, "direct": 0.0, "summon": 0.0,
		"taken": 0.0, "breaks": 0, "basic": 0, "active": 0}
	for battle: Dictionary in battles:
		for key: String in sums:
			sums[key] += battle.get(key, 0)
	sums["damage"] = sums.direct + sums.summon
	sums["dps"] = sums.damage / sums.seconds if sums.seconds > 0.0 else 0.0
	return sums


func save_data() -> Dictionary:
	return {"seconds": seconds, "partial": partial, "route": route.duplicate(true), "battles": battles.duplicate(true)}


func restore(data: Dictionary) -> void:
	seconds = maxf(0.0, float(data.get("seconds", 0)))
	partial = bool(data.get("partial", true))
	route = data.get("route", []).duplicate(true)
	battles = data.get("battles", []).duplicate(true)
