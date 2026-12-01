## 第一批联机装备能力白名单；不把未适配的全局/商店/召唤联动当作已经生效。
class_name CoopRelicPolicy
extends RefCounted


static func supports(relic: Relic, actor: Entity) -> bool:
	if relic == null or not relic.inventory_effects.is_empty(): return false
	if CoopLuckRelic.is_luck(relic): return true
	if relic.is_consumable:
		var runtime: CoopConsumableRuntime = CoopConsumableRuntime.new()
		runtime.configure(actor, null, true)
		if not runtime.unsupported_reason(relic).is_empty(): return false
		var upgraded: Relic = relic.duplicate(true) as Relic
		upgraded.leveltip = Relic.LevelTip.LEVELUP
		return runtime.unsupported_reason(upgraded).is_empty()
	var effects: Array[RelicEffect] = relic.effects.duplicate()
	# 连升级后的分支也要验证，避免买入时支持、升级后静默漏效果。
	effects.append_array(relic.great_effects)
	if effects.is_empty(): return false
	for effect: RelicEffect in effects:
		if effect == null: continue
		if effect is GrantActiveSkillEffect:
			if CoopSkillCatalog.for_source(effect.skill_data) == null: return false
		elif not effect is AddStatEffect and not effect is AddDerivedStatEffect and not effect is SellShopRefreshEffect and not effect is AddOutgoingDamageBonusEffect: return false
	return true


static func activate_equipment(actor: Entity, equipment: Equipment, prefix: String) -> Array[Relic]:
	var applied: Array[Relic] = []
	for index: int in range(equipment.equip_slots.size()):
		var slot: Slot = equipment.equip_slots[index]
		if slot == null or slot.item == null or not supports(slot.item, actor): continue
		slot.item.activate_relic(actor, null, "%s_%d" % [prefix, index])
		applied.append(slot.item)
	return applied
