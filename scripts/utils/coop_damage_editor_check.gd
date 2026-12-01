## 第三批共享伤害边界检查；只运行编辑器隔离实例，不进入正式战斗或读写存档。
extends "res://scripts/utils/coop_target_scope_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	_check_submission()
	_check_host_damage()
	_check_entity_adapter()
	_check_single_damage_component()


func _request(source: int = 1, target: int = 0) -> SkillDamageRequest:
	var request: SkillDamageRequest = SkillDamageRequest.create(10, [0], ["skill", "shock_wave"])
	request.source = source
	request.target = target
	return request


func _check_submission() -> void:
	var calls: Array[int] = [0]
	var submission: SkillDamageSubmission = SkillDamageSubmission.new()
	submission.action_guard = func() -> bool: return true
	submission.receiver = func(_request: SkillDamageRequest) -> bool:
		calls[0] += 1
		return true
	var request: SkillDamageRequest = _request()
	_check(submission.submit(request) and not submission.submit(request) and calls[0] == 1, "同一命中请求只提交一次")
	request = _request()
	request.base_damage = NAN
	_check(not submission.submit(request) and calls[0] == 1, "非法伤害不进入适配器")
	submission.scope = SkillExecutionScope.new()
	submission.scope.authoritative = false
	_check(not submission.submit(_request()), "客户端只读作用域拒绝伤害提交")
	submission.scope.authoritative = true
	submission.scope.cancel()
	_check(not submission.submit(_request()), "等待期间版本改变使提交失效")
	submission.version = submission.scope.version
	submission.action_guard = func() -> bool: return false
	_check(not submission.submit(_request()), "单人原动作守卫可以否决提交")
	var types: Array[int] = [0]
	var tags: Array[String] = ["skill"]
	request = SkillDamageRequest.create(5, types, tags)
	types.append(2)
	tags.append("changed")
	_check(request.damage_types == [0] and request.tags == ["skill"], "请求复制标签与类型数组，不改共享配置")


func _check_host_damage() -> void:
	var model: CoopCombatState = _model()
	var submission: SkillDamageSubmission = model.damage_submission(1)
	_check(submission.submit(_request()) and model.enemies[0] == 15.0, "房主伤害请求走原统一扣血入口")
	_check(not submission.submit(_request(22, 1)) and model.enemies[1] == 25.0, "接收器拒绝伪造其他施法者身份")
	_check(not submission.submit(_request(1, 99)), "接收器拒绝未知目标编号")
	model.cancel_actions(1)
	_check(not submission.submit(_request(1, 1)), "旧提交器不能跨动作取消继续伤害")
	submission = model.damage_submission(1)
	model.apply_damage(true, 1, 30.0)
	_check(not submission.submit(_request(1, 1)), "前摇中倒地不产生迟到伤害")
	model.begin([1, 22], {}, false)
	_check(not model.damage_submission(1).submit(_request()), "客户端无法通过伤害适配器扣血")
	model.begin([1, 22])
	submission = model.damage_submission(1)
	model.close_execution()
	_check(not submission.submit(_request()), "退出后的旧提交器失效")
	model.begin([1, 22])
	var request: SkillDamageRequest = _request()
	request.scaling_rule = Resource.new()
	_check(not model.damage_submission(1).submit(request), "未实现的联机成长公式明确拒绝，不静默忽略")


func _check_entity_adapter() -> void:
	var script: GDScript = _entity_adapter_fixture()
	if not script.can_instantiate(): return
	var adapter: RefCounted = script.new()
	var source: Node2D = adapter.call("make_entity")
	var target: Node2D = adapter.call("make_entity")
	var request: SkillDamageRequest = SkillDamageRequest.create(25, [0], ["skill", "shock_wave"])
	request.source = source
	request.target = target
	request.ability_id = &"104"
	request.slot_index = 2
	request.poise_damage = 30
	request.element_tags = [&"fire"]
	request.cast_record = AbilityCastRecord.new()
	request.damage_multiplier = 1.5
	request.scaling_rule = Resource.new()
	_check(adapter.call("submit", request), "实际单人适配方法调用实体apply_damage入口")
	var data: Resource = target.get("received")
	_check(data != null and data.base_damage == 25 and data.source == source and data.target == target, "单人伤害事件保留基础数值与来源目标")
	_check(data.source_ability_id == &"104" and data.source_ability_slot_index == 2 and data.poise_damage == 30, "保留技能身份、槽位与削韧")
	_check(data.scaling_rule == request.scaling_rule and data.cast_record == request.cast_record and data.skill_damage_multiplier == 1.5 and data.skill_element_tags == [&"fire"], "保留成长公式、施法记录、元素与完整伤害倍率")
	target.free()
	_check(not adapter.call("submit", request), "目标已释放时不做强转或继续提交")
	source.free()


func _entity_adapter_fixture() -> GDScript:
	# 复制生产适配与DamageData构造方法，只替换Entity类型壳，避免编辑器入口提前编译EventBus。
	var code: String = FileAccess.get_file_as_string("res://scripts/ability/core/entity_skill_damage.gd")
	code = "@tool\n" + code.replace("class_name EntitySkillDamage\n", "").replace("Entity", "TestEntity").replace("DamageData", "TestDamage").replace("DamageScalingRule", "Resource")
	var data: String = FileAccess.get_file_as_string("res://scripts/stats/damage_data.gd")
	data = data.replace("class_name DamageData\nextends Resource\n", "").replace("DamageData", "TestDamage").replace("Entity", "TestEntity").replace("DamageScalingRule", "Resource")
	code += "\nclass TestDamage extends Resource:\n" + data.indent("\t")
	code += "\nclass TestEntity extends Node2D:\n\tvar is_dead: bool = false\n\tvar received: Resource\n\tfunc apply_damage(event: Resource) -> void:\n\t\treceived = event\n\nfunc make_entity() -> TestEntity:\n\treturn TestEntity.new()\n"
	var script: GDScript = GDScript.new()
	script.source_code = code
	_check(script.reload() == OK, "生产伤害适配与DamageData可在隔离类型壳中编译")
	return script


func _check_single_damage_component() -> void:
	var script: GDScript = _entity_adapter_fixture()
	var code: String = script.source_code.replace("extends RefCounted", "extends Node")
	var component: String = FileAccess.get_file_as_string("res://scripts/ability/component/ability_deal_damage.gd")
	code += "\nvar damage: float = 25.0\nvar damage_types: Array[int] = [0]\nvar tags: Array[String] = [\"skill\", \"shock_wave\"]\nvar can_crit: bool = false\nvar scaling_rule: Resource = Resource.new()\nvar poise_damage: float = 30.0\n"
	code += component.substr(component.find("func _activate(")).replace("AbilityContext", "TestContext").replace("Entity", "TestEntity").replace("AbilityComponent", "Node")
	code += "\nclass TestAbility extends Node:\n\tvar id: StringName = &\"104\"\n\tvar runtime_slot_index: int = 1\n"
	code += "\nclass TestContext extends RefCounted:\n\tvar caster: TestEntity\n\tvar ability: TestAbility\n\tvar targets: Array\n\tvar element_tags: Array[StringName] = [&\"fire\"]\n\tvar cast_record: AbilityCastRecord = AbilityCastRecord.new()\n\tvar execution_scope: SkillExecutionScope\n\tvar execution_version: int = 0\n\tvar damage_receiver: Callable\n\tfunc is_caster_action_valid() -> bool: return is_instance_valid(caster) and not caster.is_dead\n"
	code += _source("res://scripts/ability/core/ability_context.gd", "create_damage_submission").replace("EntitySkillDamage.submit", "Callable()").indent("\t")
	code += "\nfunc make_context(source: TestEntity, target: TestEntity) -> TestContext:\n\tvar context: TestContext = TestContext.new()\n\tcontext.caster = source\n\tcontext.targets = [target]\n\tcontext.damage_receiver = submit\n\treturn context\n"
	var fixture: GDScript = GDScript.new()
	fixture.source_code = code
	_check(fixture.reload() == OK, "实际直接伤害组件及提交器创建方法可隔离编译")
	if not fixture.can_instantiate(): return
	var node: Node = fixture.new()
	var source: Node2D = node.call("make_entity")
	var target: Node2D = node.call("make_entity")
	var context: RefCounted = node.call("make_context", source, target)
	node.call("_activate", context)
	var data: Resource = target.get("received")
	_check(data != null and data.base_damage == 25.0 and data.can_crit == false and data.tags == ["skill", "shock_wave"], "原直接伤害组件通过共享请求提交而非另一次扣血")
	context.set("execution_scope", SkillExecutionScope.new())
	context.get("execution_scope").authoritative = false
	target.set("received", null)
	node.call("_activate", context)
	_check(target.get("received") == null, "只读上下文中的直接伤害组件不会提交到单人入口")
	source.free()
	target.free()
	node.free()


func _check_physics_movement() -> void:
	await super._check_physics_movement()
	await _check_shockwave_link()


func _check_shockwave_link() -> void:
	var script: GDScript = GDScript.new()
	script.source_code = _combat_fixture().source_code + "\n\n" + _source("res://scripts/hub/coop_combat_controller.gd", "_step_area_skills").replace("var actor: CoopMapPlayer", "var actor: CharacterBody2D").replace("as CoopMapPlayer", "as CharacterBody2D")
	_check(script.reload() == OK, "生产主动技能时序方法可隔离编译")
	if not script.can_instantiate(): return
	var controller: Node = script.new()
	var viewport: SubViewport = _physics_world()
	var world: Node2D = _test_world_script().new()
	viewport.add_child(world)
	var actor: CharacterBody2D = CharacterBody2D.new()
	world.add_child(actor)
	world.get("avatars")[1] = actor
	controller.set("world", world)
	var enemy: CoopCombatEnemy = CoopCombatEnemy.new()
	enemy.net_id = 0
	enemy.position = Vector2(20, 0)
	world.add_child(enemy)
	controller.get("enemies")[0] = enemy
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22], _roles())
	await physics_frame
	await physics_frame
	_check(not model.request_action(1, 1, 1, Vector2.RIGHT, Vector2.ZERO), "无共享执行器不允许旧震荡波入口付费")
	model.formula_stats = CoopSkillCatalog.stat_profiles([{ "peer_id": 1, "character_id": "warrior" }, {"peer_id": 22, "character_id": "wizard"}])
	controller.call("_step_area_skills", 0.57)
	_check(model.enemies[0] == 25.0, "震荡波前摇结束前不提交伤害")
	controller.call("_step_area_skills", 0.02)
	_check(model.enemies[0] == 25.0 and model.skills.energy[1] == 30.0, "旧时序不再结算震荡波或重复扣费")
	_check(model.players[1] == 30.0 and model.players[22] == 30.0, "共享伤害链不伤自己或队友")
	model.begin([1, 22], _roles(), false)
	model.area.casts[1] = {"skill_id": "shockwave", "aim": Vector2.RIGHT, "remaining": 0.01}
	controller.call("_step_area_skills", 0.02)
	_check(model.enemies[0] == 25.0 and model.area.effects.is_empty(), "客户端即使残留时序也不能生成权威命中")
	controller.free()
	viewport.free()
