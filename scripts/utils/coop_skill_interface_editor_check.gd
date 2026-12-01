## 通用技能接口回归：注册扩展、共享成本、槽位所有权、协议验证与完整既有技能检查。
extends "res://scripts/utils/coop_skill_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	for path: String in ["res://scripts/hub/coop_skill_definition.gd", "res://scripts/hub/coop_skill_catalog.gd", "res://scripts/hub/coop_skill_runtime.gd", "res://scripts/hub/coop_lobby_session.gd"]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and script.can_instantiate(), "通用接口脚本可实例化：" + path)
	_check_unified_requests()
	_check_relocated_slot()
	_check_registration()
	_check_common_snapshot()
	_check_action_transport()


func _check_unified_requests() -> void:
	var model: CoopCombatState = _model()
	_check(model.request_action(22, 0, 1, Vector2.RIGHT, Vector2.ZERO), "普攻走统一槽位入口")
	_check(model.consume_attack(22) == Vector2.RIGHT and model.skills.times(0)[22] == model.skills.definition(22, 0).cooldown_seconds(), "通用运行时提交原资源普攻冷却")
	_check(model.request_action(22, 1, 1, Vector2.RIGHT, Vector2.UP), "主动技能使用独立序号空间")
	_check(model.skills.energy[22] == 18.0 and model.sidestep.energy[22] == 18.0, "具体技能与通用模型读取同一份能量")
	_check(not model.request_action(22, 6, 1, Vector2.RIGHT, Vector2.ZERO), "未携带的合法范围槽位也不能释放")
	_check(not model.request_action(99, 1, 1, Vector2.RIGHT, Vector2.ZERO), "未登记角色不能调用执行器")
	_check(not model.request_action(1, 0, 2, Vector2.RIGHT, Vector2(NAN, 0)), "各槽位共用同一套输入校验")
	_check(not model.request_action(22, 1, 1, Vector2.RIGHT, Vector2.ZERO), "跨入口也不能重放已释放请求")
	model.cancel_actions(22)
	_check(model.sidestep.casts.is_empty() and model.pending_attacks.is_empty(), "统一取消清理具体执行器和输入缓冲")
	_check(model.skills.energy[22] == 18.0 and model.skills.times(1)[22] == 9.0, "取消不退还已生效的成本")
	model.tick(1.0)
	_check(model.skills.times(1)[22] == 8.0, "每个时间步只递减一次冷却，不被适配层重复推进")
	_check(model.skills.last_rejection != "", "拒绝原因可供调试读取")


func _check_relocated_slot() -> void:
	var model: CoopCombatState = _model()
	var layout: Dictionary = {0: &"scount_basic_shot", 2: &"scount_sidestep_shot"}
	_check(model.skills.begin([1, 22], {22: layout}), "服务器可以把主动技能改放第三个槽位")
	_check(model.request_action(22, 2, 1, Vector2.RIGHT, Vector2.ZERO), "具体执行器不再硬编码第二槽")
	_check(model.skills.times(2)[22] == 9.0 and model.skills.energy[22] == 18.0, "从实际释放槽位扣冷却与共享能量")
	_check(not model.skills.times(1).has(22), "没有给旧槽位虚增冷却")
	var bad: Dictionary = {0: &"scount_sidestep_shot", 1: &"scount_basic_shot"}
	_check(not CoopSkillRuntime.valid_loadout(bad), "基础攻击专用槽位不能与主动技能混装")
	_check(not CoopSkillRuntime.valid_loadout({1: &"scount_sidestep_shot"}), "携带表必须保留基础攻击槽位")


func _test_definition() -> CoopSkillDefinition:
	var entry: CoopSkillDefinition = CoopSkillDefinition.new()
	entry.skill_id = &"editor_test_active"
	entry.display_name = "仅编辑器测试技能"
	entry.executor_key = &"editor_test_executor"
	entry.input_action = &"ability_3"
	entry.cooldown = 2.0
	entry.energy_cost = 10.0
	entry.allowed_phases = ["", "channel"]
	return entry


func _check_registration() -> void:
	var entry: CoopSkillDefinition = _test_definition()
	_check(CoopSkillCatalog.register(entry), "注册第三个白名单技能，无需添加RPC")
	_check(not CoopSkillCatalog.register(entry), "注册不能悄悄替换已有技能定义")
	var bad: CoopSkillDefinition = _test_definition()
	bad.skill_id = &"invalid_test"
	bad.energy_cost = NAN
	_check(not CoopSkillCatalog.register(bad), "拒绝非法成本配置")
	var model: CoopCombatState = _model()
	var layout: Dictionary = CoopSkillCatalog.default_loadout()
	layout[2] = entry.skill_id
	_check(model.skills.begin([1, 22], {22: layout}), "服务器携带表可为某一玩家增加槽位")
	var events: Array = []
	var accept: Callable = func(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> bool:
		if not model.skills.enqueue(id, slot, sequence, aim, movement):
			return false
		var event: Dictionary = model.skills.consume(id, slot)
		if event.is_empty():
			return false
		events.append(event)
		return true
	_check(model.register_executor(entry.executor_key, accept), "注册符合统一契约的执行器")
	_check(not model.register_executor(entry.executor_key, accept), "执行器不能重复覆盖")
	_check(model.request_action(22, 2, 1, Vector2.RIGHT, Vector2.ZERO), "通过注册的统一契约启动第三个执行器")
	_check(events.size() == 1 and model.skills.energy[22] == 20.0, "第三个技能通过公共服务扣除能量")
	_check(model.request_action(22, 1, 1, Vector2.RIGHT, Vector2.ZERO), "已有技能与新增技能共享能量池")
	_check(model.sidestep.energy[22] == 8.0 and model.skills.energy[1] == 30.0, "扣费不会来自独立副本，也不扣队友能量")
	_check(not model.request_action(1, 2, 1, Vector2.RIGHT, Vector2.ZERO), "队友知道技能槽仍不能使用未携带技能")
	_check(not model.request_action(22, 2, 2, Vector2.RIGHT, Vector2.ZERO), "第三个技能仍受公共冷却限制")
	var data: Dictionary = model.skill_snapshot()
	_check(CoopSkillRuntime.valid_snapshot(data, [1, 22], model.skills.loadouts), "扩展后的槽位可按服务器携带表序列化")
	model.handlers.clear()
	CoopSkillCatalog.definitions.erase(entry.skill_id)


func _check_common_snapshot() -> void:
	var model: CoopCombatState = _model()
	model.request_action(22, 1, 1, Vector2.RIGHT, Vector2.ZERO)
	var data: Dictionary = model.skill_snapshot()
	_check(CoopSkillRuntime.valid_snapshot(data, [1, 22]), "统一快照通过校验")
	var cold: CoopCombatState = CoopCombatState.new()
	cold.players = {1: 30.0, 22: 30.0}
	_check(cold.apply_skill_snapshot(data) and cold.skills.energy[22] == 18.0, "首包早于客户端首次物理步时仍初始化并应用技能状态")
	var replica: CoopCombatState = _model()
	_check(replica.apply_skill_snapshot(bytes_to_var(var_to_bytes(data))), "统一快照可序列化往返并应用")
	_check(replica.skills.energy[22] == 18.0 and replica.sidestep.phase(22) == "slide", "通用状态分发给具体表现适配器")
	_check(replica.presentation(22)["blocks_movement"] and replica.presentation(22)["invulnerable"], "移动/无敌表现通过公共查询获取")
	for key: String in ["energy", "slots"]:
		var bad: Dictionary = data.duplicate(true)
		bad[key].erase(22)
		_check(not replica.apply_skill_snapshot(bad), "半包不能部分覆盖通用状态：" + key)
	_check(replica.skills.energy[22] == 18.0, "拒绝坏包后能量保持不变")
	for field: String in ["skill_id", "cooldown", "phase", "invulnerable"]:
		var bad: Dictionary = data.duplicate(true)
		bad["slots"][22][1][field] = -1
		_check(not CoopSkillRuntime.valid_snapshot(bad, [1, 22]), "通用槽位字段严格校验：" + field)
	var bad: Dictionary = data.duplicate(true)
	bad["slots"][22][1]["skill_id"] = "res://project.godot"
	_check(not CoopSkillRuntime.valid_snapshot(bad, [1, 22]), "不能通过快照注入资源路径或替换携带技能")
	bad = data.duplicate(true)
	bad["energy"][22] = INF
	_check(not CoopSkillRuntime.valid_snapshot(bad, [1, 22]), "能量拒绝无限值")
	bad = data.duplicate(true)
	bad["slots"][22][1]["cooldown"] = 1000.0
	_check(not CoopSkillRuntime.valid_snapshot(bad, [1, 22]), "冷却不能超过该技能配置")
	var packet: Dictionary = _packet()
	packet["skills"] = data
	_check(CoopCombatState.valid_snapshot(packet, [1, 22]), "战斗快照接受统一skills字段")
	packet["skills"] = bad
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22]), "战斗快照整体拒绝坏技能数据")


func _check_action_transport() -> void:
	var script: GDScript = GDScript.new()
	var code: String = "@tool\nextends Node\nenum Mode { OFFLINE, HOSTING, JOINING, CONNECTED }\nvar mode: Mode = Mode.HOSTING\nvar departure: CoopDepartureState = CoopDepartureState.new()\nvar state: CoopLobbyState = CoopLobbyState.new()\nsignal combat_action_requested(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2)\n"
	code += _source("res://scripts/hub/coop_lobby_session.gd", "_accept_combat_action")
	script.source_code = code
	_check(script.reload() == OK, "真实通用输入验证方法可隔离编译")
	if not script.can_instantiate():
		return
	var transport: Node = script.new()
	transport.set("state", _ready_pair())
	var gate: CoopDepartureState = transport.get("departure")
	gate.begin(_ready_pair(), 123, 0)
	gate.acknowledge(1, gate.ticket)
	gate.acknowledge(22, gate.ticket)
	gate.activate(gate.ticket)
	var events: Array = []
	transport.connect("combat_action_requested", func(id: int, slot: int, sequence: int, aim: Vector2, movement: Vector2) -> void: events.append([id, slot, sequence, aim, movement]))
	_check(transport.call("_accept_combat_action", 22, gate.ticket, 1, 1, Vector2.RIGHT, Vector2.ZERO), "正常请求送入统一信号")
	_check(not transport.call("_accept_combat_action", 99, gate.ticket, 1, 1, Vector2.RIGHT, Vector2.ZERO), "传输入口拒绝未登记身份")
	_check(not transport.call("_accept_combat_action", 22, gate.ticket + 1, 1, 2, Vector2.RIGHT, Vector2.ZERO), "传输入口拒绝旧/错批次")
	_check(not transport.call("_accept_combat_action", 22, gate.ticket, 99, 2, Vector2.RIGHT, Vector2.ZERO), "传输入口拒绝越界槽位")
	_check(not transport.call("_accept_combat_action", 22, gate.ticket, 1, 2, Vector2.RIGHT, Vector2(NAN, 0)), "传输入口拒绝非法移动输入")
	_check(events.size() == 1 and events[0][0] == 22, "拒绝请求不会发出施法信号，真实身份不被替换")
	transport.set("mode", CoopLobbySession.Mode.CONNECTED)
	_check(not transport.call("_accept_combat_action", 22, gate.ticket, 1, 3, Vector2.RIGHT, Vector2.ZERO), "客户端不能当房主处理请求")
	transport.free()


func _check_hud_values(hud: Control, local_bar: TextureProgressBar, team_bar: TextureProgressBar, attack: TextureButton) -> void:
	super._check_hud_values(hud, local_bar, team_bar, attack)
	var model: CoopCombatState = _model()
	model.request_action(22, 0, 1, Vector2.RIGHT, Vector2.ZERO)
	model.consume_attack(22)
	model.request_action(22, 1, 1, Vector2.RIGHT, Vector2.ZERO)
	hud.call("refresh_loadout", model.skill_snapshot(), 22, false)
	_check(_hud_energy_text(hud) == "18/30", "HUD从统一快照读取本人共享能量")
	_check(is_equal_approx((attack.get_node("TextureProgressBar") as TextureProgressBar).value, model.skills.times(0)[22]), "普攻格从统一槽位读取冷却")
	var active: TextureButton = hud.get("skill")
	_check((active.get_node("TextureProgressBar") as TextureProgressBar).value == 9.0, "主动格从同一份槽位数据读取冷却")
	hud.call("refresh_loadout", model.skill_snapshot(), 1, false)
	_check(_hud_energy_text(hud) == "30/30" and (active.get_node("TextureProgressBar") as TextureProgressBar).value == 0.0, "切换观察身份不混用队友成本")
