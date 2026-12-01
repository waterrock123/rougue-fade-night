## 首个联机主动技能回归：真实身体碰撞、纯时序、协议、HUD与既有共斗检查，不启动完整游戏。
extends "res://scripts/utils/coop_network_polish_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	for path: String in ["res://scripts/hub/coop_sidestep_state.gd", "res://scripts/hub/coop_sidestep_runner.gd", "res://scripts/hub/coop_departure_panel.gd"]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and script.reload() == OK, "首个主动技能脚本编译：" + path)
	_check_skill_costs()
	_check_skill_timing()
	_check_skill_lifecycle()
	_check_skill_packets()
	_check_skill_session()


func _check_skill_costs() -> void:
	var model: CoopCombatState = _model()
	_check(model.request_skill(22, 1, Vector2.RIGHT, Vector2.UP), "存活队友可以释放技能")
	_check(model.sidestep.energy[22] == 18.0 and model.sidestep.energy[1] == 30.0, "扣除本人12能量，不影响房主")
	_check(model.sidestep.cooldowns[22] == 9.0, "冷却沿用侧身快枪资源9秒")
	_check(not model.request_skill(22, 1, Vector2.LEFT, Vector2.ZERO), "可靠请求重放也不会重复扣费")
	_check(not model.request_skill(22, 2, Vector2.RIGHT, Vector2.ZERO), "冷却中不能释放")
	model.sidestep.advance(22, 1.0)
	model.tick(9.0)
	_check(model.request_skill(22, 3, Vector2.RIGHT, Vector2.ZERO), "冷却完毕可以第二次释放")
	_check(model.sidestep.energy[22] == 6.0, "第二次释放后剩余6能量")
	model.sidestep.advance(22, 1.0)
	model.tick(9.0)
	_check(not model.request_skill(22, 4, Vector2.RIGHT, Vector2.ZERO), "能量不足拒绝第三次释放")
	_check(model.sidestep.energy[22] == 6.0 and model.sidestep.cooldowns[22] == 0.0, "失败请求不扣能量或重置冷却")
	_check(not model.request_skill(99, 1, Vector2.RIGHT, Vector2.ZERO), "未知身份不能释放技能")
	_check(not model.request_skill(1, 1, Vector2(NAN, 0), Vector2.ZERO), "拒绝NaN瞄准")
	_check(not model.request_skill(1, 1, Vector2.RIGHT, Vector2(INF, 0)), "拒绝非法移动方向")
	_check(not model.request_skill(1, -1, Vector2.RIGHT, Vector2.ZERO), "拒绝负序号")
	_check(not model.request_skill(1, 1, Vector2.ZERO, Vector2.ZERO), "拒绝零瞄准")
	_check(model.request_skill(1, 1, Vector2(50, 0), Vector2(0, -100)), "方向向量放大不会使滑步更远")
	var step: Dictionary = model.sidestep.advance(1, 0.1)
	_check((step["motion"] as Vector2).is_equal_approx(Vector2(0, -45)), "移动输入优先且归一化为固定滑步距离")


func _check_skill_timing() -> void:
	var model: CoopCombatState = _model()
	model.request_skill(22, 1, Vector2.RIGHT, Vector2.ZERO)
	_check(model.sidestep.phase(22) == "slide" and model.sidestep.is_invulnerable(22), "开场进入滑步与短暂无敌")
	_check(model.apply_damage(true, 22, 5.0) == 0.0, "无敌帧通过统一扣血入口生效")
	_check(not model.request_attack(22, 1, Vector2.LEFT), "滑步中不能叠加基础攻击")
	var first: Dictionary = model.sidestep.advance(22, 0.15)
	_check((first["motion"] as Vector2).is_equal_approx(Vector2(67.5, 0)) and first["shots"] == 0, "滑步尚未结束不提前开枪")
	_check(not model.sidestep.is_invulnerable(22) and model.apply_damage(true, 22, 5.0) == 5.0, "0.15秒后可正常受伤")
	var second: Dictionary = model.sidestep.advance(22, 0.05)
	_check((second["motion"] as Vector2).is_equal_approx(Vector2(22.5, 0)) and second["shots"] == 1, "累计滑步90后发出第一发")
	_check(model.sidestep.phase(22) == "shoot", "滑步结束后进入射击动画阶段")
	_check(model.sidestep.advance(22, 0.06)["shots"] == 0, "三连发不是同帧齐射")
	_check(model.sidestep.advance(22, 0.01)["shots"] == 1, "间隔0.07秒发出第二发")
	_check(model.sidestep.advance(22, 0.07)["shots"] == 1, "再间隔0.07秒发出第三发")
	_check(model.sidestep.casts.is_empty() and model.sidestep.advance(22, 1.0).is_empty(), "三发完成后清理时序，不重复开枪")
	_check(CoopSidestepState.BULLET_DAMAGE == 8.0 and CoopSidestepState.BULLET_SPEED == 440.0, "固定基础伤害和速度匹配原技能")


func _check_skill_lifecycle() -> void:
	var model: CoopCombatState = _model()
	model.queue_attack(22, 1, Vector2.RIGHT)
	model.request_skill(22, 1, Vector2.RIGHT, Vector2.ZERO)
	_check(not model.pending_attacks.has(22), "技能开始丢弃旧普攻缓冲")
	model.sidestep.stop_slide(22)
	var event: Dictionary = model.sidestep.advance(22, 0.01)
	_check(event["motion"] == Vector2.ZERO and event["shots"] == 1, "撞墙停止位移后仍能正常开始射击")
	model.sidestep.cancel(22)
	_check(model.sidestep.advance(22, 5.0).is_empty(), "取消技能后不能继续补发剩余两发")
	model.begin([1, 22])
	_check(model.sidestep.energy[22] == 30.0 and model.sidestep.cooldowns[22] == 0.0 and model.sidestep.sequences[22] == -1, "重开恢复能量与冷却，清空动作和序号")
	model.apply_damage(true, 22, 30)
	_check(not model.request_skill(22, 1, Vector2.RIGHT, Vector2.ZERO), "倒地拒绝技能请求")
	model.apply_damage(true, 1, 30)
	_check(not model.request_skill(1, 1, Vector2.RIGHT, Vector2.ZERO), "结算后拒绝技能请求")


func _check_skill_packets() -> void:
	var model: CoopCombatState = _model()
	model.request_skill(22, 1, Vector2.RIGHT, Vector2.ZERO)
	var packet: Dictionary = _packet()
	packet["sidestep"] = model.sidestep.snapshot()
	_check(CoopCombatState.valid_snapshot(packet, [1, 22]), "技能能量冷却与阶段可随战斗帧发送")
	var replica: CoopSidestepState = CoopSidestepState.new()
	replica.apply_snapshot(bytes_to_var(var_to_bytes(packet["sidestep"])))
	_check(replica.energy[22] == 18.0 and replica.cooldowns[22] == 9.0 and replica.phase(22) == "slide", "客户端重建本人技能状态")
	_check(replica.energy[1] == 30.0 and replica.phase(1) == "", "客户端队友技能状态独立")
	for field: String in ["energy", "cooldown", "phase", "invulnerable"]:
		var bad: Dictionary = packet.duplicate(true)
		bad["sidestep"][22][field] = "bad" if field != "phase" else "unknown"
		_check(not CoopCombatState.valid_snapshot(bad, [1, 22]), "拒绝非法技能快照字段：" + field)
	packet["sidestep"][22]["energy"] = NAN
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22]), "拒绝NaN能量")
	packet["sidestep"] = {1: model.sidestep.snapshot()[1]}
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22]), "缺少队友的技能半包整体拒绝")
	var motion: CoopMapMotionState = _motion_model()
	var entries: Array = _entries()
	entries[1]["sliding"] = true
	entries[1]["velocity"] = Vector2(450, 0)
	_check(motion.accept_snapshot(entries, 3, 1), "同步模型允许明确标记的真实滑步速度")
	entries[1]["sliding"] = false
	_check(not motion.accept_snapshot(entries, 3, 2), "普通移动不会被放宽到滑步速度")
	entries[1]["sliding"] = "yes"
	_check(not motion.accept_snapshot(entries, 3, 2), "滑步标记必须是布尔值")
	entries[1]["sliding"] = true
	entries[1]["velocity"] = Vector2(900, 0)
	_check(not motion.accept_snapshot(entries, 3, 2), "滑步标记也不能突破固定速度上限")


func _check_skill_session() -> void:
	var fixture: GDScript = _session_fixture()
	if not fixture.can_instantiate():
		return
	var session: Node = fixture.new()
	session.set("state", _ready_pair())
	session.get("action_sequences")[1] = 99
	session.call("start_departure")
	_check(session.get("action_sequences").is_empty(), "出发清空上一轮技能请求序号")
	session.get("action_sequences")[1] = 88
	session.call("cancel_departure")
	_check(session.get("action_sequences").is_empty(), "取消出发清空技能请求序号")
	session.free()
	var source: String = _source("res://scripts/hub/coop_lobby_session.gd", "_accept_combat_action")
	var rpc_source: String = _source("res://scripts/hub/coop_lobby_session.gd", "_combat_action")
	_check(rpc_source.contains("get_remote_sender_id") and source.contains("batch != departure.ticket") and source.contains("Phase.ACTIVE"), "实际技能入口检查真实身份、批次与战斗阶段")
	_check(CoopLobbyRules.PROTOCOL >= 38, "协议至少38以统一敌人死亡与出招动画生命周期")


func _check_hud_values(hud: Control, local_bar: TextureProgressBar, team_bar: TextureProgressBar, attack: TextureButton) -> void:
	super._check_hud_values(hud, local_bar, team_bar, attack)
	var skill: TextureButton = hud.get("skill")
	_check(skill.get_script() == null and skill.get_signal_connection_list("pressed").is_empty(), "技能图标也解除单人施法信号")
	var model: CoopCombatState = _model()
	model.request_skill(22, 1, Vector2.RIGHT, Vector2.ZERO)
	hud.call("refresh_skill", model.sidestep.snapshot(), 22, false)
	_check(_hud_energy_text(hud) == "18/30", "HUD能量绑定本机而非房主")
	_check((skill.get_node("TextureProgressBar") as TextureProgressBar).value == 9.0, "技能格显示自己的实际冷却")
	_check((skill.get_node("KeybindLabel") as Label).text == str(hud.call("action_label", &"ability_2")), "第二技能使用真实InputMap按键")
	hud.call("refresh_skill", model.sidestep.snapshot(), 1, false)
	_check(_hud_energy_text(hud) == "30/30", "队友释放技能不扣房主HUD能量")
	model.sidestep.energy[1] = 6.0
	hud.call("refresh_skill", model.sidestep.snapshot(), 1, false)
	_check((skill.get_node("CooldownLabel") as Label).text == "能量不足", "能量不足有明确提示")
	hud.call("refresh_skill", model.sidestep.snapshot(), 1, true)
	_check((skill.get_node("CooldownLabel") as Label).text == "不可用", "倒地和结算禁用技能格")
	var host: Control = hud.get_node("%SkillHost") as Control
	_check(hud.call("blocks_pointer", host.get_global_rect().get_center()), "点击技能HUD区域不会误触世界射击")


func _check_hud_layout(hud: Control, size: Vector2) -> void:
	super._check_hud_layout(hud, size)
	var skill: Control = hud.get_node("%SkillHost") as Control
	_check(Rect2(Vector2.ZERO, size).encloses(skill.get_rect()), "技能格在窗口内：" + str(size))
	_check(not skill.get_rect().intersects((hud.get_node("%AttackHost") as Control).get_rect()), "技能格不遮挡基础攻击")


func _check_physics_movement() -> void:
	await super._check_physics_movement()
	var viewport: SubViewport = _physics_world()
	var actor: CharacterBody2D = _make_physics_actor(_physics_actor_script())
	viewport.add_child(actor)
	await physics_frame
	await physics_frame
	var model: CoopCombatState = _model()
	var runner: CoopSidestepRunner = CoopSidestepRunner.new()
	model.request_skill(22, 1, Vector2.RIGHT, Vector2.ZERO)
	var shots: Array = []
	var fire: Callable = func(id: int, point: Vector2, aim: Vector2) -> void: shots.append({"id": id, "position": point, "aim": aim})
	for frame: int in range(30):
		runner.step(1.0 / 60.0, {22: actor}, model, fire)
		await physics_frame
	_check(actor.position.x > 45.0 and actor.position.x < 52.5, "真实身体滑步被墙阻挡，不瞬移到墙外")
	_check(shots.size() == 3 and (shots[0]["position"] as Vector2).x < 52.5, "撞墙后仅三发且从墙内侧角色当前位置生成")
	_check(shots[0]["id"] == 22 and shots[0]["aim"] == Vector2.RIGHT, "射击事件保留正确玩家身份与瞄准")
	model.begin([1, 22])
	model.request_skill(22, 1, Vector2.LEFT, Vector2.ZERO)
	model.sidestep.advance(22, 0.16)
	model.apply_damage(true, 22, 30.0)
	shots.clear()
	runner.step(0.05, {22: actor}, model, fire)
	_check(shots.is_empty() and model.sidestep.casts.is_empty(), "滑步中死亡会取消后续射击与动作")
	viewport.free()
