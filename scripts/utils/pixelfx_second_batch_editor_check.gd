## 第二批八项特效隔离验收：不启动主游戏、不改变伤害或控制逻辑。
extends "res://scripts/utils/pixelfx_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["res://scripts/vfx/pixelfx_combat_observer.gd", "res://scripts/vfx/pixelfx_status_visual.gd", "res://scripts/vfx/pixelfx_radial_visual.gd", "res://scripts/status/pixelfx_status_effect.gd", "res://scripts/hub/pixelfx_status_snapshot.gd", "res://scripts/hub/pixelfx_status_presenter.gd", "res://scripts/hub/coop_combat_controller.gd", "res://scripts/ui/coop_damage_feedback_presenter.gd", "res://scripts/utils/pixelfx_offline_export.gd"]:
		_check((load(path) as GDScript).reload() == OK, "编译 " + path)
	_check_new_atlases()
	_check_damage_classification()
	_check_new_feedback_packets()
	_check_new_bindings()
	_check_status_presenter()
	_check_actual_statuses()
	_check_observer()
	_check_muzzle_signal()
	_check_live_status_visuals()
	_check_atlases()
	_check_visual_strip()
	_check_hit_facing_packets()
	_check_heal_events()
	_check_heal_visuals()
	await _check_slash_visuals()
	_check(checks >= 145, "第二批完整执行，不能以脚本中断作为通过")
	resources.clear()
	print("PIXELFX_BATCH2: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_new_atlases() -> void:
	for key: String in ["parry", "ground_slam", "muzzle", "bullet_impact", "zap_hit", "frost_nova", "root_snare", "burning"]:
		var frames: SpriteFrames = PixelfxLibrary.frames(key)
		var animation: StringName = &"active" if key in ["root_snare", "burning"] else &"default"
		_check(frames != null and frames.has_animation(animation), key + " 原生帧资源可用")
		_check(frames.get_animation_loop(animation) == (animation == &"active"), key + " 状态循环/命中不循环")
		_check(frames.get_frame_count(animation) >= 6, key + " 完整帧数")
		var length: float = frames.get_frame_count(animation) / frames.get_animation_speed(animation)
		_check(is_equal_approx(length, float(PixelfxLibrary.definition(key)["duration"])), key + " 视觉时长一致")
		if animation == &"default":
			_check(frames.get_frame_texture(animation, frames.get_frame_count(animation) - 1).get_image().is_invisible(), key + " 透明收尾")


func _damage_fixture(skill: String, tags: Array[String] = []) -> Resource:
	var data: Resource = (load("res://scripts/stats/damage_data.gd") as GDScript).new()
	data.set("source_ability_id", StringName(skill))
	data.set("tags", tags)
	data.set("final_damage", 5.0)
	return data


func _check_damage_classification() -> void:
	for id: String in ["108", "121", "122", "124"]:
		_check(PixelfxLibrary.damage_effect(_damage_fixture(id)) == "bullet_impact", id + " 枪弹命中分类")
	_check(PixelfxLibrary.damage_effect(_damage_fixture("114")) == "zap_hit", "仅闪电箭匹配电花")
	_check(PixelfxLibrary.damage_effect(_damage_fixture("118")) == "", "雷电法阵不误触发闪电箭命中")
	_check(PixelfxLibrary.damage_effect(_damage_fixture("114", ["status", "periodic"])) == "", "灼烧等持续伤害不冒充原技能命中")
	var data: Resource = _damage_fixture("108")
	data.set("is_miss", true)
	_check(PixelfxLibrary.damage_effect(data) == "", "闪避不产生成功命中反馈")
	data.set("is_miss", false)
	data.set("final_damage", 0.0)
	_check(PixelfxLibrary.damage_effect(data) == "", "零伤害不产生命中反馈")
	_check(PixelfxLibrary.is_gun_projectile(["scount_ammo_barrage"]), "弹药倾泻匹配枪口")
	_check(not PixelfxLibrary.is_gun_projectile(["guiren_magic_missile"]), "法术飞弹不播放枪口")


func _check_new_feedback_packets() -> void:
	var state: CoopDamageFeedbackState = CoopDamageFeedbackState.new()
	state.record(-1, Vector2.ZERO, "5", Color.WHITE, true, "damage", "bullet_impact", -1)
	_check(CoopDamageFeedbackState.valid(state.snapshot(), [1], [0]), "原反馈包可携带受校验的命中特效")
	var bad: Array = state.snapshot()
	bad[0]["impact"] = "res://arbitrary.tscn"
	_check(not CoopDamageFeedbackState.valid(bad, [1], [0]), "不接受网络资源路径")
	bad = state.snapshot()
	bad[0]["facing"] = 0
	_check(not CoopDamageFeedbackState.valid(bad, [1], [0]), "拒绝非法朝向")
	bad = state.snapshot()
	bad[0]["kind"] = "heal"
	_check(not CoopDamageFeedbackState.valid(bad, [1], [0]), "治疗不能伪装成枪弹命中")
	_check(PixelfxStatusSnapshot.valid({1: 3, -1: 1}, [1], [0]), "两位状态表现只读标记合法")
	for value: Variant in [128, -1, "burn", Node2D.new()]:
		_check(not PixelfxStatusSnapshot.valid({1: value}, [1], [0]), "拒绝越界位或对象")
		if value is Node: value.free()
	_check(not PixelfxStatusSnapshot.valid({-2: 1}, [1], [0]), "不接受未登记的目标")


func _check_new_bindings() -> void:
	var guard: Node = _instantiate_editor_scene(load("res://scenes/ability/manifest/perfect_guard_spark_manifest.tscn"))
	_check(guard.get("playback_seconds") == 0.22, "精准格挡原0.22秒表现不变")
	_check(guard.get_node("AnimatedSprite2D").sprite_frames == PixelfxLibrary.frames("parry"), "精准格挡绑定新图集")
	guard.free()
	var leap: Node = _instantiate_editor_scene(load("res://scenes/ability/warrior_leap_slam_ability.tscn"))
	_check(leap.get_node("Leap/Damage").get("damage") == 30.0 and leap.get_node("Leap/Damage").get("poise_damage") == 36.0, "跃地伤害削韧不变")
	_check(leap.get_node("Leap/Targets").get("radius") == 75.0, "跃地判定范围不变")
	leap.free()
	var frost: Node = _instantiate_editor_scene(load("res://scenes/ability/manifest/guiren_frost_star_ring_manifest.tscn"))
	_check(frost.get("radius") == 100.0 and frost.get("status_duration") == 0.8, "寒星环半径及冻结时间不变")
	_check(frost.get_node("VisualRoot/Sprite2D").sprite_frames == PixelfxLibrary.frames("frost_nova"), "寒星环绑定新图集")
	frost.free()
	for path: String in ["burn", "root_entangle"]:
		var data: Resource = load("res://status/%s.tres" % path)
		_check(data.get("effects").size() == 2, path + " 只追加一个视觉效果，不替换规则")
	var preview: Node = _instantiate_editor_scene(load("res://scenes/ability/pixelfx_preview.tscn"))
	root.add_child(preview)
	_check(preview.get("rows").size() == 8, "隔离预览包含全部八项")
	preview.free()


func _check_status_presenter() -> void:
	var world: Node2D = Node2D.new()
	root.add_child(world)
	var target: Node2D = Node2D.new()
	target.scale = Vector2(0.3, 0.3)
	world.add_child(target)
	var presenter: Node = (load("res://scripts/hub/pixelfx_status_presenter.gd") as GDScript).new()
	world.add_child(presenter)
	presenter.call("push", {1: 3}, {1: target}, {})
	_check(presenter.get("views").size() == 2, "灼烧和束缚各显示一份")
	var initial: Array = presenter.get("views").values()
	presenter.call("push", {1: 3}, {1: target}, {})
	_check(presenter.get("views").values() == initial, "重复状态快照不重播或堆叠")
	presenter.call("push", {}, {1: target}, {})
	_check(presenter.get("views").is_empty(), "状态移除立刻清理表现登记")
	world.free()


func _check_observer() -> void:
	var host: Node = Node2D.new()
	root.add_child(host)
	var previous: Node = current_scene
	current_scene = host
	var target: Node2D = Node2D.new()
	host.add_child(target)
	var observer: Node = (load("res://scripts/vfx/pixelfx_combat_observer.gd") as GDScript).new()
	var data: Resource = _damage_fixture("114")
	data.set("target", (load("res://scripts/entity/entity.gd") as GDScript).new())
	var actor: Node = data.get("target")
	host.add_child(actor)
	observer.call("_on_damage", data, 0.0)
	var before: int = host.get_child_count()
	observer.call("_on_damage", data, 5.0)
	_check(host.get_child_count() == before + 1, "成功闪电箭伤害产生电花，零恢复/零扣血不产生")
	observer.free()
	current_scene = previous
	host.free()


func _check_actual_statuses() -> void:
	var actor: Node = (load("res://scripts/entity/entity.gd") as GDScript).new()
	var controller: Node = (load("res://scripts/status/status_controller.gd") as GDScript).new()
	controller.name = "StatusController"
	controller.set("global_events_enabled", false)
	actor.add_child(controller)
	root.add_child(actor)
	var health: float = actor.get("current_health")
	var root_data: Resource = _executable_value(load("res://status/root_entangle.tres"))
	var burn_data: Resource = _executable_value(load("res://status/burn.tres"))
	controller.call("add_status", root_data, actor, "vfx_fixture")
	controller.call("add_status", burn_data, actor, "vfx_fixture")
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 3}, "真实状态生成两位表现标记")
	_check(actor.get("current_health") == health, "添加视觉不造成额外即时伤害")
	_check(not actor.call("can_act"), "束缚仍由原控制效果锁定行动")
	var root_effect: Resource = root_data.get("effects")[1]
	var burn_effect: Resource = burn_data.get("effects")[1]
	_check(root_effect.get("spawned_vfx").size() >= 1 and burn_effect.get("spawned_vfx").size() >= 1, "单人真实状态各生成一个视觉")
	# 编辑器PackedScene为placeholder；剥离视觉脚本后验证生产状态移除流程。
	for effect: Resource in [root_effect, burn_effect]:
		for visual: Node in effect.get("spawned_vfx").values(): visual.set_script(null)
	controller.call("remove_status", &"root_entangle")
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}) == {1: 1} and actor.call("can_act"), "解除束缚恢复原行动规则并移除对应标记")
	controller.call("clear_all_statuses")
	_check(PixelfxStatusSnapshot.capture({1: actor}, {}).is_empty(), "状态清理后不残留联网标记")
	_check(root_effect.get("spawned_vfx").is_empty() and burn_effect.get("spawned_vfx").is_empty(), "状态移除清理所有单人视觉登记")
	actor.free()


func _check_muzzle_signal() -> void:
	var bus_script: GDScript = GDScript.new()
	bus_script.source_code = "extends Node\nsignal projectile_launched(projectile, context, direction)\nsignal combat_damage_resolved(data, health_lost)\n"
	_check(bus_script.reload() == OK, "隔离发射信号载体可用")
	var bus: Node = bus_script.new()
	var host: Node = Node2D.new()
	root.add_child(host)
	host.add_child(bus)
	var observer: Node = (load("res://scripts/vfx/pixelfx_combat_observer.gd") as GDScript).new()
	bus.add_child(observer)
	var projectile_script: GDScript = GDScript.new()
	projectile_script.source_code = "extends Node2D\nvar tags: Array = [\"scount_basic\"]\n"
	_check(projectile_script.reload() == OK, "隔离枪弹标签载体可用")
	var projectile: Node2D = projectile_script.new()
	host.add_child(projectile)
	var context_script: GDScript = GDScript.new()
	context_script.source_code = "extends RefCounted\nvar caster: Node2D\nvar ability: Node\n"
	_check(context_script.reload() == OK, "隔离发射上下文可用")
	var context: RefCounted = context_script.new()
	context.set("caster", projectile)
	var previous: Node = current_scene
	current_scene = host
	var before: int = host.get_child_count()
	bus.emit_signal("projectile_launched", projectile, context, Vector2.LEFT)
	_check(host.get_child_count() == before + 1, "真实发射信号连接后产生枪口")
	var visual: Node2D = host.get_child(host.get_child_count() - 1)
	_check(is_equal_approx(absf(visual.rotation), PI), "枪口朝实际射击方向")
	projectile.set("tags", ["magic_missile"])
	bus.emit_signal("projectile_launched", projectile, context, Vector2.RIGHT)
	_check(host.get_child_count() == before + 1, "法术飞弹不冒充枪口")
	current_scene = previous
	host.free()


func _check_live_status_visuals() -> void:
	for key: String in ["root_snare", "burning"]:
		var target: Node2D = Node2D.new()
		target.scale = Vector2(0.3, 0.3)
		root.add_child(target)
		var scene: PackedScene = load("res://scenes/entity_aura_vfx/pixelfx_%s.tscn" % key)
		var visual: Node2D = _instantiate_editor_scene(scene)
		target.add_child(visual)
		visual.call("_ready")
		_check(visual.global_scale.is_equal_approx(Vector2.ONE), key + " 不继承角色缩放")
		_check(visual.get_node("AnimatedSprite2D").is_playing(), key + " 持续状态动画实际播放")
		target.position = Vector2(60, 90)
		visual.call("_process", 0.1)
		_check(visual.global_position.is_equal_approx(target.global_position), key + " 跟随实际目标")
		visual.call("finish_vfx")
		_check(visual.is_queued_for_deletion(), key + " 状态结束立即清理")
		target.free()
