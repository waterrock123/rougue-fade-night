## 换场景生命交接、结算保护和生命代价统计的编辑器隔离回归，不运行正式游戏或访问存档。
extends "res://scripts/utils/battle_statistics_editor_check.gd"

const STATS_PATH: String = "res://scripts/stats/stats_controller.gd"
const PROXY_PATH: String = "res://scripts/player_build_proxy.gd"
const PLAY_PATH: String = "res://scripts/scenes/play_scene.gd"
const RUN_PATH: String = "res://scripts/run/run.gd"
var resource_stats_script: GDScript
var proxy_script: GDScript
var handoff_script: GDScript
var build_script: GDScript


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	_prepare_fixtures()
	_prepare_resource_fixtures()
	if failures > 0:
		quit(1)
		return
	_check_model()
	_check_damage_entry()
	_check_collector()
	_check_resource_cycles()
	_check_temporary_maximum()
	_check_retired_entity_sync()
	_check_run_transition()
	_check_resolution_protection()
	_check_health_cost_statistics()
	await _check_panel()
	_check_integration()
	print("战斗生命交接与统计编辑器检查：%d项，失败%d项；未启动游戏、未访问真实存档或剪贴板。" % [checks, failures])
	quit(0 if failures == 0 else 1)


## 最大值变化由夹具模拟，但比例夹取、绑定、回写与快照恢复全部执行生产函数。
func _prepare_resource_fixtures() -> void:
	build_script = _fixture("@tool\nextends Resource\nvar current_health: float = 60.0\nvar current_energy: float = 20.0\nvar player_stats: Resource\nvar player_equipment: Resource\n")
	var source: String = "@tool\nextends Node\nvar resource_sync_enabled: bool = true\nvar player_build: Resource\nvar stats_data: Resource\nvar current_health: float = 60.0\nvar current_energy: float = 20.0\nvar final_stats: Dictionary = {\"max_health\": 60.0, \"max_energy\": 50.0}\nvar actor: Node2D\n"
	source += "func get_stat(key: StringName) -> float:\n\treturn float(final_stats.get(key, 0.0))\nfunc _sync_entity_stats(_fill: bool) -> void:\n\tif is_instance_valid(actor):\n\t\tactor.current_health = current_health\n\t\tactor.current_energy = current_energy\n"
	source += "func set_maximum(value: float) -> void:\n\tvar old: float = get_stat(&\"max_health\")\n\tfinal_stats[&\"max_health\"] = value\n\t_clamp_resources(old, get_stat(&\"max_energy\"))\n\t_sync_entity_stats(false)\n\t_sync_player_build()\nfunc recompute_stats() -> void:\n\tset_maximum(get_stat(&\"max_health\"))\n"
	for method: String in ["_clamp_resources", "_sync_player_build", "sync_runtime_resources", "restore_resource_snapshot", "bind_player_build"]:
		source += _function_source(STATS_PATH, method).replace("PlayerBuild", "Resource").replace("EventBus.attribute_update.emit()", "pass") + "\n"
	resource_stats_script = _fixture(source)
	source = "@tool\nextends Node\nvar player_build: Resource\nvar stats_controller: Node\nvar relic_controller: Node\nvar skill_controller: Node\n"
	for method: String in ["bind_player_build", "set_resource_sync_enabled", "_restore_battle_resources"]:
		source += _function_source(PROXY_PATH, method).replace("PlayerBuild", "Resource") + "\n"
	proxy_script = _fixture(source)
	source = "@tool\nextends Node2D\nvar player: Node2D\nvar resources_handed_off: bool = false\nvar resource_handoff_enabled: bool = false\n"
	handoff_script = _fixture(source + _function_source(PLAY_PATH, "enable_resource_handoff") + _function_source(PLAY_PATH, "prepare_resource_handoff"))


func _stats(build: Resource) -> Node:
	var stats: Node = resource_stats_script.new()
	stats.set("player_build", build)
	stats.set("current_health", build.get("current_health"))
	stats.set("current_energy", build.get("current_energy"))
	return stats


func _proxy(build: Resource) -> Node:
	var proxy: Node = proxy_script.new()
	var stats: Node = _stats(build)
	proxy.set("player_build", build)
	proxy.set("stats_controller", stats)
	proxy.add_child(stats)
	var equipment: Node = _fixture("@tool\nextends Node\nvar stats: Node\nvar player_build: Resource\nvar equipment_inventory: Resource\nfunc refresh_all() -> void:\n\tstats.set_maximum(50.0)\n\tstats.set_maximum(60.0)\n").new()
	equipment.set("stats", stats)
	proxy.add_child(equipment)
	proxy.set("relic_controller", equipment)
	return proxy


func _battle_actor(stats: Node) -> Node2D:
	var actor: Node2D = _fixture("@tool\nextends Node2D\nvar stats_controller: Node\nvar current_health: float\nvar current_energy: float\nfunc get_runtime_max_health() -> float:\n\treturn stats_controller.get_stat(&\"max_health\")\n").new()
	actor.set("stats_controller", stats)
	actor.set("current_health", stats.get("current_health"))
	actor.set("current_energy", stats.get("current_energy"))
	stats.set("actor", actor)
	actor.add_child(stats)
	return actor


func _check_resource_cycles() -> void:
	for initial: float in [60.0, 43.0, 0.0]:
		var build: Resource = build_script.new()
		build.set("current_health", initial)
		var proxy: Node = _proxy(build)
		for index: int in range(20):
			proxy.call("set_resource_sync_enabled", false)
			var source: Node = _stats(build)
			var actor: Node2D = _battle_actor(source)
			var battle: Node2D = handoff_script.new()
			battle.set("player", actor)
			battle.call("enable_resource_handoff")
			var snapshot: Dictionary = battle.call("prepare_resource_handoff")
			proxy.call("bind_player_build", build, snapshot)
			source.call("set_maximum", 50.0)
			_check(is_equal_approx(build.get("current_health"), initial), "连续换场景不被旧装备清理扣血：%s，第%d次" % [initial, index + 1])
			_check(build.get("current_energy") == 20.0, "换场景不丢失能量")
			_check(battle.call("prepare_resource_handoff").is_empty(), "交接只执行一次")
			actor.free()
			battle.free()
		proxy.get("stats_controller").call("set_maximum", 50.0)
		_check(is_equal_approx(build.get("current_health"), initial * 50.0 / 60.0), "恢复局外权限后真正卸装仍按比例调整")
		proxy.free()


func _check_temporary_maximum() -> void:
	var build: Resource = build_script.new()
	build.set("current_health", 45.0)
	var proxy: Node = _proxy(build)
	proxy.call("set_resource_sync_enabled", false)
	proxy.get("stats_controller").set("current_health", 5.0)
	proxy.get("stats_controller").call("sync_runtime_resources")
	_check(build.get("current_health") == 45.0, "战斗中局外代理不能用陈旧生命覆盖构筑")
	proxy.call("bind_player_build", build, {"health": 45.0, "max_health": 90.0, "energy": 70.0})
	_check(build.get("current_health") == 30.0 and build.get("current_energy") == 50.0, "临时上限撤销仍按原比例规范化，能量夹到最终上限")
	proxy.free()


func _check_run_transition() -> void:
	var source: String = "@tool\nextends Node\nvar current_view: Node\nvar player_build_proxy: Node\nvar run_stats: Resource\nvar battle_active: bool = true\n"
	for method: String in ["_capture_battle_resource_handoff", "_clear_current_view", "_replace_current_view", "_get_current_scene"]:
		source += _function_source(RUN_PATH, method) + "\n"
	var run: Node = _fixture(source).new()
	var view: Node = Node.new()
	run.add_child(view)
	run.set("current_view", view)
	root.add_child(run)
	var build: Resource = build_script.new()
	var stats: Node = _stats(build)
	var actor: Node2D = _battle_actor(stats)
	var old: Node2D = handoff_script.new()
	old.set("player", actor)
	_check(old.call("prepare_resource_handoff").is_empty() and stats.get("resource_sync_enabled"), "训练/教学未启用交接时不改变资源权限")
	old.call("enable_resource_handoff")
	old.add_child(actor)
	view.add_child(old)
	var proxy: Node = _proxy(build)
	run.add_child(proxy)
	run.set("player_build_proxy", proxy)
	var run_data: Resource = _fixture("@tool\nextends Resource\nvar player_build: Resource\n").new()
	run_data.set("player_build", build)
	run.set("run_stats", run_data)
	_check(run.call("_capture_battle_resource_handoff").is_empty() and stats.get("resource_sync_enabled"), "战斗内普通UI刷新不能提前交接")
	var cleanup: Node = _fixture("@tool\nextends Node\nvar stats: Node\nfunc _exit_tree() -> void:\n\tstats.set_maximum(50.0)\n").new()
	cleanup.set("stats", stats)
	old.add_child(cleanup)
	var next: Node2D = Node2D.new()
	run.call("_replace_current_view", next)
	_check(build.get("current_health") == 60.0 and view.get_child(0) == next, "真实remove_child清理后生命未被覆盖")
	var battle: Node2D = handoff_script.new()
	run.call("_replace_current_view", battle)
	_check(not proxy.get("stats_controller").get("resource_sync_enabled"), "新战斗入树前关闭局外资源回写")
	run.free()


func _check_retired_entity_sync() -> void:
	var actor: Node2D = _fixture("@tool\nextends Node2D\nvar current_health: float = 45.0\nvar current_energy: float = 20.0\nvar max_health: float = 60.0\nvar max_energy: float = 50.0\nvar energy_region_tick_value: float = 0.0\nvar broadcasts: int = 0\nfunc apply_runtime_stats(_stats: Dictionary) -> void:\n\tbroadcasts += 1\n").new()
	var source: String = "@tool\nextends RefCounted\nvar entity: Node2D\nvar resource_sync_enabled: bool = false\nvar current_health: float = 30.0\nvar current_energy: float = 10.0\nvar final_stats: Dictionary = {}\nfunc get_stat(_key: StringName) -> float:\n\treturn 50.0\n"
	source += _function_source(STATS_PATH, "_sync_entity_stats")
	var stats: RefCounted = _fixture(source).new()
	stats.set("entity", actor)
	stats.call("_sync_entity_stats", false)
	_check(actor.get("current_health") == 45.0 and actor.get("broadcasts") == 0, "旧控制器延迟清理不会广播错误的生命UI")
	stats.set("resource_sync_enabled", true)
	stats.call("_sync_entity_stats", false)
	_check(actor.get("current_health") == 30.0 and actor.get("broadcasts") == 1, "当前控制器仍正常同步实体和UI")
	actor.free()


func _check_resolution_protection() -> void:
	var source: String = "@tool\nextends Node2D\nvar enemy_spawner: Node\nvar resolution_bus: Node\n"
	source += _function_source(PLAY_PATH, "_begin_battle_resolution").replace("Entity", "Node2D").replace("EventBus.", "resolution_bus.")
	var scene: Node2D = _fixture(source).new()
	root.add_child(scene)
	var bus: Node = bus_script.new()
	var flags: Node = _fixture("@tool\nextends Node\nvar is_battle_active: bool = true\n").new()
	scene.set("resolution_bus", flags)
	var actor: Node2D = _damage_actor(bus)
	actor.set("current_health", 40.0)
	scene.add_child(actor)
	actor.add_to_group("player")
	actor.add_to_group("summon_pet")
	var outsider: Node2D = _damage_actor(bus)
	root.add_child(outsider)
	outsider.add_to_group("enemy")
	var spawner: Node = Node.new()
	scene.add_child(spawner)
	spawner.set_process(true)
	scene.set("enemy_spawner", spawner)
	scene.call("_begin_battle_resolution")
	actor.call("apply_damage", _damage(actor, null, 20.0))
	actor.call("apply_health_loss", 5.0)
	_check(actor.get("current_health") == 40.0, "结算期间攻击和生命代价均不能扣血")
	actor.call("apply_heal", 3.0, false)
	_check(actor.get("current_health") == 43.0, "结算保护不阻止原有治疗")
	_check(actor.get("locks") == 1 and actor.process_mode == Node.PROCESS_MODE_DISABLED, "多组同一实体只冻结一次，停止状态计时和行动")
	_check(not outsider.get("health_loss_blocked"), "冻结不影响其他战场实体")
	_check(not flags.get("is_battle_active") and not spawner.is_processing() and not paused, "停止地形与出怪但不暂停UI和渐隐")
	scene.free()
	outsider.free()
	flags.free()
	bus.free()


func _check_health_cost_statistics() -> void:
	var bus: Node = bus_script.new()
	var actor: Node2D = _damage_actor(bus)
	var model: RefCounted = _model()
	model.call("begin", {})
	var collector: Node = _collector_fixture().new()
	collector.set("model", model)
	collector.set("player", actor)
	bus.connect("direct_health_lost", Callable(collector, "_on_direct_health_lost"))
	actor.set("invulnerable", true)
	actor.call("apply_health_loss", 7.0, &"battle_start_self_damage")
	actor.call("apply_health_loss", 5.0, &"consumable_health_cost")
	_check(actor.get("current_health") == 88.0 and model.get("health_loss") == 12.0, "生命代价仍绕过闪避/无敌并按实际值统计")
	_check(model.get("damage_taken") == 0.0 and model.call("get_report").contains("进场自伤：7.0"), "生命代价与承伤分开且报告包含来源")
	actor.call("apply_health_loss", 999.0)
	_check(model.get("health_loss") == 100.0, "生命代价不记录超过剩余生命的部分")
	model.call("finish", "胜利")
	actor.set("current_health", 10.0)
	actor.call("apply_health_loss", 1.0)
	_check(model.get("health_loss") == 100.0, "冻结后的报告不再追加")
	actor.free()
	collector.free()
	bus.free()
	for path: String in ["res://relic_effect/battle_start_self_damage_effect.gd", "res://relic_effect/use_health_loss_effect.gd"]:
		_check(FileAccess.get_file_as_string(path).contains(".apply_health_loss("), "既有生命流失装备接入统一扣值入口")
	var win: String = _function_source(PLAY_PATH, "_handle_battle_completed")
	_check(win.find("_begin_battle_resolution()") < win.find("_restore_health_after_battle()"), "先保护再体质回血，保留原回血逻辑")
