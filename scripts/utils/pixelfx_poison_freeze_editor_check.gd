extends "res://scripts/utils/pixelfx_guard_ice_charge_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_new_status_assets()
	_check_freeze_lifecycle()
	_check_strike_event()
	_check_status_capture()
	_check_damage_classification()
	_check_guard_presenter()
	_check_capture()
	_check_actual_statuses()
	resources.clear()
	print("POISON_FREEZE_STRIKE: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_new_status_assets() -> void:
	for key: String in ["poisoned", "freeze_shell", "paralysis_strike"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		var animation: StringName = &"active" if key == "poisoned" else &"default"
		_check(frames != null and frames.get_frame_count(animation) >= 10, key + " 图集完整")
	var poison: Resource = load("res://status/poison.tres")
	_check(poison.get("duration") == 8.0 and poison.get("max_stacks") == 100, "中毒原8秒100层上限")
	_check(poison.get("effects")[0].get("damage_per_tick") == 1.0 and poison.get("effects")[0].get("tick_interval") == 1.0, "原每层每秒伤害保留")
	var freeze: Resource = load("res://status/freeze.tres")
	_check(freeze.get("duration") == 2.0 and freeze.get("effects").size() == 2, "冻结原控制时长与唯一控制效果保留")
	_check(not freeze.get("effects")[1].get("play_end_before_remove"), "冻结未实际结束前不提前碎裂")
	var paralysis: Resource = load("res://status/paralysis.tres")
	_check(paralysis.get("effects")[0].get("damage") == 50.0 and paralysis.get("effects")[0].get("consume_stacks_on_trigger") == 1, "原反噬50伤害只消费一层")
	_check(PixelfxStatusSnapshot.valid({1: 48}, [1], []) and not PixelfxStatusSnapshot.valid({1: 128}, [1], []), "中毒冻结位合法并拒绝未知位")
	_check(load("res://scenes/ability/pixelfx_status_live_preview.tscn") != null, "实际生命周期预览可加载")


func _check_freeze_lifecycle() -> void:
	var actor: Node2D = Node2D.new()
	actor.scale = Vector2.ONE * 0.3
	root.add_child(actor)
	var visual: Node2D = _instantiate_editor_scene(load("res://scenes/entity_aura_vfx/pixelfx_freeze_shell.tscn"))
	actor.add_child(visual)
	visual.call("_process", 0.2)
	var frame: int = visual.get_node("AnimatedSprite2D").frame
	visual.call("_process", 5.0)
	_check(visual.get_node("AnimatedSprite2D").frame == frame and not visual.get("ending"), "无论状态多长都保持冰壳，不按四秒自动解冻")
	_check(visual.global_scale.is_equal_approx(Vector2.ONE), "冰壳不继承角色模型缩放")
	actor.position = Vector2(40, 60)
	visual.call("_process", 0.0)
	_check(visual.global_position == actor.global_position, "冰壳跟随目标")
	visual.call("finish_vfx")
	visual.call("_process", 0.1)
	_check(visual.get("ending") and visual.get_node("AnimatedSprite2D").frame > frame, "实际解除后进入裂纹碎冰段")
	visual.call("_process", 0.16)
	_check(visual.is_queued_for_deletion(), "碎冰纯装饰尾声后清理")
	actor.free()


func _check_strike_event() -> void:
	var data: Resource = _damage_fixture("", ["status", "paralysis", "lightning"])
	_check(PixelfxLibrary.damage_effect(data) == "paralysis_strike", "仅原麻痹反噬事件匹配落雷")
	data.set("final_damage", 0.0)
	_check(PixelfxLibrary.damage_effect(data).is_empty(), "零伤害不伪造落雷")
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(1, Vector2.ZERO, "50", Color.WHITE, true, "damage", "paralysis_strike")
	_check(CoopDamageFeedbackState.valid(state.snapshot(), [1], []), "原伤害反馈协议接受落雷key")
	var bad: Array = state.snapshot()
	bad[0]["impact"] = "res://bad.tscn"
	_check(not CoopDamageFeedbackState.valid(bad, [1], []), "拒绝任意网络资源路径")


func _check_status_capture() -> void:
	var actor_script: GDScript = _preview_script("@tool\nextends Node2D\nvar is_dead: bool = false\nvar status_controller: Node\n")
	var status_script: GDScript = _preview_script("@tool\nextends Node\nvar mask: int = 48\nfunc has_status(id: StringName) -> bool:\n\treturn (id == &\"poison\" and (mask & 16) != 0) or (id == &\"freeze\" and (mask & 32) != 0)\n")
	var actor: Node = actor_script.new()
	var status: Node = status_script.new()
	actor.add_child(status)
	actor.set("status_controller", status)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 48}, "权威捕获中毒和冻结状态")
	status.set("mask", 32)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 32}, "中毒移除只清除对应表现位")
	actor.set("is_dead", true)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}).is_empty(), "死亡不保留冰壳或中毒标记")
	actor.free()
	var target: Node2D = Node2D.new()
	root.add_child(target)
	var visual: Node2D = _instantiate_editor_scene(load("res://scenes/entity_aura_vfx/pixelfx_freeze_shell.tscn"))
	target.add_child(visual)
	var presenter: Node = (load("res://scripts/hub/pixelfx_status_presenter.gd") as GDScript).new()
	presenter.get("views")["1_freeze_shell"] = visual
	presenter.call("push", {1: 32}, {1: target}, {})
	_check(presenter.get("views")["1_freeze_shell"] == visual and not visual.get("ending"), "重复冻结快照不重播冰壳")
	presenter.call("push", {}, {1: target}, {})
	_check(visual.get("ending") and presenter.get("views").is_empty(), "权威解除后只播放碎冰尾声")
	presenter.free()
	target.free()
