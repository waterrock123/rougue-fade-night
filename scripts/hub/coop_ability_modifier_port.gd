## 原生状态的冷却修正端口。每位玩家独立，不复制状态效果，也不运行单人输入控制器。
class_name CoopAbilityModifierPort
extends Node

var model: CoopCombatState
var peer_id: int
var modifiers: Dictionary = {}


func set_cooldown_modifier(key: Variant, data: Dictionary) -> void:
	modifiers[str(key)] = data.duplicate(true)
	if not data.get("reset_current_cooldowns", false): return
	for slot: int in model.skills.loadouts.get(peer_id, {}):
		if _matches(data, slot): model.skills.times(slot)[peer_id] = 0.0


func clear_cooldown_modifier(key: Variant) -> void:
	modifiers.erase(str(key))


func cooldown(slot: int, original: float) -> float:
	var value: float = original
	var fixed: float = INF
	for data: Dictionary in modifiers.values():
		if not _matches(data, slot): continue
		if float(data.get("cooldown_override", -1.0)) >= 0.0: fixed = minf(fixed, float(data["cooldown_override"]))
		value = value * float(data.get("cooldown_multiplier", 1.0)) - float(data.get("flat_reduction", 0.0))
	if is_finite(fixed): return fixed
	return 0.0 if original <= 0.0 else maxf(value, 0.05)


func _matches(data: Dictionary, slot: int) -> bool:
	var definition: CoopSkillDefinition = model.skills.definition(peer_id, slot)
	if definition == null: return false
	var source: Resource = definition.source_data()
	var ids: Array = data.get("target_ability_ids", [])
	var slots: Array = data.get("target_slot_indices", [])
	if data.get("excluded_slot_indices", []).has(slot): return false
	# 与单人一致：显式技能ID优先于目标栏位，排除栏位始终优先。
	if not ids.is_empty(): return source != null and ids.has(source.get("id"))
	return slots.is_empty() or slots.has(slot)
