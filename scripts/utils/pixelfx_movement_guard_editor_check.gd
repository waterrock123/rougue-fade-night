extends "res://scripts/utils/pixelfx_combat_batch_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_movement_assets()
	_check_slide_visual()
	await _check_guard_visual_trigger()
	_check_damage_classification()
	resources.clear()
	print("MOVEMENT_GUARD: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_movement_assets() -> void:
	_check(load("res://scenes/ability/pixelfx_movement_guard_preview.tscn") != null, "三项隔离预览可加载")
	_check(PixelfxLibrary.frames("sidestep_wind").get_animation_loop(&"active"), "风痕循环图集")
	_check(not PixelfxLibrary.frames("guard_block").get_animation_loop(&"default"), "普通格挡短动画")
	var ability: Node = (load("res://scenes/ability/shock_wave.tscn") as PackedScene).instantiate()
	var group: Node = ability.get_node("ShockWaveEffectGroup")
	var spawn: Node = group.get_node("SpawnShockWaveManifest")
	_check(spawn.get("forward_offset") == 0.0 and spawn.get("presentation_only"), "圆环对齐实际中心，仅为表现")
	_check(group.get("delay") == 0.18 and group.get_node("AbilityDealDamage").get("exec_delay") == 0.4, "原震荡波伤害时序")
	_check(group.get_node("AbilityGetTargets").get("radius") == 80.0 and group.get_node("AbilityDealDamage").get("damage") == 25.0, "原80范围25伤害")
	_check(group.get_node("AbilityKnockbackTargets").get("distance") == 95.0, "原95击退")
	var visual: Node = CoopManifestVisual.create(spawn.get("manifest_scene"))
	_check(is_equal_approx(CoopManifestVisual.duration(visual), 0.5) and visual.get_script() == null, "圆环可由原联机纯表现安全采样")
	_check(is_equal_approx(100.0 * float(spawn.get("scale_multiplier")), 80.0), "圆环视觉半径匹配判定")
	visual.free()
	ability.free()


func _check_slide_visual() -> void:
	var actor: Node2D = Node2D.new()
	actor.scale = Vector2.ONE * 0.3
	root.add_child(actor)
	PixelfxSidestepVisual.sync(actor, true, Vector2.UP)
	var wind: Node2D = actor.get_node("PixelfxSidestep")
	_check(wind.global_scale.is_equal_approx(Vector2.ONE) and is_equal_approx(wind.global_rotation, -PI / 2.0), "风痕按实际方向，不继承角色缩放")
	PixelfxSidestepVisual.sync(actor, true, Vector2.UP)
	_check(actor.get_node("PixelfxSidestep") == wind, "重复slide快照不重复生成")
	actor.position = Vector2(-10, 0)
	wind.call("_process", 0.1)
	_check(is_equal_approx(absf(wind.global_rotation), PI) and wind.global_position == actor.global_position, "实际身体运动可修正远端风痕方向")
	PixelfxSidestepVisual.sync(actor, false, Vector2.ZERO)
	_check(wind.is_queued_for_deletion() and not wind.visible, "射击/取消阶段立即清理风痕")
	PixelfxSidestepVisual.sync(actor, true, Vector2.RIGHT)
	var new_wind: Node = actor.get_node("PixelfxSidestep")
	var component: Node = (load("res://scripts/ability/component/pixelfx_move_then_trigger.gd") as GDScript).new()
	component.set("visual_actor", actor)
	component.call("_finish", false)
	_check(new_wind.is_queued_for_deletion() and component.get("visual_actor") == null, "原滑步取消入口清理独立视觉引用")
	component.free()
	actor.free()


func _check_guard_visual_trigger() -> void:
	var script: GDScript = _preview_script('extends "res://scripts/ability/component/pixelfx_directional_guard.gd"\nvar events: int = 0\nvar frontal: bool = true\nfunc _can_continue() -> bool:\n\treturn true\nfunc _is_frontal_attack(_data: DamageData) -> bool:\n\treturn frontal\nfunc _show_block(_actor: Node2D, _direction: Vector2) -> void:\n\tevents += 1\n')
	var guard: Node = script.new()
	var actor: Node2D = (load("res://scripts/entity/entity.gd") as GDScript).new()
	var context_script: GDScript = load("res://scripts/ability/core/ability_context.gd")
	var context: RefCounted = context_script.new(actor, null)
	guard.set("active_context", context)
	guard.set("elapsed", 0.5)
	var data: Resource = _damage_fixture("")
	data.set("final_damage", 100.0)
	guard.call("_on_incoming", data)
	await process_frame
	_check(is_equal_approx(data.get("final_damage"), 40.0) and guard.get("events") == 1, "原普通格挡减伤60%后只发一次表现")
	guard.set("elapsed", 0.1)
	data.set("final_damage", 100.0)
	guard.call("_on_incoming", data)
	await process_frame
	_check(is_equal_approx(data.get("final_damage"), 10.0) and guard.get("events") == 1, "精准格挡保持90%减伤，不重复普通护障")
	guard.set("elapsed", 0.5)
	guard.set("frontal", false)
	data.set("final_damage", 100.0)
	guard.call("_on_incoming", data)
	await process_frame
	_check(data.get("final_damage") == 100.0 and guard.get("events") == 1, "未减伤时不伪造护障")
	guard.free()
	actor.free()
