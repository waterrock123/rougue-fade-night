## 编辑器隔离检查：真实资源、消耗品库存、同步边界和完整HUD，不启动主场景。
extends "res://scripts/utils/shared_ability_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_resources_and_recovery()
	_check_consumable_isolation()
	_check_native_damage_submission()
	_check_consumable_request_gate()
	_check_network_boundaries()
	await _check_hud_layout()
	resources.clear()
	print("联机体验一致性编辑器检查：%d项，失败%d项；未启动游戏。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_resources_and_recovery() -> void:
	var fixture: Dictionary = _fixture()
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	_check(model.player_max_health[1] == 70.0 and model.player_max_health[22] == 20.0, "真实体质派生生命上限未生效")
	_check(model.skills.maximum_energy(1) == 19.0 and model.skills.maximum_energy(22) == 54.0, "真实智力派生能量上限未生效")
	_check(model.skills.cooldown_reduction[1] > 0.0, "真实属性冷却缩减缺失")
	model.skills.energy[1] = 0.0
	model.skills.energy[22] = 0.0
	model.regenerate_energy(0.5)
	_check(model.skills.energy[1] == 0.0 and model.skills.energy[22] == 0.0, "错误沿用0.5秒快速回能")
	model.regenerate_energy(4.5)
	_check(model.skills.energy[1] == 8.0 and model.skills.energy[22] == 18.0, "没有按共享5秒周期恢复各自真实属性能量")
	_check(runtime.get("players")[1].current_energy == 8.0, "房主真实实体能量与模型脱节")
	var client: CoopSkillRuntime = CoopSkillRuntime.new()
	client.begin([1, 22], model.expected_loadouts)
	_check(client.apply_snapshot(model.skill_snapshot()) and client.maximum_energy(22) == 54.0, "客户端没有同步真实能量上限")
	model.close_execution()
	fixture["viewport"].free()


func _potion() -> Resource:
	return _executable_value(load("res://relics/level_2/097_法力药水.tres")) as Resource


func _equipment_with(relic: Resource) -> Resource:
	var script: Script = load("res://scripts/package_system/equipment.gd") as Script
	var equipment: Resource = script.new()
	var slot_script: Script = load("res://scripts/package_system/slot.gd") as Script
	var slot: Resource = slot_script.new()
	slot.item = relic
	equipment.equip_slots.append(slot)
	return equipment


func _check_consumable_isolation() -> void:
	var fixture: Dictionary = _fixture()
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	var inventory: RefCounted = runtime.get("consumables")[1]
	var potion: Resource = _potion()
	var equipment: Resource = _equipment_with(potion)
	inventory.call("configure", runtime.get("players")[1], equipment, true)
	inventory.set("equipment", _executable_value(inventory.get("equipment")))
	model.skills.energy[1] = 0.0
	model.skills.energy[22] = 0.0
	runtime.call("synchronize")
	var revision: int = inventory.get("revision")
	var result: Dictionary = runtime.call("use_consumable", 1, 0, revision, Vector2.ZERO)
	_check(result.get("ok", false), "真实法力药水效果未执行")
	_check(model.skills.energy[1] == 9.5 and model.skills.energy[22] == 0.0, "药水未按各自真实上限恢复或污染队友")
	_check(equipment.equip_slots[0].item != null and inventory.get("equipment").equip_slots[0].item == null, "物品未独立复制或未实际扣除")
	_check(not runtime.call("use_consumable", 1, 0, revision, Vector2.ZERO).get("ok", false), "陈旧物品请求被重复执行")
	var snapshot: Dictionary = runtime.call("consumable_snapshot")
	_check(CoopConsumableSnapshot.valid(snapshot[1]) and CoopConsumableSnapshot.valid(snapshot[22]), "真实消耗品快照不能通过协议校验")
	model.close_execution()
	_check(not runtime.call("use_consumable", 1, 0, inventory.get("revision"), Vector2.ZERO).get("ok", false), "已结束作用域仍能使用物品")
	fixture["viewport"].free()


func _check_network_boundaries() -> void:
	var valid: Dictionary = {"revision": 1, "slots": [], "statuses": [], "active": true}
	_check(CoopConsumableSnapshot.valid(valid), "空装备快照不合法")
	for value: Variant in [NAN, -1, "1", Resource.new()]:
		var bad: Dictionary = valid.duplicate(true)
		bad["revision"] = value
		_check(not CoopConsumableSnapshot.valid(bad), "非法物品版本未拒绝")
	var runtime: CoopSkillRuntime = CoopSkillRuntime.new()
	runtime.begin([1, 22])
	var packet: Dictionary = runtime.snapshot()
	packet["max_energy"][1] = NAN
	_check(not runtime.apply_snapshot(packet) and runtime.maximum_energy(1) == 30.0, "无效能量上限污染客户端")
	var motion: CoopMapMotionState = CoopMapMotionState.new()
	motion.configure(1, [{"peer_id": 1, "character_id": "warrior"}])
	var pose: Dictionary = {"peer_id": 1, "position": Vector2.ZERO, "velocity": Vector2(150, 0), "facing": 1, "move_speed": 150.0}
	_check(motion.accept_snapshot([pose], 1, 1), "合法临时加速快照被基础移速上限错误拒绝")
	pose["move_speed"] = INF
	_check(not motion.accept_snapshot([pose], 1, 2), "非有限移动速度未拒绝")


func _check_native_damage_submission() -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var definition: CoopSkillDefinition = CoopSkillCatalog.definition(&"warrior_slash")
	definition.cached_source = _executable_value(definition.source_data())
	var source: Node = runtime.get("players")[1]
	var target: Node = runtime.get("targets")[0]
	var events: Array = []
	target.connect("damage_taken", func(data: Resource) -> void: events.append(data))
	var before: float = model.enemies[0]
	var actual: float = runtime.call("submit_hit", true, 1, 0, 5.0, &"slash", 3.0)
	_check(actual > 5.0 and model.enemies[0] == before - actual, "原型攻击没有通过真实力量成长/唯一扣血入口")
	_check(target.get("current_health") == model.enemies[0], "模型与真实实体重复扣血或生命脱节")
	_check(events.size() == 1 and events[0].source_ability_slot_index == 0 and events[0].tags.has("basic_attack"), "真实伤害未保留普攻槽位或标签")
	_check(source.get("current_health") == model.player_max_health[1], "攻击敌人误伤自己")
	for id: int in [0, 1, 2]: runtime.call("submit_hit", true, 1, id, 10000.0, &"slash", 10.0)
	_check(model.result == "胜利" and source.get("health_loss_blocked"), "结算后未冻结真实实体继续失血")
	_check(runtime.call("submit_hit", true, 1, 0, 5.0, &"slash", 3.0) == 0.0, "结算后的旧伤害请求继续生效")
	fixture["viewport"].free()


func _check_consumable_request_gate() -> void:
	var file: String = FileAccess.get_file_as_string("res://scripts/hub/coop_lobby_session.gd")
	var start: int = file.find("func _accept_consumable(")
	var end: int = file.find("\n\n", start)
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends RefCounted\nenum Mode { HOSTING, CONNECTED }\nvar mode: Mode = Mode.HOSTING\nvar state: CoopLobbyState = CoopLobbyState.new()\nvar departure: CoopDepartureState = CoopDepartureState.new()\nsignal consumable_requested(id: int, slot: int, revision: int, aim: Vector2)\n" + file.substr(start, end - start)
	_check(script.reload() == OK, "生产消耗品身份/批次校验不能隔离编译")
	if not script.can_instantiate(): return
	var gate: RefCounted = script.new()
	gate.get("state").add_player(1, "host", "warrior")
	gate.get("departure").phase = CoopDepartureState.Phase.ACTIVE
	gate.get("departure").ticket = 101
	_check(gate.call("_accept_consumable", 1, 101, 0, 1, Vector2.ZERO), "合法房主使用请求被拒绝")
	_check(not gate.call("_accept_consumable", 22, 101, 0, 1, Vector2.ZERO), "陌生玩家能操作库存")
	_check(not gate.call("_accept_consumable", 1, 100, 0, 1, Vector2.ZERO), "旧战斗批次使用请求未拒绝")
	_check(not gate.call("_accept_consumable", 1, 101, -1, 1, Vector2.ZERO), "负槽位使用请求未拒绝")
	_check(not gate.call("_accept_consumable", 1, 101, 0, -1, Vector2.ZERO), "负库存版本未拒绝")
	_check(not gate.call("_accept_consumable", 1, 101, 0, 1, Vector2(NAN, 0)), "无效目标位置未拒绝")
	gate.set("mode", 1)
	_check(not gate.call("_accept_consumable", 1, 101, 0, 1, Vector2.ZERO), "客户端被允许权威执行消耗品")


func _set_scene_owner(node: Node, scene_root: Node) -> void:
	for child: Node in node.get_children():
		child.owner = scene_root
		_set_scene_owner(child, scene_root)


func _check_hud_layout() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	var hud: Control = _instantiate_editor_scene(load("res://scenes/ui/coop_battle_hud.tscn") as PackedScene) as Control
	hud.set("keyword_database", _executable_value(load("res://custom_resource/default_keyword_database.tres")))
	_set_scene_owner(hud, hud)
	viewport.add_child(hud)
	await process_frame
	await process_frame
	hud.call("bind_maximums", {1: 70.0, 22: 20.0}, {1: 19.0, 22: 54.0})
	hud.call("_update_health", hud.get("local_bar"), 35.0, 70.0)
	_check(hud.get("local_bar").get_node("Label").text == "35/70", "HUD仍固定显示30生命")
	_check(hud.get("skill").texture_normal != null, "未复用单人主动技能外框")
	var host: Control = hud.get_node("ConsumableHost") as Control
	_check(Rect2(Vector2.ZERO, hud.size).encloses(host.get_rect()), "消耗品UI超出1920x1080视口")
	_check(not host.get_rect().intersects((hud.get_node("AttackHost") as Control).get_rect()), "消耗品与技能框重叠")
	viewport.free()
