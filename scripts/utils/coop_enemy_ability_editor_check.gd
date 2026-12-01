## 原敌人斩击场景真实执行；不启动主游戏、不访问存档。
extends "res://scripts/utils/coop_journey_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var script: GDScript = load("res://scripts/hub/coop_combat_controller.gd")
	_check(script.reload() == OK, "生产控制器编译")
	await _check_slash(false)
	await _check_slash(true)
	resources.clear()
	print("原敌人技能联机检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _enemy_fixture() -> Dictionary:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var original: Node = (load("res://entity/enemy/skeleton.tscn") as PackedScene).instantiate()
	var body: Node = (load("res://scripts/hub/coop_combat_enemy.gd") as Script).new()
	body.call("configure", 0, original.get_node("AnimatedSprite2D").sprite_frames)
	body.position = Vector2(20, 0)
	fixture["viewport"].add_child(body)
	runtime.get("enemies")[0] = body
	runtime.get("targets")[0].body = body
	var config: Node = Node.new()
	var controller: Node = Node.new()
	controller.name = "AbilityController"
	config.add_child(controller)
	var packed: PackedScene = load("res://scenes/ability/skeleton_slash.tscn")
	var ability: Node = _instantiate_editor_scene(packed)
	ability.scene_file_path = packed.resource_path
	ability.set("energy_cost", 0.0)
	ability.set("ai_max_cast_distance", 42.0)
	controller.add_child(ability)
	var executor: Node = (load("res://scripts/hub/coop_enemy_ability_runtime.gd") as Script).new()
	fixture["viewport"].add_child(executor)
	executor.set("scene_instantiator", _instantiate_editor_scene)
	executor.set("play_sounds", false)
	_check(executor.call("configure", runtime, 0, config), "读取原敌人场景内的技能引用")
	fixture["enemy_executor"] = executor
	config.free()
	original.free()
	return fixture


func _check_slash(cancelled: bool) -> void:
	var fixture: Dictionary = _enemy_fixture()
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var executor: Node = fixture["enemy_executor"]
	var player: Node = runtime.get("players")[1]
	player.stats_controller.final_stats["dodge_rate"] = 0.0
	runtime.get("targets")[0].stats_controller.final_stats["crit_chance"] = 0.0
	var before: float = model.players[1]
	var ally_before: float = model.players[22]
	_check(executor.call("try_cast", player), "原骷髅攻击成功启动")
	_check(model.players[1] == before and executor.call("busy"), "前摇期间不提前扣血")
	_check(not executor.call("try_cast", player), "施法途中不能重复执行")
	if cancelled: runtime.get("targets")[0].cancel_active_actions()
	await create_timer(0.65).timeout
	_check(model.players[1] == before if cancelled else model.players[1] < before, "死亡/硬直取消后无延迟伤害" if cancelled else "原0.5秒扇形攻击命中玩家")
	_check(runtime.get("targets")[0].current_health == 100.0, "敌人技能不伤害自己")
	_check(model.players[22] <= ally_before, "合法玩家侧目标参与原扇形查询")
	_check(not executor.call("try_cast", player), "攻击读取原技能冷却")
	_check_not_allowed_damage(executor, runtime, model)
	executor.call("tick", 2.1)
	_check(not runtime.get("targets")[0].is_movement_locked(), "原移动锁定能够正常到期")
	model.close_execution()
	fixture["viewport"].free()


func _check_not_allowed_damage(executor: Node, runtime: Node, model: CoopCombatState) -> void:
	var request: SkillDamageRequest = SkillDamageRequest.create(1.0, [0], ["skill"])
	request.source = runtime.get("targets")[0]
	request.target = runtime.get("players")[1]
	var before: float = model.players[1]
	model.revive_grace[1] = 2.0
	_check(not executor.call("_submit", request) and model.players[1] == before, "原技能不能绕过联机无敌保护")
	model.revive_grace.clear()
	request.target = runtime.get("targets")[0]
	_check(not executor.call("_submit", request), "拒绝攻击敌方同阵营目标")
	request.target = runtime.get("players")[1]
	model.result = "胜利"
	_check(not executor.call("_submit", request) and not executor.call("try_cast", request.target), "战斗结束后不能施法或结算伤害")
	model.result = ""
