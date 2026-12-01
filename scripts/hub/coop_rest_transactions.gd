## 修整期交易的房主执行器。所有检查通过后才改金币与槽位，不发单人背包信号。
class_name CoopRestTransactions
extends RefCounted


static func apply(member: CoopRunMember, operation: String, index: int, other: int) -> String:
	match operation:
		"bag_swap", "unequip_to", "equipment_swap": return _move(member, operation, index, other)
		"buy": return _buy(member, index)
		"equip": return _equip(member, index, other)
		"unequip": return _unequip(member, index)
		"sell", "discard": return _remove(member, operation, index, other == 1)
		"refresh":
			var cost: int = member.refresh_price()
			if member.gold < cost: return "金币不足"
			member.gold -= cost
			if member.free_refresh_count > 0: member.free_refresh_count -= 1
			member.refresh_shop_now()
			return ""
		"freeze":
			if not member.free_choices.is_empty():
				if index < 0 or index >= 3: return "商品不存在"
				member.free_choices[0]["frozen"][index] = not member.free_choices[0]["frozen"][index]
				return ""
			if index < 0 or index >= member.shop.slot_count or member.shop.current_slot[index].item == null: return "商品不存在"
			member.shop.set_slot_frozen(index, not member.shop.is_slot_frozen(index))
			return ""
		"upgrade": return _upgrade(member)
		"freeze_all": return _freeze_all(member)
	return "未知操作"


## 和单人相同：尚有未冻结商品则全冻，否则全部解冻；一次事务只改本人的商店。
static func _freeze_all(member: CoopRunMember) -> String:
	if not member.free_choices.is_empty(): return "免费奖励请右键单独标记"
	var value: bool = false
	for index: int in range(member.shop.slot_count):
		if member.shop.current_slot[index].item != null and not member.shop.is_slot_frozen(index): value = true
	for index: int in range(member.shop.slot_count):
		member.shop.set_slot_frozen(index, value and member.shop.current_slot[index].item != null)
	return ""


static func _buy(member: CoopRunMember, index: int) -> String:
	if not member.free_choices.is_empty(): return _claim_choice(member, index)
	if index < 0 or index >= member.shop.current_slot.size(): return "商品不存在"
	var slot: Slot = member.shop.current_slot[index]
	if slot == null or slot.item == null: return "商品已售出"
	var price: int = maxi(slot.item.price, 0)
	if member.gold < price: return "金币不足"
	if not CoopRelicMerge.receive(member, slot.item): return "背包已满"
	slot.item = null
	member.shop.set_slot_frozen(index, false)
	member.gold -= price
	return ""


## 房主原子交换槽位；先完成所有限制检查，失败不得移走任何装备。
static func _move(member: CoopRunMember, operation: String, index: int, other: int) -> String:
	var from_gear: bool = operation != "bag_swap"
	var to_gear: bool = operation == "equipment_swap"
	var sources: Array[Slot] = member.equipment.equip_slots if from_gear else member.inventory.slots
	var targets: Array[Slot] = member.equipment.equip_slots if to_gear else member.inventory.slots
	if index < 0 or index >= sources.size() or other < 0 or other >= targets.size(): return "格子不存在"
	var source: Slot = sources[index]
	var target: Slot = targets[other]
	if source == null or target == null or source.item == null: return "来源格为空"
	if source == target: return ""
	if not to_gear and member.inventory.is_slot_locked_for_use(other): return "锁定格不能主动放入装备"
	if not from_gear and member.inventory.is_slot_locked_for_use(index) and target.item != null: return "锁定格不能接收交换物品"
	if not _accepts(target, source.item) or not _accepts(source, target.item): return "格子标签限制不允许放入"
	if from_gear and not to_gear and target.item != null:
		# 反向穿戴复用同一组效果白名单与消耗品限制，不能通过卸装交换绕过。
		return _equip(member, other, index)
	var old: Relic = target.item
	target.item = source.item
	source.item = old
	return ""


static func _claim_choice(member: CoopRunMember, index: int) -> String:
	if index < 0 or index >= 3: return "选项不存在"
	var item: Relic = member.free_choices[0]["items"][index]
	if not CoopRelicMerge.receive(member, item): return "背包已满"
	# receive可能产生新的合成奖励，只移除当前这次机会。
	member.free_choices.pop_front()
	return ""


static func _equip(member: CoopRunMember, index: int, target: int) -> String:
	if index < 0 or index >= member.inventory.slots.size(): return "背包格不存在"
	var source: Slot = member.inventory.slots[index]
	if source == null or source.item == null: return "没有选择装备"
	# 锁定格只接收获得物品的临时溢出，不允许玩家交换塞入新的物品。
	if member.inventory.is_slot_locked_for_use(index) and target >= 0 and target < member.equipment.equip_slots.size() and member.equipment.equip_slots[target].item != null: return "锁定格不能接收交换物品"
	if not CoopRelicPolicy.supports(source.item, member.preview): return "此装备的联机效果尚未接入"
	if target < 0:
		for i: int in range(member.equipment.equip_slots.size()):
			if member.equipment.equip_slots[i].item == null:
				target = i
				break
	if target < 0 or target >= member.equipment.equip_slots.size(): return "装备栏已满，请先选择要替换的装备格"
	if source.item.is_consumable:
		for i: int in range(member.equipment.equip_slots.size()):
			var item: Relic = member.equipment.equip_slots[i].item
			if i != target and item != null and item.is_consumable: return "只能装备一个消耗品"
	var destination: Slot = member.equipment.equip_slots[target]
	if not _accepts(destination, source.item) or not _accepts(source, destination.item): return "格子标签限制不允许放入"
	var old: Relic = destination.item
	destination.item = source.item
	source.item = old
	return ""


static func _unequip(member: CoopRunMember, index: int) -> String:
	if index < 0 or index >= member.equipment.equip_slots.size(): return "装备格不存在"
	var source: Slot = member.equipment.equip_slots[index]
	if source == null or source.item == null: return "装备格为空"
	var destination: int = _empty_inventory(member, false, source.item)
	if destination < 0: return "没有可用的普通背包格，请通过穿戴交换"
	member.inventory.slots[destination].item = source.item
	source.item = null
	return ""


static func _remove(member: CoopRunMember, operation: String, index: int, equipped: bool) -> String:
	var slots: Array[Slot] = member.equipment.equip_slots if equipped else member.inventory.slots
	if index < 0 or index >= slots.size() or slots[index] == null or slots[index].item == null: return "装备不存在"
	var item: Relic = slots[index].item
	if operation == "sell":
		if not CoopRelicPolicy.supports(item, member.preview): return "此装备的联机出售效果尚未接入"
		member.gold += item.get_effective_sell_price()
	slots[index].item = null
	if operation == "sell":
		# 原出售效果只读取卖家的私有商店入口，不发送单机交易信号。
		var shop_access: RelicShopAccess = RelicShopAccess.new(member.refresh_shop_now, member.add_shop_free_refreshes)
		item.sell_relic(member.preview, null, "coop_sold_%s" % item.id, shop_access)
	return ""


static func _empty_inventory(member: CoopRunMember, allow_overflow: bool, item: Relic) -> int:
	for locked: bool in [false, true]:
		if locked and not allow_overflow: break
		for index: int in range(member.inventory.slots.size()):
			var slot: Slot = member.inventory.slots[index]
			if slot != null and slot.item == null and member.inventory.is_slot_locked_for_use(index) == locked and _accepts(slot, item): return index
	return -1


static func _accepts(slot: Slot, relic: Relic) -> bool:
	if relic == null: return true
	for tag: RelicTag in relic.tags:
		if tag != null and slot.limit_tag.has(tag.tag_name): return false
	return true


static func upgrade_data(member: CoopRunMember) -> ShopLevelData:
	for data: ShopLevelData in member.shop_config.level_data:
		if data != null and data.level == member.shop.level + 1: return data
	return null


static func _upgrade(member: CoopRunMember) -> String:
	var data: ShopLevelData = upgrade_data(member)
	if data == null: return "商店已达到配置的最高等级"
	if member.gold < maxi(data.upgrade_cost, 0): return "金币不足"
	for effect: ShopEffect in data.effects:
		if effect != null and not effect is AddSlotEffect: return "此商店升级效果尚未适配"
	var previous_count: int = member.shop.slot_count
	member.gold -= maxi(data.upgrade_cost, 0)
	member.shop.level = data.level
	for effect: ShopEffect in data.effects:
		if effect != null: effect.apply(member.shop)
	member.refresh_stock(false, previous_count)
	return ""
