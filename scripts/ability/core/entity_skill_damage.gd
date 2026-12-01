## 单人伤害适配。只构造DamageData，所有属性、暴击、闪避、减伤与信号仍走Entity原入口。
class_name EntitySkillDamage
extends RefCounted


static func submit(request: SkillDamageRequest) -> bool:
	if request == null or not request.is_valid(): return false
	if not _valid_entity(request.source) or not _valid_entity(request.target): return false
	if request.scaling_rule != null and not request.scaling_rule is DamageScalingRule: return false
	var source: Entity = request.source
	var target: Entity = request.target
	if source.is_dead or target.is_dead: return false
	var data: DamageData = DamageData.create(request.base_damage, request.damage_types, request.tags,
		source, target, request.can_crit, request.scaling_rule as DamageScalingRule,
		request.ability_id, request.slot_index, request.poise_damage)
	data.skill_element_tags = request.element_tags.duplicate()
	data.cast_record = request.cast_record as AbilityCastRecord
	data.skill_damage_multiplier = request.damage_multiplier
	target.apply_damage(data)
	return true


static func _valid_entity(value: Variant) -> bool:
	return typeof(value) == TYPE_OBJECT and is_instance_valid(value) and value is Entity
