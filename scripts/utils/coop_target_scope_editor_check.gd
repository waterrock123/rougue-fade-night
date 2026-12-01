## 第二批共享依赖回归：纯目标规则、单人适配、动作失效与联机真实物理，绝不启动完整游戏。
extends "res://scripts/utils/coop_shared_dependencies_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	_check_target_rules()
	_check_execution_scope()
	_check_single_targets()
	_check_coop_candidates()


func _row(id: int, point: Vector2, player: bool, enemy: bool, targetable: bool = true) -> Dictionary:
	return {"id": id, "position": point, "player": player, "enemy": enemy, "targetable": targetable}


func _check_target_rules() -> void:
	var query: SkillTargetQuery = SkillTargetQuery.new()
	query.source_id = 1
	query.source_player = true
	query.radius = 30.0
	query.direction = Vector2.RIGHT
	query.sector_angle = 90.0
	var rows: Array[Dictionary] = [_row(1, Vector2.ZERO, true, false), _row(2, Vector2(10, 0), true, false),
		_row(3, Vector2(20, 0), false, true), _row(4, Vector2(-10, 0), false, true),
		_row(5, Vector2(31, 0), false, true), _row(6, Vector2(15, 0), false, true, false)]
	rows.append(rows[2])
	_check(query.select(rows).size() == 1 and query.select(rows)[0]["id"] == 3, "共享扇形排除自身、友军、身后、超距、不可选目标并去重")
	_check(SkillTargetQuery.in_sector(Vector2(1, 1), Vector2.RIGHT, 90), "扇形边界包含在内")
	_check(not SkillTargetQuery.in_sector(Vector2(NAN, 0), Vector2.RIGHT, 90), "拒绝异常位置")
	query.mode = SkillTargetQuery.Mode.ENTITY
	query.include_self = true
	query.sector_angle = 360
	_check(query.select(rows).size() == 4, "ENTITY兼容无差别攻击与include_self")
	query.mode = SkillTargetQuery.Mode.AUTO_OPPONENT
	query.source_player = false
	query.source_enemy = true
	query.include_self = false
	_check(query.select(rows).size() == 1 and query.select(rows)[0]["id"] == 2, "敌方技能可命中玩家侧友军")
	_check(SkillTargetQuery.matches_faction(SkillTargetQuery.Mode.PLAYER, false, true, true, true, false), "保留无阵营敌人自定义player匹配")
	query.mode = SkillTargetQuery.Mode.ENEMY
	_check(query.select(rows, func(_a: Vector2, _b: Vector2) -> bool: return false).is_empty(), "遮挡回调可否决范围内目标")
	query.radius = -1
	_check(query.select(rows).is_empty(), "非法半径不命中")


func _check_execution_scope() -> void:
	var model: CoopCombatState = _model()
	var scope: SkillExecutionScope = model.execution_scopes[1]
	var version: int = scope.version
	_check(scope.allows(version) and model.can_execute(1), "房主存活角色可执行")
	model.cancel_actions(1)
	_check(not scope.allows(version) and model.can_execute(1), "取消使旧版本失效但允许新的释放")
	model.apply_damage(true, 1, 30)
	_check(not scope.active and not model.can_execute(1), "倒地关闭作用域")
	model.begin([1, 22], {}, false)
	_check(not model.can_execute(1) and not model.request_action(1, 0, 1, Vector2.RIGHT, Vector2.ZERO), "客户端只读作用域不能执行付费动作")
	_check(not model.request_attack(1, 1, Vector2.RIGHT), "旧普攻入口也不能绕过客户端只读限制")
	scope = model.execution_scopes[22]
	model.begin([1, 22])
	_check(not scope.active, "重开使外部仍持有的旧作用域失效")
	scope = model.execution_scopes[1]
	model.close_execution()
	_check(not scope.active and not model.can_execute(1), "退出场景关闭全部执行作用域")
	model.begin([1, 22])
	scope = model.execution_scopes[1]
	for id: int in model.enemies.keys(): model.apply_damage(false, id, 25)
	_check(not scope.active, "胜利立即关闭延迟执行作用域")


func _single_target_fixture() -> GDScript:
	var code: String = FileAccess.get_file_as_string("res://scripts/ability/component/ability_get_targets.gd")
	code = "@tool\n" + code.replace("class_name AbilityGetTarget\n", "").replace("extends AbilityComponent", "extends Node").replace("AbilityContext", "TestContext").replace("Entity", "TestEntity")
	var component_source: String = FileAccess.get_file_as_string("res://scripts/ability/core/ability_component.gd")
	var start: int = component_source.find("func activate(")
	var end: int = component_source.find("\n\nfunc _activate(", start)
	code += "\nvar exec_delay: float = 0.0\n" + component_source.substr(start, end - start).replace("AbilityContext", "TestContext")
	code += "\nclass TestEntity extends Node2D:\n\tvar side: int = 0\n\tvar is_dead: bool = false\n\tvar action_version: int = 0\n\tvar targetable: bool = true\n\tfunc is_player_side() -> bool: return side == 1\n\tfunc is_enemy_side() -> bool: return side == 2\n\tfunc matches_target_group(_group: StringName) -> bool: return is_player_side()\n\tfunc can_be_targeted() -> bool: return targetable and not is_dead\n\tfunc get_action_version() -> int: return action_version\n\tfunc get_facing_direction() -> Vector2: return Vector2.RIGHT\n"
	code += "\nclass TestContext extends RefCounted:\n\tvar caster: TestEntity\n\tvar targets: Array[Variant] = []\n\tvar target_candidates_provider: Callable\n\tvar locked_direction: Vector2 = Vector2.ZERO\n\tvar input_snapshot: SkillInputSnapshot\n\tvar execution: AbilityExecutionState\n\tvar execution_scope: SkillExecutionScope\n\tvar execution_version: int = 0\n\tvar caster_action_version: int = 0\n"
	for method: String in ["get_aim_position", "bind_execution_scope", "is_caster_action_valid", "get_target_positon", "is_battle_active"]:
		code += "\n" + _source("res://scripts/ability/core/ability_context.gd", method).replace("Entity", "TestEntity").replace("EventBus.is_battle_active", "false").indent("\t")
	code += "\nfunc make_actor(side: int) -> TestEntity:\n\tvar actor: TestEntity = TestEntity.new()\n\tactor.side = side\n\treturn actor\nfunc make_context(actor: TestEntity) -> TestContext:\n\tvar context: TestContext = TestContext.new()\n\tcontext.caster = actor\n\treturn context\n"
	var script: GDScript = GDScript.new()
	script.source_code = code
	_check(script.reload() == OK, "实际单人取目标组件与上下文守卫可隔离编译")
	return script


func _check_single_targets() -> void:
	var script: GDScript = _single_target_fixture()
	if not script.can_instantiate(): return
	var component: Node = script.new()
	var caster: Node2D = component.call("make_actor", 1)
	var enemy: Node2D = component.call("make_actor", 2)
	var ally: Node2D = component.call("make_actor", 1)
	var freed: Node2D = Node2D.new()
	freed.free()
	enemy.position = Vector2(20, 0)
	var context: RefCounted = component.call("make_context", caster)
	var candidates: Array = [caster, enemy, ally, enemy, freed, Vector2.ZERO]
	context.set("target_candidates_provider", func() -> Array: return candidates)
	_check(component.call("check_colliders_around_position", context, 30.0) == [enemy], "单人注入集合无需场景树且排除友军、重复、释放与非法候选")
	enemy.position = Vector2(40, 0)
	_check(component.call("check_colliders_around_position", context, 30.0).is_empty(), "注入目标仍受半径约束")
	enemy.position = Vector2(20, 0)
	component.set("search_shape", 1)
	component.set("direction_mode", 1)
	context.set("input_snapshot", SkillInputSnapshot.from_directions(Vector2.ZERO, Vector2.LEFT, Vector2.ZERO))
	_check(component.call("check_colliders_around_position", context, 30.0).is_empty(), "单人扇形使用注入瞄准，不读本机相机")
	context.set("input_snapshot", SkillInputSnapshot.from_directions(Vector2.ZERO, Vector2.RIGHT, Vector2.ZERO))
	_check(component.call("check_colliders_around_position", context, 30.0) == [enemy], "注入右向瞄准命中右侧敌人")
	var scope: SkillExecutionScope = SkillExecutionScope.new()
	context.call("bind_execution_scope", scope)
	scope.cancel()
	_check(component.call("check_colliders_around_position", context, 30.0).is_empty(), "环境取消阻止旧单人上下文取目标")
	context.set("targets", [freed, Vector2(5, 6)])
	_check(context.call("get_target_positon", 0) == Vector2.ZERO and context.call("get_target_positon", 1) == Vector2(5, 6) and context.call("get_target_positon", 9) == Vector2.ZERO, "目标位置接口安全处理已释放目标、坐标与越界索引")
	scope.close()
	_check(not context.call("is_battle_active"), "注入战斗状态不依赖单人全局战斗标记")
	scope = SkillExecutionScope.new()
	context.call("bind_execution_scope", scope)
	caster.set("action_version", 1)
	_check(not context.call("is_caster_action_valid"), "注入环境不会绕过原Entity动作版本检查")
	caster.free()
	_check(not context.call("is_caster_action_valid"), "施法者已释放时安全返回无效")
	enemy.free()
	ally.free()
	component.free()


func _check_coop_candidates() -> void:
	var alive: Node2D = Node2D.new()
	alive.position = Vector2(20, 0)
	var dead: Node2D = Node2D.new()
	var freed: Node2D = Node2D.new()
	freed.free()
	var rows: Array[Dictionary] = CoopSkillTargets.enemies_in_range({0: alive, 1: dead, 2: freed, 3: Vector2.ZERO}, {0: 25.0, 1: 0.0, 2: 25.0}, Vector2.ZERO, 30)
	_check(rows.size() == 1 and rows[0]["id"] == 0, "联机只接受注册存活对象，敌人id0不与施法者默认id冲突")
	_check(CoopSkillTargets.enemies_in_range({0: alive}, {0: 25}, Vector2.ZERO, 30, Vector2.LEFT, 90).is_empty(), "联机适配使用相同扇形规则")
	alive.free()
	dead.free()


func _check_physics_movement() -> void:
	await super._check_physics_movement()
	await _check_single_query_physics()
	await _check_visible_homing()


func _check_single_query_physics() -> void:
	var script: GDScript = _single_target_fixture()
	if not script.can_instantiate(): return
	var component: Node = script.new()
	var viewport: SubViewport = _physics_world()
	viewport.add_child(component)
	var caster: Node2D = component.call("make_actor", 1)
	var enemy: Node2D = component.call("make_actor", 2)
	enemy.position = Vector2(35, 0)
	viewport.add_child(caster)
	viewport.add_child(enemy)
	var area: Area2D = Area2D.new()
	var collider: CollisionShape2D = CollisionShape2D.new()
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = 10
	collider.shape = shape
	area.add_child(collider)
	enemy.add_child(area)
	var context: RefCounted = component.call("make_context", caster)
	await physics_frame
	await physics_frame
	_check(component.call("check_colliders_around_position", context, 30.0) == [enemy], "默认单人物理取样保留大型目标边缘相交，不要求中心在圆内")
	enemy.set("targetable", false)
	_check(component.call("check_colliders_around_position", context, 30.0).is_empty(), "默认物理查询仍排除无敌帧目标")
	enemy.set("targetable", true)
	var scope: SkillExecutionScope = SkillExecutionScope.new()
	context.call("bind_execution_scope", scope)
	component.set("exec_delay", 0.02)
	component.call("activate", context)
	scope.cancel()
	await create_timer(0.04).timeout
	_check(context.get("targets").is_empty(), "真实延迟组件等待期间取消不会执行子效果")
	context.call("bind_execution_scope", scope)
	component.call("activate", context)
	await create_timer(0.04).timeout
	_check(context.get("targets") == [enemy], "新版本延迟组件正常执行且不改变targets数组类型")
	context.set("targets", [])
	component.call("activate", context)
	component.get_parent().remove_child(component)
	await create_timer(0.04).timeout
	_check(context.get("targets").is_empty(), "组件离树后计时结束不再执行")
	component.free()
	viewport.free()


func _check_visible_homing() -> void:
	var controller: Node = _combat_fixture().new()
	var viewport: SubViewport = _physics_world()
	var world: Node2D = _test_world_script().new()
	viewport.add_child(world)
	controller.set("world", world)
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22], _roles())
	var hidden: CoopCombatEnemy = CoopCombatEnemy.new()
	var visible: CoopCombatEnemy = CoopCombatEnemy.new()
	hidden.net_id = 0
	visible.net_id = 1
	hidden.position = Vector2(65, 0)
	visible.position = Vector2(0, 75)
	world.add_child(hidden)
	world.add_child(visible)
	controller.get("enemies")[0] = hidden
	controller.get("enemies")[1] = visible
	await physics_frame
	await physics_frame
	_check(controller.call("_missile_target", Vector2.ZERO) == visible.position, "房主飞弹跳过更近但隔墙的目标，选择范围内可见敌人")
	controller.call("_blast", Vector2.ZERO, 80.0, 5.0, false)
	_check(model.enemies[0] == 25.0 and model.enemies[1] == 20.0, "共享圆形筛选仍使用真实墙体过滤爆炸目标")
	model.result = "胜利"
	controller.call("_blast", Vector2.ZERO, 80.0, 5.0, false)
	_check(model.enemies[1] == 20.0, "结算后的迟到范围事件不造成伤害")
	controller.free()
	viewport.free()
