extends "res://scripts/utils/pixelfx_poison_freeze_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_bleed_bindings()
	_check_bounty_visual()
	_check_bleed_snapshot()
	_check_new_feedback_packets()
	_check_actual_statuses()
	resources.clear()
	print("BLEED_BOUNTY: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_bleed_bindings() -> void:
	var bleed: Resource = load("res://status/bleed.tres")
	_check(bleed.get("duration") == 30.0 and bleed.get("max_stacks") == 50 and bleed.get("max_duration") == 30.0, "流血时长、层数上限保持原样")
	var tick: Resource = bleed.get("effects")[0]
	_check(tick.get("tick_interval") == 5.0 and tick.get("damage_per_tick") == 1.0 and tick.get("stat_penalty_per_tick") == -1.0, "原五秒跳伤和属性惩罚不变")
	_check(bleed.get("effects").size() == 2 and not bleed.get("effects")[1].get("play_end_before_remove"), "仅增加随状态清理的视觉效果")
	var frames: SpriteFrames = PixelfxLibrary.frames("bleeding")
	_check(frames.get_animation_loop(&"active") and frames.get_frame_count(&"active") == 48, "流血离线图集循环")
	_check(not PixelfxLibrary.enabled("power_gain"), "电力获得未接入运行白名单")
	var mark: Resource = load("res://status/bounty_mark.tres")
	_check(mark.get("duration") == 6.0 and not mark.get("dispellable"), "原六秒标记规则保持")
	_check(load("res://scenes/ability/pixelfx_bleed_bounty_preview.tscn") != null, "两项独立预览加载")


func _check_bounty_visual() -> void:
	var actor_script: GDScript = _preview_script("@tool\nextends Node2D\nvar is_dead: bool = false\n")
	var actor: Node2D = actor_script.new()
	actor.scale = Vector2.ONE * 0.3
	actor.position = Vector2(60, 90)
	root.add_child(actor)
	var visual: Node2D = (load("res://scripts/ability/manifest/bounty_mark_visual.gd") as GDScript).new()
	actor.add_child(visual)
	visual.call("_process", 0.1)
	_check(visual.global_scale.is_equal_approx(Vector2.ONE) and visual.global_rotation == 0.0, "准星保持世界像素比例")
	_check(visual.global_position == Vector2(60, 72), "围绕目标上半身，不覆盖脚部")
	actor.position = Vector2(80, 100)
	visual.call("_process", 0.1)
	_check(visual.global_position == Vector2(80, 82), "标记跟随实际目标")
	actor.set("is_dead", true)
	visual.call("_process", 0.1)
	_check(visual.is_queued_for_deletion(), "死亡后标记清理")
	actor.free()


func _check_bleed_snapshot() -> void:
	_check(PixelfxStatusSnapshot.valid({1: 64}, [1], []) and not PixelfxStatusSnapshot.valid({1: 128}, [1], []), "流血新增位合法，未知位拒绝")
	var actor_script: GDScript = _preview_script("@tool\nextends Node2D\nvar is_dead: bool = false\nvar status_controller: Node\n")
	var status_script: GDScript = _preview_script("@tool\nextends Node\nvar active: bool = true\nfunc has_status(id: StringName) -> bool:\n\treturn active and id == &\"bleed\"\n")
	var actor: Node2D = actor_script.new()
	var status: Node = status_script.new()
	actor.add_child(status)
	actor.set("status_controller", status)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 64}, "权威捕获真实流血状态")
	status.set("active", false)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}).is_empty(), "流血解除后快照移除")
	root.add_child(actor)
	var presenter: Node = (load("res://scripts/hub/pixelfx_status_presenter.gd") as GDScript).new()
	presenter.call("push", {1: 64}, {1: actor}, {})
	var visual: Node = presenter.get("views")["1_bleeding"]
	presenter.call("push", {1: 64}, {1: actor}, {})
	_check(presenter.get("views").size() == 1 and presenter.get("views")["1_bleeding"] == visual, "重复快照不会堆叠血滴")
	presenter.call("push", {}, {1: actor}, {})
	_check(presenter.get("views").is_empty() and visual.is_queued_for_deletion(), "客户端清理结束状态")
	presenter.free()
	actor.free()
