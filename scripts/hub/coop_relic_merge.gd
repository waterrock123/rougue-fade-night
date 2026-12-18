## 房主局部合成器：装备栏与背包共同计数，不发送单人 EventBus。
class_name CoopRelicMerge
extends RefCounted


static func receive(member: CoopRunMember, relic: Relic, allow_overflow: bool = true) -> bool:
	for locked: bool in [false, true]:
		if locked and not allow_overflow: break
		for index: int in range(member.inventory.slots.size()):
			var slot: Slot = member.inventory.slots[index]
			if slot.item == null and member.inventory.is_slot_locked_for_use(index) == locked and _accepts(slot, relic):
				slot.item = relic
				resolve(member)
				return true
	# 满背包时允许新获得的装备作为外部材料，不需要先占一个空格。
	var matches: Array[Slot] = _matches(member, relic)
	var required: int = maxi(relic.upgrade_merge_count, 2)
	if matches.size() < required - 1: return false
	# 外部材料也必须满足目标格标签限制，不能借合成绕过槽位限制。
	if not _accepts(matches[0], relic): return false
	var upgraded: Relic = _upgraded(member, relic)
	if upgraded == null: return false
	_commit(member, matches.slice(0, required - 1), upgraded)
	resolve(member)
	return true


static func resolve(member: CoopRunMember) -> int:
	var count: int = 0
	var slots: Array[Slot] = member.equipment.equip_slots.duplicate()
	slots.append_array(member.inventory.slots)
	for slot: Slot in slots:
		if slot.item == null: continue
		var relic: Relic = slot.item
		var required: int = maxi(relic.upgrade_merge_count, 2)
		var matches: Array[Slot] = _matches(member, relic)
		if matches.size() < required: continue
		var upgraded: Relic = _upgraded(member, relic)
		if upgraded == null: continue
		_commit(member, matches.slice(0, required), upgraded)
		count += 1
	return count


static func _matches(member: CoopRunMember, relic: Relic) -> Array[Slot]:
	var result: Array[Slot] = []
	if CoopLuckRelic.is_luck(relic) or relic.is_temporary or relic.leveltip != Relic.LevelTip.UNLEVELUP: return result
	var slots: Array[Slot] = member.equipment.equip_slots.duplicate()
	slots.append_array(member.inventory.slots)
	for slot: Slot in slots:
		var item: Relic = slot.item
		if item != null and item.id == relic.id and not item.is_temporary and item.leveltip == Relic.LevelTip.UNLEVELUP and _accepts(slot, relic): result.append(slot)
	return result


static func _accepts(slot: Slot, item: Relic) -> bool:
	for tag: RelicTag in item.tags:
		if tag != null and slot.limit_tag.has(tag.tag_name): return false
	return true


static func _upgraded(member: CoopRunMember, relic: Relic) -> Relic:
	var result: Relic = member._copy(relic) as Relic
	result.leveltip = Relic.LevelTip.LEVELUP
	return result if CoopRelicPolicy.supports(result, member.preview) else null


static func _commit(member: CoopRunMember, slots: Array[Slot], upgraded: Relic) -> void:
	# 优先保留左侧已穿戴位置；全部材料消耗后只写回一件，保留格子锁定属性。
	for slot: Slot in slots: slot.item = null
	slots[0].item = upgraded
	member.queue_merge_reward()
