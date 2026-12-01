## 复用单人防交叉拓扑，只生成当前联机支持的战斗节点；不调用全局随机或事件脚本。
class_name CoopRouteBuilder
extends RefCounted

const EVENTS: CoopPublicEventConfig = preload("res://custom_resource/coop_public_event.tres")


static func build(seed_value: int, floor_index: int = 0) -> Array[Dictionary]:
	if CoopCampaignRules.floor_config(floor_index) == null: return []
	var script: Script = load("res://scenes/map/map_generator.gd")
	var generator: Node = script.new()
	generator.call("configure_floor", CoopCampaignRules.floor_config(floor_index))
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = seed_value ^ (floor_index * 104729)
	var floors: Array = generator.call("generate_combat_route", random)
	var result: Array[Dictionary] = []
	var event_random: RandomNumberGenerator = RandomNumberGenerator.new()
	event_random.seed = seed_value ^ (floor_index * 104729) ^ 53291
	for floor_rooms: Array in floors:
		for room: Room in floor_rooms:
			var links: Array[int] = []
			for next_room: Room in room.next_rooms: links.append(next_room.row * 4 + next_room.column)
			var battle_index: int = CoopCampaignRules.pick_battle(floor_index, room.row, random)
			var battle: Resource = CoopCampaignRules.battle(floor_index, room.row, battle_index)
			result.append({"id": room.row * 4 + room.column, "row": room.row, "column": room.column, "position": room.position, "next": links,
				"map": CoopCampaignRules.map_for(floor_index, battle, random), "battle": battle_index, "boss": room.row == floors.size() - 1})
			if EVENTS.enabled and room.row > 0 and room.row < floors.size() - 1 and event_random.randf() < EVENTS.room_chance:
				result.back()["event"] = CoopPublicEventState.KEY
	generator.free()
	return result
