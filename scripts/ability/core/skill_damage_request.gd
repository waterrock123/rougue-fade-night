## 一次命中的共享描述，不负责扣血、不读取属性，也不直接通过RPC传输。
## 单人source/target为Entity，联机为可信注册表的编号，由各自适配器校验。
@tool
class_name SkillDamageRequest
extends RefCounted

var source: Variant
var target: Variant
var base_damage: float = 0.0
var damage_types: Array[int] = []
var tags: Array[String] = []
var can_crit: bool = true
var scaling_rule: Resource
var ability_id: StringName = &""
var slot_index: int = -1
var poise_damage: float = 0.0
var element_tags: Array[StringName] = []
var cast_record: RefCounted
var damage_multiplier: float = 1.0


static func create(amount: float, types: Array[int], damage_tags: Array[String]) -> SkillDamageRequest:
	var request: SkillDamageRequest = SkillDamageRequest.new()
	request.base_damage = amount
	request.damage_types = types.duplicate()
	request.tags = damage_tags.duplicate()
	return request


func is_valid() -> bool:
	return is_finite(base_damage) and base_damage >= 0.0 and is_finite(poise_damage) and is_finite(damage_multiplier) and damage_multiplier >= 0.0 and is_finite(base_damage * damage_multiplier)
