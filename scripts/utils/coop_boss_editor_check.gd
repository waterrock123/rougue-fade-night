## 完整骷髅Boss轮换及持续作战检查，仅编辑器隔离实例，不启动主游戏、不写存档。
extends "res://scripts/utils/coop_sword_manifest_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for path: String in ["scripts/entity/enemy.gd", "scripts/hub/coop_enemy_ability_runtime.gd", "scripts/hub/coop_combat_controller.gd"]:
		_check((load("res://" + path) as GDScript).reload() == OK, "生产脚本编译：" + path)
	var fixture: Dictionary = _fixture(4)
	_check(fixture["model"].players.size() == 4, "完整轮换使用四人名单和独立玩家实体")
	_check_energy(fixture)
	await _check_rotation(fixture)
	_check_battle_pool()
	_check_endings(fixture)
	fixture["model"].close_execution()
	fixture["viewport"].free()
	fixture["session"].free()
	resources.clear()
	print("联机骷髅Boss整体验证：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_energy(fixture: Dictionary) -> void:
	var executor: Node = fixture["executor"]
	var actor: Node = fixture["runtime"].get("targets")[0]
	_check(actor.energy_region_freq == 2.0, "继承原Boss两秒回能间隔")
	actor.current_energy = 0.0
	actor.stats_controller.current_energy = 0.0
	actor.energy_timer = 0.0
	var amount: float = actor.stats_controller.get_stat("energy_regen_tick_value")
	executor.call("tick", 1.99)
	_check(actor.current_energy == 0.0, "不足一个间隔不回能")
	executor.call("tick", 0.01)
	_check(is_equal_approx(actor.current_energy, amount) and actor.stats_controller.current_energy == actor.current_energy, "到间隔按真实属性回能并同步控制器")
	executor.call("tick", 100.0)
	_check(actor.current_energy == actor.max_energy, "回能不能超过真实能量上限")
	actor.current_energy = 0.0
	actor.energy_timer = 0.0
	fixture["model"].result = "胜利"
	executor.call("tick", 100.0)
	_check(actor.current_energy == 0.0, "战斗结束不继续回能")
	fixture["model"].result = ""
	executor.call("tick", 100.0)
	_check(actor.current_energy == actor.max_energy, "能量用尽后可恢复，不永久停招")
	actor.current_energy = 0.0
	actor.is_dead = true
	executor.call("tick", 2.0)
	_check(actor.current_energy == 0.0, "死亡实体不继续回能")
	actor.is_dead = false
	executor.call("tick", 100.0)


func _check_rotation(fixture: Dictionary) -> void:
	var executor: Node = fixture["executor"]
	var runtime: Node = fixture["runtime"]
	var model: CoopCombatState = fixture["model"]
	var calls: Array = []
	executor.set("enemy_spawn_receiver", func(scene: PackedScene, _point: Vector2, _component: Node, guard: Callable) -> bool:
		if guard.is_valid() and guard.call(): calls.append(scene.resource_path)
		return true)
	executor.get("cooldown_times").fill(0.0)
	executor.set("next_index", 0)
	for id: int in model.players:
		model.players[id] = 50000.0
		model.player_max_health[id] = 50000.0
		runtime.get("players")[id].stats_controller.final_stats["dodge_rate"] = 0.0
	var seen: Array[int] = []
	for turn: int in range(8):
		executor.call("tick", 30.0)
		fixture["body"].position = Vector2(60, 0)
		runtime.call("synchronize")
		_check(executor.call("try_cast", runtime.get("players")[1]), "第%d轮可实际施放" % (turn + 1))
		seen.append(executor.get("current_index"))
		var waited: float = 0.0
		while executor.call("busy") and waited < 8.0:
			await create_timer(0.05).timeout
			executor.call("tick", 0.05)
			runtime.get("manifests").call("tick", 0.05)
			waited += 0.05
		_check(not executor.call("busy"), "原技能正常完成而非永久卡在施法状态")
	_check(seen == [0, 1, 2, 3, 0, 1, 2, 3], "连续两轮原四技能按顺序轮换")
	_check(calls.size() == 8 and calls[0] == CoopEnemyCatalog.SCENES[4], "两次原召唤分别产生四只黄金骷髅请求")
	_check(executor.get("teleport_sequence") == 2, "两轮瞬移都按原关键帧执行")
	_check(model.players[1] < 50000.0, "整套技能的实际伤害进入同一战斗模型")


func _check_battle_pool() -> void:
	var column: int = CoopCampaignRules.column_count(0) - 1
	var found: bool = false
	for battle: Resource in CoopCampaignRules.battle_pool(0, column):
		var schedule: CoopWaveSchedule = CoopWaveSchedule.new()
		_check(schedule.configure(battle, 987), "原Boss战资源可编排")
		var skeleton: bool = false
		for wave: Dictionary in schedule.waves:
			for group: Dictionary in wave["groups"]:
				for row: Dictionary in group["rows"]:
					if CoopEnemyCatalog.kind(row["scene"]) == 5: skeleton = true
		if skeleton:
			found = true
			_check(CoopEnemyCatalog.supports(schedule), "原骷髅Boss阵容不再回退预演")
	_check(found, "第一层Boss池确有骷髅Boss原阵容")
	_check(CoopEnemyCatalog.kind(load("res://entity/enemy/mushroom_tree_boss.tscn")) == CoopEnemyCatalog.ANCIENT_TREE, "古树Boss已登记真实阵容")


func _check_endings(fixture: Dictionary) -> void:
	var model: CoopCombatState = fixture["model"]
	_check(model.register_enemy(1, 50.0, true), "Boss召唤单位加入清场计数")
	model.apply_damage(false, 0, 100000.0)
	_check(model.result.is_empty(), "Boss死而召唤物尚存不能提前胜利")
	model.apply_damage(false, 1, 1000.0)
	_check(model.result == "胜利", "Boss及召唤物全部清空后胜利")
	fixture["runtime"].call("synchronize")
	fixture["executor"].call("tick", 0.05)
	_check(not fixture["executor"].call("try_cast", fixture["runtime"].get("players")[1]), "结算后不能再次施法")
