## 只在编辑器检查原资源、房主实际冷却和同步，不启动游戏、不访问玩家存档。
extends "res://scripts/utils/shared_ability_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for key: String in ["warrior", "scount", "wizard"]: _check_character(key)
	var invalid: CoopSkillDefinition = CoopSkillDefinition.new()
	invalid.cooldown_character_id = "missing_character"
	_check(is_nan(invalid.cooldown_seconds()), "缺失来源不能退回旧冷却")
	_check_cast_modifiers()
	resources.clear()
	print("联机冷却来源编辑器检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_character(key: String) -> void:
	var character: Resource = CoopLobbyRules.get_character(key)
	var entry: Resource = character.get("start_skill")
	var data: Resource = entry.get("skill_data")
	var duration: float = float(data.get("base_cooldown"))
	var layout: Dictionary = CoopSkillCatalog.character_loadout(key)
	var definition: CoopSkillDefinition = CoopSkillCatalog.definition(layout[0])
	_check(is_equal_approx(definition.cooldown_seconds(), duration), key + "普攻与实际开局技能相同")
	var runtime: CoopSkillRuntime = CoopSkillRuntime.new()
	runtime.begin([1, 22], {1: layout, 22: layout})
	runtime.cooldown_reduction[1] = 0.1
	_check(runtime.enqueue(1, 0, 1, Vector2.RIGHT, Vector2.ZERO) and not runtime.consume(1, 0).is_empty(), key + "实际消费普攻输入")
	_check(is_equal_approx(runtime.times(0)[1], duration * 0.9), key + "减冷却仅计算一次")
	_check(is_zero_approx(runtime.times(0)[22]), key + "不改变队友冷却")
	runtime.tick(duration * 0.4)
	_check(is_equal_approx(runtime.times(0)[1], duration * 0.5), key + "真实时间只扣除一次")
	_check(runtime.consume(1, 0).is_empty(), key + "未结束不能提前续放")
	_check(CoopSkillRuntime.valid_snapshot(runtime.snapshot(), [1, 22], {1: layout, 22: layout}), key + "新冷却快照合法")
	runtime.tick(duration)
	_check(runtime.enqueue(1, 0, 2, Vector2.RIGHT, Vector2.ZERO) and not runtime.consume(1, 0).is_empty(), key + "冷却结束可再释放")


func _check_cast_modifiers() -> void:
	# 延用真实状态和吟唱检查，保证加速咒不错误影响普攻、状态移除后恢复原冷却。
	var script: Script = load("res://scripts/hub/coop_ability_modifier_port.gd")
	var port: Node = script.new()
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1], {1: {0: &"magic_missiles", 1: &"haste_spell"}})
	port.set("model", model)
	port.set("peer_id", 1)
	port.call("set_cooldown_modifier", "haste", {"excluded_slot_indices": [0], "cooldown_multiplier": 0.8})
	_check(is_equal_approx(port.call("cooldown", 0, 0.65), 0.65), "加速咒不缩短基础攻击")
	_check(is_equal_approx(port.call("cooldown", 1, 8.0), 6.4), "主动冷却正常应用一次状态倍率")
	port.call("clear_cooldown_modifier", "haste")
	_check(is_equal_approx(port.call("cooldown", 1, 8.0), 8.0), "移除状态撤销修正")
	port.free()
