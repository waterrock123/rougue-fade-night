## 三角色主动技能回归：共享成本、取消、坏包、范围伤害与真实墙体遮挡。
extends "res://scripts/utils/coop_characters_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22], _roles())
	_check(not model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "未注册共享执行器时不会回退旧震荡波")
	_check(model.skills.energy[1] == 30.0 and model.skills.times(1)[1] == 0.0, "缺失执行环境不能消耗能量或冷却")
	_check(model.request_action(22, 1, 1, Vector2.UP, Vector2.ZERO), "贵人可使用火球术")
	_check(model.skills.energy[22] == 15.0 and model.skills.times(1)[22] == 8.0, "火球消耗15、冷却8且与队友独立")
	_check(not model.request_action(22, 1, 1, Vector2.UP, Vector2.ZERO), "重复请求不重复扣费")
	var events: Array[Dictionary] = model.area.advance(0.1)
	_check(events.size() == 1 and events[0]["skill_id"] == "fireball", "火球短前摇后产生一次发射事件")
	_check(model.area.advance(0.47).is_empty(), "旧范围时序没有残留震荡波")
	_check(model.area.advance(0.02).is_empty() and model.area.advance(1.0).is_empty(), "旧时序不再产生震荡波命中")
	model.tick(8.0)
	model.request_action(22, 1, 2, Vector2.RIGHT, Vector2.ZERO)
	model.apply_damage(true, 22, 30.0)
	_check(not model.area.casts.has(22), "倒地取消未释放火球技能")
	model.area.add_effect("explosion", Vector2(10, 20))
	model.area.weak[0] = 5.0
	var packet: Dictionary = _packet()
	packet["skills"] = model.skill_snapshot()
	packet["area"] = model.area.snapshot()
	_check(CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "范围技能状态可验证序列化")
	packet["area"]["effects"][1]["position"] = Vector2(NAN, 0)
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "拒绝非法爆炸位置")
	model.area.tick_visual(5.1)
	_check(model.area.effects.is_empty() and model.area.weak.is_empty(), "表现和虚弱自然结束")
	model.begin([1, 22], _roles())
	_check(model.area.casts.is_empty() and model.skills.energy[1] == 30.0, "重进清空旧施法并恢复测试能量")


func _check_physics_movement() -> void:
	await super._check_physics_movement()
	var controller: Node = _combat_fixture().new()
	var viewport: SubViewport = _physics_world()
	var world: Node2D = _test_world_script().new()
	viewport.add_child(world)
	controller.set("world", world)
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22], _roles())
	var enemy: CoopCombatEnemy = CoopCombatEnemy.new()
	enemy.configure(0, SpriteFrames.new())
	enemy.position = Vector2(20, 0)
	world.add_child(enemy)
	controller.get("enemies")[0] = enemy
	model.formula_stats[1] = SkillStatSnapshot.from_reader(func(_key: String) -> float: return 0.0)
	await physics_frame
	await physics_frame
	controller.call("_blast", Vector2.ZERO, 80.0, 10.0, false, 22)
	_check(model.enemies[0] == 15.0 and not model.area.weak.has(0), "火球范围向假接收器提交基础伤害，不额外附带旧虚弱")
	_check(enemy.position == Vector2(20, 0), "火球爆炸没有错误附加击退")
	enemy.position = Vector2(20, 0)
	model.enemies[0] = 25.0
	await physics_frame
	controller.get("bullets")[1] = {"position": Vector2.ZERO, "direction": Vector2.RIGHT, "distance": 0.0, "kind": 3, "owner": 22}
	controller.call("_step_bullets", 0.05)
	controller.call("_step_bullets", 0.05)
	_check(model.enemies[0] == 0.0 and controller.get("bullets").is_empty(), "火球扫掠命中后提交给假接收器并消失，不验证原生结算")
	_check(model.players[1] == 30.0 and model.players[22] == 30.0, "爆炸不伤害任何玩家")
	controller.free()
	viewport.free()
