## 伤害公式专用属性读取接口；只复制数值，不持有实体或StatsController。
@tool
class_name SkillStatSnapshot
extends RefCounted

const PRIMARY: Array[String] = ["strength", "dexterity", "intelligence", "constitution", "speed", "charm", "luck"]
const FORMULA_STATS: Array[String] = ["strength", "dexterity", "intelligence", "constitution", "speed", "charm", "luck", "crit_chance", "crit_damage"]
var _values: Dictionary = {}


static func from_reader(reader: Callable) -> SkillStatSnapshot:
	if not reader.is_valid(): return null
	var snapshot: SkillStatSnapshot = SkillStatSnapshot.new()
	for key: String in FORMULA_STATS:
		var value: Variant = reader.call(key)
		if not (value is float or value is int) or not is_finite(float(value)): return null
		snapshot._values[key] = float(value)
	return snapshot


static func from_character_data(data: Resource) -> SkillStatSnapshot:
	if data == null: return null
	var values: Dictionary = {}
	for key: String in PRIMARY: values[key] = data.get(key)
	values["crit_chance"] = base_crit_chance(float(data.get("base_crit_chance")), float(data.get("luck")))
	values["crit_damage"] = data.get("base_crit_damage")
	return from_reader(func(key: String) -> Variant: return values.get(key))


static func base_crit_chance(base: float, luck: float) -> float:
	return base + luck * 0.002


static func base_move_speed(base: float, speed: float) -> float:
	return base + speed * 10.0


func formula_values(base_damage: float, final_damage: float) -> Dictionary:
	var values: Dictionary = _values.duplicate()
	values["base_damage"] = base_damage
	values["final_damage"] = final_damage
	return values
