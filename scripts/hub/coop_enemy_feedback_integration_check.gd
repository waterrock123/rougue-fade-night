## 运行：Godot --headless --editor --path . --script res://scripts/hub/coop_enemy_feedback_integration_check.gd
## 独立编辑器 SceneTree；不启动主场景、不读写存档，不借用父级 runtime 自动挂载。
extends "res://scripts/utils/shared_ability_editor_check.gd"

var audit: Dictionary = {"global_breaks": 0}
var watched_bus: Node
var bus_callback: Callable


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_watch_global_bus()
	var fixture: Dictionary = _feedback_fixture()
	_check_native_attachment(fixture)
	_check_host_restriction(fixture)
	var baseline: Dictionary = fixture["adapter"].call("snapshot")
	_check_native_hit(fixture)
	var hit: Dictionary = fixture["adapter"].call("snapshot")
	_finish_stun(fixture)
	_check_three_hit_poise(fixture)
	var active: Dictionary = fixture["adapter"].call("snapshot")
	_check_poise_break(fixture)
	var broken: Dictionary = fixture["adapter"].call("snapshot")
	_check_client_feedback(fixture, baseline, hit, active, broken)
	_finish_stun(fixture)
	_check(not fixture["poise"].get("poise_break_active"), "长硬直结束仍处于破韧")
	_check(fixture["adapter"].call("can_act"), "破韧恢复后动作锁未释放")
	_check(fixture["poise"].get("current_poise") == fixture["poise"].get("max_poise"), "破韧恢复未补满韧性")
	_check_native_death(fixture)
	_check(audit["global_breaks"] == 0, "本地反馈泄漏到全局破韧 EventBus")
	_unwatch_global_bus()
	fixture["scope"].free()
	fixture["config"].free()
	resources.clear()
	await process_frame
	print("联机敌人原生反馈集成检查：%d项，失败%d项；未启动主场景。" % [checks, failures])
	quit(0 if failures == 0 else 1)


## 根脚本用 .new 获取默认导出值，只叠加 SceneState 配置，绝不让原 Enemy 入树。
func _feedback_source() -> Node:
	var scene: PackedScene = load("res://entity/enemy/skeleton.tscn") as PackedScene
	var state: SceneState = scene.get_state()
	var source_script: Script = load("res://scripts/entity/enemy.gd") as Script
	var source: Node = source_script.new()
	var allowed: Dictionary = {}
	var config_script: Script = load("res://scripts/hub/coop_enemy_feedback_config.gd") as Script
	var constants: Dictionary = config_script.get_script_constant_map()
	for mapping: Dictionary in [constants["HIT"], constants["POISE"], constants["FEEDBACK"]]:
		for property: String in mapping.values():
			allowed[property] = true
	for index: int in range(state.get_node_count()):
		if String(state.get_node_path(index)) != ".":
			continue
		for property: int in range(state.get_node_property_count(index)):
			var key: String = String(state.get_node_property_name(index, property))
			if allowed.has(key):
				source.set(key, _executable_value(state.get_node_property_value(index, property)))
	for key: String in allowed:
		source.set(key, _executable_value(source.get(key)))
	var placeholder: Node = scene.instantiate()
	var sprite: AnimatedSprite2D = placeholder.get_node("AnimatedSprite2D").duplicate() as AnimatedSprite2D
	source.add_child(sprite)
	placeholder.free()
	return source


func _feedback_body(scope: Node, config: Node, id: int) -> CharacterBody2D:
	var script: Script = load("res://scripts/hub/coop_combat_enemy.gd") as Script
	var body: CharacterBody2D = script.new()
	var sprite: AnimatedSprite2D = config.get_node("AnimatedSprite2D") as AnimatedSprite2D
	body.call("configure", id, sprite.sprite_frames)
	scope.add_child(body)
	return body


func _feedback_fixture() -> Dictionary:
	var scope: SubViewport = SubViewport.new()
	scope.size = Vector2i(320, 240)
	scope.world_2d = World2D.new()
	scope.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(scope)
	var config: Node = _feedback_source()
	var body: CharacterBody2D = _feedback_body(scope, config, 0)
	var script: Script = load("res://scripts/hub/coop_authority_entity.gd") as Script
	var actor: Node2D = script.new()
	var data: Resource = _executable_value(load("res://resource/enemy/skeleton.tres")) as Resource
	var counts: Dictionary = {"resolved": 0, "lost": 0.0, "damage": 0, "breaks": 0, "interrupts": 0}
	actor.call("configure", body, data, false, func(lost: float) -> void:
		counts["resolved"] += 1
		counts["lost"] += lost)
	scope.add_child(actor)
	var maximum: float = float(actor.call("get_runtime_max_health"))
	body.set("maximum_health", maximum)
	body.call("display", maximum, &"idle")
	actor.get("stats_controller").get("final_stats")["dodge_rate"] = 0.0
	var adapter_script: Script = load("res://scripts/hub/coop_enemy_feedback_adapter.gd") as Script
	var adapter: Node = adapter_script.new()
	scope.add_child(adapter)
	adapter.call("configure", actor, body, config)
	var poise: Node = adapter.get("poise_controller")
	# 仅静音外部音频输出；原反馈组件、材质、Tween、信号和本地浮字仍真实运行。
	adapter.get("presenter").get("feedback_controller").set("break_sound", null)
	actor.connect("damage_taken", func(_damage: Resource) -> void: counts["damage"] += 1)
	adapter.connect("local_poise_broken", func(_target: Node, _breaker: Node, _damage: Resource) -> void: counts["breaks"] += 1)
	adapter.connect("action_interrupted", func() -> void: counts["interrupts"] += 1)
	return {"scope": scope, "config": config, "body": body, "actor": actor, "adapter": adapter,
		"poise": poise, "hit": adapter.get("hit_reaction_controller"), "counts": counts, "maximum": maximum}


func _check_native_attachment(fixture: Dictionary) -> void:
	var actor: Node = fixture["actor"]
	var presenter: Node = fixture["adapter"].get("presenter")
	_check(actor.get_script() == load("res://scripts/hub/coop_authority_entity.gd"), "未创建真实权威实体脚本")
	_check(fixture["body"].get_script() == load("res://scripts/hub/coop_combat_enemy.gd"), "未创建真实敌人身体脚本")
	_check(actor.get_node("HitReactionController") == fixture["hit"], "真实受击组件未挂在实体桥上")
	_check(actor.get_node("PoiseController") == fixture["poise"], "真实韧性组件未挂在实体桥上")
	_check(actor.get_node("PoiseFeedbackController") == presenter.get("feedback_controller"), "真实反馈组件未挂在实体桥上")
	_check(actor.get("animated_sprite") == fixture["body"].get("sprite"), "反馈没有使用真实身体 Sprite")
	_check(fixture["poise"].get("hit_stuns_required") == 3, "原骷髅配置不是三次硬直入韧性")
	_check(fixture["poise"].get("max_poise") == fixture["config"].get("max_poise"), "未复用原场景韧性")
	_check(presenter.get("feedback_controller").get("visual_material") != null, "原生反馈未绑定实体材质")
	_check(fixture["body"].get("sprite").material != fixture["config"].get_node("AnimatedSprite2D").material, "身体材质未隔离")
	_check(not actor.is_in_group("enemy"), "联机实体加入了单人敌人组")
	_check(actor.get("stats_controller").get("player_build") == null, "联机实体意外绑定单人构筑")
	_check(fixture["poise"].get("local_damage_sink").is_valid(), "原生伤害没有本地出口")
	_check(fixture["poise"].get("local_break_event_sink").is_valid(), "破韧事件未隔离全局总线")
	_check(fixture["poise"].get("local_break_feedback_sink").is_valid(), "浮字未隔离全局 FloatText")


func _native_damage(actor: Node, poise: float = 0.0, amount: float = 1.0) -> Resource:
	var script: Script = load("res://scripts/stats/damage_data.gd") as Script
	var damage: Resource = script.new()
	damage.set("base_damage", amount)
	damage.set("final_damage", amount)
	damage.set("can_crit", false)
	damage.set("poise_damage", poise)
	damage.set("ignore_static_damage_reduction", true)
	damage.set("ignore_damage_reduction_rate", true)
	return actor.call("apply_damage", damage) as Resource


func _check_host_restriction(fixture: Dictionary) -> void:
	var script: Script = load("res://scripts/stats/damage_data.gd") as Script
	var damage: Resource = script.new()
	damage.set("target", fixture["actor"])
	damage.set("final_damage", 1.0)
	fixture["adapter"].set("authoritative", false)
	fixture["adapter"].call("on_damage", damage)
	_check(fixture["adapter"].get("hit_seq") == 0, "非权威入口推进了受击计数")
	_check(not fixture["adapter"].call("can_act"), "非权威入口允许行动")
	_check(fixture["adapter"].call("snapshot").is_empty(), "非权威入口生成了房主快照")
	_check(fixture["actor"].get("action_lock_sources").is_empty(), "非权威入口获取了动作锁")
	fixture["adapter"].set("authoritative", true)


func _check_native_hit(fixture: Dictionary) -> void:
	var damage: Resource = _native_damage(fixture["actor"])
	_check(damage != null and damage.get("final_damage") == 1.0, "原生伤害链未结算")
	_check(fixture["actor"].get("current_health") == fixture["maximum"] - 1.0, "真实血量未单次扣减")
	_check(fixture["counts"]["resolved"] == 1 and fixture["counts"]["damage"] == 1, "统一伤害回调或受击信号重复")
	_check(fixture["hit"].get("hit_stun_active"), "原生受击未进入短硬直")
	_check(not fixture["adapter"].call("can_act"), "短硬直未阻止权威动作")
	_check(fixture["actor"].get("action_lock_sources").has("enemy_hit_stun"), "没有真实 Entity 动作锁")
	_check(fixture["counts"]["interrupts"] == 1, "短硬直没有单次通知取消前摇")
	fixture["adapter"].call("on_damage", damage)
	_check(fixture["adapter"].get("hit_seq") == 1, "同一伤害重复反馈")
	_check(fixture["poise"].get("completed_hit_stuns") == 1, "同一伤害重复累计硬直")
	_check(fixture["actor"].get("status_controller").get("statuses").is_empty(), "反馈擅自附加状态")


func _finish_stun(fixture: Dictionary) -> void:
	var hit: Node = fixture["hit"]
	hit.call("_process", float(hit.get("hit_stun_remaining")) + 0.01)
	# 仅绕过墙钟恢复窗口，保留真实结束逻辑与 hit_stun_ended 信号链。
	hit.set("next_allowed_hit_stun_msec", 0)


func _check_three_hit_poise(fixture: Dictionary) -> void:
	_check(fixture["adapter"].call("can_act"), "普通硬直结束未解除动作锁")
	for index: int in range(2):
		_native_damage(fixture["actor"])
		_check(not fixture["poise"].get("poise_active"), "最后一次硬直结束前过早进入韧性")
		_finish_stun(fixture)
	_check(fixture["poise"].get("poise_active"), "三次真实硬直结束未进入韧性")
	_check(fixture["poise"].get("current_poise") == fixture["poise"].get("max_poise"), "入韧性未补满")
	var material: ShaderMaterial = fixture["adapter"].get("presenter").get("feedback_controller").get("visual_material")
	_check(bool(material.get_shader_parameter("poise_glow_enabled")), "真实身体没有启用韧性发光")
	_check(fixture["counts"]["damage"] == 3 and fixture["counts"]["interrupts"] == 3, "三次命中反馈数量不一致")


func _check_poise_break(fixture: Dictionary) -> void:
	var maximum: float = float(fixture["poise"].get("max_poise"))
	_native_damage(fixture["actor"], maximum * 0.4)
	_check(is_equal_approx(float(fixture["poise"].get("current_poise")), maximum * 0.6), "固定削韧没有进入原生组件")
	_check(not fixture["hit"].get("hit_stun_active"), "韧性中错误触发普通短硬直")
	_native_damage(fixture["actor"], maximum)
	_check(fixture["poise"].get("poise_break_active"), "韧性归零未破韧")
	_check(fixture["poise"].get("current_poise") == 0.0, "破韧韧性值未归零")
	_check(not fixture["adapter"].call("can_act"), "破韧未获取原生硬直动作锁")
	_check(fixture["counts"]["breaks"] == 1 and fixture["counts"]["interrupts"] == 4, "本地破韧或长硬直事件重复")
	_check(fixture["counts"]["resolved"] == 5 and fixture["counts"]["lost"] == 5.0, "反馈重复造成伤害")
	_check(fixture["actor"].get("current_health") == fixture["maximum"] - 5.0, "破韧修改了原生伤害外的血量")
	_check(fixture["actor"].get("status_controller").get("statuses").is_empty(), "破韧重复应用状态")
	var presenter: Node = fixture["adapter"].get("presenter")
	_check(float(presenter.get("label_remaining")) > 0.0, "本地破韧浮字出口未执行")
	_check(presenter.get("feedback_controller").get("break_flash_tween") != null, "原生破韧闪光未执行")
	_check(audit["global_breaks"] == 0, "破韧走到了单人 EventBus")


func _check_client_feedback(fixture: Dictionary, baseline: Dictionary, hit: Dictionary, active: Dictionary, broken: Dictionary) -> void:
	var body: CharacterBody2D = _feedback_body(fixture["scope"], fixture["config"], 1)
	body.set("maximum_health", fixture["maximum"])
	body.call("display", fixture["maximum"], &"idle")
	var script: Script = load("res://scripts/hub/coop_enemy_feedback_presenter.gd") as Script
	var presenter: Node = script.new()
	fixture["scope"].add_child(presenter)
	presenter.call("configure", null, body, fixture["config"])
	presenter.get("feedback_controller").set("break_sound", null)
	var client: Node = presenter.get("proxy")
	var poise: Node = presenter.get("poise_controller")
	var events: Array[int] = [0]
	poise.connect("poise_broken", func(_duration: float) -> void: events[0] += 1)
	for data: Dictionary in [baseline, hit, active, broken]:
		_check(CoopEnemyFeedbackSnapshot.valid_snapshot(data), "房主生成非法反馈快照")
		_check(bool(presenter.call("apply_presentation", data)), "客户端拒绝合法新快照")
		if data == hit:
			_check(presenter.get("presentation_stunned") and float(presenter.get("hit_remaining")) > 0.0, "客户端受击快照未播放表现")
		if data == active:
			_check(poise.get("poise_active"), "客户端未显示房主韧性状态")
	_check(events[0] == 1 and poise.get("poise_break_active"), "客户端未单次播放破韧表现")
	_check_client_read_only(presenter, body, broken)
	var tween: Tween = presenter.get("feedback_controller").get("break_flash_tween")
	var label_time: float = float(presenter.get("label_remaining"))
	_check(not presenter.call("apply_presentation", broken), "重复快照未拒绝")
	_check(not presenter.call("apply_presentation", hit), "乱序快照未拒绝")
	_check(events[0] == 1 and presenter.get("feedback_controller").get("break_flash_tween") == tween, "重复或乱序快照重播破韧")
	_check(float(presenter.get("label_remaining")) == label_time, "重复快照刷新了浮字计时")
	_check(client.get("action_lock_sources").is_empty(), "客户端表现获取了原生动作锁")
	_check(body.get("health") == fixture["maximum"], "客户端表现改变身体血量")
	_check(fixture["counts"]["resolved"] == 5, "客户端表现重复提交房主伤害")
	presenter.free()
	body.free()


func _check_client_read_only(presenter: Node, body: Node, broken: Dictionary) -> void:
	var client: Node = presenter.get("proxy")
	var poise: Node = presenter.get("poise_controller")
	var health: float = float(client.get("current_health"))
	var damage_script: Script = load("res://scripts/stats/damage_data.gd") as Script
	var damage: Resource = damage_script.new()
	damage.set("target", client)
	damage.set("final_damage", 50.0)
	damage.set("poise_damage", 1000.0)
	client.emit_signal("damage_taken", damage)
	poise.call("receive_damage", damage)
	_check(poise.get("target") == null and poise.get("completed_hit_stuns") == 0, "客户端本地伤害推进了韧性计算")
	_check(poise.get("current_poise") == broken["poise"], "客户端伤害修改快照韧性")
	_check(client.get("current_health") == health, "客户端反馈链扣除了血量")
	_check(client.get("status_controller") == null and client.get("stats_controller") == null, "客户端表现桥创建了战斗系统")
	presenter.call("_process", 0.01)
	_check(body.get("sprite").material != null, "客户端未使用真实身体材质")
	var malformed: Dictionary = broken.duplicate()
	malformed["revision"] += 1
	malformed["poise"] = NAN
	_check(not presenter.call("apply_presentation", malformed), "客户端接受非有限韧性")


func _check_native_death(fixture: Dictionary) -> void:
	_native_damage(fixture["actor"])
	_check(fixture["hit"].get("hit_stun_active"), "死亡清理测试前未建立真实硬直")
	_native_damage(fixture["actor"], 0.0, fixture["maximum"] * 2.0)
	fixture["adapter"].call("_process", 0.0)
	var data: Dictionary = fixture["adapter"].call("snapshot")
	_check(CoopEnemyFeedbackSnapshot.valid_snapshot(data) and data["dead"], "死亡快照非法或未标记死亡")
	_check(not fixture["hit"].get("hit_stun_active"), "桥接实体未发 died 时遗留硬直")
	_check(fixture["actor"].get("action_lock_sources").is_empty(), "死亡遗留原生动作锁")
	_check(not fixture["adapter"].call("can_act"), "死亡实体仍可行动")


## 辅助编辑器树通常没有自动加载；若存在则旁听真实总线，绝不创建或替换全局对象。
func _watch_global_bus() -> void:
	watched_bus = root.get_node_or_null("EventBus")
	if watched_bus == null:
		var main_tree: SceneTree = Engine.get_main_loop() as SceneTree
		if main_tree != null:
			watched_bus = main_tree.root.get_node_or_null("EventBus")
	if watched_bus != null and watched_bus.has_signal("enemy_poise_broken"):
		bus_callback = func(_target: Node, _breaker: Node, _data: Resource) -> void: audit["global_breaks"] += 1
		watched_bus.connect("enemy_poise_broken", bus_callback)


func _unwatch_global_bus() -> void:
	if is_instance_valid(watched_bus) and bus_callback.is_valid():
		if watched_bus.is_connected("enemy_poise_broken", bus_callback):
			watched_bus.disconnect("enemy_poise_broken", bus_callback)
