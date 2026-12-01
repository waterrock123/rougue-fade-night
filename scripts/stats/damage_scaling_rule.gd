## 单人兼容适配：保留旧资源类型和入口，公式配置与求值由共享基类负责。
class_name DamageScalingRule
extends DamageFormulaSpec


func get_bonus_damage(stats_controller: StatsController, damage_data: DamageData) -> float:
	if not enabled or stats_controller == null or damage_data == null: return 0.0
	var snapshot: SkillStatSnapshot = SkillStatSnapshot.from_reader(stats_controller.get_stat)
	return get_bonus_from_snapshot(snapshot, damage_data.base_damage, damage_data.final_damage, damage_data.damage_types)


func _build_formula_values(stats_controller: StatsController, damage_data: DamageData) -> Dictionary:
	var snapshot: SkillStatSnapshot = SkillStatSnapshot.from_reader(stats_controller.get_stat)
	return snapshot.formula_values(damage_data.base_damage, damage_data.final_damage) if snapshot != null else {}
