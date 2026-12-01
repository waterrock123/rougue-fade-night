## 验证真实战斗数据进入奖励/商店的全员一致性；编辑器隔离测试，不启动主游戏、不写存档。
extends "res://scripts/utils/coop_boss_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check((load("res://scripts/hub/coop_journey.gd") as GDScript).reload() == OK, "结算脚本编译")
	for count: int in [2, 4]:
		var fixture: Dictionary = _settlement_fixture(count)
		_check_rejections(fixture)
		_check_handoff(fixture)
		fixture["model"].close_execution()
		fixture["viewport"].free()
	_check_freed_actor()
	resources.clear()
	print("联机全员战后交接检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _settlement_fixture(count: int) -> Dictionary:
	var fixture: Dictionary = _empty_runtime(count)
	var journey: Node = (load("res://scripts/hub/coop_journey.gd") as Script).new()
	fixture["viewport"].add_child(journey)
	journey.set("resource_cloner", _copy_resource)
	var roster: Array = []
	for id: int in fixture["model"].players:
		roster.append({"peer_id": id, "character_id": "wizard" if id == 22 else "warrior", "name": "队员%d" % id})
	_check(journey.call("configure", roster, 4321), "建立%d人独立局内资料" % count)
	fixture["journey"] = journey
	return fixture


func _assert_unchanged(fixture: Dictionary, text: String) -> void:
	var journey: Node = fixture["journey"]
	_check(not journey.call("finish_battle", 1, fixture["runtime"]), text)
	_check(not journey.get("flow").in_rest and journey.get("flow").battle_ticket == 0, "失败不能先消耗结算票据或切换阶段")
	for member: RefCounted in journey.get("members").values():
		_check(member.get("rewards").is_empty() and member.get("version") == 1 and member.get("rest_count") == 0, "失败不能给部分玩家发奖励或改变版本")


func _check_rejections(fixture: Dictionary) -> void:
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	_assert_unchanged(fixture, "未胜利不能结算")
	model.result = "胜利"
	var saved: Variant = runtime.get("consumables")[22]
	runtime.get("consumables").erase(22)
	_assert_unchanged(fixture, "缺少队友消耗品资料时整体拒绝")
	runtime.get("consumables")[22] = saved
	var owner: Variant = saved.entity
	saved.entity = runtime.get("players")[1]
	_assert_unchanged(fixture, "消耗品绑定了其他玩家时拒绝，防止装备串线")
	saved.entity = owner
	var health: float = runtime.get("players")[22].current_health
	runtime.get("players")[22].current_health = NAN
	_assert_unchanged(fixture, "非有限资源拒绝结算")
	runtime.get("players")[22].current_health = health
	model.players[22] = NAN
	_assert_unchanged(fixture, "模型内非法生命值不能进入奖励")
	model.players[22] = health


func _check_handoff(fixture: Dictionary) -> void:
	var journey: Node = fixture["journey"]
	var runtime: Node = fixture["runtime"]
	var ids: Array = fixture["model"].players.keys()
	runtime.get("players")[22].current_health = 0.0
	fixture["model"].players[22] = 0.0
	_check(journey.call("finish_battle", 1, runtime), "全员数据完整后，同票据可重试成功；倒地队友也能结算")
	_check(not journey.call("finish_battle", 1, runtime), "拒绝重复胜利结算")
	_check(journey.call("get_member", 22).health > 0.0, "倒地队友按原规则恢复生命")
	for index: int in range(ids.size()):
		var id: int = ids[index]
		var member: RefCounted = journey.call("get_member", id)
		_check(member.get("rewards").size() == 5, "每人获得独立五选一奖励")
		_check(journey.call("act", id, 1, member.get("version"), "reward", 0, -1) == "", "各自选择奖励")
		if index < ids.size() - 1:
			_check(journey.get("flow").phases[id] == "waiting" and not journey.get("flow").can_edit(id), "先选完的人只等待，不提前打开商店")
	for id: int in ids:
		var member: RefCounted = journey.call("get_member", id)
		_check(journey.get("flow").phases[id] == "rest", "全员选完同步进入独立商店")
		_check(journey.call("act", id, 1, member.get("version"), "ready", 1, -1) == "", "各自结束修整")
	_check(journey.call("advance"), "全员完成后离开修整期")
	for id: int in ids: _check(journey.call("get_member", id).gold == 0, "离开修整期按原规则清空金币")
	_check(not journey.call("finish_battle", 1, runtime), "跨阶段旧战斗票据不能重新领奖")


func _check_freed_actor() -> void:
	var fixture: Dictionary = _settlement_fixture(2)
	fixture["model"].result = "胜利"
	fixture["runtime"].get("players")[22].free()
	_assert_unchanged(fixture, "已释放实体先检查有效性，不强制转换已释放对象")
	fixture["runtime"].get("players").erase(22)
	fixture["model"].close_execution()
	fixture["viewport"].free()
