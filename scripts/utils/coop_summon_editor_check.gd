## 验证原召唤组件、连续编号和安全生成；仅编辑器隔离实例，不启动主游戏或读写存档。
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["coop_combat_controller", "coop_enemy_ability_runtime", "coop_shared_ability_runtime"]:
		_check((load("res://scripts/hub/%s.gd" % path) as GDScript).reload() == OK, "生产脚本编译：" + path)
	_check_counts()
	await _check_component_ports()
	await _check_original_summon()
	await _check_gold_slash()
	resources.clear()
	print("联机召唤与黄金骷髅检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_counts() -> void:
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22])
	model.begin_waves({"total": 2, "pending": 2, "wave": 1, "count": 1, "preview": false})
	_check(model.register_enemy(0, 30), "登记首个波次敌人")
	_check(model.register_enemy(1, 20, true), "中途召唤登记")
	_check(model.wave_info["total"] == 3 and model.wave_info["pending"] == 1, "召唤只增加总数，不消费后续波次")
	_check(model.register_enemy(2, 30), "后续波次可继续登记")
	model.apply_damage(false, 0, 100)
	model.apply_damage(false, 2, 100)
	_check(model.result.is_empty(), "召唤物存活时不能提前胜利")
	model.apply_damage(false, 1, 100)
	_check(model.result == "胜利", "原怪与召唤怪都清空才胜利")
	_check(not model.register_enemy(3, 20, true), "结算后禁止召唤")
	model.begin([1, 22])
	model.begin_waves({"total": 256, "pending": 256, "wave": 1, "count": 1, "preview": false})
	_check(not model.register_enemy(0, 20, true), "为计划中的波次保留容量，不能超256")
	model.close_execution()


func _source_scene(scene: PackedScene) -> Node:
	var node: Node = _instantiate_editor_scene(scene)
	var controller: Node = node.get_node_or_null("AbilityController")
	if controller == null: return node
	var raw: Node = scene.instantiate()
	for child: Node in controller.get_children():
		var config: Node = raw.get_node("AbilityController").get_node(NodePath(child.name))
		var ability: Node = _instantiate_editor_scene(load(config.scene_file_path) as PackedScene)
		ability.scene_file_path = config.scene_file_path
		for key: String in ["cooldown", "energy_cost", "ai_min_cast_distance", "ai_max_cast_distance"]: ability.set(key, config.get(key))
		controller.remove_child(child)
		child.free()
		controller.add_child(ability)
	raw.free()
	return node


func _ground(world: Node2D) -> void:
	var layer: TileMapLayer = TileMapLayer.new()
	layer.name = "GroundLayer"
	var tiles: TileSet = TileSet.new()
	tiles.tile_size = Vector2i(16, 16)
	var atlas: TileSetAtlasSource = TileSetAtlasSource.new()
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.width = 16
	texture.height = 16
	atlas.texture = texture
	atlas.texture_region_size = Vector2i(16, 16)
	atlas.create_tile(Vector2i.ZERO)
	tiles.add_source(atlas, 0)
	layer.tile_set = tiles
	world.add_child(layer)
	for y: int in range(-20, 21):
		for x: int in range(-20, 21): layer.set_cell(Vector2i(x, y), 0, Vector2i.ZERO)
	world.set("map_bounds", Rect2(-320, -320, 656, 656))


func _check_original_summon() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	runtime.set("scene_instantiator", _source_scene)
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	var world: Node2D = (load("res://scripts/hub/coop_departure_world.gd") as Script).new()
	fixture["viewport"].add_child(world)
	_ground(world)
	var anchor: Node2D = (load("res://scripts/hub/coop_map_player.gd") as Script).new()
	world.get("avatars")[1] = anchor
	controller.set("world", world)
	controller.set("session", session)
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	for kind: int in range(CoopEnemyCatalog.SCENES.size()): controller.get("enemy_configs")[kind] = _source_scene(load(CoopEnemyCatalog.SCENES[kind]) as PackedScene)
	fixture["viewport"].add_child(controller)
	model.wave_info["total"] = 2
	model.wave_info["pending"] = 1
	var schedule: CoopWaveSchedule = controller.get("schedule")
	schedule.configure(_battle([_wave(2, 0.1, 1)]), 2)
	schedule.advance(0.1, 0)
	var runner: Node = (load("res://scripts/ability/core/authority_ability_runner.gd") as Script).new()
	fixture["viewport"].add_child(runner)
	runner.set("scene_instantiator", _instantiate_editor_scene)
	_check(runner.call("start", load("res://scenes/ability/boss_summon_minions.tscn"), runtime.get("targets")[0], func(context: RefCounted) -> void:
		context.enemy_spawn_receiver = Callable(controller, "_queue_summon")
		context.summon_random = RandomNumberGenerator.new()
		context.presentation_receiver = func(_kind: StringName, _component: Node, _params: Dictionary) -> void: pass), "执行原Boss召唤技能图")
	_check(controller.get("summon_queue").is_empty(), "保留原0.4秒前摇")
	await create_timer(0.5).timeout
	_check(controller.get("summon_queue").size() == 4 and model.enemies.size() == 1, "前摇后只排队，不在回调中改变物理世界")
	controller.call("_step_summons")
	_check(model.enemies.size() == 5 and model.external_enemy_count == 4, "实际登记四只原黄金骷髅")
	_check(model.wave_info["total"] == 6 and model.wave_info["pending"] == 1, "中途召唤不覆盖计划波次")
	_check(controller.call("_step_waves", 0.1) and model.enemies.has(5), "后续计划序号被映射为全场连续编号")
	_check(model.wave_info["total"] == 6 and model.wave_info["pending"] == 0, "后续波次保留召唤计数")
	_check(CoopCombatState.valid_snapshot(controller.call("_snapshot"), model.players.keys(), model.expected_loadouts), "中途召唤与后续波次的完整生产快照可被客户端接收")
	_check_queue_boundaries(controller)
	_check_vault_spawn(controller, model)
	model.close_execution()
	fixture["viewport"].free()
	anchor.free()
	session.free()


func _check_vault_spawn(controller: Node, model: CoopCombatState) -> void:
	model.result = ""
	controller.set("vault_bounties_pending", 2)
	controller.call("_spawn_vault_bounties", 0.05)
	_check(model.bounty_enemies.size() == 2 and controller.get("vault_bounties_pending") == 0, "宝库预约实际生成两只悬赏骑士")
	for id: int in model.bounty_enemies:
		var body: Node = controller.get("enemies")[id]
		_check(body.has_node("BountyMarker") and not body.has_meta("bounty_active"), "悬赏骑士生成时中立，且有悬赏标识")
	_check(CoopCombatState.valid_snapshot(controller.call("_snapshot"), model.players.keys(), model.expected_loadouts), "悬赏骑士快照可被客户端接收")


func _check_queue_boundaries(controller: Node) -> void:
	# 技能瞬时结束后context可能已释放；边界校验使用独立有效作用域。
	var guard: Callable = func() -> bool: return true
	var component: Node = _instantiate_editor_scene(load("res://scenes/ability/boss_summon_minions.tscn")).get_node("SummonDelayGroup/AbilitySummonEnemies")
	var root_ability: Node = component.get_parent().get_parent()
	var scene: PackedScene = load(CoopEnemyCatalog.SCENES[4])
	_check(not controller.call("_queue_summon", load("res://entity/enemy/mushroom_tree_boss.tscn"), Vector2.ZERO, component, guard), "独立流程Boss不能作为通用召唤物")
	_check(not controller.call("_queue_summon", scene, Vector2.ZERO, component, func() -> bool: return false), "无效动作不入队")
	var count: int = controller.get("state").enemies.size()
	controller.call("_queue_summon", scene, Vector2(99999, 99999), component, guard)
	controller.call("_step_summons")
	_check(controller.get("state").enemies.size() == count, "场外找不到合法地面时跳过，不越界生成")
	for index: int in range(40): controller.call("_queue_summon", scene, Vector2.ZERO, component, guard)
	_check(controller.get("summon_queue").size() == 32, "召唤队列有界")
	controller.call("_step_summons")
	_check(controller.get("summon_queue").size() == 28, "每帧最多处理四个召唤请求")
	controller.get("state").result = "胜利"
	controller.call("_step_summons")
	_check(controller.get("summon_queue").is_empty(), "结算清空待召唤请求")
	root_ability.free()


func _check_gold_slash() -> void:
	var fixture: Dictionary = _ranged_fixture(4)
	var model: CoopCombatState = fixture["model"]
	var target: Node = fixture["runtime"].get("players")[1]
	fixture["runtime"].get("enemies")[0].position = Vector2(20, 0)
	model.players[1] = 5000.0
	model.player_max_health[1] = 5000.0
	fixture["runtime"].call("synchronize")
	target.stats_controller.final_stats["dodge_rate"] = 0.0
	_check(fixture["executor"].call("try_cast", target), "黄金骷髅启动原双斩")
	_check(model.players[1] == 5000.0, "双斩前摇不提前伤害")
	await create_timer(0.6).timeout
	var after_first: float = model.players[1]
	_check(after_first < 5000.0, "原双斩第一段实际命中")
	await create_timer(0.75).timeout
	_check(model.players[1] < after_first, "原双斩延迟第二段实际命中")
	model.close_execution()
	fixture["viewport"].free()


func _check_component_ports() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var ability: Node = _instantiate_editor_scene(load("res://scenes/ability/boss_summon_minions.tscn"))
	fixture["viewport"].add_child(ability)
	var component: Node = ability.get_node("SummonDelayGroup/AbilitySummonEnemies")
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 321
	seed(987)
	var expected: int = randi()
	seed(987)
	var first: Array = component.call("_build_spawn_offsets", random)
	random.seed = 321
	_check(component.call("_build_spawn_offsets", random) == first and randi() == expected, "召唤布局可重复且不污染全局随机")
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(fixture["runtime"].get("targets")[0], ability)
	context.set("summon_random", random)
	var requests: Array = []
	context.set("enemy_spawn_receiver", func(scene: PackedScene, point: Vector2, _component: Node, guard: Callable) -> bool:
		requests.append({"scene": scene, "point": point, "guard": guard})
		return true)
	component.set("spawn_interval", 0.2)
	component.call("activate", context)
	_check(requests.size() == 1, "逐只召唤立即提交第一只，不提前提交全部")
	fixture["runtime"].get("targets")[0].cancel_active_actions()
	await create_timer(0.25).timeout
	_check(requests.size() == 1 and not requests[0]["guard"].call(), "动作取消后停止后续召唤且已入队校验失效")
	var count: int = fixture["viewport"].get_child_count()
	context.set("enemy_spawn_receiver", Callable(self, "missing_spawn_receiver"))
	component.call("_activate", context)
	_check(fixture["viewport"].get_child_count() == count, "失效注入端不能回退单人生成路径")
	fixture["model"].close_execution()
	fixture["viewport"].free()
