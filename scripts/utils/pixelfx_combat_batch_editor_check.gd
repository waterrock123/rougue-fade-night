extends "res://scripts/utils/pixelfx_poison_freeze_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_combat_bindings()
	_check_critical()
	_check_radial_visual()
	_check_revive_order()
	_check_heal_events()
	resources.clear()
	print("COMBAT_BATCH: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_combat_bindings() -> void:
	for key: String in ["critical_hit", "revive_wings"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		_check(frames != null and not frames.get_animation_loop(&"default"), key + " 一次性原生动画")
		_check(frames.get_frame_texture(&"default", frames.get_frame_count(&"default") - 1).get_image().is_invisible(), key + " 透明尾帧")
	for kind: String in ["fire", "lightning"]:
		var area: Node = (load("res://scenes/ability/manifest/guiren_biphasic_%s_manifest.tscn" % kind) as PackedScene).instantiate()
		_check(area.get("radius") == 120.0 and area.get("damage") == 30.0, "双相原半径和基础伤害")
		_check(area.get("initial_delay") == (0.0 if kind == "fire" else 0.4), "双相0.4秒间隔不变")
		_check(area.get_node("VisualRoot").get_script().resource_path.ends_with("pixelfx_biphasic_visual.gd"), "绑定纯表现节点")
		area.free()
	var preview: Node = _instantiate_editor_scene(load("res://scenes/ability/pixelfx_combat_batch_preview.tscn"))
	root.add_child(preview)
	_check(preview.get("rows").size() == 4, "四份素材独立预览")
	preview.free()


func _check_critical() -> void:
	var data: Resource = _damage_fixture("108")
	data.set("is_crit", true)
	_check(PixelfxLibrary.damage_effect(data) == "critical_hit", "实际暴击替换普通枪弹反馈")
	data.set("is_miss", true)
	_check(PixelfxLibrary.damage_effect(data).is_empty(), "闪避不冒充暴击")
	data.set("is_miss", false)
	data.set("final_damage", 0.0)
	_check(PixelfxLibrary.damage_effect(data).is_empty(), "零伤害不播放暴击")
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(1, Vector2.ZERO, "10", Color.WHITE, true, "damage", "critical_hit")
	_check(CoopDamageFeedbackState.valid(state.snapshot(), [1], []), "暴击复用可信伤害反馈")
	var world: Node2D = Node2D.new()
	root.add_child(world)
	for index: int in range(20): PixelfxFeedbackVisual.play(world, "critical_hit", Vector2.ZERO)
	_check(world.get_child_count() == 16, "暴击装饰最多同时16份")
	world.free()


func _check_radial_visual() -> void:
	var script: GDScript = _preview_script("@tool\nextends Node2D\nvar active: bool = true\nvar emitted: int = 0\nvar elapsed: float = 0.2\nvar initial_delay: float = 0.4\n")
	var host: Node2D = script.new()
	root.add_child(host)
	var visual: Node2D = (load("res://scripts/vfx/pixelfx_biphasic_visual.gd") as GDScript).new()
	host.add_child(visual)
	visual.call("_process", 0.0)
	_check(not visual.visible, "实际脉冲发出之前不显示命中")
	host.set("elapsed", 0.5)
	host.set("emitted", 1)
	visual.call("_process", 0.0)
	_check(visual.visible and visual.get("sprite").frame > 0, "只按原时间推进表现")
	_check(host.get("elapsed") == 0.5 and host.get("emitted") == 1, "表现不修改时钟和脉冲")
	host.free()


func _check_revive_order() -> void:
	var source: String = FileAccess.get_file_as_string("res://relic_effect/prevent_death_once_effect.gd")
	source = source.replace("EventBus.combat_item_triggered.emit(entity, context.own_relic)", "pass")
	var body: String = source.substr(source.find("func _prevent_death(")).replace("RelicContext", "RefCounted").replace("Entity", "Node2D").replace("PixelfxFeedbackVisual.revive(entity)", "_wings(entity)")
	var helper_script: GDScript = _preview_script("@tool\nextends RefCounted\nvar usage_key: StringName = &\"used\"\nvar permanent_cost = null\nvar health_fraction: float = 0.2\nvar wing_count: int = 0\nfunc _wings(entity):\n\tassert(entity.current_health > 0.0)\n\twing_count += 1\n" + body)
	var actor_script: GDScript = _preview_script("@tool\nextends Node2D\nvar is_dead: bool = false\nvar current_health: float = 0.0\nvar stats_controller = null\nfunc get_runtime_max_health() -> float:\n\treturn 100.0\nfunc apply_heal(amount: float):\n\tcurrent_health += amount\n")
	var ctx_script: GDScript = _preview_script("@tool\nextends RefCounted\nvar owner: Node\n")
	var helper: RefCounted = helper_script.new()
	var actor: Node2D = actor_script.new()
	var ctx: RefCounted = ctx_script.new()
	ctx.set("owner", actor)
	helper.call("_prevent_death", ctx)
	_check(actor.get("current_health") == 20.0 and helper.get("wing_count") == 1, "20%生命成功恢复后立即播放光翼")
	actor.set("current_health", 0.0)
	helper.call("_prevent_death", ctx)
	_check(helper.get("wing_count") == 1, "已使用过不重复复活或播放光翼")
	actor.free()
