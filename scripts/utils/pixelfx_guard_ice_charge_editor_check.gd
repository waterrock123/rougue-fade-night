extends "res://scripts/utils/pixelfx_second_batch_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_guard_assets()
	_check_guard_presenter()
	_check_charge_cleanup()
	_check_capture()
	_check_new_feedback_packets()
	_check_actual_statuses()
	_check_live_status_visuals()
	resources.clear()
	print("GUARD_ICE_CHARGE: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_guard_assets() -> void:
	for key: String in ["divine_shield", "ice_lance", "spell_charge"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		var animation: StringName = &"default" if key == "ice_lance" else &"active"
		_check(frames != null and frames.get_animation_loop(animation), key + " 原生循环图集")
	var profile: Dictionary = CoopManifestProfile.build(load("res://scenes/ability/manifest/Icepitonmanifest.tscn"))
	_check(profile["damage"] == 30.0 and profile["shape"].size == Vector2(29, 16), "冰锥伤害及碰撞不变")
	_check(is_equal_approx(profile["timelines"][&"start"]["duration"], 0.3), "冰锥原起始时间轴不变")
	var shield: Resource = load("res://status/shield_spell.tres")
	_check(shield.get("duration") == 60.0 and shield.get("effects")[0].get("value_per_stack") == 4.0, "护甲+4持续60秒")
	for name: String in ["shield", "haste"]:
		var ability: Node = (load("res://scenes/ability/guiren_%s_spell_ability.tscn" % name) as PackedScene).instantiate()
		_check(ability.get_node("Channel").get("channel_seconds") == 2.0 and ability.get_node("Channel").get_child_count() == 1, "原两秒吟唱和唯一增益子组件")
		ability.free()
	var preview: Node = _instantiate_editor_scene(load("res://scenes/ability/pixelfx_guard_ice_charge_preview.tscn"))
	root.add_child(preview)
	_check(preview.get("rows").size() == 3, "三项独立预览")
	preview.free()


func _check_guard_presenter() -> void:
	_check(PixelfxStatusSnapshot.valid({1: 12}, [1], []), "护甲和吟唱位合法")
	_check(not PixelfxStatusSnapshot.valid({1: 128}, [1], []), "拒绝未定义位")
	var actor: Node2D = Node2D.new()
	root.add_child(actor)
	var presenter: Node = (load("res://scripts/hub/pixelfx_status_presenter.gd") as GDScript).new()
	root.add_child(presenter)
	presenter.call("push", {1: 12}, {1: actor}, {})
	_check(presenter.get("views").size() == 2, "客户端创建护罩和蓄能")
	var charge: Node = presenter.get("views")["1_spell_charge"]
	presenter.call("push", {1: 12}, {1: actor}, {})
	_check(presenter.get("views")["1_spell_charge"] == charge, "重复快照不叠加")
	presenter.call("push", {1: 4}, {1: actor}, {})
	_check(presenter.get("views").size() == 1 and charge.is_queued_for_deletion(), "吟唱结束移除蓄能，保留护甲护罩")
	presenter.call("push", {}, {1: actor}, {})
	_check(presenter.get("views").is_empty(), "状态移除清理护罩")
	presenter.free()
	actor.free()


func _check_charge_cleanup() -> void:
	for completed: bool in [false, true]:
		var component: Node = (load("res://scripts/ability/component/pixelfx_channel.gd") as GDScript).new()
		var visual: Node2D = Node2D.new()
		root.add_child(visual)
		component.set("charge_visual", visual)
		component.call("_finish", completed)
		_check(visual.is_queued_for_deletion() and component.get("charge_visual") == null, "结束或取消立即清理本地蓄能")
		component.free()


func _check_capture() -> void:
	var runtime_script: GDScript = _preview_script("@tool\nextends Node\nvar runners: Dictionary = {}\n")
	var actor_script: GDScript = _preview_script("@tool\nextends Node2D\nvar is_dead: bool = false\nvar status_controller: Node\n")
	var status_script: GDScript = _preview_script("@tool\nextends Node\nfunc has_status(id: StringName) -> bool:\n\treturn id == &\"shield_spell\"\n")
	var runner_script: GDScript = _preview_script("@tool\nextends Node\nvar ability: Node\n")
	var channel_script: GDScript = _preview_script("@tool\nextends Node\nvar active_context: RefCounted = RefCounted.new()\n")
	var runtime: Node = runtime_script.new()
	var actor: Node = actor_script.new()
	var status: Node = status_script.new()
	var runner: Node = runner_script.new()
	var ability: Node = Node.new()
	var channel: Node = channel_script.new()
	channel.name = "Channel"
	ability.add_child(channel)
	runner.add_child(ability)
	runner.set("ability", ability)
	actor.add_child(status)
	actor.set("status_controller", status)
	runtime.add_child(actor)
	runtime.add_child(runner)
	runtime.get("runners")[1] = runner
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 12}, "真实捕获路径包含护甲和读条")
	channel.set("active_context", null)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 4}, "取消读条后快照只保留护甲")
	actor.set("is_dead", true)
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}).is_empty(), "死亡清空状态和吟唱表现")
	runtime.free()


func _preview_script(code: String) -> GDScript:
	var script: GDScript = GDScript.new()
	script.source_code = code
	_check(script.reload() == OK, "隔离只读快照宿主编译")
	return script

