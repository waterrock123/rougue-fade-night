## 按原技能组件验证声音选择及去重；编辑器隔离，不播放真实声音、不启动主游戏。
extends "res://scripts/utils/coop_boss_editor_check.gd"


func _run() -> void:
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for name: String in ["coop_enemy_cue_presenter", "coop_enemy_ability_runtime", "coop_combat_controller"]:
		_check((load("res://scripts/hub/%s.gd" % name) as GDScript).reload() == OK, "生产脚本编译：" + name)
	_check_selection_and_deduplication()
	_check_separate_budgets()
	await _check_original_sound()
	resources.clear()
	print("联机敌人组件音效检查：%d项，失败%d项。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _sound_row(serial: int, slot: int = 0, component: String = "AbilityPlaySound", elapsed: float = 0.0) -> Dictionary:
	return {"serial": serial, "slot": slot, "component": component, "kind": "sound", "position": Vector2(73, 19), "direction": Vector2.LEFT, "elapsed": elapsed}


func _check_separate_budgets() -> void:
	for first_kind: StringName in [&"sound", &"telegraph"]:
		var state: CoopEnemyCueState = CoopEnemyCueState.new()
		var second_kind: StringName = &"telegraph" if first_kind == &"sound" else &"sound"
		for index: int in range(10): state.record(first_kind, "Cue", 0, {}, 0.5 if first_kind == &"sound" else 5.0)
		_check(state.rows.size() == 8, "单类提示保留8条上限：" + String(first_kind))
		for index: int in range(10): state.record(second_kind, "Cue", 0, {}, 0.5 if second_kind == &"sound" else 5.0)
		_check(state.rows.size() == 16 and CoopEnemyCueState.valid(state.snapshot()), "声画互不挤占且满额快照合法：" + String(first_kind))
		state.tick(0.51)
		_check(state.rows.size() == 8 and state.rows.all(func(row: Dictionary) -> bool: return row["kind"] != "sound"), "声音过期不清除仍在播放的视觉提示")
		for index: int in range(10): state.record(&"sound", "Cue", 0, {}, 0.5)
		_check(state.rows.size() == 16 and CoopEnemyCueState.valid(state.snapshot()), "过期后释放声音配额且序号保持合法")
		state.tick(0.0, true)
		_check(state.snapshot().is_empty(), "动作中断同时清理声画提示")
	# 总数未超限也必须检查分类上限，不能借用另一类配额。
	for kind: String in ["sound", "telegraph"]:
		var invalid_rows: Array = []
		for index: int in range(9):
			var row: Dictionary = _sound_row(index + 1)
			row["kind"] = kind
			invalid_rows.append(row)
		_check(not CoopEnemyCueState.valid(invalid_rows), "拒绝单类超额快照：" + kind)


func _check_selection_and_deduplication() -> void:
	var source: Node = _source_scene(load("res://entity/enemy/skeleton_boss.tscn"))
	var world: Node2D = Node2D.new()
	root.add_child(world)
	var presenter: Node = (load("res://scripts/hub/coop_enemy_cue_presenter.gd") as Script).new()
	presenter.set("world", world)
	presenter.set("source", source)
	world.add_child(presenter)
	var played: Array = []
	presenter.set("audio_receiver", func(config: Resource, point: Vector2) -> void: played.append({"config": config, "point": point}))
	var rows: Array = [_sound_row(1), _sound_row(2, 1, "DealDamageGroup/AbilityDealDamage/PlayImpactSound"), _sound_row(3, 3)]
	_check(CoopEnemyCueState.valid(rows), "合法按组件声音提示")
	presenter.call("push", rows)
	_check(played.size() == 3, "一个快照中的三个独立声音均可播放")
	var abilities: Node = source.get_node("AbilityController")
	_check(played[0]["config"] == abilities.get_child(0).get_node("AbilityPlaySound").audio_config, "召唤读取原召唤音效")
	_check(played[1]["config"] == abilities.get_child(1).get_node("DealDamageGroup/AbilityDealDamage/PlayImpactSound").audio_config, "斩击读取原命中音效，不误用召唤音效")
	_check(played[2]["config"] == abilities.get_child(3).get_node("AbilityPlaySound").audio_config, "瞬移读取原瞬移音效")
	_check(played[2]["point"] == Vector2(73, 19) and presenter.get("visuals").is_empty(), "使用触发位置，声音不创建视觉节点")
	presenter.call("push", rows)
	presenter.call("push", [])
	presenter.call("push", rows)
	_check(played.size() == 3, "重复快照及提示移除后的旧快照均不重播")
	presenter.call("push", [_sound_row(4, 0, "AbilityPlaySound", 0.4)])
	presenter.call("push", [_sound_row(4)])
	_check(played.size() == 3, "过期声音不补播，也不因后续更年轻旧包而重播")
	presenter.call("push", [_sound_row(5, 1, "ShortSlashTelegraph")])
	_check(played.size() == 3, "不能把预警组件当声音组件")
	var bad: Dictionary = _sound_row(6, 0, "../../outside")
	_check(not CoopEnemyCueState.valid([bad]), "拒绝越界组件路径")
	presenter.call("push", [bad])
	_check(presenter.get("last_sound_serial") == 5, "非法包不能推进声音高水位")
	presenter.set("play_sounds", false)
	presenter.call("push", [_sound_row(6)])
	_check(played.size() == 3, "房主表现端静音，避免原组件与快照双重播放")
	presenter.set("play_sounds", true)
	presenter.call("push", [_sound_row(6)])
	_check(played.size() == 3, "重新启用声音不回放旧提示")
	presenter.set("audio_receiver", Callable(self, "missing_audio_receiver"))
	presenter.call("push", [_sound_row(7)])
	_check(played.size() == 3, "注入声音端失效时不回退全局播放")
	world.free()
	source.free()


func _check_original_sound() -> void:
	var fixture: Dictionary = _fixture()
	var executor: Node = fixture["executor"]
	executor.get("cooldown_times").fill(0.0)
	executor.set("next_index", 0)
	_check(executor.call("try_cast", fixture["runtime"].get("players")[1]), "执行原召唤技能音效组件")
	var rows: Array = executor.get("cues").snapshot()
	_check(rows.size() == 1 and rows[0]["kind"] == "sound" and rows[0]["slot"] == 0 and rows[0]["component"] == "AbilityPlaySound", "原组件产生精确槽位/相对路径提示")
	_check(rows[0]["position"] == fixture["body"].global_position, "房主记录实际触发地点而非默认原点")
	for index: int in range(7): executor.get("cues").record(&"sound", "AbilityPlaySound", 0, {}, 0.5)
	for index: int in range(8): executor.get("cues").record(&"telegraph", "ShortSlashTelegraph", 1, {}, 0.5)
	_check(executor.get("cues").snapshot().size() == 16, "完整生产快照覆盖8条声音与8条视觉提示")
	fixture["body"].set_meta("kind", 5)
	fixture["controller"].get("enemy_abilities")[0] = executor
	var packet: Dictionary = fixture["controller"].call("_snapshot")
	_check(CoopCombatState.valid_snapshot(packet, fixture["model"].players.keys(), fixture["model"].expected_loadouts), "完整Boss声音快照可通过生产协议校验")
	executor.call("tick", 0.51)
	_check(executor.get("cues").snapshot().is_empty(), "声音提示有界过期，不永久堆积")
	fixture["model"].close_execution()
	fixture["viewport"].free()
	fixture["session"].free()


