## 在编辑器隔离执行生产表现脚本，检查范围、生命周期、脉冲与瞬移落点。
extends "res://scripts/utils/pixelfx_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["res://scripts/vfx/pixelfx_stream_visual.gd", "res://scripts/vfx/pixelfx_rune_visual.gd", "res://scripts/ability/component/pixelfx_teleport_to_cursor.gd", "res://scripts/vfx/pixelfx_preview.gd"]:
		_check((load(path) as GDScript).reload() == OK, "编译 " + path)
	_check_batch3_frames()
	_check_batch3_bindings()
	_check_stream()
	_check_rune()
	_check_teleport_endpoints()
	_check(checks >= 45, "第三批全部检查执行完毕")
	resources.clear()
	print("PIXELFX_BATCH3: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_batch3_frames() -> void:
	for key: String in ["flamethrower", "rune_circle", "blink_out", "blink_in"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		_check(frames != null and frames.has_animation(&"default"), key + " 图集加载")
		var count: int = frames.get_frame_count(&"default")
		_check(count >= 16, key + " 完整动画")
		_check(is_equal_approx(count / frames.get_animation_speed(&"default"), float(PixelfxLibrary.definition(key)["duration"])), key + " 视觉时长")
		_check(frames.get_animation_loop(&"default") == (key in ["flamethrower", "rune_circle"]), key + " 循环标记")
		if key.begins_with("blink"):
			_check(frames.get_frame_texture(&"default", count - 1).get_image().is_invisible(), key + " 透明收尾")
	var preview: Node = _instantiate_editor_scene(load("res://scenes/ability/pixelfx_third_batch_preview.tscn"))
	root.add_child(preview)
	_check(preview.get("rows").size() == 4, "新增三技能四份素材的独立预览")
	preview.free()


func _check_batch3_bindings() -> void:
	var stream: Node = (load("res://scenes/ability/manifest/flamethrower_stream_manifest.tscn") as PackedScene).instantiate()
	_check(stream.get("lifetime") == 5.0 and stream.get("tick_interval") == 0.2, "喷火持续5秒、每0.2秒伤害")
	_check(stream.get("max_range") == 120.0 and stream.get("angle_degrees") == 40.0 and stream.get("damage") == 10.0, "喷火范围角度和伤害不变")
	_check(stream.has_node("PixelfxVisual") and stream.get("hit_status") != null and stream.get("caster_status") != null, "喷火保留命中及施法状态")
	stream.free()
	var area: Node = (load("res://scenes/ability/manifest/guiren_lightning_circle_manifest.tscn") as PackedScene).instantiate()
	_check(area.get("radius") == 80.0 and area.get("damage") == 8.0, "雷阵半径与伤害不变")
	_check(area.get("pulse_count") == 4 and area.get("pulse_interval") == 1.0 and area.get("initial_delay") == 1.0, "雷阵四跳首次1秒不变")
	_check(area.get("status_only_last_pulse") and area.has_node("PixelfxVisual"), "雷阵末跳控制不变")
	area.free()
	var step: Node = (load("res://scenes/ability/guiren_arcane_step_ability.tscn") as PackedScene).instantiate()
	_check(step.get_node("Teleport").get("max_distance") == 160.0 and step.get_node("Teleport").get("exec_delay") == 0.0, "瞬移距离与执行时序不变")
	_check(step.has_node("Guard") and step.get_node("Teleport").get_script().get_base_script().resource_path.ends_with("ability_teleport_to_cursor.gd"), "继承原瞬移与落点防御逻辑")
	step.free()


func _visual_area() -> Node2D:
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends Node2D\nvar cast_context: Resource\nvar finished: bool = false\nvar elapsed: float = 0.0\nvar active: bool = false\nvar emitted: int = 0\nvar radius: float = 80.0\nvar initial_delay: float = 1.0\nvar pulse_interval: float = 1.0\nvar pulse_count: int = 4\n"
	_check(script.reload() == OK, "隔离只读属性宿主")
	return script.new()


func _check_stream() -> void:
	var host: Node2D = _visual_area()
	root.add_child(host)
	var visual: Node2D = (load("res://scripts/vfx/pixelfx_stream_visual.gd") as GDScript).new()
	host.add_child(visual)
	visual.call("_process", 0.0)
	_check(not visual.visible, "喷火未激活不展示")
	host.set("cast_context", Resource.new())
	host.position = Vector2(80, 60)
	host.rotation = PI * 0.75
	host.scale = Vector2.ONE * 0.3
	host.set("elapsed", 0.8)
	visual.call("_process", 0.0)
	_check(visual.visible and visual.global_position.is_equal_approx(host.global_position), "喷火跟随施法者")
	_check(is_equal_approx(visual.global_rotation, host.global_rotation) and visual.global_scale.is_equal_approx(Vector2.ONE), "喷火跟随原瞄准、不继承人物缩放")
	_check(visual.get("sprite").frame == 16, "喷火采样原生命周期")
	host.set("finished", true)
	visual.call("_process", 0.0)
	_check(not visual.visible, "喷火结束不残留")
	host.free()


func _check_rune() -> void:
	var host: Node2D = _visual_area()
	root.add_child(host)
	var visual: Node2D = (load("res://scripts/vfx/pixelfx_rune_visual.gd") as GDScript).new()
	host.add_child(visual)
	visual.call("_process", 0.0)
	_check(not visual.visible, "法阵未激活隐藏")
	host.set("active", true)
	host.set("elapsed", 0.5)
	visual.call("_process", 0.0)
	_check(visual.visible and is_equal_approx(visual.modulate.a, 0.5), "首跳前仅展示预告符文")
	_check(visual.scale.is_equal_approx(Vector2.ONE * 1.6), "俯视法阵匹配80范围")
	for index: int in range(1, 5):
		host.set("emitted", index)
		host.set("elapsed", float(index))
		visual.call("_process", 0.0)
		_check(is_equal_approx(visual.modulate.a, 1.0), "第%d个真实脉冲闪亮" % index)
		visual.call("_process", 0.1)
		_check(is_equal_approx(visual.get("glow"), 0.6) and host.get("emitted") == index, "重复显示不产生脉冲")
	host.set("elapsed", 4.3)
	visual.call("_process", 0.3)
	_check(is_zero_approx(visual.modulate.a), "原0.3秒尾声内淡出")
	host.free()


func _check_teleport_endpoints() -> void:
	var host: Node2D = Node2D.new()
	root.add_child(host)
	var component: Node = (load("res://scripts/ability/component/pixelfx_teleport_to_cursor.gd") as GDScript).new()
	component.call("show_endpoints", host, Vector2(30, 50), Vector2(30, 50))
	_check(host.get_child_count() == 0, "完全被墙阻挡不伪造折跃")
	component.call("show_endpoints", host, Vector2(30, 50), Vector2(90, 70))
	_check(host.get_child_count() == 2, "有效折跃只有起点和落点两份表现")
	_check(host.get_child(0).global_position == Vector2(30, 50) and host.get_child(1).global_position == Vector2(90, 70), "表现使用实际起点及受阻后的真实落点")
	for visual: Node in host.get_children():
		visual.call("_process", 0.41)
		_check(visual.is_queued_for_deletion(), "折跃表现独立结束")
	component.free()
	host.free()
