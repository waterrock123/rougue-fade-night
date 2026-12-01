## 可被单人和房主共用的伤害成长配置；不引用Entity、DamageData、全局信号或网络。
@tool
class_name DamageFormulaSpec
extends Resource

enum FormulaMode { ADD_ALL_MATCHING, USE_HIGHEST_MATCHING }
@export_group("配置")
@export var enabled: bool = true
@export var formula_mode: FormulaMode = FormulaMode.ADD_ALL_MATCHING
@export var fallback_formula: String = ""
@export_group("伤害类型加成")
@export_multiline var physical_formula: String = "strength"
@export_multiline var ranged_formula: String = "floor(dexterity / 2.0)"
@export_multiline var fire_formula: String = ""
@export_multiline var ice_formula: String = ""
@export_multiline var lightning_formula: String = ""
@export_multiline var poison_formula: String = ""


func get_bonus_from_snapshot(snapshot: SkillStatSnapshot, base: float, final: float, types: Array[int]) -> float:
	if not enabled or snapshot == null: return 0.0
	var values: Dictionary = snapshot.formula_values(base, final)
	var results: Array[float] = []
	for type: int in types:
		var formula: String = _get_formula_for_type(type)
		if not formula.is_empty(): results.append(_evaluate_formula(formula, values))
	if results.is_empty(): return _evaluate_formula(fallback_formula, values)
	var total: float = 0.0
	for value: float in results:
		total = maxf(total, value) if formula_mode == FormulaMode.USE_HIGHEST_MATCHING else total + value
	return total if is_finite(total) else 0.0


func _get_formula_for_type(type: int) -> String:
	# 顺序对应DamageData.DamageType；保留原资源中的字段名与枚举值，不迁移既有资源。
	var formulas: Array[String] = [physical_formula, ranged_formula, fire_formula, ice_formula, lightning_formula, poison_formula]
	return formulas[type] if type >= 0 and type < formulas.size() else ""


func _evaluate_formula(formula: String, values: Dictionary) -> float:
	if formula.is_empty(): return 0.0
	var expression: Expression = Expression.new()
	var names: PackedStringArray = []
	var inputs: Array = []
	for key: String in values.keys():
		names.append(key)
		inputs.append(values[key])
	if expression.parse(formula, names) != OK:
		push_warning("DamageScalingRule parse failed: %s" % formula)
		return 0.0
	var result: Variant = expression.execute(inputs, null, true)
	if expression.has_execute_failed() or not (result is float or result is int): return 0.0
	return maxf(float(result), 0.0) if is_finite(float(result)) else 0.0
