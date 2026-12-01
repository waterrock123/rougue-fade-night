## 仅编辑器隔离检查：实际生产波次、动态实体、原远程技能；不启动主场景、不读写存档。
extends "res://scripts/utils/coop_enemy_ability_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["coop_combat_controller", "coop_departure_world", "coop_enemy_ability_runtime", "coop_shared_ability_runtime"]:
		var script: GDScript = load("res://scripts/hub/%s.gd" % path)
		_check(script.reload() == OK, "生产脚本编译：" + path)
	_check_timing()
	_check_frame_budget()
	_check_victory()
	_check_packets()
	_check_real_plans()
	_check_controller_selection()
	await _check_ranged_enemy()
	await _check_slash(false)
	await _check_slash(true)
	resources.clear()
	print("联机真实波次与远程敌人检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _wave(count: int, interval: float = 0.0, batch: int = 1) -> Resource:
	var data: Resource = (load("res://custom_resource/battle_wave_data.gd") as Script).new()
	data.get("packed_enemies").append(load(CoopEnemyCatalog.SCENES[0]) as PackedScene)
	data.set("max_enemies", count)
	data.set("spawn_interval", interval)
	data.set("spawn_batch_size", batch)
	return data


func _battle(waves: Array) -> Resource:
	var data: Resource = (load("res://custom_resource/battle_stats.gd") as Script).new()
	data.get("waves").assign(waves)
	return data


func _check_timing() -> void:
	var first: Resource = _wave(3, 0.5, 2)
	first.set("next_wave_delay", 1.0)
	var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
	_check(schedule.configure(_battle([first, _wave(1)]), 5), "配置两波")
	_check(schedule.advance(0.49, 0).is_empty(), "首批也遵守生成间隔")
	_check(schedule.advance(0.02, 0).size() == 2, "按批次生成两只")
	_check(schedule.advance(0.5, 2).size() == 1, "余下一只不超过总数")
	_check(schedule.advance(9.0, 3).is_empty() and schedule.wave_index == 0, "未清场不推进")
	_check(schedule.advance(0.5, 0).is_empty() and schedule.wave_index == 0, "清场后才计波间延迟")
	schedule.advance(0.5, 0)
	var last: Array[Dictionary] = schedule.advance(0.0, 0)
	_check(last.size() == 1 and last[0]["id"] == 3, "后续波次延续唯一编号")
	_check(schedule.snapshot(false)["pending"] == 0, "总待生成数归零")
	first.set("advance_mode", 0)
	first.set("next_wave_delay", 0.2)
	_check(schedule.configure(_battle([first, _wave(1)]), 5), "重设会清空旧计时")
	schedule.advance(2.0, 0)
	schedule.advance(0.2, 3)
	_check(schedule.wave_index == 1 and schedule.advance(0.0, 3).size() == 1, "TIME允许上一波存活时推进")


func _check_frame_budget() -> void:
	var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
	_check(schedule.configure(_battle([_wave(30, 1.0, 20)]), 1), "大批次有效配置")
	_check(schedule.advance(1.0, 0).size() == 12, "每帧限制十二次实例化")
	_check(schedule.advance(0.0, 12).size() == 8, "跨帧补齐同一批，不重复等待间隔")
	_check(schedule.advance(0.5, 20).is_empty(), "新批仍遵守完整间隔")
	_check(schedule.advance(0.5, 20).size() == 10 and schedule.emitted == 30, "末批不重不漏")
	_check(not schedule.configure(_battle([_wave(257)]), 1), "限制敌人总数")
	_check(not schedule.configure(_battle([_wave(1, NAN)]), 1), "拒绝非有限间隔")
	_check(not schedule.configure(_battle([]), 1), "拒绝空战斗")


func _check_victory() -> void:
	for count: int in [2, 3, 4]:
		var ids: Array = range(1, count + 1)
		var model: CoopCombatState = CoopCombatState.new()
		model.begin(ids)
		_check(model.begin_waves({"total": 2, "pending": 2, "wave": 1, "count": 2, "preview": false}), "多人数初始化波次")
		_check(model.register_enemy(0, 10.0), "登记首波敌人")
		model.apply_damage(false, 0, 10.0)
		_check(model.result.is_empty(), "有待生成敌人时不提前胜利")
		_check(not model.register_enemy(0, 10.0), "重复编号不消耗待生成名额")
		_check(model.register_enemy(1, 10.0), "登记下一波敌人")
		model.apply_damage(false, 1, 10.0)
		_check(model.result == "胜利", "全部波次清空才胜利")
		_check(not model.register_enemy(2, 10.0), "结算后拒绝迟到生成")
		model.close_execution()
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22])
	model.begin_waves({"total": 2, "pending": 2, "wave": 1, "count": 2, "preview": false})
	model.apply_damage(true, 1, 1000.0)
	model.apply_damage(true, 22, 1000.0)
	_check(model.result == "失败", "等待出怪期间全队倒地也能战败")
	model.close_execution()


func _check_packets() -> void:
	var data: Dictionary = {"players": {1: 30.0, 22: 30.0}, "enemies": [], "bullets": {}, "result": "", "waves": {"total": 2, "pending": 2, "wave": 1, "count": 2, "preview": false}}
	_check(CoopCombatState.valid_snapshot(data, [1, 22]), "首帧零敌人但仍有待生成的快照合法")
	data["result"] = "胜利"
	_check(not CoopCombatState.valid_snapshot(data, [1, 22]), "拒绝还有后续波次的胜利包")
	data["result"] = ""
	data["waves"]["pending"] = 1
	data["enemies"] = [{"id": 0, "kind": 1, "position": Vector2.ZERO, "health": 20.0, "max_health": 20.0, "animation": "idle", "left": false}]
	_check(CoopCombatState.valid_snapshot(data, [1, 22]), "动态敌人数量与种类合法")
	data["enemies"][0]["kind"] = 999
	_check(not CoopCombatState.valid_snapshot(data, [1, 22]), "拒绝未登记种类")
	data["enemies"][0]["kind"] = 0
	data["enemies"][0]["id"] = 1
	_check(not CoopCombatState.valid_snapshot(data, [1, 22]), "编号必须连续，不得跳过尚未生成条目")
	data["enemies"][0]["id"] = 0
	data["manifest_shots"] = [{"id": 1, "owner": -2, "kind": 3, "position": Vector2.ZERO, "direction": Vector2.RIGHT, "phase": "fly", "elapsed": 0.0}]
	_check(not CoopCombatState.valid_snapshot(data, [1, 22]), "不能引用尚未生成的敌方弹丸来源")
	data["manifest_shots"][0]["owner"] = -1
	_check(CoopCombatState.valid_snapshot(data, [1, 22]), "合法敌方弹丸来源可被接收")


func _fingerprint(schedule: CoopWaveSchedule) -> Array:
	var result: Array = []
	for wave: Dictionary in schedule.waves:
		for group: Dictionary in wave["groups"]:
			for row: Dictionary in group["rows"]: result.append([row["id"], row["scene"].resource_path])
	return result


func _check_real_plans() -> void:
	var first: CoopWaveSchedule = CoopWaveSchedule.new()
	var second: CoopWaveSchedule = CoopWaveSchedule.new()
	for floor_number: int in range(2):
		for column: int in range(CoopCampaignRules.column_count(floor_number)):
			for data: Resource in CoopCampaignRules.battle_pool(floor_number, column):
				_check(first.configure(data, 654321), "原战斗资源可以编译为波次计划")
				_check(second.configure(data, 654321) and _fingerprint(first) == _fingerprint(second), "同种子阵容一致")
	var preview: Resource = load(CoopEnemyCatalog.PREVIEW)
	_check(first.configure(preview, 1) and CoopEnemyCatalog.supports(first) and first.total == 3 and first.waves.size() == 2, "预演是显式独立资源，不冒充原Boss")
	var fixed: Resource = (load("res://custom_resource/enemy_spawn_entry.gd") as Script).new()
	fixed.set("enemy_scene", load(CoopEnemyCatalog.SCENES[1]))
	fixed.set("count", 2)
	var wave: Resource = _wave(1)
	wave.get("fixed_spawns").assign([fixed])
	first.configure(_battle([wave]), 88)
	var rows: Array[Dictionary] = first.advance(0, 0)
	_check(rows.size() == 3 and rows[0]["entry"] == fixed and rows[0]["scene"].resource_path == CoopEnemyCatalog.SCENES[1], "固定生成优先，随机池排在后面")
	seed(531)
	var expected: int = randi()
	seed(531)
	first.configure(preview, 3)
	_check(randi() == expected, "独立随机源不污染其他系统")


func _empty_runtime(count: int = 2, compact: bool = false) -> Dictionary:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(320, 240)
	viewport.world_2d = World2D.new()
	root.add_child(viewport)
	PhysicsServer2D.space_set_active(viewport.world_2d.space, true)
	var model: CoopCombatState = CoopCombatState.new()
	var members: Array = [{"peer_id": 1, "character_id": "warrior"}, {"peer_id": 22, "character_id": "wizard"}]
	for index: int in range(2, count): members.append({"peer_id": 21 + index, "character_id": "warrior"})
	var ids: Array = []
	for member: Dictionary in members: ids.append(member["peer_id"])
	model.begin(ids, CoopSkillCatalog.member_loadouts(members))
	model.begin_waves({"total": 1, "pending": 1, "wave": 1, "count": 1, "preview": false})
	var bodies: Dictionary = {}
	for id: int in ids:
		var body: CharacterBody2D = CharacterBody2D.new()
		body.position = Vector2(ids.find(id) * 4, 0) if compact else Vector2(0, 0 if id == 1 else 180)
		body.collision_layer = 2
		var shape: CollisionShape2D = CollisionShape2D.new()
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = 6.0
		shape.shape = circle
		body.add_child(shape)
		viewport.add_child(body)
		bodies[id] = body
	var runtime: Node = (load("res://scripts/hub/coop_shared_ability_runtime.gd") as Script).new()
	runtime.set("scene_instantiator", _instantiate_editor_scene)
	viewport.add_child(runtime)
	runtime.call("configure", model, bodies, {}, members)
	return {"viewport": viewport, "model": model, "runtime": runtime}


func _check_controller_selection() -> void:
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("session", session)
	controller.get("state").begin([1, 22])
	session.get("departure").payload = {"seed": 654321, "floor_index": 0, "room_id": 0, "battle_index": 0}
	_check(controller.call("_configure_schedule"), "生产控制器读取所选原战斗")
	_check(not controller.get("preview_encounter") and controller.get("schedule").total == 15, "支持的阵容使用原十五只敌人而非测试三只")
	_check(controller.get("state").enemies.is_empty() and controller.get("state").wave_info["pending"] == 15, "开场不预塞假敌人")
	var column: int = CoopCampaignRules.column_count(0) - 1
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 1
	session.get("departure").payload = {"seed": 654321, "floor_index": 0, "room_id": column * 4, "battle_index": CoopCampaignRules.pick_battle(0, column, random)}
	_check(controller.call("_configure_schedule"), "原Boss战编排可配置")
	var original: CoopWaveSchedule = CoopWaveSchedule.new()
	_check(original.configure(CoopCampaignRules.battle(0, column, int(session.get("departure").payload["battle_index"])), 3), "读取抽中的真实Boss战资源")
	_check(bool(controller.get("preview_encounter")) == not CoopEnemyCatalog.supports(original), "仅未支持的Boss阵容使用预演")
	controller.free()
	session.free()


func _ranged_fixture(kind: int = 1, count: int = 2, compact: bool = false) -> Dictionary:
	var fixture: Dictionary = _empty_runtime(count, compact)
	var scene: PackedScene = load(CoopEnemyCatalog.SCENES[kind])
	var original: Node = _instantiate_editor_scene(scene)
	var raw: Node = scene.instantiate()
	var controller: Node = original.get_node("AbilityController")
	for child: Node in controller.get_children():
		var raw_ability: Node = raw.get_node("AbilityController").get_node(NodePath(child.name))
		var path: String = raw_ability.scene_file_path
		var ability: Node = _instantiate_editor_scene(load(path) as PackedScene)
		ability.scene_file_path = path
		ability.name = child.name
		for key: String in ["cooldown", "energy_cost", "ai_min_cast_distance", "ai_max_cast_distance"]: ability.set(key, raw_ability.get(key))
		controller.remove_child(child)
		child.free()
		controller.add_child(ability)
	raw.free()
	var body: Node = (load("res://scripts/hub/coop_combat_enemy.gd") as Script).new()
	body.call("configure", 0, original.get_node("AnimatedSprite2D").sprite_frames)
	body.call("apply_original_config", original)
	body.set_meta("kind", kind)
	body.position = Vector2(40, 0)
	fixture["viewport"].add_child(body)
	var runtime: Node = fixture["runtime"]
	runtime.get("enemies")[0] = body
	_check(runtime.call("add_enemy", 0, body, original), "后续波次登记真实敌人属性")
	_check(runtime.get("enemy_feedback").has(0) and runtime.get("targets")[0].stats_controller.stats_data.entity_name == original.get_node("StatsController").stats_data.entity_name, "使用对应敌人自己的属性和受击控制器")
	var executor: Node = (load("res://scripts/hub/coop_enemy_ability_runtime.gd") as Script).new()
	fixture["viewport"].add_child(executor)
	executor.set("scene_instantiator", _instantiate_editor_scene)
	executor.set("play_sounds", false)
	_check(executor.call("configure", runtime, 0, original), "使用对应敌人的原技能")
	original.free()
	fixture["executor"] = executor
	return fixture


func _check_ranged_enemy() -> void:
	var fixture: Dictionary = _ranged_fixture()
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var executor: Node = fixture["executor"]
	var target: Node = runtime.get("players")[1]
	_check_target_injection(runtime)
	target.stats_controller.final_stats["dodge_rate"] = 0.0
	runtime.get("targets")[0].stats_controller.final_stats["crit_chance"] = 0.0
	var before: float = model.players[1]
	await physics_frame
	await physics_frame
	_check(executor.call("try_cast", target), "原远程技能接受目标")
	_check(runtime.get("manifests").rows.is_empty(), "保留原0.4秒前摇")
	await create_timer(0.5).timeout
	_check(runtime.get("manifests").rows.size() == 1, "原组件通过权威端生成火球")
	var shots: Array = runtime.get("manifests").snapshot(runtime.get("players"))
	_check(shots.size() == 1 and shots[0]["owner"] == -1 and shots[0]["kind"] == 3 and CoopManifestProfile.valid_snapshot(shots, [1, 22]), "敌方火球同步可信种类及独立来源")
	for step: int in range(30): runtime.get("manifests").tick(0.01)
	_check(model.players[1] < before, "远程火球通过真实实体扣血")
	_check(runtime.get("targets")[0].current_health == model.enemy_max_health[0], "敌方火球不打自己")
	_check_dynamic_snapshot(runtime, model)
	_check_protected_projectile(runtime, model, executor)
	model.close_execution()
	fixture["viewport"].free()


func _check_dynamic_snapshot(runtime: Node, model: CoopCombatState) -> void:
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	var data: Dictionary = controller.call("_snapshot")
	_check(CoopCombatState.valid_snapshot(data, [1, 22], model.expected_loadouts), "真实动态实体快照通过生产接收校验")
	controller.free()


func _check_target_injection(runtime: Node) -> void:
	var source: Node = runtime.get("targets")[0]
	var component: Node = (load("res://scripts/ability/component/ability_target_player.gd") as Script).new()
	source.add_child(component)
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(source, null)
	context.set("target_candidates_provider", func() -> Array: return runtime.get("players").values())
	component.call("_activate", context)
	_check(context.get("targets").size() == 1 and context.get("targets")[0] == runtime.get("players")[1], "目标组件从本场注册表选择最近玩家")
	source.add_to_group("player")
	context.set("target_candidates_provider", func() -> Array: return [])
	component.call("_activate", context)
	_check(context.get("targets").is_empty(), "注入空候选时不回退全局player组")
	source.remove_from_group("player")
	component.queue_free()


func _check_protected_projectile(runtime: Node, model: CoopCombatState, executor: Node) -> void:
	runtime.get("manifests").rows.clear()
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(runtime.get("targets")[0], null)
	context.call("bind_execution_scope", executor.get("scope"))
	context.set("targets", [Vector2.ZERO])
	var scene: PackedScene = load(CoopManifestProfile.SCENES[3])
	_check(runtime.get("manifests").launch(scene, context, Vector2(40, 0), Vector2.LEFT), "测试保护期间真实火球")
	model.revive_grace[1] = 2.0
	var before: float = model.players[1]
	for step: int in range(60): runtime.get("manifests").tick(0.01)
	_check(model.players[1] == before, "火球不会绕过联机复活/闪避保护")
	executor.get("scope").close()
	runtime.get("manifests").tick(0.01)
	_check(runtime.get("manifests").rows.is_empty(), "战斗作用域关闭会清理飞行弹丸")
