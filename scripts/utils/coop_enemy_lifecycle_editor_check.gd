## 原敌人动画生命周期专项：真实斩击与致命伤，不启动主游戏、不写存档。
extends "res://scripts/utils/coop_wave_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["coop_combat_enemy", "coop_enemy_ability_runtime", "coop_authority_entity", "coop_shared_ability_runtime", "coop_enemy_feedback_presenter", "coop_combat_controller"]:
		_check((load("res://scripts/hub/%s.gd" % path) as GDScript).reload() == OK, "生产脚本编译：" + path)
	_check_attack_priority()
	await _check_escaped_slash()
	await _check_interrupted_slash()
	await _check_death_lifecycle()
	await _check_death_fallbacks()
	_check(checks >= 42, "生命周期专项完整执行，不能将中断作为通过")
	resources.clear()
	print("联机敌人死亡与出招生命周期检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _native_body(frames: SpriteFrames = null) -> Node:
	var body: Node = (load("res://scripts/hub/coop_combat_enemy.gd") as Script).new()
	if frames == null:
		var source: Node = (load(CoopEnemyCatalog.SCENES[0]) as PackedScene).instantiate()
		frames = source.get_node("AnimatedSprite2D").sprite_frames
		source.free()
	body.call("configure", 0, frames)
	return body


func _check_attack_priority() -> void:
	var body: Node = _native_body()
	root.add_child(body)
	body.call("play_committed_attack", &"slash")
	body.sprite.set_frame_and_progress(3, 0.4)
	body.call("display", 25.0, &"walk")
	_check(body.call("is_attack_committed") and body.sprite.animation == &"slash" and body.sprite.frame == 3, "普通行走刷新不能打断或重置已承诺的攻击动画")
	body.sprite.emit_signal("animation_finished")
	_check(not body.call("is_attack_committed"), "攻击动画完成解除优先级")
	body.call("display", 25.0, &"walk")
	_check(body.sprite.animation == &"walk", "播完后允许恢复移动动画")
	body.call("play_committed_attack", &"slash")
	_check(body.sprite.frame == 0, "下一次相同攻击从首帧开始")
	body.call("cancel_committed_attack")
	body.call("display", 25.0, &"idle")
	_check(not body.call("is_attack_committed") and body.sprite.animation == &"idle", "明确中断后不阻止其他动画")
	body.call("play_committed_attack", &"missing_animation")
	_check(not body.call("is_attack_committed"), "缺失攻击动画不能造成永久忙碌")
	body.free()


func _check_escaped_slash() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var executor: Node = fixture["executor"]
	var body: Node = runtime.get("enemies")[0]
	var model: CoopCombatState = fixture["model"]
	var before: Dictionary = model.players.duplicate()
	_check(executor.call("try_cast", runtime.get("players")[1]), "实际原骷髅技能启动")
	for id: int in runtime.get("players"):
		runtime.get("players")[id].body.position = Vector2(500 + id, 500)
	runtime.call("synchronize")
	await create_timer(0.65).timeout
	executor.call("tick", 0.65)
	_check(model.players == before, "玩家及时离开后原范围判定允许攻击落空，不追加追踪命中")
	_check(not is_instance_valid(executor.get("runner")) and executor.call("busy"), "伤害步骤已结束，但动画未结束时仍保持出招状态")
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	var target: Node = (load("res://scripts/hub/coop_map_player.gd") as Script).new()
	target.position = Vector2(700, 700)
	var point: Vector2 = body.position
	_check(controller.call("_step_native_enemy", body, executor, target), "目标远离时AI仍消耗本次出招，不转入追逐")
	_check(body.position == point and body.sprite.animation == &"slash", "骷髅留在原地完成斩击动画")
	await create_timer(0.55).timeout
	executor.call("tick", 0.55)
	_check(not executor.call("busy") and not body.call("is_attack_committed"), "真实原1秒斩击播完后解除动作忙碌")
	controller.free()
	target.free()
	model.close_execution()
	fixture["viewport"].free()


func _check_interrupted_slash() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var executor: Node = fixture["executor"]
	var body: Node = runtime.get("enemies")[0]
	var model: CoopCombatState = fixture["model"]
	_check(executor.call("try_cast", runtime.get("players")[1]), "中断场景先发动原斩击")
	var before: Dictionary = model.players.duplicate()
	runtime.get("players")[1].stats_controller.final_stats["crit_chance"] = 0.0
	runtime.call("submit_hit", true, 1, 0, 1.0, &"basic_attack", 0.0)
	executor.call("tick", 0.0)
	_check(not body.call("is_attack_committed") and not executor.call("busy"), "真实短硬直仍能中断攻击，不会被动画优先级保护")
	await create_timer(0.6).timeout
	_check(model.players == before, "硬直中断后不会补结算原延迟斩击")
	model.close_execution()
	fixture["viewport"].free()


func _check_death_lifecycle() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var body: Node = runtime.get("enemies")[0]
	runtime.get("players")[1].stats_controller.final_stats["crit_chance"] = 0.0
	body.call("play_committed_attack", &"slash")
	body.sprite.speed_scale = 0.0
	body.velocity = Vector2(100, 0)
	runtime.call("submit_hit", true, 1, 0, 10000.0, &"basic_attack", 0.0)
	_check(model.result == "胜利" and body.get("defeated") and body.visible, "最后一击立即开始死亡动画，但不立即隐藏")
	_check(body.sprite.animation == &"die" and body.sprite.speed_scale == 1.0 and not body.call("is_attack_committed"), "死亡覆盖出招及停帧")
	_check(body.velocity.is_zero_approx() and body.collision_layer == 0 and body.collision_mask == 0 and not body.label.visible, "死亡立即停移并取消碰撞和血量文字")
	var point: Vector2 = body.position
	body.call("move_authority", Vector2.RIGHT, 1.0)
	_check(body.position == point, "死亡身体不能被AI继续移动")
	var controller: Node = (load("res://scripts/hub/coop_combat_controller.gd") as Script).new()
	controller.set("state", model)
	controller.set("shared_runtime", runtime)
	controller.set("enemies", runtime.get("enemies"))
	_check(controller.call("_result_transition_delay") >= body.call("defeat_remaining_seconds"), "胜利过场至少保留剩余死亡动画时间")
	var packet: Dictionary = controller.call("_snapshot")
	_check(CoopCombatState.valid_snapshot(packet, model.players.keys(), model.expected_loadouts) and packet["enemies"][0]["animation"] == "die", "致命伤当帧即发送合法死亡动画快照")
	var client: Node = _native_body(body.sprite.sprite_frames)
	fixture["viewport"].add_child(client)
	client.call("display", 0.0, &"die")
	_check(client.visible and client.sprite.animation == &"die", "客户端血量归零同样先播放死亡动画")
	_check_duplicate_death(client)
	await _check_dead_feedback(runtime, client, fixture["viewport"])
	await create_timer(body.call("defeat_remaining_seconds") + 0.15).timeout
	_check(not body.visible and body.get("defeat_finished") and not client.visible, "真实死亡动画播完后房主与客户端都隐藏")
	body.call("display", 0.0, &"die")
	client.call("display", 25.0, &"walk")
	_check(not body.visible and not client.visible and client.health == 0.0, "后续死亡或陈旧存活刷新不重播、不复活")
	controller.free()
	model.close_execution()
	fixture["viewport"].free()


func _check_duplicate_death(body: Node) -> void:
	body.sprite.set_frame_and_progress(1, 0.4)
	body.call("display", 0.0, &"die")
	_check(body.sprite.frame == 1 and is_equal_approx(body.sprite.frame_progress, 0.4), "重复死亡快照不会把动画重置到第一帧")
	body.call("display", 5.0, &"walk")
	_check(body.sprite.animation == &"die" and body.health == 0.0, "死亡过程中忽略过期的移动动画")


func _check_dead_feedback(runtime: Node, body: Node, parent: Node) -> void:
	var source: Node = (load(CoopEnemyCatalog.SCENES[0]) as PackedScene).instantiate()
	var presenter: Node = (load("res://scripts/hub/coop_enemy_feedback_presenter.gd") as Script).new()
	parent.add_child(presenter)
	presenter.call("configure", null, body, source)
	source.free()
	presenter.set("remote_frozen", true)
	presenter.set("visual_paused", true)
	presenter.set("freeze_paused", true)
	body.sprite.speed_scale = 0.0
	var data: Dictionary = runtime.call("feedback_snapshot", 0)
	_check(presenter.call("apply_presentation", data), "客户端接受真实死亡反馈状态")
	presenter.call("_process", 0.01)
	_check(body.sprite.animation == &"die" and body.sprite.speed_scale > 0.0, "冰冻、硬直表现不会覆盖或暂停死亡动画")
	_check(not presenter.get("remote_frozen") and not presenter.get("visual_paused") and not presenter.get("freeze_paused"), "死亡清除纯表现覆盖，不创建客户端伤害逻辑")
	await process_frame
	presenter.free()


func _check_death_fallbacks() -> void:
	var source: Node = _native_body()
	var original: SpriteFrames = source.sprite.sprite_frames
	var frames: SpriteFrames = original.duplicate(true)
	frames.set_animation_loop(&"die", true)
	var looped: Node = _native_body(frames)
	root.add_child(looped)
	looped.call("display", 0.0, &"die")
	await create_timer(looped.call("defeat_remaining_seconds") + 0.15).timeout
	_check(not looped.visible and looped.get("defeat_finished"), "误设循环的死亡动画也只播一轮，不永久残留")
	_check(not original.get_animation_loop(&"die"), "不修改共享原美术的循环配置")
	frames = original.duplicate(true)
	frames.remove_animation(&"die")
	var missing: Node = _native_body(frames)
	root.add_child(missing)
	missing.call("display", 0.0, &"die")
	_check(not missing.visible and missing.get("defeat_finished"), "缺失死亡素材时安全隐藏，不停在攻击末帧")
	looped.free()
	missing.free()
	source.free()
