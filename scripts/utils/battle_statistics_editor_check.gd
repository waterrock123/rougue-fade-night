## 统计模型、事件采集、真实扣血入口与UI布局的编辑器隔离检查，不启动游戏、不访问存档。
extends SceneTree

const MODEL_PATH: String = "res://scripts/ui/battle_statistics_model.gd"
const COLLECTOR_PATH: String = "res://scripts/ui/battle_statistics_collector.gd"
const PANEL_PATH: String = "res://scripts/ui/battle_statistics_panel.gd"
var checks: int = 0
var failures: int = 0
var bus_script: GDScript
var actor_script: GDScript
var data_script: GDScript


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_prepare_fixtures()
	_check_model()
	_check_damage_entry()
	_check_collector()
	await _check_panel()
	_check_integration()
	print("战斗统计编辑器检查：%d项，失败%d项；未启动游戏、未访问存档或剪贴板。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _prepare_fixtures() -> void:
	for path: String in [MODEL_PATH, COLLECTOR_PATH, PANEL_PATH, "res://scripts/run/run.gd", "res://scripts/scenes/play_scene.gd"]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and script.reload(true) == OK, "生产脚本可解析：" + path)
	bus_script = _fixture("@tool\nextends Node\nsignal combat_damage_resolved(data: Resource, amount: float)\nsignal enemy_spawned(enemy: Node2D)\nsignal enemy_killed(enemy: Node2D, killer: Node2D)\n")
	bus_script = _fixture(bus_script.source_code + "signal direct_health_lost(actor: Node2D, amount: float, reason: StringName)\nsignal player_health_changed(current: float, maximum: float)\n")
	actor_script = _fixture("@tool\nextends Node2D\nvar ally: bool = false\nvar link: Node2D\nvar stats_controller: Node\nfunc is_player_side() -> bool:\n\treturn ally\nfunc get_summoner() -> Node2D:\n\treturn link\n")
	data_script = _fixture("@tool\nextends Resource\nvar source: Node2D\nvar target: Node2D\nvar final_damage: float = 0.0\nvar is_miss: bool = false\n")


func _model() -> RefCounted:
	return (load(MODEL_PATH) as GDScript).new()


func _check_model() -> void:
	var model: RefCounted = _model()
	_check(model.call("get_report").contains("尚无"), "未开战不显示伪造数据")
	model.call("begin", {"seed": 654321, "character": "测试角色"})
	model.call("advance", 10.0)
	model.call("advance", -1.0)
	model.call("advance", NAN)
	model.call("record_output", 80.0)
	model.call("record_output", 20.0, true)
	model.call("record_output", INF)
	model.call("record_received", 12.0)
	model.call("record_received", -5.0)
	model.call("record_cast", "basic", "基础攻击", true)
	model.call("record_cast", "fire", "火球术", false)
	model.call("record_cast", "fire", "火球术", false)
	model.call("record_enemy_spawn", 11)
	model.call("record_enemy_spawn", 11)
	model.call("record_enemy_spawn", 12)
	model.call("record_enemy_killed", 11, true)
	model.call("record_enemy_killed", 11, true)
	model.call("record_enemy_left", 11)
	model.call("record_enemy_left", 12)
	var data: Dictionary = model.call("get_snapshot")
	_check(data["elapsed"] == 10.0 and data["dps"] == 10.0, "正向有限时间与实际DPS")
	_check(data["direct_damage"] == 80.0 and data["summon_damage"] == 20.0 and data["damage_taken"] == 12.0, "本体/召唤/承伤分开记录")
	_check(data["basic_casts"] == 1 and data["active_casts"] == 2, "普攻与非基础主动分开计数")
	_check(data["spawned"] == 2 and data["killed"] == 1 and data["departed"] == 1 and data["alive"] == 0, "生成/击杀/离场幂等，死亡不重复减在场数")
	data["skills"]["fire"]["count"] = 999
	_check(model.get("skills")["fire"]["count"] == 2, "UI快照不会反写统计模型")
	model.call("finish", "胜利")
	model.call("finish", "中途离开")
	model.call("advance", 10.0)
	model.call("record_output", 999.0)
	_check(model.get("outcome") == "胜利" and model.get("elapsed_seconds") == 10.0 and model.get("direct_damage") == 80.0, "结算后不追加时间/输出或覆盖结果")
	_check(model.call("get_report").contains("654321") and model.call("get_report").contains("火球术：2次"), "可复制带种子与技能明细的文本")
	model.call("begin", {})
	_check(model.get("skills").is_empty() and model.get("enemies").is_empty() and model.get("damage_taken") == 0.0, "下一战清空上一场记录")


func _damage(target: Node2D, source: Node2D, amount: float) -> Resource:
	var data: Resource = data_script.new()
	data.set("target", target)
	data.set("source", source)
	data.set("final_damage", amount)
	return data


## 保留真实apply_damage与通知顺序，只用无视觉夹具替换属性/飘字等外部依赖。
func _damage_actor(bus: Node) -> Node2D:
	var source: String = "@tool\nextends Node2D\nvar stats_bus: Node\nvar is_dead: bool = false\nvar current_health: float = 100.0\nvar stats_controller: Node\nvar invulnerable: bool = false\nsignal damage_receive_prepared(data: Resource)\nsignal damage_taken(data: Resource)\nsignal damage_dealt(data: Resource)\nsignal damage_evaded(data: Resource)\n"
	source += "func _normalize_damage_event(data: Resource) -> Resource:\n\treturn data\nfunc is_invulnerable() -> bool:\n\treturn invulnerable\nfunc _show_damage_taken_effect() -> void:\n\tpass\nfunc show_damage_popup(_data: Resource) -> void:\n\tpass\nfunc _handle_damage_callback(_data: Resource) -> void:\n\tpass\nfunc _die() -> void:\n\tis_dead = true\n"
	source += "var health_loss_blocked: bool = false\nvar locks: int = 0\nvar heal_text_color: Color = Color.GREEN\nfunc add_action_lock(_key: Variant) -> void:\n\tlocks += 1\nfunc get_runtime_max_health() -> float:\n\treturn 100.0\nfunc show_heal_popup(_amount: float, _color: Color) -> void:\n\tpass\n"
	for method: String in ["apply_damage", "_subtract_health_damage", "_notify_damage_applied", "apply_health_loss", "apply_heal"]:
		source += _function_source("res://scripts/entity/entity.gd", method).replace("DamageData", "Resource").replace("EventBus.", "stats_bus.") + "\n"
	var actor: Node2D = _fixture(source).new()
	actor.set("stats_bus", bus)
	return actor


func _check_damage_entry() -> void:
	var bus: Node = bus_script.new()
	var target: Node2D = _damage_actor(bus)
	var amounts: Array[float] = []
	bus.connect("combat_damage_resolved", func(_data: Resource, amount: float) -> void: amounts.append(amount))
	target.call("apply_damage", _damage(target, null, 10.0))
	target.call("apply_damage", _damage(target, null, 999.0))
	_check(amounts == [10.0, 90.0], "实际扣血不统计过量伤害")
	target.set("is_dead", false)
	target.set("current_health", 100.0)
	target.set("invulnerable", true)
	target.call("apply_damage", _damage(target, null, 10.0))
	_check(amounts.size() == 2, "无敌不产生承伤统计")
	target.set("invulnerable", false)
	var nested: Array[bool] = [false]
	target.connect("damage_taken", func(_data: Resource) -> void:
		if not nested[0]:
			nested[0] = true
			target.call("apply_damage", _damage(target, null, 5.0)))
	target.call("apply_damage", _damage(target, null, 10.0))
	_check(amounts.slice(2) == [10.0, 5.0], "受击追加伤害分别记账，不重复外层伤害")
	_check(target.get("current_health") == 85.0, "只读统计没有修改扣血结果")
	target.free()
	bus.free()


func _collector_fixture() -> GDScript:
	var source: String = FileAccess.get_file_as_string(COLLECTOR_PATH)
	source = source.replace("class_name BattleStatisticsCollector", "@tool")
	source = source.replace("AbilityController", "Node").replace("EnemySpawner", "Node")
	source = source.replace("AbilityContext", "RefCounted").replace("DamageData", "Resource")
	source = source.replace("Entity", "Node2D").replace("Ability", "Node").replace("EventBus.", "test_bus.")
	source = source.replace('get_node_or_null("Node")', 'get_node_or_null("AbilityController")')
	return _fixture(source + "\nvar test_bus: Node\n")


func _check_collector() -> void:
	var scene: Node2D = Node2D.new()
	root.add_child(scene)
	var player: Node2D = actor_script.new()
	player.set("ally", true)
	scene.add_child(player)
	var ability_controller: Node = _fixture("@tool\nextends Node\nsignal cast_prepared(context: RefCounted)\n").new()
	ability_controller.name = "AbilityController"
	player.add_child(ability_controller)
	var enemy: Node2D = actor_script.new()
	scene.add_child(enemy)
	enemy.add_to_group("enemy")
	var bus: Node = bus_script.new()
	var collector: Node = _collector_fixture().new()
	var model: RefCounted = _model()
	collector.set("test_bus", bus)
	scene.add_child(collector)
	collector.call("start", model, scene, player, null, {"character": "隔离测试"})
	collector.call("start", model, scene, player, null, {})
	_check(model.get("context").get("character") == "隔离测试", "重复初始化不会重置数据或重复连接")
	bus.emit_signal("enemy_spawned", enemy)
	_check(model.get("enemies").size() == 1, "初次扫描与生成信号不会重复计数")
	bus.emit_signal("combat_damage_resolved", _damage(enemy, player, 10.0), 10.0)
	bus.emit_signal("combat_damage_resolved", _damage(player, null, 7.0), 7.0)
	_check_sources(collector, bus, model, scene, player, enemy)
	_check_casts(ability_controller, model, player)
	collector.call("_process", 2.0)
	paused = true
	collector.call("_process", 3.0)
	paused = false
	_check(model.get("elapsed_seconds") == 2.0, "暂停时不计战斗时间")
	bus.emit_signal("enemy_killed", enemy, player)
	bus.emit_signal("enemy_killed", enemy, player)
	enemy.free()
	_check(model.get("killed_enemies") == 1 and model.call("get_snapshot")["alive"] == 0, "击杀后释放不会重复计数")
	_check(model.get("direct_damage") == 10.0 and model.get("damage_taken") == 7.0, "仅本场玩家的输出和承伤进入模型")
	scene.free()
	_check(not model.get("running") and model.get("outcome") == "中途离开", "直接离场冻结统计")
	_check(bus.get_signal_connection_list("combat_damage_resolved").is_empty() and bus.get_signal_connection_list("enemy_spawned").is_empty(), "切场景解除全局监听，不保留悬挂回调")
	bus.free()


func _check_sources(collector: Node, bus: Node, model: RefCounted, scene: Node2D, player: Node2D, enemy: Node2D) -> void:
	var pet: Node2D = actor_script.new()
	pet.set("link", player)
	scene.add_child(pet)
	bus.emit_signal("combat_damage_resolved", _damage(enemy, pet, 6.0), 6.0)
	var object: Node2D = actor_script.new()
	scene.add_child(object)
	bus.emit_signal("combat_damage_resolved", _damage(object, player, 99.0), 99.0)
	bus.emit_signal("combat_damage_resolved", _damage(enemy, object, 99.0), 99.0)
	var outside: Node2D = actor_script.new()
	root.add_child(outside)
	outside.add_to_group("enemy")
	bus.emit_signal("combat_damage_resolved", _damage(outside, player, 99.0), 99.0)
	bus.emit_signal("enemy_spawned", outside)
	_check(model.get("summon_damage") == 6.0 and model.get("enemies").size() == 1, "召唤物归属正确，排除地图物件和其他战场")
	outside.free()
	pet.set("link", pet)
	_check(not collector.call("_is_owned_summon", pet), "召唤者循环引用安全退出")
	var freed: Node2D = actor_script.new()
	var old_data: Resource = _damage(enemy, freed, 99.0)
	freed.free()
	_check(not collector.call("_is_owned_summon", freed), "已释放的伤害来源不会被强制转换")
	bus.emit_signal("combat_damage_resolved", old_data, 99.0)
	var stale: Node2D = actor_script.new()
	var stale_data: Resource = _damage(stale, player, 99.0)
	stale.free()
	bus.emit_signal("combat_damage_resolved", stale_data, 99.0)
	_check(model.get("direct_damage") == 10.0 and model.get("summon_damage") == 6.0, "释放来源/目标后的旧伤害事件安全忽略")


func _check_casts(controller: Node, model: RefCounted, player: Node2D) -> void:
	var skill_script: GDScript = _fixture("@tool\nextends Node\nvar id: StringName = &\"basic\"\nvar ability_name: String = \"基础攻击\"\n")
	var context_script: GDScript = _fixture("@tool\nextends RefCounted\nvar caster: Node2D\nvar ability: Node\nvar cast_record: Dictionary = {\"is_basic_attack\": true}\n")
	var skill: Node = skill_script.new()
	var context: RefCounted = context_script.new()
	context.set("caster", player)
	context.set("ability", skill)
	controller.emit_signal("cast_prepared", context)
	skill.set("id", &"fire")
	skill.set("ability_name", "火球术")
	context.set("cast_record", {"is_basic_attack": false})
	controller.emit_signal("cast_prepared", context)
	_check(model.get("basic_casts") == 1 and model.get("active_casts") == 1, "付费完成后的施法信号按技能分类统计")
	skill.free()


func _check_panel() -> void:
	var old_size: Vector2i = root.size
	root.size = Vector2i(1920, 1080)
	var packed: PackedScene = load("res://scenes/ui/battle_statistics_panel.tscn")
	var panel: Control = packed.instantiate()
	panel.set_script(_fixture(FileAccess.get_file_as_string(PANEL_PATH).replace("class_name BattleStatisticsPanel", "@tool")))
	var model: RefCounted = _model()
	model.call("begin", {"character": "测试角色", "floor": "冰原 · 霜境", "room": "第1列", "battle": "冰原初遇"})
	for index: int in range(20):
		model.call("record_cast", str(index), "用于检查换行与滚动的长技能名称%d" % index, false)
	panel.call("bind_model", model)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(layer)
	layer.add_child(panel)
	await process_frame
	await process_frame
	var box: Control = panel.get_node("Panel")
	var folded_height: float = box.size.y
	var button: Button = panel.get_node("Panel/Margin/Column/ToggleButton")
	for index: int in range(3):
		button.button_pressed = true
		await process_frame
		await process_frame
		_check(box.get_global_rect().end.x <= 1920.0 and box.get_global_rect().end.y < 1080.0, "展开面板保持在屏幕内")
		button.button_pressed = false
		await process_frame
		await process_frame
		_check(is_equal_approx(box.size.y, folded_height), "反复折叠不残留空白高度")
	_check(panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "全屏根节点不拦截战斗输入")
	_check((panel.get_node("Panel/Margin/Column/Body/SkillsLabel") as RichTextLabel).scroll_active, "技能多时可滚动查看")
	layer.free()
	root.size = old_size


func _check_integration() -> void:
	var run_source: String = FileAccess.get_file_as_string("res://scripts/run/run.gd")
	var play_source: String = FileAccess.get_file_as_string("res://scripts/scenes/play_scene.gd")
	var init := _function_source("res://scripts/run/run.gd", "_initialize_battle_statistics")
	_check(init.contains("not OS.is_debug_build()") and init.find("BattleStatisticsModel.new()") < init.find("not OS.is_debug_build()"), "正式版保留战报统计，仅开发版显示调试面板")
	_check(run_source.find("_prepare_battle_statistics(play_scene)\n\t_replace_current_view(play_scene)") >= 0, "进场前注入共享模型")
	_check(play_source.find("_initialize_battle_statistics()\n\tEventBus.is_battle_active = true") >= 0, "开始事件前绑定，捕获进场效果")
	for method: String in ["_handle_game_over", "_handle_battle_completed", "_handle_battle_end_requested"]:
		_check(_function_source("res://scripts/scenes/play_scene.gd", method).contains("_finish_battle_statistics("), "结算冻结统计：" + method)
	var collector_source: String = FileAccess.get_file_as_string(COLLECTOR_PATH)
	_check(_function_source(COLLECTOR_PATH, "_process").find("get_nodes_in_group") < 0, "没有逐帧扫描敌人")
	_check(collector_source.contains("cast_prepared.connect") and not collector_source.contains("ability_preview_started.connect"), "瞄准/取消/失败施法不计次数")
	_check(not FileAccess.get_file_as_string("res://scripts/autoload/save_manager.gd").contains("battle_statistics_model"), "统计不写入正式存档")


func _function_source(path: String, method: String) -> String:
	var source: String = FileAccess.get_file_as_string(path)
	var start: int = source.find("func " + method + "(")
	_check(start >= 0, "生产函数存在：" + method)
	var end: int = source.find("\nfunc ", start + 1)
	return source.substr(start, end - start if end >= 0 else -1).strip_edges() + "\n"


func _fixture(source: String) -> GDScript:
	var script: GDScript = GDScript.new()
	script.source_code = source
	_check(script.reload() == OK, "隔离脚本解析")
	return script


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[失败] " + message)
