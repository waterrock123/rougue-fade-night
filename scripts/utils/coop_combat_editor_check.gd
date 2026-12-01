## 共斗伤害与结果隔离检查，叠加已有真实物理与底层回环测试，不启动完整游戏。
extends "res://scripts/utils/coop_map_movement_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	for path: String in ["res://scripts/hub/coop_combat_controller.gd", "res://scripts/hub/coop_combat_enemy.gd", "res://scripts/hub/coop_combat_state.gd"]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and script.reload() == OK, "战斗脚本编译：" + path)
	_check_combat()
	_check_packets()
	_check_aim_conversion()
	_check_downed_animation()
	_check_departure_session()
	_check_departure_assets()
	_check_static_map()
	_check_map_inputs()
	_check_map_snapshots()
	_check_map_lifecycle()
	await _check_physics_movement()
	await _check_network()
	print("共斗测试战斗编辑器检查：%d项，失败%d项；未启动完整游戏，完整RPC和双窗口手感需实测。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _model() -> CoopCombatState:
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22])
	return model


func _check_combat() -> void:
	var model: CoopCombatState = _model()
	_check(model.request_attack(22, 1, Vector2.RIGHT), "存活玩家可攻击")
	_check(not model.request_attack(22, 1, Vector2.LEFT), "重复包不会重复发射")
	_check(not model.request_attack(22, 2, Vector2.RIGHT), "冷却由房主判定")
	model.tick(model.skills.definition(22, 0).cooldown_seconds() + 0.01)
	_check(model.request_attack(22, 3, Vector2.RIGHT), "冷却后可再次攻击")
	_check(not model.request_attack(99, 1, Vector2.RIGHT), "未知身份不能攻击")
	_check(not model.request_attack(1, 1, Vector2(NAN, 0)), "拒绝非法瞄准")
	_check(model.apply_damage(true, 1, 999) == 30 and model.result.is_empty(), "一个玩家倒地不结束战斗")
	_check(not model.request_attack(1, 2, Vector2.RIGHT), "倒地玩家不能攻击")
	model.apply_damage(true, 22, 30)
	_check(model.result == "失败", "全员倒地判负")
	_check(model.apply_damage(false, 0, 100) == 0, "结算后冻结伤害")
	model = _model()
	for id: int in range(3):
		model.apply_damage(false, id, 25)
	_check(model.result == "胜利", "全部敌人死亡判胜")
	_check(model.apply_damage(true, 1, 10) == 0, "胜利后不能残留扣血")
	model.begin([1, 22])
	_check(model.result.is_empty() and model.players[1] == 30 and model.shots[22] == 0, "新战斗不继承旧伤害、射击计数与结果")


func _packet() -> Dictionary:
	var rows: Array = []
	for id: int in range(3):
		rows.append({"id": id, "position": Vector2(10, 10), "health": 25.0, "animation": "walk", "left": false})
	return {"players": {1: 30.0, 22: 20.0}, "enemies": rows, "bullets": {1: {"position": Vector2.ZERO, "direction": Vector2.RIGHT}}, "result": ""}


func _check_packets() -> void:
	_check(CoopCombatState.valid_snapshot(_packet(), [1, 22]), "完整帧可校验")
	for key: String in ["players", "enemies", "bullets", "result"]:
		var bad: Dictionary = _packet()
		bad[key] = 123
		_check(not CoopCombatState.valid_snapshot(bad, [1, 22]), "拒绝坏字段：" + key)
	var bad: Dictionary = _packet()
	bad["players"][22] = NAN
	_check(not CoopCombatState.valid_snapshot(bad, [1, 22]), "拒绝NaN生命")
	bad = _packet()
	bad["enemies"][1]["id"] = 0
	_check(not CoopCombatState.valid_snapshot(bad, [1, 22]), "拒绝重复敌人ID")
	var round_trip: Dictionary = bytes_to_var(var_to_bytes(_packet()))
	_check(CoopCombatState.valid_snapshot(round_trip, [1, 22]), "战斗帧可通过网络序列化往返")


func _check_aim_conversion() -> void:
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends RefCounted\n" + _source("res://scripts/hub/coop_departure_panel.gd", "aim_from_view")
	_check(script.reload() == OK, "实际瞄准换算可编译")
	var helper: RefCounted = script.new()
	var canvas: Transform2D = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(-500, 212))
	var aim: Vector2 = helper.call("aim_from_view", Vector2(275, 175), Vector2(500, 350), Vector2(1000, 700), canvas, Vector2(500, 69))
	_check(aim.is_equal_approx(Vector2(25, 0)), "相机缩放和UI拉伸后依旧瞄准鼠标，而不是子视口原点")
	_check(helper.call("aim_from_view", Vector2(800, 600), Vector2(500, 350), Vector2(1000, 700), canvas, Vector2.ZERO) == Vector2.ZERO, "点击地图外的按钮不会误射")


func _check_downed_animation() -> void:
	var script: GDScript = _render_actor_script()
	if not script.can_instantiate():
		return
	var actor: CharacterBody2D = script.new()
	var sprite: AnimatedSprite2D = actor.get("animated_sprite")
	var original: SpriteFrames = load("res://sprite_frames/new_scount_frames.tres") as SpriteFrames
	_check(original.has_animation(&"die") and original.get_frame_count(&"die") > 1, "浪子存在完整战败动画")
	var frames: SpriteFrames = original.duplicate() as SpriteFrames
	frames.set_animation_loop(&"die", true)
	sprite.sprite_frames = frames
	actor.set("downed", true)
	actor.call("_update_character_animation", 0.0)
	_check(sprite.animation == &"die" and sprite.frame == 0, "倒地从战败动画首帧开始")
	actor.call("_update_character_animation", 0.1)
	_check(sprite.frame > 0 and sprite.frame < frames.get_frame_count(&"die") - 1, "倒地动画会正常逐帧推进")
	actor.call("_update_character_animation", 10.0)
	var last: int = frames.get_frame_count(&"die") - 1
	_check(sprite.frame == last and not sprite.is_playing(), "循环资源也只播放一次并停在最后一帧")
	for index: int in range(30):
		actor.call("_update_character_animation", 0.1)
	_check(sprite.animation == &"die" and sprite.frame == last, "持续生命同步和动画更新不重播、不覆盖战败姿态")
	_check(not original.get_animation_loop(&"die") and frames.get_animation_loop(&"die"), "没有修改共享动画的循环配置")
	actor.set("downed", false)
	actor.call("_update_character_animation", 0.1)
	_check(actor.get("downed_animation") == &"", "离开倒地状态重置一次性播放记录")
	sprite.free()
	actor.get("name_label").free()
	actor.get("camera").free()
	actor.free()
