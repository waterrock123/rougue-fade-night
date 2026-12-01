## 只在编辑器隔离实例中执行原瞬移斩，不启动主游戏或写入存档。
extends "res://scripts/utils/coop_summon_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for name: String in ["coop_enemy_ability_runtime", "coop_enemy_cue_presenter", "coop_combat_controller"]:
		_check((load("res://scripts/hub/%s.gd" % name) as GDScript).reload() == OK, "生产脚本编译：" + name)
	_check_packets()
	await _check_flash(false)
	await _check_flash(true)
	resources.clear()
	print("联机瞬移斩检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_packets() -> void:
	var state: CoopEnemyCueState = CoopEnemyCueState.new()
	state.record(&"afterimage", "SpawnAfterimageBefore", 3, {"animation": "flash_slash", "frame": 5, "left": false}, 0.38)
	_check(CoopEnemyCueState.valid(state.snapshot()), "合法残影快照")
	var rows: Array = state.snapshot()
	rows[0]["frame"] = -1
	_check(not CoopEnemyCueState.valid(rows), "拒绝非法动画帧")
	rows = state.snapshot()
	rows[0]["animation"] = "x".repeat(65)
	_check(not CoopEnemyCueState.valid(rows), "拒绝超长动画名")
	_check(CoopEnemyCatalog.kind(load("res://entity/enemy/skeleton_boss.tscn")) == 5, "整套技能接齐后登记原骷髅Boss")


func _fixture(count: int = 2) -> Dictionary:
	var fixture: Dictionary = _empty_runtime(count)
	var runtime: Node = fixture["runtime"]
	var original: Node = _source_scene(load("res://entity/enemy/skeleton_boss.tscn"))
	var body: Node = (load("res://scripts/hub/coop_combat_enemy.gd") as Script).new()
	body.call("configure", 0, original.get_node("AnimatedSprite2D").sprite_frames)
	body.call("apply_original_config", original)
	body.position = Vector2(100, 0)
	fixture["viewport"].add_child(body)
	runtime.get("enemies")[0] = body
	_check(runtime.call("add_enemy", 0, body, original), "隔离登记原Boss属性和身体")
	var executor: Node = (load("res://scripts/hub/coop_enemy_ability_runtime.gd") as Script).new()
	fixture["viewport"].add_child(executor)
	executor.set("scene_instantiator", _instantiate_editor_scene)
	executor.set("play_sounds", false)
	_check(executor.call("configure", runtime, 0, original), "读取原Boss四个技能")
	for index: int in range(3): executor.get("cooldown_times")[index] = 100.0
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	var session: Node = (load("res://scripts/hub/coop_lobby_session.gd") as Script).new()
	session.set("mode", CoopLobbySession.Mode.HOSTING)
	var world: Node2D = (load("res://scripts/hub/coop_departure_world.gd") as Script).new()
	fixture["viewport"].add_child(world)
	_ground(world)
	var ground: TileMapLayer = world.get_node("GroundLayer")
	ground.tile_set.add_custom_data_layer()
	ground.tile_set.set_custom_data_layer_name(0, "blocks_movement")
	ground.tile_set.set_custom_data_layer_type(0, TYPE_BOOL)
	ground.tile_set.add_custom_data_layer()
	ground.tile_set.set_custom_data_layer_name(1, "move_cost")
	ground.tile_set.set_custom_data_layer_type(1, TYPE_FLOAT)
	(ground.tile_set.get_source(0) as TileSetAtlasSource).get_tile_data(Vector2i.ZERO, 0).set_custom_data("move_cost", 1.0)
	controller.set("world", world)
	controller.set("session", session)
	controller.set("state", fixture["model"])
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	controller.get("enemy_configs")[0] = _source_scene(load("res://entity/enemy/skeleton_boss.tscn"))
	var map: Node = (load("res://scripts/battlemap/battle_map.gd") as Script).new()
	map.get("ground_layers").append(world.get_node("GroundLayer"))
	map.call("rebuild_navigation_grid")
	controller.set("navigation", map)
	fixture["viewport"].add_child(controller)
	executor.set("teleport_receiver", Callable(controller, "_enemy_teleport_position").bind(0))
	fixture.merge({"body": body, "executor": executor, "controller": controller, "session": session})
	original.free()
	return fixture


func _flash_seconds(sprite: AnimatedSprite2D, frame: int) -> float:
	var seconds: float = 0.0
	for index: int in range(frame): seconds += sprite.sprite_frames.get_frame_duration(&"flash_slash", index)
	return seconds / sprite.sprite_frames.get_animation_speed(&"flash_slash")


func _check_flash(cancelled: bool) -> void:
	var fixture: Dictionary = _fixture()
	var runtime: Node = fixture["runtime"]
	var executor: Node = fixture["executor"]
	var target: Node = runtime.get("players")[1]
	var model: CoopCombatState = fixture["model"]
	model.players[1] = 5000.0
	model.player_max_health[1] = 5000.0
	runtime.call("synchronize")
	target.stats_controller.final_stats["dodge_rate"] = 0.0
	_check(executor.call("try_cast", target), "原瞬移斩开始")
	var sprite: AnimatedSprite2D = fixture["body"].sprite
	var jump_time: float = _flash_seconds(sprite, 5)
	await create_timer(jump_time * 0.5).timeout
	_check(fixture["body"].position == Vector2(100, 0) and model.players[1] == 5000.0, "原第五帧前不提前瞬移或伤害")
	if cancelled: runtime.get("targets")[0].cancel_active_actions()
	await create_timer(jump_time * 0.5 + 0.08).timeout
	if cancelled:
		_check(executor.get("teleport_sequence") == 0 and fixture["body"].position == Vector2(100, 0), "被打断后不会延迟瞬移")
	else:
		_check(executor.get("teleport_sequence") == 1 and fixture["body"].position.x < 0, "原第五帧实际移动身体到目标背后")
		_check(runtime.get("targets")[0].global_position == fixture["body"].global_position, "数据实体与物理身体同步")
		_check_afterimages(fixture)
	await create_timer(maxf(_flash_seconds(sprite, 11) - jump_time, 0.2)).timeout
	_check((model.players[1] < 5000.0) != cancelled, "原第十帧造成伤害，中断后无幽灵伤害")
	if not cancelled: await _check_safe_failure(fixture)
	model.close_execution()
	fixture["viewport"].free()
	fixture["session"].free()


func _check_afterimages(fixture: Dictionary) -> void:
	var rows: Array = fixture["executor"].get("cues").snapshot().filter(func(row: Dictionary) -> bool: return row["kind"] == "afterimage")
	_check(rows.size() == 2 and rows[0]["position"].x > rows[1]["position"].x, "瞬移前后各留下原位置残影")
	var presenter: Node = (load("res://scripts/hub/coop_enemy_cue_presenter.gd") as Script).new()
	presenter.set("world", fixture["controller"].get("world"))
	presenter.set("body", fixture["body"])
	presenter.set("play_sounds", false)
	presenter.set("source", fixture["controller"].get("enemy_configs")[0])
	fixture["viewport"].add_child(presenter)
	presenter.call("push", rows)
	_check(presenter.get("visuals").size() == 2, "客户端按本地原Boss帧与shader创建两个残影")
	for row: Dictionary in presenter.get("visuals").values():
		_check(row["node"].get_script() == null and row["node"].material is ShaderMaterial, "残影只有视觉无业务脚本")
	presenter.call("push", rows)
	_check(presenter.get("visuals").size() == 2, "重复快照不会重复创建残影")
	var controller: Node = fixture["controller"]
	controller.call("_apply_enemy_teleport", fixture["body"], {"position": Vector2(-38, 0), "teleport_seq": 1})
	_check(fixture["body"].position == Vector2(-38, 0), "客户端瞬移立即跳转，不拖着身体插值")
	fixture["body"].position = Vector2(-36, 0)
	controller.call("_apply_enemy_teleport", fixture["body"], {"position": Vector2(-38, 0), "teleport_seq": 1})
	_check(fixture["body"].position == Vector2(-36, 0), "重复瞬移序号不重置后续平滑位置")


func _check_safe_failure(fixture: Dictionary) -> void:
	var executor: Node = fixture["executor"]
	var component: Node = executor.get("templates")[3].get_node("TeleportBehindTarget")
	var target: Node = fixture["runtime"].get("players")[1]
	var before: Vector2 = fixture["body"].position
	component.set("behind_distance", 99999.0)
	_check(executor.call("_teleport", component, target) == null and fixture["body"].position == before, "所有落点在场外时保留原位置")
	component.set("behind_distance", 38.0)
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(240, 240)
	shape.shape = rectangle
	wall.add_child(shape)
	fixture["viewport"].add_child(wall)
	await physics_frame
	await physics_frame
	_check(executor.call("_teleport", component, target) == null and fixture["body"].position == before, "完整身体形状无法落进World墙体")
	var context: RefCounted = (load("res://scripts/ability/core/ability_context.gd") as Script).new(fixture["runtime"].get("targets")[0], executor.get("templates")[3])
	context.set("target_candidates_provider", func() -> Array: return [])
	_check(component.call("_get_target", context) == null, "空的本场候选不回退全局玩家组")
	context.set("targets", [target])
	context.set("teleport_receiver", Callable(self, "missing_teleport_receiver"))
	component.call("_activate", context)
	_check(fixture["body"].position == before, "失效瞬移端不回退单人地图")
	fixture["model"].revive_grace[1] = 2.0
	fixture["model"].result = "胜利"
	_check(executor.call("_teleport", component, target) == null, "战斗结束拒绝瞬移")
