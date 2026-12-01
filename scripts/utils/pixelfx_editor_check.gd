## 特效专项：在编辑器中隔离执行，不启动主游戏、不改变结算。
extends "res://scripts/utils/coop_damage_feedback_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["res://scripts/vfx/pixelfx_library.gd", "res://scripts/vfx/pixelfx_feedback_visual.gd", "res://scripts/vfx/slash_hit_feedback.gd", "res://scripts/ability/manifest/pixelfx_visual_manifest.gd", "res://scripts/utils/pixelfx_offline_export.gd", "res://scripts/hub/coop_combat_controller.gd", "res://scripts/ui/coop_damage_feedback_presenter.gd"]:
		_check((load(path) as GDScript).reload() == OK, "编译 " + path)
	_check_atlases()
	_check_visual_strip()
	_check_effect_packets()
	_check_hit_facing_packets()
	_check_heal_visuals()
	_check_heal_events()
	await _check_slash_visuals()
	_check(checks >= 58, "专项完整执行，包含斩击方向检查")
	resources.clear()
	print("PIXELFX_CHECK: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_atlases() -> void:
	for key: String in ["hit_spark", "fireball_explosion", "heal"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		_check(frames != null and not frames.get_animation_loop(&"default"), key + " 本地图集非循环")
		var count: int = frames.get_frame_count(&"default")
		_check(count == (18 if key == "heal" else 11), key + " 完整帧数")
		var seconds: float = count / frames.get_animation_speed(&"default")
		_check(is_equal_approx(seconds, float(PixelfxLibrary.definition(key)["duration"])), key + " 独立视觉时长")
		var last: Texture2D = frames.get_frame_texture(&"default", count - 1)
		_check(last.get_image().is_invisible(), key + " 尾帧透明，不突然截断")
	_check(PixelfxLibrary.frames("untrusted/path") == null, "资源只接受本地白名单")
	var slash: Node = _instantiate_editor_scene(load("res://scenes/ability/manifest/slash_ability_manifest.tscn"))
	var original: SpriteFrames = slash.get_node("AnimatedSprite2D").sprite_frames
	_check(original.get_frame_count(&"default") == 4 and original.get_animation_speed(&"default") == 13.0, "挥剑原四帧13fps不变")
	slash.free()


func _check_visual_strip() -> void:
	var scene: PackedScene = load("res://scenes/ability/manifest/guiren_fireball_explosion_visual.tscn")
	var visual: Node2D = CoopManifestVisual.create(scene)
	_check(visual.get_script() == null and visual.get_child_count() == 1, "联机剥离业务脚本，只保留视觉树")
	var sprite: AnimatedSprite2D = visual.get_node("AnimatedSprite2D")
	CoopManifestVisual.sample(visual, 0.5)
	_check(sprite.frame == 5 and not sprite.is_playing(), "迟到事件按年龄直接采样，不重新播放")
	_check(is_equal_approx(CoopManifestVisual.duration(visual), 0.35), "爆炸仍占原0.35秒窗口")
	_check(sprite.position == Vector2(-75, -98) and not sprite.centered, "爆炸图集原点正确")
	visual.free()
	var single: Node = _instantiate_editor_scene(scene)
	root.add_child(single)
	single.call("_activate", null)
	single.call("_update_pulse", 0.5)
	_check(single.get_node("AnimatedSprite2D").frame == 5, "单人Manifest使用同一图集时间轴")
	PixelfxLibrary.definitions["fireball_explosion"]["enabled"] = false
	single.call("_activate", null)
	_check(not single.get_node("AnimatedSprite2D").visible, "关闭图集时回退原脉冲")
	_check(single.get("radius") == 90.0 and single.get("duration") == 0.35, "原脉冲范围与窗口保留")
	PixelfxLibrary.definitions["fireball_explosion"]["enabled"] = true
	single.free()


func _check_effect_packets() -> void:
	var state: CoopAreaSkillState = CoopAreaSkillState.new()
	state.add_effect("explosion", Vector2.ZERO)
	state.add_effect("slash_hit", Vector2.ONE)
	_check(CoopAreaSkillState.valid_snapshot(state.snapshot(), [], {}), "复用表现包支持爆炸及斩击火花")
	var bad: Dictionary = state.snapshot()
	bad["effects"][2]["kind"] = "res://arbitrary.gd"
	_check(not CoopAreaSkillState.valid_snapshot(bad, [], {}), "表现不接受网络任意资源路径")
	for index: int in range(30): state.add_effect("slash_hit", Vector2.ZERO)
	_check(state.effects.size() == 16 and state.effects[1]["kind"] == "explosion", "密集火花有上限且不挤掉已有爆炸")
	state.tick_visual(0.36)
	_check(state.effects.is_empty(), "现有表现窗口结束正常清理")
	_check(CoopLobbyRules.PROTOCOL >= 40, "新增火花朝向拒绝旧协议客户端")


func _check_heal_visuals() -> void:
	var target: Node2D = Node2D.new()
	root.add_child(target)
	target.global_position = Vector2(30, 40)
	var first: PixelfxFeedbackVisual = PixelfxFeedbackVisual.heal(target, 0.2)
	var second: PixelfxFeedbackVisual = PixelfxFeedbackVisual.heal(target, 0.1)
	_check(first == second and target.get_child_count() == 1, "同目标治疗光效只刷新不叠加")
	_check(first.sprite.frame == 3, "治疗从权威事件年龄取帧")
	target.global_position = Vector2(60, 90)
	first._process(0.01)
	_check(first.global_position == target.global_position, "治疗跟随目标脚部")
	PixelfxLibrary.definitions["heal"]["enabled"] = false
	_check(PixelfxFeedbackVisual.heal(target) == null, "本地可关闭装饰表现")
	PixelfxLibrary.definitions["heal"]["enabled"] = true
	first._process(0.6)
	_check(first.is_queued_for_deletion(), "治疗视觉到期释放")
	target.free()


func _check_slash_visuals() -> void:
	var fixture: Dictionary = _ranged_fixture(0)
	var context: RefCounted = _flight(fixture)
	var runtime: Node = fixture["runtime"]
	var source: Node = runtime.get("players")[1]
	var target: Node = runtime.get("targets")[0]
	var listener: Node = (load("res://scripts/vfx/slash_hit_feedback.gd") as GDScript).new()
	root.add_child(listener)
	# 单人监听使用同一个伤害记录，联机注入端不在房主创建视觉。
	context.caster = source
	context.damage_receiver = Callable()
	listener.call("_activate", context)
	var data: Resource = (load("res://scripts/stats/damage_data.gd") as GDScript).new()
	data.source = source
	data.target = target
	data.final_damage = 5.0
	data.cast_record = context.cast_record
	data.source_ability_id = context.ability.id if context.ability != null else &""
	var host: Node = Node2D.new()
	root.add_child(host)
	var previous: Node = current_scene
	current_scene = host
	listener.call("_on_damage_dealt", data)
	_check(host.get_child_count() == 1, "确认施法记录的成功斩击产生一次火花")
	_check_slash_facing(listener, data, source, target, host)
	data.is_miss = true
	listener.call("_on_damage_dealt", data)
	_check(host.get_child_count() == 1, "miss不产生火花")
	data.is_miss = false
	data.cast_record = AbilityCastRecord.new()
	listener.call("_on_damage_dealt", data)
	_check(host.get_child_count() == 1, "其他施法记录不串特效")
	current_scene = previous
	listener.free()
	host.free()
	fixture["model"].close_execution()
	fixture["viewport"].free()
	await process_frame


func _check_slash_facing(listener: Node, data: Resource, source: Node2D, target: Node2D, host: Node) -> void:
	for direction: int in [-1, 1]:
		source.global_position = Vector2(100, 50)
		target.global_position = source.global_position + Vector2(30 * direction, 0)
		listener.call("_on_damage_dealt", data)
		var visual: PixelfxFeedbackVisual = host.get_child(host.get_child_count() - 1)
		_check(visual.scale.x == float(direction), "单人火花随攻击者到受击者方向镜像")
		_check(visual.sprite.to_global(Vector2(22, 32)).is_equal_approx(target.global_position), "左右命中的原点仍在目标位置")
		visual.free()


func _check_hit_facing_packets() -> void:
	var state: CoopAreaSkillState = CoopAreaSkillState.new()
	state.add_effect("slash_hit", Vector2(30, 40), -1)
	_check(CoopAreaSkillState.valid_snapshot(state.snapshot(), [], {}) and state.effects[1]["facing"] == -1, "房主快照保留向左火花方向")
	for invalid: Variant in [0, 2, 1.0, "left", null]:
		var bad: Dictionary = state.snapshot()
		bad["effects"][1]["facing"] = invalid
		_check(not CoopAreaSkillState.valid_snapshot(bad, [], {}), "拒绝非法或缺失的火花朝向")
	var visual: CoopAreaSkillVisual = (load("res://scripts/hub/coop_area_skill_visual.gd") as GDScript).new()
	root.add_child(visual)
	visual.kind = "slash_hit"
	visual.position = Vector2(30, 40)
	for direction: int in [-1, 1]:
		visual.hit_facing = direction
		visual.refresh()
		_check(visual.scale.x == float(direction) and visual.position == Vector2(30, 40), "联机按权威朝向镜像且不偏移命中位置")
	visual.free()
	_check(PixelfxLibrary.hit_facing(Vector2.ZERO, Vector2(0, -30)) == 1, "纵向重合时朝向保持确定性")


func _check_heal_events() -> void:
	var world: Node2D = Node2D.new()
	root.add_child(world)
	var target: Node2D = Node2D.new()
	world.add_child(target)
	var presenter: Node = (load("res://scripts/ui/coop_damage_feedback_presenter.gd") as GDScript).new()
	world.add_child(presenter)
	presenter.set("world", world)
	presenter.set("avatars", {1: target})
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(1, Vector2.ZERO, "+0", Color.GREEN, false, "heal")
	presenter.call("push", state.snapshot(), [])
	var visual: PixelfxFeedbackVisual = target.get_node_or_null("PixelfxHeal")
	_check(visual != null, "真实小数恢复的+0反馈仍播放光环")
	visual._process(0.1)
	presenter.call("push", state.snapshot(), [])
	_check(target.get_child_count() == 1 and is_equal_approx(visual.elapsed, 0.1), "重复快照不重播或回退治疗动画")
	state.record(1, Vector2.ZERO, "+5", Color.GREEN, false, "heal")
	state.rows.back()["elapsed"] = 0.4
	presenter.call("push", state.snapshot(), [])
	_check(is_equal_approx(visual.elapsed, 0.1), "过期治疗事件不补播")
	world.free()
