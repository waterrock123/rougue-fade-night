## 三角色共斗回归：携带表、混搭、真实物理几何与HUD；假命中接收器不覆盖原生伤害结算。
extends "res://scripts/utils/coop_skill_interface_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	for path: String in ["res://scripts/hub/coop_basic_attack_state.gd", "res://scripts/hub/coop_attack_rules.gd"]:
		var script: GDScript = load(path) as GDScript
		_check(script != null and script.can_instantiate(), "角色普攻脚本可实例化：" + path)
	_check_role_pairs()
	_check_role_models()
	_check_role_geometry()
	_check_role_packets()
	_check_emitters()


func _roles() -> Dictionary:
	return {1: CoopSkillCatalog.character_loadout("warrior"), 22: CoopSkillCatalog.character_loadout("wizard")}


func _check_role_pairs() -> void:
	var fixture: GDScript = _session_fixture()
	for host_role: String in ["warrior", "scount", "wizard"]:
		for guest_role: String in ["warrior", "scount", "wizard"]:
			var room: CoopLobbyState = _pair()
			room.choose_character(1, host_role)
			room.choose_character(22, guest_role)
			room.set_ready(1, true)
			room.set_ready(22, true)
			var session: Node = fixture.new()
			session.set("state", room)
			_check(session.call("combat_characters_ready") and session.call("start_departure"), "双方组合可以出发：%s/%s" % [host_role, guest_role])
			var gate: CoopDepartureState = session.get("departure")
			var layouts: Dictionary = CoopSkillCatalog.member_loadouts(gate.payload["players"])
			_check(layouts[1] == CoopSkillCatalog.character_loadout(host_role) and layouts[22] == CoopSkillCatalog.character_loadout(guest_role), "出发记录按双方角色建立可信技能表")
			session.free()
	_check(CoopSkillCatalog.character_loadout("unknown").is_empty(), "未知角色不会偷偷回退为浪子")


func _check_role_models() -> void:
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22], _roles())
	_check(model.request_action(1, 0, 1, Vector2.RIGHT, Vector2.ZERO) and model.consume_attack(1) == Vector2.RIGHT, "战狂基础攻击通过公共成本入口")
	_check(model.skills.times(0)[1] == model.skills.definition(1, 0).cooldown_seconds() and model.skills.energy[1] == 30.0, "战狂采用实际开局普攻冷却，无能量消耗")
	_check(model.request_action(22, 0, 1, Vector2.RIGHT, Vector2.ZERO) and model.consume_attack(22) == Vector2.RIGHT, "贵人基础攻击通过公共成本入口")
	_check(model.skills.times(0)[22] == 0.65 and model.skills.energy[22] == 27.0, "贵人0.65秒冷却，每次齐射只扣3能量")
	_check(not model.request_action(1, 6, 1, Vector2.RIGHT, Vector2.ZERO) and not model.request_action(22, 6, 1, Vector2.RIGHT, Vector2.ZERO), "角色不能使用未携带的额外技能槽")
	model.skills.energy[22] = 2.0
	model.tick(1.0)
	_check(not model.request_action(22, 0, 2, Vector2.RIGHT, Vector2.ZERO), "贵人能量不足不能发射免费飞弹")
	model.basic.start(1, "warrior_slash", 1, Vector2.RIGHT)
	_check(model.basic.advance(0.09).is_empty(), "斩击延迟前没有命中事件")
	_check(model.basic.advance(0.01).size() == 1, "0.1秒时仅触发一次命中事件")
	_check(model.basic.advance(1.0).is_empty(), "后续帧不重复造成近战伤害")
	model.basic.start(1, "warrior_slash", 2, Vector2.RIGHT)
	model.apply_damage(true, 1, 30.0)
	_check(model.basic.actions.is_empty() and model.basic.advance(1.0).is_empty(), "斩击前摇中死亡取消命中事件")


func _check_role_geometry() -> void:
	_check(CoopAttackRules.in_slash(Vector2(20, 0), Vector2.RIGHT), "正前方近距离属于斩击区域")
	_check(not CoopAttackRules.in_slash(Vector2(-20, 0), Vector2.RIGHT), "斩击不会命中身后")
	_check(not CoopAttackRules.in_slash(Vector2(31, 0), Vector2.RIGHT), "超出半径不会命中")
	var directions: Array[Vector2] = CoopAttackRules.volley(Vector2.RIGHT)
	_check(directions.size() == 3 and directions[0].y < 0.0 and directions[1] == Vector2.RIGHT and directions[2].y > 0.0, "三发飞弹呈扇形而不是平行并排")
	var targets: Array[Vector2] = [Vector2(200, 0), Vector2(80, 0)]
	_check(CoopAttackRules.nearest(Vector2.ZERO, targets) == 1, "只锁定160范围内最近目标")
	targets = [Vector2(200, 0)]
	_check(CoopAttackRules.nearest(Vector2.ZERO, targets) == -1, "远处敌人不立即吸引飞弹")
	_check(CoopAttackRules.nearest(Vector2(100, 0), targets) == 0, "飞弹飞到敌人附近才获得目标")
	var turned: Vector2 = CoopAttackRules.steer(Vector2.RIGHT, Vector2.UP, 0.05)
	_check(absf(turned.angle()) <= 0.12501 and turned.x > 0.9, "追踪角速度有限，不瞬间转向敌人")


func _check_role_packets() -> void:
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22], _roles())
	model.basic.start(1, "warrior_slash", 1, Vector2.RIGHT)
	model.basic.start(22, "magic_missiles", 1, Vector2.UP)
	var data: Dictionary = model.skill_snapshot()
	var cold: CoopCombatState = CoopCombatState.new()
	cold.players = {1: 30.0, 22: 30.0}
	cold.expected_loadouts = _roles()
	_check(cold.apply_skill_snapshot(data), "混搭角色首包按各自携带表初始化")
	var packet: Dictionary = _packet()
	packet["skills"] = data
	packet["attacks"] = model.basic.snapshot()
	_check(CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "不同角色的技能与攻击表现整包通过校验")
	var replica: CoopBasicAttackState = CoopBasicAttackState.new()
	replica.apply_snapshot(packet["attacks"])
	_check(replica.advance(1.0).is_empty(), "客户端表现重建不会再次产生命中事件")
	packet["attacks"][22]["skill_id"] = "warrior_slash"
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "贵人不能被快照替换成战狂攻击")
	packet["attacks"] = model.basic.snapshot()
	packet["attacks"][1]["remaining"] = NAN
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "拒绝非法攻击时序")
	packet["attacks"] = model.basic.snapshot()
	packet["bullets"][1]["kind"] = 2
	_check(CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "魔法飞弹显示类型可同步")
	packet["bullets"][1]["kind"] = 99
	_check(not CoopCombatState.valid_snapshot(packet, [1, 22], _roles()), "拒绝未知弹丸显示类型")


func _combat_fixture() -> GDScript:
	var script: GDScript = GDScript.new()
	var code: String = "@tool\nextends Node\nvar state: CoopCombatState = CoopCombatState.new()\nvar bullets: Dictionary = {}\nvar next_bullet: int = 0\nvar world: Node2D\nvar enemies: Dictionary = {}\nfunc _draw_bullets(_rows: Dictionary) -> void:\n\tpass\n"
	# 只验证生产几何向新提交接口发送的事件；护甲/属性/削韧等原生行为由parity覆盖。
	code += "\nvar hit_submissions: Array[Dictionary] = []\n"
	code += "\nfunc _hit(side: bool, source_id: int, target_id: int, damage: float, kind: StringName, poise: float) -> void:\n\thit_submissions.append({\"side\": side, \"source_id\": source_id, \"target_id\": target_id, \"damage\": damage, \"kind\": kind, \"poise\": poise})\n\tstate.apply_damage(not side, target_id, damage)\n"
	for method: String in ["_release_attack", "_release_missiles", "_missile_target", "_clear_line", "_resolve_slash", "_step_bullets", "_blast", "_projectile_capacity"]:
		code += "\n\n" + _source("res://scripts/hub/coop_combat_controller.gd", method).replace("var actor: CoopMapPlayer", "var actor: CharacterBody2D")
	script.source_code = code
	_check(script.reload() == OK, "生产发射/几何方法与假命中提交接口可隔离编译")
	return script


func _test_world_script() -> GDScript:
	var script: GDScript = GDScript.new()
	script.source_code = "@tool\nextends Node2D\nvar avatars: Dictionary = {}\n"
	_check(script.reload() == OK, "角色物理检查世界壳可编译")
	return script


func _check_emitters() -> void:
	var script: GDScript = _combat_fixture()
	if not script.can_instantiate():
		return
	var controller: Node = script.new()
	var world: Node2D = _test_world_script().new()
	var actor: CharacterBody2D = CharacterBody2D.new()
	world.get("avatars")[22] = actor
	controller.set("world", world)
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22], _roles())
	model.request_action(22, 0, 1, Vector2.RIGHT, Vector2.ZERO)
	controller.call("_release_attack", 22)
	_check(controller.get("bullets").size() == 3 and model.skills.energy[22] == 27.0, "真实齐射方法生成3发且只扣一次能量")
	var presenter: CoopProjectilePresenter = CoopProjectilePresenter.new()
	presenter.push(controller.get("bullets"), 1.0)
	_check(presenter.sample(0.0)[1]["kind"] == 2, "客户端平滑不会把魔法飞弹变回普通子弹")
	actor.free()
	world.free()
	controller.free()


func _check_hud_values(hud: Control, local_bar: TextureProgressBar, team_bar: TextureProgressBar, attack: TextureButton) -> void:
	super._check_hud_values(hud, local_bar, team_bar, attack)
	var model: CoopCombatState = CoopCombatState.new()
	model.begin([1, 22], _roles())
	hud.call("configure_character", "warrior")
	hud.call("refresh_loadout", model.skill_snapshot(), 1, false)
	_check((hud.get_node("%SkillHost") as Control).visible and (hud.get_node("AttackTitle") as Label).text == "战狂斩击", "战狂HUD显示本人普攻与主动技能格")
	model.request_action(22, 0, 1, Vector2.RIGHT, Vector2.ZERO)
	model.consume_attack(22)
	hud.call("configure_character", "wizard")
	hud.call("refresh_loadout", model.skill_snapshot(), 22, false)
	_check(_hud_energy_text(hud) == "27/30" and (attack.get_node("TextureProgressBar") as TextureProgressBar).value == 0.65, "贵人HUD显示自己的能量与冷却")
	_check((hud.get_node("AttackTitle") as Label).text == "魔法飞弹" and (hud.get_node("SkillTitle") as Label).text == "火球术", "贵人正确显示火球术而不是残留浪子技能")
	hud.call("configure_character", "scount")
	hud.call("refresh_loadout", _model().skill_snapshot(), 22, false)
	_check((hud.get_node("%SkillHost") as Control).visible, "切回浪子时恢复侧身快枪图标")
	_check((attack.get_node("MarginContainer/TextureRect") as TextureRect).texture.resource_path.ends_with("fa838.png"), "切回浪子时不残留贵人或战狂图标")


func _check_physics_movement() -> void:
	await super._check_physics_movement()
	await _check_role_physics()


func _add_physics_ally(world: Node2D) -> void:
	var ally: CharacterBody2D = _make_physics_actor(_physics_actor_script())
	ally.position = Vector2(8, 0)
	world.add_child(ally)


func _check_role_physics() -> void:
	var script: GDScript = _combat_fixture()
	if not script.can_instantiate():
		return
	var viewport: SubViewport = _physics_world()
	var world: Node2D = _test_world_script().new()
	viewport.add_child(world)
	var actor: CharacterBody2D = _make_physics_actor(_physics_actor_script())
	world.add_child(actor)
	world.get("avatars")[1] = actor
	_add_physics_ally(world)
	var enemy: CoopCombatEnemy = CoopCombatEnemy.new()
	enemy.configure(0, SpriteFrames.new())
	enemy.position = Vector2(20, 0)
	world.add_child(enemy)
	var controller: Node = script.new()
	controller.set("world", world)
	controller.get("enemies")[0] = enemy
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22], _roles())
	await physics_frame
	await physics_frame
	controller.call("_resolve_slash", 1, Vector2.RIGHT)
	_check(model.enemies[0] == 15.0, "近战几何向假接收器提交10点基础伤害，不验证原生减伤")
	var hits: Array = controller.get("hit_submissions")
	_check(hits.size() == 1 and hits[0]["source_id"] == 1 and hits[0]["target_id"] == 0 and hits[0]["kind"] == &"slash" and hits[0]["poise"] == 10.0, "近战提交保留来源、目标、类型与削韧参数")
	model.enemies[0] = 25.0
	controller.get("bullets")[1] = {"position": Vector2.ZERO, "direction": Vector2.RIGHT, "distance": 0.0, "kind": 2, "owner": 22}
	controller.call("_step_bullets", 0.05)
	controller.call("_step_bullets", 0.05)
	_check(model.enemies[0] == 22.0 and controller.get("bullets").is_empty(), "飞弹几何向假接收器提交3点基础伤害，命中立即消失")
	_check(hits.size() == 2 and hits[1]["source_id"] == 22 and hits[1]["kind"] == &"missile" and hits[1]["poise"] == 1.0, "飞弹提交保留拥有者、类型与削韧参数")
	_check(model.players[1] == 30.0 and model.players[22] == 30.0, "飞弹穿过玩家身体但不伤害或被队友挡住")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.position = Vector2(10, 0)
	wall.collision_layer = 1
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(4, 80)
	collider.shape = shape
	wall.add_child(collider)
	world.add_child(wall)
	await physics_frame
	await physics_frame
	controller.call("_resolve_slash", 1, Vector2.RIGHT)
	_check(model.enemies[0] == 22.0, "墙体真实遮挡近战，不能隔墙扣血")
	controller.get("bullets")[2] = {"position": Vector2.ZERO, "direction": Vector2.RIGHT, "distance": 0.0, "kind": 2, "owner": 22}
	controller.call("_step_bullets", 0.05)
	_check(model.enemies[0] == 22.0 and controller.get("bullets").is_empty(), "飞弹撞墙消失，不伤害墙后敌人")
	controller.free()
	viewport.free()
