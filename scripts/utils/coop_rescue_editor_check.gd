## 救援规则与真实战斗代理的编辑器隔离检查，不启动主场景或访问玩家存档。
extends "res://scripts/utils/shared_ability_editor_check.gd"


func _run() -> void:
	if not Engine.is_editor_hint():
		quit(1)
		return
	await create_timer(3.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_check_channel()
	_check_interruptions()
	_check_protocol()
	_check_session_gate()
	_check_revival()
	_check_native_revival()
	_check_rescue_display()
	resources.clear()
	print("联机救援编辑器检查：%d项，失败%d项；未启动游戏。" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _new_rescue() -> CoopRescueState:
	var rescue: CoopRescueState = CoopRescueState.new()
	rescue.configure([1, 22])
	return rescue


func _step(rescue: CoopRescueState, moving: Dictionary = {}, blocked: Dictionary = {}, clear: bool = true, points: Dictionary = {}) -> Array[Dictionary]:
	var positions: Dictionary = points if not points.is_empty() else {1: Vector2.ZERO, 22: Vector2(24, 0)}
	return rescue.tick(0.05, 100, {1: 30.0, 22: 0.0}, positions, moving, blocked, func(_a: Vector2, _b: Vector2) -> bool: return clear)


func _check_channel() -> void:
	var rescue: CoopRescueState = _new_rescue()
	_check(not rescue.accept(99, true, 1, 100), "陌生人不能救援")
	_check(rescue.accept(1, true, 1, 100), "存活成员救援意图被接受")
	_check(not rescue.accept(1, false, 1, 100), "重复序号不能覆盖救援意图")
	_check(not rescue.accept(1, true, -1, 100), "负序号被拒绝")
	var finished: Array[Dictionary] = []
	for index: int in range(59):
		rescue.accept(1, true, index + 2, 100)
		finished.append_array(_step(rescue))
	_check(finished.is_empty(), "不足3秒不能复活")
	_check(rescue.snapshot().size() == 1 and float(rescue.snapshot()[0]["progress"]) > 0.98, "进度由房主计时")
	finished = _step(rescue)
	_check(finished.size() == 1 and finished[0] == {"rescuer": 1, "target": 22}, "3秒后完成指定队友的救援")
	_check(_step(rescue).is_empty() and rescue.snapshot().is_empty(), "完成后不会重复复活")


func _check_interruptions() -> void:
	for reason: String in ["move", "hurt", "wall", "range", "release", "timeout", "downed"]:
		var rescue: CoopRescueState = _new_rescue()
		rescue.accept(1, true, 1, 100)
		_step(rescue)
		match reason:
			"move": _step(rescue, {1: true})
			"hurt": _step(rescue, {}, {1: true})
			"wall": _step(rescue, {}, {}, false)
			"range": _step(rescue, {}, {}, true, {1: Vector2.ZERO, 22: Vector2(49, 0)})
			"release": rescue.accept(1, false, 2, 100)
			"timeout": rescue.tick(0.05, 601, {1: 30.0, 22: 0.0}, {}, {}, {}, Callable())
			"downed": rescue.tick(0.05, 100, {1: 0.0, 22: 0.0}, {}, {}, {}, Callable())
		_check(rescue.snapshot().is_empty(), "救援中断并清空进度：" + reason)
	var rescue: CoopRescueState = _new_rescue()
	rescue.accept(1, true, 1, 100)
	rescue.tick(99.0, 100, {1: 30.0, 22: 0.0}, {1: Vector2.ZERO, 22: Vector2(24, 0)}, {}, {}, func(_a: Vector2, _b: Vector2) -> bool: return true)
	_check(float(rescue.snapshot()[0]["progress"]) < 0.02, "单次超大步长不能跳过读条")


func _check_protocol() -> void:
	var row: Dictionary = {"rescuer": 1, "target": 22, "progress": 0.5}
	_check(CoopRescueState.valid_snapshot([row], [1, 22]), "合法救援快照")
	_check(not CoopRescueState.valid_snapshot([row, row], [1, 22]), "同一救援者重复行被拒绝")
	for key: String in ["rescuer", "target", "progress"]:
		var bad: Dictionary = row.duplicate()
		bad[key] = NAN if key == "progress" else 99
		_check(not CoopRescueState.valid_snapshot([bad], [1, 22]), "非法救援字段被拒绝：" + key)
	row["target"] = 1
	_check(not CoopRescueState.valid_snapshot([row], [1, 22]), "不能救自己")


func _check_revival() -> void:
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22])
	model.player_max_health[22] = 50.0
	var old: SkillExecutionScope = model.execution_scopes[22]
	model.apply_damage(true, 22, 1000.0)
	_check(model.result.is_empty() and not model.can_execute(22), "一人倒地不立刻失败")
	_check(not model.revive_player(22, NAN), "非法复活比例被拒绝")
	_check(model.revive_player(22), "房主复活倒地成员")
	_check(is_equal_approx(model.players[22], model.player_max_health[22] * 0.3), "复活恢复30%最大生命")
	_check(old != model.execution_scopes[22] and not old.allows(old.version) and model.can_execute(22), "新作用域不复活旧任务")
	_check(model.apply_damage(true, 22, 10.0) == 0.0, "复活保护期阻止伤害")
	model.tick(2.1)
	_check(model.apply_damage(true, 22, 1.0) == 1.0, "保护期结束后可正常受伤")
	model.apply_damage(true, 22, 1000.0)
	model.apply_damage(true, 1, 1000.0)
	_check(model.result == "失败" and not model.revive_player(22), "全员倒地维持失败，不允许迟到救援")
	model.begin([1, 22], {}, false)
	model.players[22] = 0.0
	_check(not model.revive_player(22), "客户端模型不能自行复活")
	model.close_execution()


func _check_native_revival() -> void:
	var fixture: Dictionary = _fixture()
	var model: CoopCombatState = fixture["model"]
	var runtime: Node = fixture["runtime"]
	var actor: Node = runtime.get("players")[22]
	model.skills.energy[22] = 7.0
	model.apply_damage(true, 22, 1000.0)
	runtime.call("synchronize")
	_check(actor.get("is_dead"), "原生代理同步倒地")
	_check(runtime.call("revive_player", 22), "运行时复活真实代理")
	_check(not actor.get("is_dead") and is_equal_approx(float(actor.get("current_health")), float(model.players[22])), "原生生命与模型一致")
	_check(model.skills.energy[22] == 7.0, "复活不会免费回满能量")
	_check(not runtime.call("revive_player", 22), "存活成员不能再次复活")
	model.close_execution()
	fixture["viewport"].free()


## 提取生产接收方法，模拟网络已认证的发送者；不在编辑器里启动网络会话。
func _check_session_gate() -> void:
	var source: String = FileAccess.get_file_as_string("res://scripts/hub/coop_lobby_session.gd")
	var start: int = source.find("func _accept_rescue(")
	var end: int = source.find("\n\nfunc ", start)
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends RefCounted\nenum Mode { OFFLINE, HOSTING, JOINING, CONNECTED }\nvar mode: Mode = Mode.HOSTING\nvar departure: CoopDepartureState = CoopDepartureState.new()\nvar state: CoopLobbyState = CoopLobbyState.new()\nsignal rescue_requested(id: int, held: bool, sequence: int)\n" + source.substr(start, end - start)
	_check(script.reload() == OK, "真实会话救援接收方法可独立编译")
	if not script.can_instantiate(): return
	var session: RefCounted = script.new()
	session.get("departure").phase = CoopDepartureState.Phase.ACTIVE
	session.get("departure").ticket = 7
	session.get("state").players[22] = {}
	_check(session.call("_accept_rescue", 22, 7, true, 1), "当前批次的已认证成员可以请求救援")
	_check(not session.call("_accept_rescue", 99, 7, true, 1), "会话拒绝陌生人")
	_check(not session.call("_accept_rescue", 22, 6, true, 1), "会话拒绝旧战斗批次")
	_check(not session.call("_accept_rescue", 22, 7, true, -1), "会话拒绝非法序号")
	session.get("departure").phase = CoopDepartureState.Phase.INTERMISSION
	_check(not session.call("_accept_rescue", 22, 7, true, 1), "整备中不能救援")
	session.get("departure").phase = CoopDepartureState.Phase.ACTIVE
	session.set("mode", 3)
	_check(not session.call("_accept_rescue", 22, 7, true, 1), "非房主不能受理救援")


func _check_rescue_display() -> void:
	var source: String = FileAccess.get_file_as_string("res://scripts/ui/coop_battle_hud.gd")
	var start: int = source.find("func _setup_rescue_ui(")
	var end: int = source.find("\n\nfunc refresh_data", start)
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends Control\nvar rescue_hint: Label\nvar rescue_progress: ProgressBar\nfunc action_label(_action: StringName) -> String:\n\treturn \"确认键\"\n" + source.substr(start, end - start)
	_check(script.reload() == OK, "生产救援显示方法可独立编译")
	if not script.can_instantiate(): return
	var hud: Control = script.new()
	root.add_child(hud)
	hud.call("_setup_rescue_ui")
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22])
	model.players[22] = 0.0
	hud.call("_refresh_rescue", model, 1)
	_check(hud.get("rescue_hint").visible and not hud.get("rescue_progress").visible, "有倒地队友时显示按键提示")
	model.rescue_rows = [{"rescuer": 1, "target": 22, "progress": 0.5}]
	hud.call("_refresh_rescue", model, 22)
	_check(hud.get("rescue_progress").visible and hud.get("rescue_progress").value == 0.5, "被救援端显示房主进度")
	model.rescue_rows.clear()
	hud.call("_refresh_rescue", model, 22)
	_check(not hud.get("rescue_progress").visible, "中断后隐藏旧进度")
	model.result = "失败"
	hud.call("_refresh_rescue", model, 1)
	_check(not hud.get("rescue_hint").visible, "战斗结束后隐藏救援提示")
	model.close_execution()
	hud.free()
