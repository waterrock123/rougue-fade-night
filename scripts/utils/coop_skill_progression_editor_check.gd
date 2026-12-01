## 新技能接入、原生吟唱、被动隔离及成长奖励的编辑器检查，不启动主场景。
extends "res://scripts/utils/shared_ability_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_progression()
	_check_reordered_fireball()
	_check_passives()
	await _check_channels()
	resources.clear()
	print("联机通用技能与成长检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_progression() -> void:
	var progress: CoopSkillProgression = CoopSkillProgression.new()
	progress.configure("wizard")
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 1234
	var first: Array[String] = progress.options(0, random, 5)
	_check(first.size() == 5 and first.has("passive:002") and first.has("passive:003"), "首轮被动候选及属性保底")
	_check(not first.has("passive:007"), "未持有前置不能直接抽升级技能")
	_check(progress.acquire("passive:002"), "取得初始被动")
	var next: Array[String] = progress.options(3, random, 5)
	_check(next[0] == "passive:007" and next[1] == "passive:008", "升级分支优先出现")
	_check(progress.acquire("passive:007") and progress.passives == ["007"], "升级替换而非叠加旧被动")
	_check(not progress.acquire("passive:008"), "没有前置不能并列取得另一分支")
	_check(progress.acquire("passive:003") and progress.passives.size() == 2, "被动上限两个")
	var active: Array[String] = progress.options(1, random, 5)
	_check(active.has("active:shield_spell") and active.has("active:haste_spell") and not active.has("active:shockwave"), "主动奖励遵守归属和去重")
	_check(progress.acquire("active:shield_spell") and progress.layout()[2] == &"shield_spell", "取得新主动后自动携带")
	_check(not progress.acquire("active:shield_spell"), "不会重复取得主动")
	_check(not progress.acquire("active:shockwave"), "领取接口也拒绝跨角色技能")
	_check(progress.toggle(1) and not progress.layout().has(2), "卸下携带但保留拥有")
	_check(progress.owned.has("shield_spell") and progress.toggle(1), "可重新携带")
	_check(CoopJourneySnapshot.valid_skills(progress.snapshot()), "技能资料快照合法")
	var bad: Dictionary = progress.snapshot()
	bad["equipped"].append("../fake")
	_check(not CoopJourneySnapshot.valid_skills(bad), "拒绝伪造资源路径")
	_check(progress.options(2, random, 5).all(func(key: String) -> bool: return PrimaryStatRewardRules.KEYS.has(key)), "第三轮纯属性奖励")
	var room: CoopLobbyState = CoopLobbyState.new()
	room.add_player(1, "A", "warrior")
	room.add_player(22, "B", "wizard")
	room.set_ready(1, true)
	room.set_ready(22, true)
	var gate: CoopDepartureState = CoopDepartureState.new()
	gate.begin(room, 1, 0)
	gate.payload["players"][1]["loadout"] = progress.layout()
	_check(gate.valid_payload(gate.payload, room), "房主下发新携带表可通过加载屏障")
	gate.payload["players"][1]["loadout"][2] = &"shockwave"
	_check(not gate.valid_payload(gate.payload, room), "携带表拒绝跨角色技能")


func _check_passives() -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var first: Node = runtime.get("players")[1]
	var second: Node = runtime.get("players")[22]
	var script: Script = load("res://scripts/hub/coop_passive_controller.gd")
	var controller: Node = script.new()
	first.add_child(controller)
	var own: float = first.stats_controller.get_stat("strength")
	var other: float = second.stats_controller.get_stat("strength")
	controller.call("rebuild", first, ["002"] as Array[String], _clone)
	_check(first.stats_controller.get_stat("strength") == own + 2, "复用原强健肉体效果")
	_check(second.stats_controller.get_stat("strength") == other, "被动不串到队友")
	controller.call("rebuild", first, ["007"] as Array[String], _clone)
	_check(first.stats_controller.get_stat("strength") == own + 3, "替换时移除原被动加成")
	controller.call("rebuild", first, ["007"] as Array[String], _clone)
	_check(first.stats_controller.get_stat("strength") == own + 3, "重复重建不累计加成")
	first.status_controller.clear_all_statuses()
	controller.call("restore_statuses")
	_check(first.status_controller.has_status(&"armor") and first.stats_controller.get_stat("strength") == own + 3, "清状态后恢复被动护甲但不重复叠加力量")
	first.set("passive_controller", controller)
	fixture["model"].players[1] = 0.0
	first.call("synchronize", 0.0)
	_check(runtime.call("revive_player", 1) and first.status_controller.has_status(&"armor"), "真实救援链路恢复被动护甲")
	_check(first.stats_controller.get_stat("strength") == own + 3, "救援后一级属性不重复增长")
	controller.call("clear")
	_check(first.stats_controller.get_stat("strength") == own, "清理完整撤销属性")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _clone(value: Resource) -> Resource:
	return _executable_value(value.duplicate(true))


func _check_reordered_fireball() -> void:
	var runtime: CoopSkillRuntime = CoopSkillRuntime.new()
	var layouts: Dictionary = {22: {0: &"magic_missiles", 1: &"shield_spell", 3: &"fireball"}}
	runtime.begin([22], layouts)
	var area: CoopAreaSkillState = CoopAreaSkillState.new()
	_check(area.request(22, 3, 1, Vector2.RIGHT, Vector2.ZERO, runtime), "火球移到第四格仍可施放")
	_check(CoopAreaSkillState.valid_snapshot(area.snapshot(), [22], layouts), "火球快照按实际槽位校验，不写死第二格")
	var bad: Dictionary = area.snapshot()
	bad["casts"][22]["slot"] = 1
	_check(not CoopAreaSkillState.valid_snapshot(bad, [22], layouts), "火球不能伪装成其他技能槽")


func _check_channels() -> void:
	for key: StringName in [&"shield_spell", &"haste_spell"]:
		var definition: CoopSkillDefinition = CoopSkillCatalog.definition(key)
		definition.cached_source = _executable_value(definition.source_data())
	var fixture: Dictionary = _fixture()
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	var actor: Node = runtime.get("players")[22]
	for slot: int in [2, 3]:
		model.skills.loadouts[22][slot] = &"shield_spell" if slot == 2 else &"haste_spell"
		model.skills.times(slot)[22] = 0.0
		model.skills.serials(slot)[22] = -1
	model.skills.energy[22] = model.skills.maximum_energy(22)
	_check(model.request_action(22, 2, 1, Vector2.RIGHT, Vector2.ZERO), "同一通用执行器接受护盾术")
	_check(cues.any(func(data: Dictionary) -> bool: return data["skill"] == "shield_spell" and AbilityCueRules.valid(data, [1, 22])), "新技能的表现提示通过通用校验")
	_check(runtime.get("runners").has(22) and actor.is_movement_locked(), "吟唱任务保持执行器存活并锁移动")
	_check(not model.request_action(22, 3, 1, Vector2.RIGHT, Vector2.ZERO), "吟唱时不能插入其他技能")
	_check(not actor.status_controller.has_status(&"shield_spell"), "吟唱结束前不发放增益")
	runtime.get("runners")[22].ability.get_node("Channel").call("_process", 2.1)
	_check(actor.status_controller.has_status(&"shield_spell") and not actor.is_movement_locked(), "原组件结束吟唱并施加护甲")
	_check(model.players[1] == model.player_max_health[1] and not runtime.get("players")[1].status_controller.has_status(&"shield_spell"), "自身增益不影响队友")
	model.skills.energy[22] = model.skills.maximum_energy(22)
	_check(model.request_action(22, 3, 2, Vector2.RIGHT, Vector2.ZERO), "同一执行器切换加速咒场景")
	runtime.get("runners")[22].ability.get_node("Channel").call("_process", 2.1)
	_check(actor.status_controller.has_status(&"haste_spell"), "加速咒原状态生效")
	_check(is_equal_approx(runtime.call("_cooldown", 22, 2, 10.0), 8.0) and is_equal_approx(runtime.call("_cooldown", 22, 0, 10.0), 10.0), "原冷却状态按目标栏位修正，排除普攻")
	actor.status_controller.remove_status(&"haste_spell")
	_check(is_equal_approx(runtime.call("_cooldown", 22, 2, 10.0), 10.0), "状态移除撤销冷却修正")
	var port: Node = actor.get_ability_modifier_port()
	port.call("set_cooldown_modifier", "test", {"target_ability_ids": [&"115"], "target_slot_indices": [0], "cooldown_multiplier": 0.5})
	_check(is_equal_approx(runtime.call("_cooldown", 22, 2, 10.0), 5.0), "按技能ID匹配优先于栏位，与单人一致")
	port.call("clear_cooldown_modifier", "test")
	_check(is_zero_approx(runtime.call("_cooldown", 22, 2, 0.0)), "无冷却技能不被强行添加最小冷却")
	model.skills.times(2)[22] = 0.0
	model.skills.energy[22] = model.skills.maximum_energy(22)
	_check(model.request_action(22, 2, 3, Vector2.RIGHT, Vector2.ZERO), "第二次吟唱可开始")
	actor.cancel_active_actions()
	runtime.get("runners")[22].ability.get_node("Channel").call("_process", 2.1)
	_check(not actor.is_movement_locked(), "动作打断不会残留移动锁")
	await process_frame
	_check(runtime.get("runners").is_empty(), "任务取消后执行器释放")
	model.close_execution()
	fixture["viewport"].free()
