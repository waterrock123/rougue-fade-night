## 真实伤害到表现通道专项：不重复结算、不启动主游戏、不调用全局飘字/声音。
extends "res://scripts/utils/coop_manifest_lookup_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["res://scripts/hub/coop_damage_feedback_state.gd", "res://scripts/hub/coop_authority_entity.gd", "res://scripts/hub/coop_shared_ability_runtime.gd", "res://scripts/hub/coop_combat_controller.gd", "res://scripts/ui/coop_damage_feedback_presenter.gd", "res://scripts/autoload/float_text.gd"]:
		_check((load(path) as GDScript).reload() == OK, "生产编译：" + path)
	_check_feedback_packets()
	_check_feedback_presenter()
	_check_heal_packets()
	_check_heal_presenter()
	await _check_native_popup_parent()
	await _check_actual_feedback()
	_check_actual_healing()
	_check_healing_consumable()
	_check(checks >= 65, "完整执行伤害与治疗表现专项，不以脚本中断作为通过")
	resources.clear()
	print("联机伤害与治疗反馈检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_feedback_packets() -> void:
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	for index: int in range(70): state.record(1, Vector2.ZERO, "5", Color.WHITE, true)
	_check(state.rows.size() == 64 and CoopDamageFeedbackState.valid(state.snapshot(), [1, 22], [0]), "64条表现上限且满额包合法")
	state.tick(0.51)
	_check(state.rows.is_empty(), "反馈有界过期")
	state.record(-1, Vector2.ZERO, "miss", Color(0.65, 0.85, 1), false)
	_check(state.rows[0]["id"] == 65 and CoopDamageFeedbackState.valid(state.snapshot(), [1, 22], [0]), "配额复用不重置序号且支持敌方miss")
	var bad: Array = state.snapshot()
	bad[0]["flash"] = true
	_check(not CoopDamageFeedbackState.valid(bad, [1, 22], [0]), "miss不能伪造受击闪白")
	bad = state.snapshot()
	bad[0]["target"] = -2
	_check(not CoopDamageFeedbackState.valid(bad, [1, 22], [0]), "不能引用未登记实体")
	bad = state.snapshot()
	bad[0]["text"] = "res://arbitrary.gd"
	_check(not CoopDamageFeedbackState.valid(bad, [1, 22], [0]), "反馈不接受任意文本或资源路径")
	for time: float in [0.0, 0.025, 0.1, 0.125]: _check(CoopDamageFeedbackState.flash_on(time), "两次短闪的亮相位")
	for time: float in [0.055, 0.075, 0.155, 0.2]: _check(not CoopDamageFeedbackState.flash_on(time), "短闪的暗相位与结束清理")


func _check_feedback_presenter() -> void:
	var world: Node2D = Node2D.new()
	root.add_child(world)
	var script: GDScript = GDScript.new()
	script.source_code = "extends Node2D\nvar animated_sprite: AnimatedSprite2D\nvar downed: bool = false\n"
	_check(script.reload() == OK, "隔离玩家视觉载体可编译")
	var avatars: Dictionary = {}
	for id: int in [1, 22]:
		var actor: Node2D = script.new()
		var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
		actor.set("animated_sprite", sprite)
		actor.add_child(sprite)
		world.add_child(actor)
		avatars[id] = actor
	var presenter: Node = (load("res://scripts/ui/coop_damage_feedback_presenter.gd") as Script).new()
	world.add_child(presenter)
	presenter.call("configure", world, avatars)
	_check(avatars[1].animated_sprite.material != avatars[22].animated_sprite.material, "各玩家复制原材质，不串闪白")
	var received: Array = []
	presenter.set("popup_receiver", func(text: String, _point: Vector2, color: Color) -> void: received.append([text, color]))
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(1, Vector2.ZERO, "30", Color.YELLOW, true)
	presenter.call("push", state.snapshot(), [0])
	presenter.call("push", state.snapshot(), [0])
	presenter.call("push", [], [0])
	presenter.call("push", state.snapshot(), [0])
	_check(received == [["30", Color.YELLOW]], "黄色暴击数字按权威颜色显示且旧快照不重放")
	presenter.call("_process", 0.025)
	_check(avatars[1].animated_sprite.material.get_shader_parameter("is_hurt") == true and avatars[22].animated_sprite.material.get_shader_parameter("is_hurt") == false, "只有受击者闪白")
	presenter.call("_process", 0.2)
	_check(avatars[1].animated_sprite.material.get_shader_parameter("is_hurt") == false, "闪白结束关闭shader参数")
	_check_player_heal_presentation(presenter, state, avatars, received)
	state.tick(0.4)
	state.record(22, Vector2.ZERO, "miss", Color.WHITE, false)
	state.rows.back()["elapsed"] = 0.4
	presenter.call("push", state.snapshot(), [0])
	_check(received.size() == 1, "过期表现不补播")
	state.record(22, Vector2.ZERO, "4", Color.WHITE, true)
	presenter.call("push", state.snapshot(), [0])
	avatars[22].animated_sprite.free()
	presenter.call("_process", 0.01)
	_check(presenter.get("flashes").size() <= 1, "视觉子节点提前释放时不转换已释放对象")
	world.free()


func _check_actual_feedback() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	_flight(fixture)
	var source: Node = runtime.get("targets")[0]
	source.stats_controller.final_stats["crit_chance"] = 0.0
	var before: float = model.players[1]
	runtime.call("submit_hit", false, 0, 1, 5.0, &"enemy_melee", 0.0)
	var rows: Array = runtime.get("damage_feedback").snapshot()
	_check(model.players[1] < before and rows.size() == 1 and rows[0]["target"] == 1, "实际伤害只扣一次且生成一次玩家反馈")
	var first: float = model.players[1]
	runtime.get("players")[1].stats_controller.final_stats["dodge_rate"] = 1.0
	runtime.call("submit_hit", false, 0, 1, 5.0, &"enemy_melee", 0.0)
	rows = runtime.get("damage_feedback").snapshot()
	_check(model.players[1] == first and rows.size() == 2 and rows[1]["text"] == "miss" and not rows[1]["flash"], "真实闪避只显示miss，不掉血也不闪白")
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	var packet: Dictionary = controller.call("_snapshot")
	_check(CoopCombatState.valid_snapshot(packet, model.players.keys(), model.expected_loadouts), "完整生产快照包含合法反馈")
	packet["damage_feedback"][0]["target"] = 999
	_check(not CoopCombatState.valid_snapshot(packet, model.players.keys(), model.expected_loadouts), "完整协议拒绝陌生反馈目标")
	controller.free()
	model.close_execution()
	fixture["viewport"].free()


func _check_native_popup_parent() -> void:
	var helper: Node = (load("res://scripts/autoload/float_text.gd") as Script).new()
	root.add_child(helper)
	var viewport: SubViewport = SubViewport.new()
	viewport.world_2d = World2D.new()
	root.add_child(viewport)
	var world: Node2D = Node2D.new()
	viewport.add_child(world)
	helper.call("show_damage_text", "7", Vector2(40, 20), Color.WHITE, world)
	_check(world.get_child_count() == 1 and helper.get_child_count() == 0, "复用原FloatText时，数字进入战斗视口而不是全局主视口")
	var label: Label = world.get_child(0)
	_check(label.scale == Vector2(0.15, 0.15) and label.label_settings.font_size == 100 and label.label_settings.font == helper.get("damage_font"), "字体、描边与缩放沿用原伤害数字样式")
	helper.call("show_damage_text", "+6", Vector2(60, 30), Color(0.55, 1, 0.62), world)
	var heal_label: Label = world.get_child(1)
	_check(heal_label.text == "+6" and heal_label.label_settings.font_color == Color(0.55, 1, 0.62) and heal_label.get_parent() == world, "治疗数字复用原生FloatText字体和战斗视口，显示绿色实际量")
	viewport.free()
	helper.free()
	await process_frame


func _check_player_heal_presentation(presenter: Node, state: CoopDamageFeedbackState, avatars: Dictionary, received: Array) -> void:
	state.record(1, Vector2.ZERO, "+2", Color.GREEN, false, "heal")
	presenter.call("push", state.snapshot(), [0])
	presenter.call("_process", 0.025)
	_check(received.back() == ["+2", Color.GREEN] and presenter.get("flashes").is_empty(), "玩家治疗显示数字且不启动受击闪白")
	_check(avatars[1].animated_sprite.material.get_shader_parameter("is_hurt") == false, "治疗不改变已结束的玩家受击材质")
	# 保持旧用例对伤害数量的断言，仅移除测试观察值，不回退生产序号。
	received.pop_back()


func _check_heal_packets() -> void:
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(22, Vector2(7, 9), "+5", Color(0.55, 1, 0.62), false, "heal")
	_check(CoopDamageFeedbackState.valid(state.snapshot(), [1, 22], [0]), "治疗分类与正数前缀合法")
	for values: Array in [["heal", "+5", true], ["heal", "5", false], ["heal", "+-5", false], ["heal", "miss", false], ["damage", "+5", false], ["energy", "+5", false], ["heal", "+res://a", false]]:
		var bad: Array = state.snapshot()
		bad[0]["kind"] = values[0]
		bad[0]["text"] = values[1]
		bad[0]["flash"] = values[2]
		_check(not CoopDamageFeedbackState.valid(bad, [1, 22], [0]), "拒绝错误治疗类别/数字/闪白：%s" % str(values))
	var missing: Array = state.snapshot()
	missing[0].erase("kind")
	_check(not CoopDamageFeedbackState.valid(missing, [1, 22], [0]), "新协议拒绝缺少反馈类别的旧包")
	state.record(-1, Vector2.ZERO, "+3", Color.GREEN, false, "heal")
	_check(CoopDamageFeedbackState.valid(state.snapshot(), [1, 22], [0]), "同一通道支持登记过的敌方治疗表现")


func _check_heal_presenter() -> void:
	var world: Node2D = Node2D.new()
	root.add_child(world)
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(-1, Vector2(40, 20), "+5", Color(0.55, 1, 0.62), false, "heal")
	for peer: int in range(4):
		var presenter: Node = (load("res://scripts/ui/coop_damage_feedback_presenter.gd") as Script).new()
		world.add_child(presenter)
		presenter.call("configure", world, {})
		var received: Array = []
		presenter.set("popup_receiver", func(text: String, point: Vector2, color: Color) -> void: received.append([text, point, color]))
		presenter.call("push", state.snapshot(), [0])
		presenter.call("push", [], [0])
		presenter.call("push", state.snapshot(), [0])
		_check(received == [["+5", Vector2(40, 20), Color(0.55, 1, 0.62)]], "第%d个显示端只展示一次权威绿色治疗数字" % peer)
		_check(presenter.get("flashes").is_empty(), "治疗显示端不创建受击闪白")
		state.rows[0]["elapsed"] = 0.4
		state.rows[0]["id"] += 1
		presenter.call("push", state.snapshot(), [0])
		_check(received.size() == 1, "延迟到达的治疗不补播")
		state.rows[0]["elapsed"] = 0.0
		presenter.free()
	world.free()


func _check_actual_healing() -> void:
	var fixture: Dictionary = _ranged_fixture(0, 4, true)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var peers: Array = runtime.get("players").keys()
	for id: int in peers:
		var actor: Node = runtime.get("players")[id]
		var cap: float = actor.call("get_runtime_max_health")
		actor.call("synchronize", cap - 6.0)
		runtime.call("_refresh_player_resources", id)
		_check(actor.call("apply_heal", 5.0) == 5.0 and model.players[id] == cap - 1.0, "各玩家统一治疗只结算实际恢复量")
		_check(actor.call("apply_heal", 20.0) == 1.0 and model.players[id] == cap, "过量治疗按剩余血量截断")
	var rows: Array = runtime.get("damage_feedback").snapshot()
	_check(rows.size() == 8 and CoopDamageFeedbackState.valid(rows, peers, [0]), "四名玩家的治疗事件均归属正确且协议有效")
	for index: int in range(rows.size()):
		_check(rows[index]["text"] == ("+5" if index % 2 == 0 else "+1") and rows[index]["target"] == peers[floori(index * 0.5)] and rows[index]["kind"] == "heal" and not rows[index]["flash"], "实际量与归属进入纯治疗反馈，不闪白")
	var actor: Node = runtime.get("players")[1]
	_check(actor.call("apply_heal", 10.0) == 0.0 and runtime.get("damage_feedback").rows.size() == 8, "满血不生成治疗数字")
	actor.call("synchronize", actor.call("get_runtime_max_health") - 10.0)
	_check(actor.call("apply_heal", 2.0, false) == 2.0 and runtime.get("damage_feedback").rows.size() == 8, "关闭飘字不影响治疗数值")
	actor.stats_controller.final_stats["healing_received_multiplier"] = 2.0
	_check(actor.call("apply_heal", 2.0, true, Color.CYAN) == 4.0 and runtime.get("damage_feedback").rows.back()["text"] == "+4" and runtime.get("damage_feedback").rows.back()["color"] == Color.CYAN, "原生治疗倍率与自定义颜色保留")
	_check(actor.call("apply_heal", -1.0) == 0.0 and actor.call("apply_heal", 0.0) == 0.0, "非正治疗不会生成伪恢复")
	actor.is_dead = true
	_check(actor.call("apply_heal", 1.0) == 0.0 and runtime.get("damage_feedback").rows.size() == 9, "死亡不治疗也不生成数字")
	model.close_execution()
	runtime.call("_exit_tree")
	_check(not actor.heal_feedback_receiver.is_valid(), "退出前断开治疗回调，避免跨场景残留")
	fixture["viewport"].free()


func _check_healing_consumable() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var actor: Node = runtime.get("players")[1]
	var cap: float = actor.call("get_runtime_max_health")
	actor.call("synchronize", cap - 6.0)
	runtime.call("_refresh_player_resources", 1)
	var inventory: RefCounted = runtime.get("consumables")[1]
	var slot: Resource = (load("res://scripts/package_system/slot.gd") as Script).new()
	slot.item = _executable_value(load("res://relics/level_5/128_压缩菊花茶.tres"))
	inventory.equipment.equip_slots.clear()
	inventory.equipment.equip_slots.append(slot)
	var revision: int = inventory.revision
	_check(inventory.call("try_use", 0, revision)["ok"], "使用真实原生治疗消耗品成功")
	var rows: Array = runtime.get("damage_feedback").snapshot()
	_check(model.players[1] == cap and rows.size() == 1 and rows[0]["text"] == "+6", "真实消耗品从统一治疗入口显示实际恢复6点，不显示请求20点")
	_check(not inventory.call("try_use", 0, revision)["ok"] and runtime.get("damage_feedback").rows.size() == 1, "重放使用请求不回血、不重复飘字")
	_check(model.players[22] == model.player_max_health[22], "使用药品不改变队友血量")
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	_check(CoopCombatState.valid_snapshot(controller.call("_snapshot"), model.players.keys(), model.expected_loadouts), "含治疗反馈的完整生产快照通过校验")
	controller.free()
	model.close_execution()
	fixture["viewport"].free()
