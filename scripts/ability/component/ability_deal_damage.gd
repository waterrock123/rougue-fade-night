## 对 AbilityContext.targets 中的实体造成一次 DamageData 伤害。支持暴击、伤害类型、标签和属性成长公式。
class_name AbilityDealDamage
extends AbilityComponent

@export var damage: float = 10.0
@export var can_crit: bool = true
@export var damage_types: Array[int] = [DamageData.DamageType.PHYSICAL]
@export var tags: Array[String] = ["skill"]
@export var scaling_rule: DamageScalingRule = DamageScalingRule.new()
## 普通直接攻击默认造成 12 点削韧；持续或纯效果伤害应在场景中改为 0。
@export var poise_damage: float = 12.0


# 对当前上下文中的目标逐个造成伤害。
# 这里负责创建 DamageData，并把“这次攻击的成长公式”一起塞进去。
func _activate(context: AbilityContext):
	if context == null or not context.is_caster_action_valid():
		return
	var submission: SkillDamageSubmission = context.create_damage_submission()
	for target: Variant in context.targets:
		if not context.is_caster_action_valid():
			return
		if typeof(target) != TYPE_OBJECT or not is_instance_valid(target) or not target is Entity: continue
		if not submission.submit(_make_request(context, target)): continue
		for child: Node in get_children():
			if child is AbilityComponent: child.activate(context)


func _make_request(context: AbilityContext, target: Entity) -> SkillDamageRequest:
	var request: SkillDamageRequest = SkillDamageRequest.create(damage, damage_types, tags)
	request.source = context.caster
	request.target = target
	request.can_crit = can_crit
	request.scaling_rule = scaling_rule
	request.poise_damage = poise_damage
	if is_instance_valid(context.ability):
		request.ability_id = context.ability.id
		request.slot_index = context.ability.runtime_slot_index
	request.element_tags = context.element_tags.duplicate()
	request.cast_record = context.cast_record
	request.damage_multiplier = context.cast_record.damage_multiplier
	return request
