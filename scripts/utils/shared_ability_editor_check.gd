## 直接加载生产运行环境及原技能场景，不启动主场景、不读写存档。
extends SceneTree

var checks: int = 0
var failures: int = 0
var cues: Array[Dictionary] = []
var resources: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(text)


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_cue_rules()
	await _check_original_scene()
	_check_failed_instantiation()
	_check_cue_receiving()
	resources.clear()
	print("原技能权威执行编辑器检查：%d项，失败%d项；未启动游戏。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_cue_rules() -> void:
	var cue: Dictionary = {"serial": 1, "peer": 1, "skill": "shockwave", "kind": "animation", "component": "AbilityAnimationRunner", "position": Vector2.ZERO, "direction": Vector2.RIGHT}
	_check(AbilityCueRules.valid(cue, [1, 22]), "合法表现提示被拒绝")
	cue["component"] = "../other"
	_check(not AbilityCueRules.valid(cue, [1, 22]), "组件路径越界未拒绝")
	cue["component"] = "AbilityAnimationRunner"
	cue["position"] = Vector2(NAN, 0)
	_check(not AbilityCueRules.valid(cue, [1, 22]), "无效位置未拒绝")
	var task: AbilityExecutionState = AbilityExecutionState.new()
	task.begin_task()
	task.arm()
	_check(not task.ended, "任务未结束却提前完成")
	task.end_task()
	_check(task.ended, "任务归零没有完成")


func _check_failed_instantiation() -> void:
	var fixture: Dictionary = _fixture()
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	runtime.set("scene_instantiator", func(_scene: PackedScene) -> Node: return Node.new())
	_check(not model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "非法技能场景仍被判定释放成功")
	_check(model.skills.energy[1] == model.skills.maximum_energy(1) and model.skills.times(1)[1] == 0.0, "实例化失败后没有恢复能量或冷却")
	_check(runtime.get("runners").is_empty(), "实例化失败后残留施法状态")
	_check(not model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "失败请求的重复序号被再次执行")
	model.close_execution()
	fixture["viewport"].free()


func _fixture() -> Dictionary:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(320, 240)
	viewport.world_2d = World2D.new()
	root.add_child(viewport)
	PhysicsServer2D.space_set_active(viewport.world_2d.space, true)
	var model: CoopCombatState = CoopCombatState.new()
	var definition: CoopSkillDefinition = CoopSkillCatalog.definition(&"shockwave")
	definition.cached_source = _executable_value(definition.source_data())
	var members: Array = [{"peer_id": 1, "character_id": "warrior"}, {"peer_id": 22, "character_id": "wizard"}]
	model.begin([1, 22], CoopSkillCatalog.member_loadouts(members))
	var actors: Dictionary = {1: CharacterBody2D.new(), 22: CharacterBody2D.new()}
	var foes: Dictionary = {0: CharacterBody2D.new(), 1: CharacterBody2D.new(), 2: CharacterBody2D.new()}
	for actor: Node in actors.values(): viewport.add_child(actor)
	for id: int in foes.keys():
		foes[id].position = Vector2(20 + id * 200, 0)
		viewport.add_child(foes[id])
	_add_wall_fixture(viewport, foes[0])
	var script: Script = load("res://scripts/hub/coop_shared_ability_runtime.gd") as Script
	var runtime: Node = script.new()
	runtime.set("scene_instantiator", _instantiate_editor_scene)
	viewport.add_child(runtime)
	runtime.call("configure", model, actors, foes, members)
	var target: Node = runtime.get("targets")[0]
	var stats: Node = target.get("stats_controller")
	stats.get("stats_data").base_max_health = 80.0
	stats.call("recompute_stats")
	stats.get("final_stats")["dodge_rate"] = 0.0
	runtime.get("players")[1].stats_controller.final_stats["crit_chance"] = 0.0
	model.enemies[0] = 100.0
	runtime.call("synchronize")
	runtime.connect("cue_emitted", func(data: Dictionary) -> void: cues.append(data))
	return {"viewport": viewport, "model": model, "runtime": runtime, "target": target, "actors": actors, "foes": foes}


func _add_wall_fixture(viewport: SubViewport, body: CharacterBody2D) -> void:
	body.collision_layer = 4
	body.collision_mask = 1
	var collider: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 6.0
	collider.shape = circle
	body.add_child(collider)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(80, 0)
	wall.collision_layer = 1
	var wall_shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4, 80)
	wall_shape.shape = rectangle
	wall.add_child(wall_shape)
	viewport.add_child(wall)


func _check_original_scene() -> void:
	var fixture: Dictionary = _fixture()
	var viewport: SubViewport = fixture["viewport"]
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	await physics_frame
	await physics_frame
	_check(model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "原场景震荡波未接受请求")
	var ability: Node = runtime.get("runners")[1].ability
	_check(ability.get_node("ShockWaveEffectGroup").delay == 0.18 and ability.get_node("ShockWaveEffectGroup/AbilityDealDamage").exec_delay == 0.4, "没有读取原场景延迟配置")
	_check(model.skills.energy[1] == model.skills.maximum_energy(1) - 15.0 and model.area.casts.is_empty(), "未单次扣费或仍使用旧时序")
	var client: CoopCombatState = CoopCombatState.new()
	client.players = model.players.duplicate()
	client.expected_loadouts = model.expected_loadouts
	_check(client.apply_skill_snapshot(model.skill_snapshot()) and client.presentation(1)["phase"] == "cast", "客户端未消费共享施法表现阶段")
	await create_timer(0.25).timeout
	_check(model.enemies[0] == 100.0, "原场景延迟尚未结束却已扣血")
	await create_timer(0.6).timeout
	_check(model.enemies[0] == 68.0, "原场景伤害未按25加7力量生效")
	_check(model.players[1] == model.player_max_health[1] and model.players[22] == model.player_max_health[22], "原场景伤害打到了自身或队友")
	_check(cues.size() >= 3, "原组件未发出动画、Manifest与声音提示")
	_check(runtime.get("runners").is_empty(), "组件任务结束后仍停留施法状态")
	_check(fixture["foes"][0].position.x > 20 and fixture["foes"][0].position.x < 74.1, "原击退组件没有推动真实身体或穿过墙体")
	var target: Node = fixture["target"]
	var statuses: Node = target.get("status_controller")
	_check(statuses.call("has_status", &"002"), "没有创建真实虚弱StatusInstance")
	_check(target.get("stats_controller").get_stat(&"strength") == -1.0 and target.get("stats_controller").get_stat(&"dexterity") == 0.0 and target.get("stats_controller").get_stat(&"speed") == -2.0, "原虚弱资源的力量/敏捷/速度削减未执行")
	statuses.call("_process", 5.1)
	_check(not statuses.call("has_status", &"002") and target.get("stats_controller").get_stat(&"strength") == 3.0, "真实状态到期没有恢复属性")
	_check_presentation(fixture)
	await _check_changed_config(fixture)
	await _check_knockback_cancel(fixture)
	await _check_cancel(fixture)
	model.close_execution()
	viewport.free()


func _check_presentation(fixture: Dictionary) -> void:
	var script: Script = load("res://scripts/hub/coop_ability_presenter.gd") as Script
	var presenter: Node = script.new()
	fixture["viewport"].add_child(presenter)
	var scene: PackedScene = CoopSkillCatalog.definition(&"shockwave").source_data().get("ability_scene") as PackedScene
	var display: Node2D = Node2D.new()
	fixture["viewport"].add_child(display)
	presenter.call("configure", display, fixture["actors"], scene)
	presenter.get("source").free()
	presenter.set("source", _instantiate_editor_scene(scene))
	for cue: Dictionary in cues:
		if cue["kind"] == "manifest": presenter.call("present", cue)
	_check(presenter.get("visuals").size() == 1, "客户端表现没有按原Manifest配置生成")
	if presenter.get("visuals").size() == 1:
		var visual: Node = presenter.get("visuals")[0]["node"]
		_check(visual.get_script() == null and visual.find_children("*", "CollisionObject2D", true, false).is_empty(), "纯表现仍含业务脚本或碰撞")
	_check(fixture["model"].enemies[0] == 68.0, "消费表现提示重复造成伤害")
	presenter.free()


func _changed_scene(scene: PackedScene) -> Node:
	var instance: Node = _instantiate_editor_scene(scene)
	instance.get_node("ShockWaveEffectGroup/AbilityDealDamage").damage = 40.0
	return instance


func _check_changed_config(fixture: Dictionary) -> void:
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	runtime.set("scene_instantiator", _changed_scene)
	model.tick(4.0)
	model.skills.energy[1] = model.skills.maximum_energy(1)
	model.enemies[0] = 100.0
	fixture["foes"][0].position = Vector2(20, 0)
	fixture["target"].stats_controller.final_stats["dodge_rate"] = 0.0
	_check(model.request_action(1, 1, 2, Vector2.RIGHT, Vector2.ZERO), "第二次原技能释放失败")
	await create_timer(0.85).timeout
	_check(is_equal_approx(float(model.enemies[0]), 53.0), "仅修改场景伤害配置未影响权威执行，实际剩余生命：%s" % model.enemies[0])


func _check_cancel(fixture: Dictionary) -> void:
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	model.tick(4.0)
	model.skills.energy[1] = model.skills.maximum_energy(1)
	model.enemies[0] = 100.0
	fixture["foes"][0].position = Vector2(20, 0)
	_check(model.request_action(1, 1, 4, Vector2.RIGHT, Vector2.ZERO), "取消测试释放失败")
	await create_timer(0.1).timeout
	model.apply_damage(true, 1, float(model.players[1]))
	await create_timer(0.75).timeout
	_check(model.enemies[0] == 100.0 and runtime.get("runners").is_empty(), "前摇倒地后旧组件树仍造成伤害或残留")


func _check_knockback_cancel(fixture: Dictionary) -> void:
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	model.tick(4.0)
	model.skills.energy[1] = model.skills.maximum_energy(1)
	model.enemies[0] = 100.0
	fixture["foes"][0].position = Vector2(20, 0)
	_check(model.request_action(1, 1, 3, Vector2.RIGHT, Vector2.ZERO), "击退中断测试释放失败")
	await create_timer(0.62).timeout
	_check(fixture["target"].is_movement_locked(), "击退未创建按来源移动锁")
	model.cancel_actions(1)
	await process_frame
	_check(not fixture["target"].is_movement_locked() and runtime.get("runners").is_empty(), "击退中断后遗留移动锁")


func _instantiate_editor_scene(scene: PackedScene) -> Node:
	# 编辑器PackedScene中的非tool脚本为placeholder；用同一生产脚本.new及原导出配置构造可执行实例。
	var source: Node = scene.instantiate()
	var state: SceneState = scene.get_state()
	var configs: Dictionary = {}
	for index: int in range(state.get_node_count()):
		var properties: Dictionary = {}
		for property: int in range(state.get_node_property_count(index)):
			properties[String(state.get_node_property_name(index, property))] = state.get_node_property_value(index, property)
		configs[String(state.get_node_path(index)).trim_prefix("./")] = properties
	var instance: Node = _clone_executable(source, source, configs)
	source.free()
	return instance


func _clone_executable(source: Node, origin: Node, configs: Dictionary) -> Node:
	var script: Script = source.get_script() as Script
	var node: Node = script.new() if script != null else ClassDB.instantiate(source.get_class())
	node.name = source.name
	var properties: Dictionary = configs.get(String(origin.get_path_to(source)), {})
	for key: String in properties.keys():
		if key != "script": node.set(key, _executable_value(properties[key]))
	for child: Node in source.get_children(): node.add_child(_clone_executable(child, origin, configs))
	return node


func _executable_value(value: Variant) -> Variant:
	if value is Array:
		var array: Array = value.duplicate()
		for index: int in range(array.size()): array[index] = _executable_value(array[index])
		return array
	if not value is Resource or value.get_script() == null: return value
	if resources.has(value): return resources[value]
	var script: Script = value.get_script() as Script
	var resource: Resource = script.new()
	resources[value] = resource
	for property: Dictionary in value.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_STORAGE and property["name"] != "script":
			resource.set(property["name"], _executable_value(value.get(property["name"])))
	return resource


func _check_cue_receiving() -> void:
	# 编辑器--script使用辅助SceneTree，不能承载高层RPC寻址；隔离执行生产接收方法，传输交给双窗口验收。
	var source: String = FileAccess.get_file_as_string("res://scripts/hub/coop_lobby_session.gd")
	var method: String = source.substr(source.find("func _ability_cue(")).replace("multiplayer.get_remote_sender_id()", "sender")
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends RefCounted\nenum Mode { HOSTING, CONNECTED }\nvar mode: Mode = Mode.CONNECTED\nvar sender: int = 1\nvar state: CoopLobbyState = CoopLobbyState.new()\nvar departure: CoopDepartureState = CoopDepartureState.new()\nvar cue_ticket: int = -1\nvar received_cue_serial: int = 0\nsignal ability_cue_received(data: Dictionary)\n" + method
	_check(script.reload() == OK, "生产表现提示接收方法不能隔离编译")
	if not script.can_instantiate(): return
	var receiver: RefCounted = script.new()
	receiver.get("state").add_player(1, "host", "warrior")
	receiver.get("departure").phase = CoopDepartureState.Phase.ACTIVE
	receiver.get("departure").ticket = 101
	var received: Array = []
	receiver.connect("ability_cue_received", func(data: Dictionary) -> void: received.append(data))
	var cue: Dictionary = {"serial": 1, "peer": 1, "skill": "shockwave", "kind": "animation", "component": "AbilityAnimationRunner", "position": Vector2.ZERO, "direction": Vector2.RIGHT}
	receiver.call("_ability_cue", cue, 101)
	_check(received.size() == 1, "合法房主提示没有被消费")
	receiver.call("_ability_cue", cue, 101)
	_check(received.size() == 1, "重复序号被重复消费")
	cue["serial"] = 2
	receiver.call("_ability_cue", cue, 100)
	_check(received.size() == 1, "旧战斗批次未拒绝")
	receiver.set("sender", 22)
	receiver.call("_ability_cue", cue, 101)
	_check(received.size() == 1, "非房主来源未拒绝")
	receiver.set("sender", 1)
	cue["component"] = "../other"
	receiver.call("_ability_cue", cue, 101)
	_check(received.size() == 1, "越界组件提示未拒绝")
