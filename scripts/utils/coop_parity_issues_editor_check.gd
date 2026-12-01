## 本轮反馈的独立奖励、刷新权限与音频导入检查；不启动主游戏、不播放音频。
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["res://scripts/autoload/audio_controller.gd", "res://scripts/ui/coop_intermission_view.gd", "res://scripts/ui/coop_bag_panel.gd", "res://scripts/ui/coop_journey_item_card.gd", "res://scripts/hub/coop_departure_panel.gd"]:
		_check((load(path) as GDScript).reload() == OK, "编译：" + path)
	for path: String in ["res://assets/Music/cc0_homestead.mp3", "res://assets/Music/cc0_fairy_lights.mp3"]:
		var stream: AudioStream = load(path) as AudioStream
		_check(stream != null and stream.get_length() > 1.0, "音乐可解码且有有效时长：" + path)
	var scope: Node = Node.new()
	root.add_child(scope)
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	scope.add_child(journey)
	journey.set("resource_cloner", _copy_resource)
	_check(journey.call("configure", [{"peer_id": 1, "character_id": "warrior", "name": "A"}, {"peer_id": 22, "character_id": "warrior", "name": "B"}], 12345), "同角色双人初始化")
	_check_private_rewards(journey)
	scope.free()
	resources.clear()
	print("联机反馈首批修复检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_private_rewards(journey: Node) -> void:
	journey.get("flow").finish_battle(88)
	var first: RefCounted = journey.call("get_member", 1)
	var second: RefCounted = journey.call("get_member", 22)
	first.call("enter_rewards")
	second.call("enter_rewards")
	_check(first.get("reward_random").seed != second.get("reward_random").seed, "同角色玩家仍有独立奖励种子")
	_check(first.get("shop") != second.get("shop") and first.get("random") != second.get("random"), "各自货架与商店随机源独立")
	var peer_rewards: Array = second.get("rewards").duplicate()
	var peer_state: int = second.get("reward_random").state
	var shop_state: int = first.get("random").state
	first.set("level_up_reward_refresh_count", 1)
	var version: int = first.get("version")
	_check(journey.call("act", 1, 88, version, "reward_refresh", 0, -1).is_empty(), "有次数时房主允许刷新本人奖励")
	_check(first.get("level_up_reward_refresh_count") == 0 and first.get("version") == version + 1, "恰好消耗一次刷新并更新版本")
	_check(second.get("rewards") == peer_rewards and second.get("reward_random").state == peer_state, "本人刷新不改变队友奖励与随机状态")
	_check(first.get("random").state == shop_state, "奖励刷新不推进商店随机源")
	_check(not journey.call("act", 1, 88, version, "reward_refresh", 0, -1).is_empty(), "旧版本请求不能重复刷新")
	_check(not journey.call("act", 1, 88, first.get("version"), "reward_refresh", 0, -1).is_empty(), "次数不足时拒绝刷新")
	var data: Dictionary = journey.call("snapshot_for", 1)
	_check(CoopJourneySnapshot.valid(data, [1, 22], 1) and data["reward_refresh_count"] == 0, "快照携带本人刷新次数")
	data["reward_refresh_count"] = -1
	_check(not CoopJourneySnapshot.valid(data, [1, 22], 1), "拒绝非法刷新次数")
	journey.call("act", 1, 88, first.get("version"), "reward", 0, -1)
	first.set("level_up_reward_refresh_count", 1)
	_check(not journey.call("act", 1, 88, first.get("version"), "reward_refresh", 0, -1).is_empty(), "领奖后的等待阶段不能刷新或再次领奖")
