## 原树人完整技能链的编辑器隔离检查；不启动主游戏，不读写存档。
extends "res://scripts/utils/coop_enemy_rotation_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["coop_enemy_ability_runtime", "coop_enemy_cue_presenter", "coop_combat_controller", "coop_departure_world", "coop_map_player"]:
		var script: GDScript = load("res://scripts/hub/%s.gd" % path)
		_check(script.reload() == OK, "生产脚本编译：" + path)
	_check_cue_packets()
	_check_animation_resume()
	await _check_root(false, false)
	await _check_root(true, false)
	await _check_root(false, true)
	await _check_root_cancel()
	await _check_root_party()
	resources.clear()
	print("联机树人预警与缠绕检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_cue_packets() -> void:
	var state: CoopEnemyCueState = CoopEnemyCueState.new()
	state.record(&"telegraph", "RootWarning", 0, {"position": Vector2(4, 8), "direction": Vector2.LEFT}, 0.75)
	_check(CoopEnemyCueState.valid(state.snapshot()), "合法预警快照")
	var rows: Array = state.snapshot()
	rows[0]["component"] = "../../other"
	_check(not CoopEnemyCueState.valid(rows), "拒绝越界组件路径")
	rows = state.snapshot()
	rows[0]["elapsed"] = NAN
	_check(not CoopEnemyCueState.valid(rows), "拒绝非有限进度")
	rows = state.snapshot()
	rows.append(rows[0].duplicate())
	_check(not CoopEnemyCueState.valid(rows), "拒绝重复提示序号")
	state.tick(0.8)
	_check(state.snapshot().is_empty(), "到期自动移除预警")
	state.record(&"manifest", "RootHitGroup/SpawnRootVinesManifest", 0, {}, 2.0)
	state.tick(0.0, true)
	_check(state.snapshot().is_empty(), "中断清理表现")
	_check(not CoopCombatState._valid_controls({999: {"action": true, "movement": false, "frozen": true}}, [1, 22]), "拒绝其他玩家控制状态")
	_check(not CoopCombatState._valid_controls({1: {"action": 1}}, [1, 22]), "拒绝错误控制字段类型")


func _check_root(dodge: bool, protected: bool) -> void:
	var fixture: Dictionary = _rotation_fixture()
	var executor: Node = fixture["executor"]
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var target: Node = fixture["target"]
	target.stats_controller.final_stats["dodge_rate"] = 0.0
	if protected: model.revive_grace[1] = 2.0
	var health: float = model.players[1]
	var source_health: float = fixture["actor"].current_health
	var ally_health: float = model.players[22]
	_check(executor.call("try_cast", target), "启动原根须技能")
	var rows: Array = executor.get("cues").snapshot()
	_check(rows.size() == 1 and rows[0]["kind"] == "telegraph" and rows[0]["position"] == Vector2.ZERO, "原红圈锁定目标初始位置")
	_check(model.players[1] == health and not target.status_controller.has_status(&"root_entangle"), "前摇期间无伤害和缠绕")
	var presenter: Node = _check_presenter(fixture, rows)
	if dodge: runtime.get("avatars")[1].position = Vector2(300, 0)
	await create_timer(0.85).timeout
	executor.call("tick", 0.76)
	var should_hit: bool = not dodge and not protected
	_check((model.players[1] < health) == should_hit, "原延迟伤害只命中未躲开且未受保护的玩家")
	_check(target.status_controller.has_status(&"root_entangle") == should_hit, "状态与伤害使用相同阵营/复活保护")
	_check(fixture["actor"].current_health == source_health and model.players[22] == ally_health, "不攻击自己或范围外队友")
	_check_after_hit(fixture, presenter, should_hit)
	model.close_execution()
	fixture["viewport"].free()


func _check_presenter(fixture: Dictionary, rows: Array) -> Node:
	var original: Node = _tree_source()
	var presenter: Node = (load("res://scripts/hub/coop_enemy_cue_presenter.gd") as Script).new()
	var world: Node2D = Node2D.new()
	fixture["viewport"].add_child(world)
	presenter.set("world", world)
	presenter.set("source", original)
	fixture["viewport"].add_child(presenter)
	presenter.call("push", rows)
	_check(presenter.get("visuals").size() == 1, "客户端按原组件创建预警")
	var visual: Node2D = presenter.get("visuals").values()[0]["node"]
	_check(visual.global_position == Vector2.ZERO and is_equal_approx((visual.get_child(0) as Polygon2D).polygon[0].length(), 70.0), "红圈沿用原位置和70半径")
	presenter.call("push", rows)
	_check(presenter.get("visuals").size() == 1 and world.get_child_count() == 1, "重复快照不重复创建表现")
	fixture["client_source"] = original
	return presenter


func _check_after_hit(fixture: Dictionary, presenter: Node, hit: bool) -> void:
	var executor: Node = fixture["executor"]
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var target: Node = fixture["target"]
	var rows: Array = executor.get("cues").snapshot()
	_check(rows.size() == 1 and rows[0]["kind"] == "manifest", "红圈到期后同步原藤蔓动画")
	presenter.call("push", rows)
	var visual: Node2D = presenter.get("visuals").values()[0]["node"]
	_check(visual.get_script() == null and visual.find_children("*", "CollisionObject2D", true, false).is_empty(), "客户端藤蔓没有业务脚本或碰撞")
	runtime.call("synchronize")
	_check(bool(model.presentation(1)["blocks_movement"]) == hit and model.can_execute(1) != hit, "行动锁独立于技能类型限制移动和施法")
	_check(CoopCombatState._valid_controls(model.controls, model.players.keys()), "真实控制状态可同步")
	if hit:
		_check(model.presentation(1)["frozen"], "动画暂停也同步到客户端")
		_check(not model.request_action(1, 0, 900, Vector2.RIGHT, Vector2.ZERO), "缠绕不能释放基础攻击")
		target.status_controller.call("_process", 2.0)
		runtime.call("synchronize")
		_check(not model.presentation(1)["blocks_movement"] and model.can_execute(1), "状态到期恢复行动")
	presenter.call("push", [])
	_check(presenter.get("visuals").is_empty(), "结束/取消快照清除客户端表现")
	fixture["client_source"].free()


func _check_root_cancel() -> void:
	var fixture: Dictionary = _rotation_fixture()
	var executor: Node = fixture["executor"]
	var health: float = fixture["model"].players[1]
	_check(executor.call("try_cast", fixture["target"]), "启动可中断根须")
	fixture["actor"].cancel_active_actions()
	executor.call("tick", 0.01)
	_check(executor.get("cues").snapshot().is_empty(), "动作失效立即撤销预警")
	await create_timer(0.85).timeout
	_check(fixture["model"].players[1] == health and not fixture["target"].status_controller.has_status(&"root_entangle"), "中断后不产生幽灵伤害或控制")
	fixture["model"].close_execution()
	fixture["viewport"].free()


func _check_animation_resume() -> void:
	var body: Node = (load("res://scripts/hub/coop_map_player.gd") as Script).new()
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	var frames: SpriteFrames = SpriteFrames.new()
	frames.add_animation(&"idle")
	frames.add_frame(&"idle", null)
	sprite.sprite_frames = frames
	body.add_child(sprite)
	body.set("animated_sprite", sprite)
	sprite.play(&"idle")
	body.set_meta("coop_frozen", true)
	body.call("_update_character_animation", 0.01)
	_check(not sprite.is_playing(), "控制时保持当前动画帧")
	body.set_meta("coop_frozen", false)
	body.call("_update_character_animation", 0.01)
	_check(sprite.is_playing(), "控制到期后即便仍为同一动画也能恢复播放")
	body.free()


func _check_root_party() -> void:
	var fixture: Dictionary = _rotation_fixture(4, true)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var before: Dictionary = model.players.duplicate()
	for target: Node in runtime.get("players").values(): target.stats_controller.final_stats["dodge_rate"] = 0.0
	_check(fixture["executor"].call("try_cast", fixture["target"]), "四人战斗启动原根须")
	await create_timer(0.85).timeout
	runtime.call("synchronize")
	for id: int in model.players:
		_check(model.players[id] < before[id] and not model.can_execute(id) and model.presentation(id)["blocks_movement"], "四人分别获得真实伤害和独立行动限制：%d" % id)
	runtime.get("players")[1].status_controller.call("_process", 2.0)
	runtime.call("synchronize")
	_check(model.can_execute(1) and not model.can_execute(22), "一人的控制到期不解除队友状态")
	model.close_execution()
	fixture["viewport"].free()
