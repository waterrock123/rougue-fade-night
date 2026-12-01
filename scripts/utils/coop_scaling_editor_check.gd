## 属性读取与成长公式共享检查；仅编辑器隔离实例，不运行主场景或读写玩家存档。
extends "res://scripts/utils/coop_damage_editor_check.gd"


func _check_combat() -> void:
	super._check_combat()
	_check_formula_math()
	_check_single_adapter()
	_check_host_scaling()


func _snapshot(values: Dictionary) -> SkillStatSnapshot:
	return SkillStatSnapshot.from_reader(func(key: String) -> float: return float(values.get(key, 0.0)))


func _check_formula_math() -> void:
	var values: Dictionary = {"strength": 7.0, "dexterity": 5.0, "intelligence": 3.0}
	var snapshot: SkillStatSnapshot = _snapshot(values)
	values["strength"] = 99.0
	var rule: DamageFormulaSpec = DamageFormulaSpec.new()
	_check(rule.get_bonus_from_snapshot(snapshot, 25, 25, [0]) == 7, "共享物理公式读取复制的力量，不持有活实体")
	_check(rule.get_bonus_from_snapshot(snapshot, 25, 25, [0, 1]) == 9, "多伤害类型按原规则累加成长")
	rule.formula_mode = DamageFormulaSpec.FormulaMode.USE_HIGHEST_MATCHING
	_check(rule.get_bonus_from_snapshot(snapshot, 25, 25, [0, 1]) == 7, "最高匹配模式兼容旧资源枚举")
	rule.fallback_formula = "intelligence * 2"
	_check(rule.get_bonus_from_snapshot(snapshot, 25, 25, [2]) == 6, "未匹配类型使用后备公式")
	rule.enabled = false
	_check(rule.get_bonus_from_snapshot(snapshot, 25, 25, [0]) == 0, "关闭成长后不附加伤害")
	rule.enabled = true
	rule.physical_formula = "strength - 99"
	_check(rule.get_bonus_from_snapshot(snapshot, 25, 25, [0]) == 0, "负成长保持原有归零行为")
	rule.physical_formula = "base_damage * 0.5 + final_damage"
	_check(rule.get_bonus_from_snapshot(snapshot, 10, 15, [0]) == 20, "公式保留基础和当前伤害变量")
	var copy: Dictionary = snapshot.formula_values(0, 0)
	copy["strength"] = 999
	_check(snapshot.formula_values(0, 0)["strength"] == 7, "读取结果不能修改内部快照")
	_check(SkillStatSnapshot.from_reader(func(_key: String) -> float: return NAN) == null, "非有限属性不能进入公式快照")


func _check_single_adapter() -> void:
	var code: String = FileAccess.get_file_as_string("res://scripts/stats/damage_scaling_rule.gd")
	code = "@tool\n" + code.replace("class_name DamageScalingRule\n", "").replace("StatsController", "TestStats").replace("DamageData", "TestDamage")
	code += "\nclass TestStats extends RefCounted:\n\tvar values: Dictionary = {}\n\tfunc get_stat(key: String) -> float: return float(values.get(key, 0.0))\n"
	code += "\nclass TestDamage extends RefCounted:\n\tvar base_damage: float = 25.0\n\tvar final_damage: float = 25.0\n\tvar damage_types: Array[int] = [0]\n"
	code += "\nfunc make_stats() -> TestStats:\n\treturn TestStats.new()\nfunc make_damage() -> TestDamage:\n\treturn TestDamage.new()\n"
	var script: GDScript = GDScript.new()
	script.source_code = code
	_check(script.reload() == OK, "生产DamageScalingRule旧入口可隔离编译")
	if not script.can_instantiate(): return
	var adapter: Resource = script.new()
	var stats: RefCounted = adapter.call("make_stats")
	stats.set("values", {"strength": 7.0})
	var damage: RefCounted = adapter.call("make_damage")
	_check(adapter.call("get_bonus_damage", stats, damage) == 7, "单人旧入口转交共享求值")
	stats.get("values")["strength"] = 12.0
	_check(adapter.call("get_bonus_damage", stats, damage) == 12, "单人每次命中仍读取实时属性，不冻结为开局数值")
	_check(adapter.get("physical_formula") == "strength" and int(adapter.get("formula_mode")) == 0, "旧资源字段默认值及枚举未改变")


func _check_host_scaling() -> void:
	var members: Array = [{"peer_id": 1, "character_id": "warrior"}, {"peer_id": 22, "character_id": "wizard"}]
	var model: CoopCombatState = _model()
	model.formula_stats = CoopSkillCatalog.stat_profiles(members)
	_check(model.formula_stats.size() == 2 and model.formula_stats[1].formula_values(0, 0)["strength"] == 7, "房主按可信角色资源建立独立属性")
	model.enemies[0] = 100.0
	var request: SkillDamageRequest = _request()
	request.base_damage = 25
	request.scaling_rule = DamageFormulaSpec.new()
	_check(model.damage_submission(1).submit(request) and model.enemies[0] == 68, "战狂震荡波使用25+7力量且只结算一次成长")
	model.enemies[0] = 100.0
	request = _request(22)
	request.base_damage = 25
	request.scaling_rule = DamageFormulaSpec.new()
	var strength: float = model.formula_stats[22].formula_values(0, 0)["strength"]
	_check(model.damage_submission(22).submit(request) and model.enemies[0] == 75 - strength, "队友请求读取自身角色而非房主属性")
	request = _request()
	request.scaling_rule = DamageFormulaSpec.new()
	model.formula_stats.erase(1)
	_check(not model.damage_submission(1).submit(request), "缺失施法者属性时拒绝成长请求，不借用队友")
	model.begin([1, 22])
	_check(model.formula_stats.is_empty(), "重开清空上一场角色属性")
	model.formula_stats = CoopSkillCatalog.stat_profiles(members)
	model.begin([1, 22], {}, false)
	model.formula_stats = CoopSkillCatalog.stat_profiles(members)
	_check(not model.damage_submission(1).submit(request), "客户端即使有属性也不能结算成长伤害")
	var profiles: Dictionary = CoopSkillCatalog.stat_profiles([{ "peer_id": 1, "character_id": "warrior" }, {"peer_id": 22, "character_id": "warrior"}])
	_check(profiles[1] != profiles[22], "同角色队友也不共享可变快照实例")


func _check_physics_movement() -> void:
	await super._check_physics_movement()
	var controller: Node = _combat_fixture().new()
	var viewport: SubViewport = _physics_world()
	var world: Node2D = _test_world_script().new()
	viewport.add_child(world)
	controller.set("world", world)
	var enemy: CoopCombatEnemy = CoopCombatEnemy.new()
	enemy.net_id = 0
	enemy.position = Vector2(20, 0)
	world.add_child(enemy)
	controller.get("enemies")[0] = enemy
	var model: CoopCombatState = controller.get("state")
	model.begin([1, 22], _roles())
	model.formula_stats = CoopSkillCatalog.stat_profiles([{ "peer_id": 1, "character_id": "warrior" }, {"peer_id": 22, "character_id": "wizard"}])
	model.enemies[0] = 100.0
	await physics_frame
	await physics_frame
	controller.call("_blast", Vector2.ZERO, 80.0, 25.0, true, 1)
	_check(model.enemies[0] == 100.0, "已迁移的震荡波不能从旧爆炸入口再次造成伤害")
	_check(not model.area.weak.has(0), "旧入口不再创建简化虚弱，真实效果由原技能树验证")
	controller.free()
	viewport.free()
