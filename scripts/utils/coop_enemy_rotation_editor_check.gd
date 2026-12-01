## 编辑器隔离验证原敌人多技能调度与原树皮护甲，不启动主游戏或写入存档。
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var script: GDScript = load("res://scripts/hub/coop_enemy_ability_runtime.gd")
	_check(script.reload() == OK, "多技能执行器编译")
	var fixture: Dictionary = _rotation_fixture()
	_check_original_tree(fixture)
	_check_selection(fixture)
	await _check_two_casts(fixture)
	fixture["model"].close_execution()
	fixture["viewport"].free()
	await _check_slash(false)
	await _check_slash(true)
	resources.clear()
	print("联机敌人多技能检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _tree_source() -> Node:
	var scene: PackedScene = load("res://entity/enemy/treepeople.tscn")
	var original: Node = _instantiate_editor_scene(scene)
	var raw: Node = scene.instantiate()
	var controller: Node = original.get_node("AbilityController")
	for child: Node in controller.get_children():
		var config: Node = raw.get_node("AbilityController").get_node(NodePath(child.name))
		var ability: Node = _instantiate_editor_scene(load(config.scene_file_path) as PackedScene)
		ability.scene_file_path = config.scene_file_path
		for key: String in ["cooldown", "energy_cost", "ai_min_cast_distance", "ai_max_cast_distance"]: ability.set(key, config.get(key))
		controller.remove_child(child)
		child.free()
		controller.add_child(ability)
	raw.free()
	return original


func _rotation_fixture(count: int = 2, compact: bool = false) -> Dictionary:
	var fixture: Dictionary = _empty_runtime(count, compact)
	var runtime: Node = fixture["runtime"]
	var original: Node = _tree_source()
	var body: Node = (load("res://scripts/hub/coop_combat_enemy.gd") as Script).new()
	body.call("configure", 0, original.get_node("AnimatedSprite2D").sprite_frames)
	body.call("apply_original_config", original)
	body.position = Vector2(40, 0)
	fixture["viewport"].add_child(body)
	runtime.get("enemies")[0] = body
	_check(runtime.call("add_enemy", 0, body, original), "登记原树人属性")
	var executor: Node = (load("res://scripts/hub/coop_enemy_ability_runtime.gd") as Script).new()
	fixture["viewport"].add_child(executor)
	executor.set("scene_instantiator", _instantiate_editor_scene)
	executor.set("play_sounds", false)
	_check(executor.call("configure", runtime, 0, original), "读取原树人的两个技能")
	original.free()
	fixture["executor"] = executor
	fixture["actor"] = runtime.get("targets")[0]
	fixture["target"] = runtime.get("players")[1]
	return fixture


func _check_original_tree(fixture: Dictionary) -> void:
	var executor: Node = fixture["executor"]
	_check(executor.get("templates").size() == 2, "不再只读取第一个技能")
	_check(executor.get("selection_mode") == 1 and executor.get("fallback_range") == 140.0, "读取原顺序模式和后备距离")
	_check(executor.get("templates")[0].cooldown == 12.0 and executor.get("templates")[1].cooldown == 20.0, "保留敌人场景中的独立冷却覆盖")
	_check(executor.call("_choose", fixture["target"]) == 0, "原顺序从根须开始")
	_check(CoopEnemyCatalog.kind(load("res://entity/enemy/treepeople.tscn")) == 3, "完成根须同步后开放原树人")


func _check_selection(fixture: Dictionary) -> void:
	var executor: Node = fixture["executor"]
	var target: Node = fixture["target"]
	executor.get("cooldown_times")[0] = 5.0
	_check(executor.call("_choose", target) == 1, "首技能冷却中仍可选第二技能")
	executor.get("cooldown_times")[1] = 2.0
	_check(executor.call("_choose", target) == -1, "全部冷却中不施法")
	executor.call("tick", 2.0)
	_check(executor.get("cooldown_times") == [3.0, 0.0], "每个冷却独立推进")
	executor.get("cooldown_times")[0] = 0.0
	executor.set("next_index", 1)
	_check(executor.call("_choose", target) == 1, "顺序模式尊重下一个技能")
	executor.set("selection_mode", 0)
	_check(executor.call("_choose", target) == 0, "首个可用模式维持原优先级")
	executor.get("templates")[0].ai_max_cast_distance = 10.0
	_check(executor.call("_choose", target) == 1, "目标超出首技能距离时选其他技能")
	executor.get("templates")[1].energy_cost = 100000.0
	_check(executor.call("_choose", target) == -1, "每个技能独立检查能量成本")
	executor.get("templates")[0].ai_max_cast_distance = 0.0
	executor.get("templates")[1].energy_cost = 0.0
	executor.set("selection_mode", 2)
	var seen: Dictionary = {}
	seed(919)
	var expected: int = randi()
	seed(919)
	for index: int in range(40): seen[executor.call("_choose", target)] = true
	_check(seen.has(0) and seen.has(1) and seen.size() == 2, "随机模式只选择合法技能且可选中两项")
	_check(randi() == expected, "随机技能选择不污染全局随机源")
	executor.set("selection_mode", 1)
	executor.set("next_index", 0)


func _check_two_casts(fixture: Dictionary) -> void:
	var executor: Node = fixture["executor"]
	var actor: Node = fixture["actor"]
	var target: Node = fixture["target"]
	var baseline: float = actor.stats_controller.get_stat("static_damage_reduction")
	executor.get("cooldown_times")[0] = 100.0
	_check(executor.call("try_cast", target), "原树皮护甲执行成功")
	_check(actor.status_controller.has_status(&"tree_bark_armor") and actor.stats_controller.get_stat("static_damage_reduction") == baseline + 4.0, "原状态资源实际提供四点护甲")
	var expected: float = 20.0 * (1.0 - clampf(actor.stats_controller.get_stat("cooldown_reduction"), 0.0, 0.9))
	_check(executor.get("cooldown_times")[0] == 100.0 and is_equal_approx(executor.get("cooldown_times")[1], expected), "施放第二技能不重置第一技能冷却，且读取真实冷却减免")
	_check(not executor.call("try_cast", target), "不能在原动作锁期间重施法")
	executor.call("tick", 0.4)
	# 第二轮使用同一原护甲图，但保留另一槽独立配置，隔离验证连续施法和状态刷新。
	executor.get("scenes")[0] = load("res://scenes/ability/tree_bark_armor.tscn")
	executor.get("templates")[0].cooldown = 12.0
	executor.get("cooldown_times")[0] = 0.0
	_check(executor.call("try_cast", target), "第二技能冷却中仍能执行另一槽技能")
	_check(executor.get("current_index") == 0 and executor.get("cooldown_times")[1] > 19.0, "执行另一技能不清空已运行的冷却")
	_check(actor.stats_controller.get_stat("static_damage_reduction") == baseline + 4.0, "重复护甲按原状态刷新而非重复叠加")
	executor.call("tick", 0.4)
	executor.get("cooldown_times").fill(0.0)
	var energy: float = actor.current_energy
	var next: int = executor.get("next_index")
	executor.set("scene_instantiator", func(_scene: PackedScene) -> Node: return Node.new())
	_check(not executor.call("try_cast", target), "技能实例化失败会安全拒绝")
	_check(actor.current_energy == energy and executor.get("cooldown_times") == [0.0, 0.0] and executor.get("next_index") == next, "失败不消耗能量、不启动冷却、不推进顺序")
	fixture["model"].result = "胜利"
	_check(not executor.call("try_cast", target), "结算后禁止全部技能")
	actor.status_controller.call("_process", 8.1)
	_check(actor.stats_controller.get_stat("static_damage_reduction") == baseline, "原护甲到期正确撤销")
	await process_frame
